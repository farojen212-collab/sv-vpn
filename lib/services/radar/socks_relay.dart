/// Buffered raw-socket transport for the Internet Radar, plus a small SOCKS5
/// client used to probe a method through its local loopback proxy port.
///
/// Adapted from MLM Scout's socket yardstick (Original developer: mlmvpn —
/// https://github.com/mlmvpn). Raw sockets are used instead of `Socket` so a
/// SOCKS handshake can be read without losing the byte stream, and TLS can
/// then be upgraded in place with `RawSecureSocket.secure`.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Thrown when the user stopped the run (or the probe was cancelled).
class RadarAborted implements Exception {
  const RadarAborted();

  @override
  String toString() => 'RadarAborted';
}

/// Thrown when the far end closed the connection before enough bytes arrived.
class RadarEof implements Exception {
  const RadarEof();

  @override
  String toString() => 'RadarEof';
}

/// A local SOCKS5 proxy refused to connect (or spoke something else).
class Socks5Exception implements Exception {
  const Socks5Exception(this.message);

  final String message;

  @override
  String toString() => 'Socks5Exception: $message';
}

/// Cancels every connection opened under it, so a stopped run never waits out
/// a probe's timeout.
class RadarAbort {
  final Completer<void> _completer = Completer<void>();
  final Set<RadarConn> _connections = <RadarConn>{};

  bool get aborted => _completer.isCompleted;
  Future<void> get whenAborted => _completer.future;

  void check() {
    if (aborted) throw const RadarAborted();
  }

  void _attach(RadarConn c) {
    _connections.add(c);
    if (aborted) c.destroy();
  }

  void _detach(RadarConn c) {
    _connections.remove(c);
  }

  void abort() {
    if (_completer.isCompleted) return;
    _completer.complete();
    for (final c in _connections.toList(growable: false)) {
      c.destroy();
    }
    _connections.clear();
  }
}

/// Byte queue fed by the socket listener. A null [error] with [closed] set is
/// an orderly EOF after any buffered bytes are drained.
class _Incoming {
  final ListQueue<Uint8List> _chunks = ListQueue<Uint8List>();
  final List<Completer<void>> _waiters = <Completer<void>>[];
  int _head = 0;
  int _length = 0;
  bool _closed = false;
  Object? _error;

  int get length => _length;
  bool get closed => _closed;
  Object? get error => _error;

  void add(Uint8List data) {
    if (data.isEmpty) return;
    _chunks.add(data);
    _length += data.length;
    _wake();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _wake();
  }

  void fail(Object error, {bool force = false}) {
    if (_closed && !force) return;
    _error ??= error;
    _wake();
  }

  void clear() {
    _chunks.clear();
    _head = 0;
    _length = 0;
  }

  void reset() {
    clear();
    _closed = false;
    _error = null;
  }

  int indexOfNewline() {
    var seen = 0;
    var first = true;
    for (final chunk in _chunks) {
      final start = first ? _head : 0;
      for (var i = start; i < chunk.length; i++) {
        if (chunk[i] == 0x0A) return seen + (i - start);
      }
      seen += chunk.length - start;
      first = false;
    }
    return -1;
  }

  Uint8List take(int n) {
    final want = math.min(n, _length);
    if (want <= 0) return Uint8List(0);
    final out = Uint8List(want);
    var written = 0;
    while (written < want) {
      final chunk = _chunks.first;
      final avail = chunk.length - _head;
      final take = math.min(avail, want - written);
      out.setRange(written, written + take, chunk, _head);
      written += take;
      _head += take;
      if (_head >= chunk.length) {
        _chunks.removeFirst();
        _head = 0;
      }
    }
    _length -= written;
    return out;
  }

  Future<void> waitMore(Duration timeout) {
    if (_length > 0 || _closed || _error != null) return Future.value();
    final c = Completer<void>();
    _waiters.add(c);
    return c.future.timeout(
      timeout,
      onTimeout: () {
        _waiters.remove(c);
        throw TimeoutException('radar read timeout', timeout);
      },
    );
  }

  void _wake() {
    if (_waiters.isEmpty) return;
    final list = List<Completer<void>>.of(_waiters);
    _waiters.clear();
    for (final c in list) {
      if (!c.isCompleted) c.complete();
    }
  }
}

/// One TCP connection with a byte-queue reader, writable directly, and able to
/// upgrade itself to TLS in place (so a SOCKS5-tunnelled connection can speak
/// HTTPS). Every wait is bounded by the timeout the caller passes.
class RadarConn {
  RadarConn._(this._sock, this._abort) {
    _abort?._attach(this);
    _listen();
  }

  RawSocket? _sock;
  StreamSubscription<RawSocketEvent>? _sub;
  final RadarAbort? _abort;
  final _Incoming _in = _Incoming();
  Uint8List _out = Uint8List(0);
  int _outOffset = 0;
  bool _destroyed = false;

  bool get isDestroyed => _destroyed;
  bool get isSecure => _sock is RawSecureSocket;

  void _listen() {
    final s = _sock;
    if (s == null) return;
    _sub = s.listen(
      _onEvent,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  void _onEvent(RawSocketEvent event) {
    final s = _sock;
    if (s == null || _destroyed) return;
    if (event == RawSocketEvent.write) {
      _flushWrites();
      return;
    }
    if (event != RawSocketEvent.read && event != RawSocketEvent.readClosed) {
      return;
    }
    try {
      // Only read what the socket reports as available: calling read() with
      // nothing buffered can spuriously fail on some platforms.
      while (!_destroyed) {
        final avail = s.available();
        if (avail <= 0) break;
        final data = s.read(avail);
        if (data == null || data.isEmpty) break;
        _in.add(data);
      }
    } catch (e) {
      if (!_destroyed && event != RawSocketEvent.readClosed) _in.fail(e);
    }
    if (event == RawSocketEvent.readClosed) _in.close();
  }

  void _onError(Object error, StackTrace stack) {
    if (!_destroyed) _in.fail(error);
  }

  void _onDone() {
    if (!_destroyed) _in.close();
  }

  /// Sends all of [data]; bytes the socket cannot take right now are queued
  /// and written when it reports itself writable.
  void write(List<int> data) {
    final s = _sock;
    if (s == null || _destroyed) {
      if (_abort?.aborted ?? false) throw const RadarAborted();
      throw const SocketException('connection is closed');
    }
    if (data.isEmpty) return;
    if (_outOffset >= _out.length) {
      _out = Uint8List.fromList(data);
      _outOffset = 0;
    } else {
      final remain = _out.length - _outOffset;
      final merged = Uint8List(remain + data.length);
      merged.setRange(0, remain, _out, _outOffset);
      merged.setRange(remain, merged.length, data);
      _out = merged;
      _outOffset = 0;
    }
    _flushWrites();
  }

  void _flushWrites() {
    final s = _sock;
    if (s == null || _destroyed) return;
    while (_outOffset < _out.length) {
      final remaining = _out.length - _outOffset;
      final n = s.write(_out, _outOffset, remaining);
      if (n <= 0) break;
      _outOffset += n;
      // A short write means the socket wants us to wait for writability.
      if (n < remaining) break;
    }
    if (_outOffset < _out.length) {
      try {
        if (!s.writeEventsEnabled) s.writeEventsEnabled = true;
      } catch (_) {}
    } else if (_out.isNotEmpty) {
      _out = Uint8List(0);
      _outOffset = 0;
    }
  }

  /// Reads one line ending in `\n` (the `\r` and `\n` are stripped). Returns
  /// null when the connection closes before any byte of a line.
  Future<String?> readLine({
    int maxLen = 8192,
    required Duration timeout,
  }) async {
    final out = BytesBuilder();
    while (true) {
      final idx = _in.indexOfNewline();
      if (idx >= 0) {
        final part = _in.take(idx + 1);
        final line = Uint8List(part.length - 1);
        line.setRange(0, line.length, part);
        if (out.isEmpty) {
          var end = line.length;
          if (end > 0 && line[end - 1] == 0x0D) end--;
          if (end > maxLen) throw const FormatException('line too long');
          return latin1.decode(line.sublist(0, end));
        }
        out.add(line);
        var full = out.toBytes();
        if (full.isNotEmpty && full.last == 0x0D) {
          full = full.sublist(0, full.length - 1);
        }
        if (full.length > maxLen) throw const FormatException('line too long');
        return latin1.decode(full);
      }
      if (_in.length > 0) {
        final room = maxLen + 2 - out.length;
        if (room <= 0) throw const FormatException('line too long');
        out.add(_in.take(math.min(_in.length, room)));
        if (out.length > maxLen + 1) throw const FormatException('line too long');
        continue;
      }
      final err = _in.error;
      if (err != null) throw err;
      if (_in.closed) {
        if (out.isEmpty) return null;
        var full = out.toBytes();
        if (full.isNotEmpty && full.last == 0x0D) {
          full = full.sublist(0, full.length - 1);
        }
        if (full.length > maxLen) throw const FormatException('line too long');
        return latin1.decode(full);
      }
      await _in.waitMore(timeout);
    }
  }

  Future<Uint8List> readExact(int n, {required Duration timeout}) async {
    if (n <= 0) return Uint8List(0);
    final out = Uint8List(n);
    var got = 0;
    while (got < n) {
      if (_in.length > 0) {
        final take = math.min(n - got, _in.length);
        final chunk = _in.take(take);
        out.setRange(got, got + take, chunk);
        got += take;
        continue;
      }
      final err = _in.error;
      if (err != null) throw err;
      if (_in.closed) throw const RadarEof();
      await _in.waitMore(timeout);
    }
    return out;
  }

  /// Waits for any buffered bytes and returns up to [maxBytes] of them, or
  /// null once the connection closed with nothing left.
  Future<Uint8List?> readChunk(
    int maxBytes, {
    required Duration timeout,
  }) async {
    while (true) {
      if (_in.length > 0) {
        return _in.take(math.min(maxBytes, _in.length));
      }
      final err = _in.error;
      if (err != null) throw err;
      if (_in.closed) return null;
      await _in.waitMore(timeout);
    }
  }

  /// Upgrades this connection to TLS for [host] (SNI and certificate name).
  /// When [verify] is false an untrusted certificate is accepted (used only
  /// for the "is a domestic site reachable" probe, as in MLM Scout).
  Future<void> secure(
    String host, {
    required Duration timeout,
    bool verify = true,
  }) async {
    final raw = _sock;
    if (raw == null || _destroyed) {
      if (_abort?.aborted ?? false) throw const RadarAborted();
      throw const SocketException('connection is closed');
    }
    if (raw is RawSecureSocket) return;
    final sub = _sub;
    if (sub == null) throw StateError('connection is not listening');
    _in.reset();

    final Future<RawSecureSocket> handshake = RawSecureSocket.secure(
      raw,
      subscription: sub,
      host: host,
      onBadCertificate: verify ? null : (X509Certificate _) => true,
    );
    final abort = _abort;
    RawSecureSocket secure;
    try {
      final raced = abort == null
          ? handshake
          : Future.any<RawSecureSocket>([
              handshake,
              abort.whenAborted
                  .then<RawSecureSocket>((_) => throw const RadarAborted()),
            ]);
      secure = await raced.timeout(timeout);
    } catch (e) {
      destroy();
      if (abort?.aborted ?? false) throw const RadarAborted();
      rethrow;
    }
    if (_destroyed || (abort?.aborted ?? false)) {
      try {
        _killRaw(secure);
      } catch (_) {}
      throw const RadarAborted();
    }
    _sock = secure;
    _sub = null;
    _in.reset();
    _listen();
    _flushWrites();
  }

  /// Tears the connection down immediately and wakes every waiting reader.
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    _abort?._detach(this);
    final s = _sock;
    _sock = null;
    _killRaw(s);
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      try {
        unawaited(sub.cancel().catchError((Object _) {}));
      } catch (_) {}
    }
    _out = Uint8List(0);
    _outOffset = 0;
    _in.fail(const RadarAborted(), force: true);
  }
}

/// Closes a raw socket immediately without waiting for the graceful close.
void _killRaw(RawSocket? s) {
  if (s == null) return;
  try {
    s.shutdown(SocketDirection.both);
  } catch (_) {}
  try {
    unawaited(s.close().then<void>((_) {}, onError: (Object _) {}));
  } catch (_) {}
}

/// Resolves [host] to an address, preferring IPv4 when both families exist.
/// An IP literal is returned as-is without asking a resolver.
Future<InternetAddress> resolveRadarHost(
  String host, {
  int timeoutMs = 5000,
  bool ipv4Only = false,
  RadarAbort? abort,
}) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return literal;
  abort?.check();
  final lookup = InternetAddress.lookup(host);
  final raced = abort == null
      ? lookup
      : Future.any<List<InternetAddress>>([
          lookup,
          abort.whenAborted
              .then<List<InternetAddress>>((_) => throw const RadarAborted()),
        ]);
  final list = await raced.timeout(Duration(milliseconds: timeoutMs));
  if (abort?.aborted ?? false) throw const RadarAborted();
  if (list.isEmpty) throw SocketException('no address for $host');
  for (final a in list) {
    if (a.type == InternetAddressType.IPv4) return a;
  }
  if (ipv4Only) throw SocketException('no IPv4 address for $host');
  return list.first;
}

/// Opens a direct TCP connection over the phone's own line.
Future<RadarConn> openRawTcp(
  String host,
  int port, {
  InternetAddress? address,
  required int timeoutMs,
  RadarAbort? abort,
}) async {
  abort?.check();
  final target =
      address ?? await resolveRadarHost(host, timeoutMs: timeoutMs, abort: abort);
  abort?.check();
  final timeout = Duration(milliseconds: timeoutMs);
  ConnectionTask<RawSocket>? task;
  try {
    task = await RawSocket.startConnect(target, port).timeout(timeout);
    final socketFuture = task.socket;
    final RawSocket sock;
    if (abort == null) {
      sock = await socketFuture.timeout(timeout);
    } else {
      sock = await Future.any<RawSocket>([
        socketFuture,
        abort.whenAborted
            .then<RawSocket>((_) => throw const RadarAborted()),
      ]).timeout(timeout);
    }
    if (abort?.aborted ?? false) {
      _killRaw(sock);
      throw const RadarAborted();
    }
    try {
      sock.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    return RadarConn._(sock, abort);
  } catch (e) {
    final t = task;
    if (t != null) {
      try {
        final late = t.socket;
        unawaited(late.then<void>((s) {
          _killRaw(s);
        }, onError: (Object _) {}));
        t.cancel();
      } catch (_) {}
    }
    if (abort?.aborted ?? false) throw const RadarAborted();
    rethrow;
  }
}

/// Performs the SOCKS5 no-auth CONNECT handshake for [host]:[port] on [conn].
/// Host names are sent unresolved (ATYP 3) so the far end resolves them.
Future<void> socks5Connect(
  RadarConn conn,
  String host,
  int port, {
  required int timeoutMs,
}) async {
  final timeout = Duration(milliseconds: timeoutMs);
  conn.write(const [0x05, 0x01, 0x00]);
  final greeting = await conn.readExact(2, timeout: timeout);
  if (greeting[0] != 0x05) {
    throw Socks5Exception('bad greeting version ${greeting[0]}');
  }
  if (greeting[1] != 0x00) {
    throw Socks5Exception('no-auth method rejected (${greeting[1]})');
  }

  final request = BytesBuilder();
  request.addByte(0x05);
  request.addByte(0x01);
  request.addByte(0x00);
  final literal = InternetAddress.tryParse(host);
  if (literal != null && literal.type == InternetAddressType.IPv4) {
    request.addByte(0x01);
    request.add(literal.rawAddress);
  } else if (literal != null && literal.type == InternetAddressType.IPv6) {
    request.addByte(0x04);
    request.add(literal.rawAddress);
  } else {
    final name = ascii.encode(host);
    if (name.isEmpty || name.length > 255) {
      throw Socks5Exception('bad host name');
    }
    request.addByte(0x03);
    request.addByte(name.length);
    request.add(name);
  }
  request.addByte((port >> 8) & 0xFF);
  request.addByte(port & 0xFF);
  conn.write(request.toBytes());

  final head = await conn.readExact(4, timeout: timeout);
  if (head[0] != 0x05) {
    throw Socks5Exception('bad reply version ${head[0]}');
  }
  if (head[1] != 0x00) {
    throw Socks5Exception('connect refused (code ${head[1]})');
  }
  final atyp = head[3];
  var addrLen = 0;
  if (atyp == 0x01) {
    addrLen = 4;
  } else if (atyp == 0x04) {
    addrLen = 16;
  } else if (atyp == 0x03) {
    final l = await conn.readExact(1, timeout: timeout);
    addrLen = l[0];
  } else {
    throw Socks5Exception('bad address type $atyp');
  }
  if (addrLen > 0) await conn.readExact(addrLen, timeout: timeout);
  await conn.readExact(2, timeout: timeout);
}

/// Opens `host:port` through the local SOCKS5 proxy on `127.0.0.1:[socksPort]`.
Future<RadarConn> openViaSocks5(
  int socksPort,
  String host,
  int port, {
  required int timeoutMs,
  RadarAbort? abort,
}) async {
  final conn = await openRawTcp(
    '127.0.0.1',
    socksPort,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  try {
    await socks5Connect(conn, host, port, timeoutMs: timeoutMs);
    return conn;
  } catch (e) {
    conn.destroy();
    if (abort?.aborted ?? false) throw const RadarAborted();
    rethrow;
  }
}
