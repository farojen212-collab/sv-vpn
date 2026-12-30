/// The Radar's shared yardstick: the same real requests, measured either
/// through a method's local SOCKS5 port (the name resolved at the far end, as
/// an app's traffic would be) or straight over the phone's own line.
///
/// Targets and rules mirror MLM Scout's ScoutNet (Original developer: mlmvpn
/// — https://github.com/mlmvpn). Targets are deliberately not on Cloudflare
/// only where a Worker-based method could not reach them; the verify host is
/// Google's 204, small and everywhere.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'socks_relay.dart';

/// Google's 204: "data went through" means this answered.
const String kRadarVerifyHost = 'www.gstatic.com';

/// Filtered in Iran by name: a tunnel must open it to be more than "weak".
const String kRadarFilteredHost = 'www.youtube.com';
const String kRadarPath204 = '/generate_204';
const String kRadarSpeedUrl =
    'https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb';
const String kRadarUserAgent = 'Mozilla/5.0 (Linux; Android) SVVPN-Radar';

/// Direct-line speed sources tried in order: Google's host refuses Iranian
/// addresses, the following ones are served to anyone.
const List<String> kRadarDirectSpeedUrls = [
  kRadarSpeedUrl,
  'https://speed.cloudflare.com/__down?bytes=25000000',
  'https://cachefly.cachefly.net/50mb.test',
];

class RadarHit {
  const RadarHit(this.ms, this.date);

  final int ms;
  final String? date;
}

class RadarResp {
  const RadarResp(this.code, this.headers, this.body);

  final int code;
  final Map<String, String> headers;
  final Uint8List body;
}

class RadarSpeed {
  const RadarSpeed(this.bytes, this.ms);

  final int bytes;
  final int ms;

  double get mbps =>
      ms <= 0 ? 0.0 : bytes * 8.0 / 1000000.0 / (ms / 1000.0);
}

class _Deadline {
  _Deadline(int timeoutMs)
      : _timeoutMs = timeoutMs,
        _watch = Stopwatch()..start();

  final int _timeoutMs;
  final Stopwatch _watch;

  Duration get left {
    final ms = _timeoutMs - _watch.elapsedMilliseconds;
    return Duration(milliseconds: ms < 1 ? 1 : ms);
  }

  void check() {
    if (_watch.elapsedMilliseconds >= _timeoutMs) {
      throw TimeoutException('radar timeout', Duration(milliseconds: _timeoutMs));
    }
  }
}

Future<RadarConn> _open(
  int? socksPort,
  String host,
  int port,
  InternetAddress? address,
  int timeoutMs,
  RadarAbort? abort,
) {
  if (socksPort != null) {
    return openViaSocks5(socksPort, host, port, timeoutMs: timeoutMs, abort: abort);
  }
  return openRawTcp(
    host,
    port,
    address: address,
    timeoutMs: timeoutMs,
    abort: abort,
  );
}

/// One HTTP/1.1 response on an open connection.
Future<RadarResp> readRadarHttp(
  RadarConn conn, {
  int maxBody = 16 * 1024,
  required Duration timeout,
}) async {
  final deadline = _Deadline(timeout.inMilliseconds);
  final status = await conn.readLine(timeout: deadline.left);
  if (status == null) throw const RadarEof();
  final match = RegExp(r'^HTTP/1\.[01] (\d{3})').firstMatch(status);
  if (match == null) throw const FormatException('not http');
  final code = int.parse(match.group(1)!);
  final headers = <String, String>{};
  while (true) {
    final line = await conn.readLine(timeout: deadline.left);
    if (line == null || line.isEmpty) break;
    final i = line.indexOf(':');
    if (i > 0) {
      headers[line.substring(0, i).trim().toLowerCase()] =
          line.substring(i + 1).trim();
    }
  }
  if (code == 204 || code == 304 || (code >= 100 && code < 200)) {
    return RadarResp(code, headers, Uint8List(0));
  }
  final body = BytesBuilder();
  final te = headers['transfer-encoding']?.toLowerCase() ?? '';
  if (te.contains('chunked')) {
    while (body.length < maxBody) {
      final sizeLine = await conn.readLine(timeout: deadline.left);
      if (sizeLine == null) break;
      final sizeStr = sizeLine.split(';').first.trim();
      final size = int.tryParse(sizeStr, radix: 16);
      if (size == null) break;
      if (size == 0) {
        await conn.readLine(timeout: deadline.left);
        break;
      }
      final want = min(size, maxBody - body.length);
      if (want > 0) {
        body.add(await conn.readExact(want, timeout: deadline.left));
      }
      if (want < size) {
        var left = size - want;
        while (left > 0) {
          final chunk =
              await conn.readChunk(min(left, 8192), timeout: deadline.left);
          if (chunk == null) break;
          left -= chunk.length;
        }
      }
      await conn.readLine(timeout: deadline.left);
    }
  } else {
    final len = int.tryParse(headers['content-length'] ?? '');
    if (len != null) {
      final want = min(len, maxBody);
      if (want > 0) {
        body.add(await conn.readExact(want, timeout: deadline.left));
      }
    } else {
      while (body.length < maxBody) {
        final chunk = await conn.readChunk(
          min(8192, maxBody - body.length),
          timeout: deadline.left,
        );
        if (chunk == null) break;
        body.add(chunk);
      }
    }
  }
  return RadarResp(code, headers, body.toBytes());
}

Future<RadarResp> _getOn(
  RadarConn conn,
  String host,
  String path, {
  required bool keepAlive,
  int maxBody = 16 * 1024,
  int timeoutMs = 8000,
}) async {
  final sb = StringBuffer()
    ..write('GET $path HTTP/1.1\r\n')
    ..write('Host: $host\r\n')
    ..write('User-Agent: $kRadarUserAgent\r\n')
    ..write('Accept: */*\r\n')
    ..write('Connection: ${keepAlive ? 'keep-alive' : 'close'}\r\n\r\n');
  conn.write(ascii.encode(sb.toString()));
  return readRadarHttp(
    conn,
    maxBody: maxBody,
    timeout: Duration(milliseconds: timeoutMs),
  );
}

Future<RadarResp?> _getHttps(
  int? socksPort,
  String host,
  String path, {
  int maxBody = 16 * 1024,
  int timeoutMs = 8000,
  int port = 443,
  InternetAddress? address,
  RadarAbort? abort,
}) async {
  RadarConn? conn;
  try {
    abort?.check();
    conn = await _open(socksPort, host, port, address, timeoutMs, abort);
    await conn.secure(host, timeout: Duration(milliseconds: timeoutMs));
    return await _getOn(
      conn,
      host,
      path,
      keepAlive: false,
      maxBody: maxBody,
      timeoutMs: timeoutMs,
    );
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    conn?.destroy();
  }
}

/// A 204 from [host] over HTTPS, timed from the first byte sent; the server's
/// Date header travels with it.
Future<RadarHit?> radarHttps204({
  int? socksPort,
  String host = kRadarVerifyHost,
  int timeoutMs = 10000,
  InternetAddress? address,
  RadarAbort? abort,
}) async {
  final sw = Stopwatch()..start();
  final resp = await _getHttps(
    socksPort,
    host,
    kRadarPath204,
    maxBody: 0,
    timeoutMs: timeoutMs,
    address: address,
    abort: abort,
  );
  if (resp == null || resp.code != 204) return null;
  return RadarHit(sw.elapsedMilliseconds, resp.headers['date']);
}

/// Plain HTTP over the phone's own line, to see whether the line rewrites
/// unencrypted traffic.
Future<RadarResp?> radarHttpPlain({
  String host = 'connectivitycheck.gstatic.com',
  String path = kRadarPath204,
  int timeoutMs = 6000,
  RadarAbort? abort,
}) async {
  RadarConn? conn;
  try {
    conn = await openRawTcp(host, 80, timeoutMs: timeoutMs, abort: abort);
    return await _getOn(
      conn,
      host,
      path,
      keepAlive: false,
      maxBody: 4096,
      timeoutMs: timeoutMs,
    );
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    conn?.destroy();
  }
}

/// [n] small HTTPS requests on ONE open connection through [socksPort] (or
/// straight over the active route when null, e.g. while OpenVPN's TUN is up),
/// each timed on its own. The first request (which pays for the handshakes) is
/// not counted. A connection the far end closes is reopened and the train goes
/// on; an empty list means nothing answered at all.
Future<List<int>> radarLatencyTrain({
  int? socksPort,
  int n = 8,
  int timeoutMs = 6000,
  RadarAbort? abort,
}) async {
  final out = <int>[];

  Future<RadarConn> openAndWarm() async {
    final c = await _open(socksPort, kRadarVerifyHost, 443, null, timeoutMs, abort);
    try {
      await c.secure(kRadarVerifyHost, timeout: Duration(milliseconds: timeoutMs));
      final r = await _getOn(
        c,
        kRadarVerifyHost,
        kRadarPath204,
        keepAlive: true,
        maxBody: 0,
        timeoutMs: timeoutMs,
      );
      if (r.code != 204) throw const SocketException('not 204');
      return c;
    } catch (e) {
      c.destroy();
      if (e is RadarAborted) rethrow;
      rethrow;
    }
  }

  RadarConn? conn;
  var failures = 0;
  try {
    conn = await openAndWarm();
    while (out.length < n && failures < 3) {
      final c = conn;
      if (c == null) break;
      final sw = Stopwatch()..start();
      var ok = false;
      try {
        final r = await _getOn(
          c,
          kRadarVerifyHost,
          kRadarPath204,
          keepAlive: true,
          maxBody: 0,
          timeoutMs: timeoutMs,
        );
        ok = r.code == 204;
      } catch (e) {
        if (e is RadarAborted) rethrow;
        ok = false;
      }
      if (ok) {
        out.add(sw.elapsedMilliseconds);
      } else {
        failures++;
        c.destroy();
        conn = null;
        try {
          conn = await openAndWarm();
        } catch (e) {
          if (e is RadarAborted) rethrow;
          conn = null;
        }
      }
    }
  } catch (e) {
    if (e is RadarAborted) rethrow;
  } finally {
    conn?.destroy();
  }
  return out;
}

/// Where a method comes out, asked through it; two letters or null. The first
/// source is not on Cloudflare.
Future<String?> radarExitCountry({
  int? socksPort,
  int timeoutMs = 6000,
  RadarAbort? abort,
}) async {
  String? cc(String? s) {
    final v = s?.trim().toUpperCase();
    if (v == null || !RegExp(r'^[A-Z]{2}$').hasMatch(v)) return null;
    return v;
  }

  final info = await _getHttps(
    socksPort,
    'ipinfo.io',
    '/json',
    maxBody: 2048,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  if (info != null) {
    final body = utf8.decode(info.body, allowMalformed: true);
    final m = RegExp(r'"country"\s*:\s*"([A-Za-z]{2})"').firstMatch(body);
    final c = cc(m?.group(1));
    if (c != null) return c;
  }
  final trace = await _getHttps(
    socksPort,
    'www.cloudflare.com',
    '/cdn-cgi/trace',
    maxBody: 2048,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  if (trace != null) {
    final body = utf8.decode(trace.body, allowMalformed: true);
    final m = RegExp(r'^loc=([A-Za-z]{2})', multiLine: true).firstMatch(body);
    return cc(m?.group(1));
  }
  return null;
}

/// A listener or a WireGuard handshake is insufficient: WARP is proven at the
/// HTTPS exit. Exactly one `warp=` line, and it must say on/plus.
bool radarWarpVerified(int code, String body) {
  final values = const LineSplitter()
      .convert(body)
      .map((l) => l.trim())
      .where((l) => l.startsWith('warp='))
      .toList(growable: false);
  return code == 200 &&
      values.length == 1 &&
      (values.single == 'warp=on' || values.single == 'warp=plus');
}

Future<bool> radarProbeWarp({
  required int socksPort,
  int timeoutMs = 6000,
  RadarAbort? abort,
}) async {
  final resp = await _getHttps(
    socksPort,
    'www.cloudflare.com',
    '/cdn-cgi/trace',
    maxBody: 4096,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  if (resp == null) return false;
  return radarWarpVerified(
    resp.code,
    utf8.decode(resp.body, allowMalformed: true),
  );
}

/// A short throughput sample: up to [maxBytes] of [url], timed from the first
/// byte of the body to the last (the handshakes belong to connect time). Null
/// when nothing usable came (fewer than 64 KB).
Future<RadarSpeed?> radarDownload({
  int? socksPort,
  required String url,
  required int maxBytes,
  int timeoutMs = 20000,
  InternetAddress? address,
  RadarAbort? abort,
}) async {
  RadarConn? conn;
  try {
    abort?.check();
    final u = Uri.parse(url);
    final host = u.host;
    final port = u.hasPort ? u.port : 443;
    final path =
        (u.path.isEmpty ? '/' : u.path) + (u.hasQuery ? '?${u.query}' : '');
    final sw = Stopwatch()..start();
    Duration left() {
      final ms = timeoutMs - sw.elapsedMilliseconds;
      return Duration(milliseconds: ms < 1 ? 1 : ms);
    }

    conn = await _open(socksPort, host, port, address, timeoutMs, abort);
    await conn.secure(host, timeout: Duration(milliseconds: timeoutMs));
    final req = 'GET $path HTTP/1.1\r\n'
        'Host: $host\r\n'
        'User-Agent: $kRadarUserAgent\r\n'
        'Range: bytes=0-${maxBytes - 1}\r\n'
        'Connection: close\r\n\r\n';
    conn.write(ascii.encode(req));
    final status = await conn.readLine(timeout: left());
    if (status == null ||
        !RegExp(r'^HTTP/1\.[01] 20[06] ').hasMatch('$status ')) {
      return null;
    }
    while (true) {
      final line = await conn.readLine(timeout: left());
      if (line == null || line.isEmpty) break;
    }
    var got = 0;
    int? firstMs;
    while (got < maxBytes) {
      final want = min(16384, maxBytes - got);
      final chunk = await conn.readChunk(want, timeout: left());
      if (chunk == null) break;
      if (chunk.isEmpty) continue;
      firstMs ??= sw.elapsedMilliseconds;
      got += chunk.length;
    }
    if (got < 64 * 1024) return null;
    final endMs = sw.elapsedMilliseconds;
    final rawMs = endMs - (firstMs ?? endMs);
    return RadarSpeed(got, rawMs < 0 ? 0 : rawMs);
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    conn?.destroy();
  }
}

/// Time to a TCP handshake over the phone's own line, or null.
Future<int?> radarTcpTime({
  InternetAddress? address,
  String? host,
  int port = 443,
  int timeoutMs = 4000,
  RadarAbort? abort,
}) async {
  if (address == null && host == null) return null;
  final sw = Stopwatch()..start();
  RadarConn? conn;
  try {
    conn = await openRawTcp(
      host ?? address!.address,
      port,
      address: address,
      timeoutMs: timeoutMs,
      abort: abort,
    );
    return sw.elapsedMilliseconds;
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    conn?.destroy();
  }
}

/// Time to a finished TLS handshake with [sni] at [address], or null.
Future<int?> radarTlsTime({
  required InternetAddress address,
  required String sni,
  int port = 443,
  int timeoutMs = 6000,
  bool verify = true,
  RadarAbort? abort,
}) async {
  final sw = Stopwatch()..start();
  RadarConn? conn;
  try {
    conn = await openRawTcp(
      sni,
      port,
      address: address,
      timeoutMs: timeoutMs,
      abort: abort,
    );
    await conn.secure(
      sni,
      timeout: Duration(milliseconds: timeoutMs),
      verify: verify,
    );
    return sw.elapsedMilliseconds;
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    conn?.destroy();
  }
}

// ---- DNS wire helpers --------------------------------------------------------

Uint8List radarDnsQuery(int id, String name, int type) {
  final b = BytesBuilder();
  b.add([(id >> 8) & 0xFF, id & 0xFF, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in name.split('.')) {
    final bytes = ascii.encode(label);
    b.addByte(bytes.length);
    b.add(bytes);
  }
  b.add([0, (type >> 8) & 0xFF, type & 0xFF, 0, 1]);
  return b.toBytes();
}

/// True when a DoH response matches [id], has no error and carries at least
/// one A record.
bool radarDohAnswerOk(Uint8List b, int id) {
  try {
    int u16(int i) => ((b[i] & 0xFF) << 8) | (b[i + 1] & 0xFF);
    if (b.length < 12) return false;
    if (u16(0) != id) return false;
    if ((u16(2) & 0x8000) == 0) return false;
    if ((u16(2) & 0x000F) != 0) return false;
    final qd = u16(4);
    final an = u16(6);
    if (an == 0) return false;
    var p = 12;
    int skip(int pos) {
      while (true) {
        if (pos >= b.length) throw const FormatException('dns name');
        final n = b[pos] & 0xFF;
        if (n == 0) return pos + 1;
        if ((n & 0xC0) == 0xC0) return pos + 2;
        pos += n + 1;
      }
    }

    for (var i = 0; i < qd; i++) {
      p = skip(p);
      p += 4;
    }
    for (var i = 0; i < an; i++) {
      p = skip(p);
      if (p + 10 > b.length) return false;
      final type = u16(p);
      final rdlen = u16(p + 8);
      p += 10;
      if (p + rdlen > b.length) return false;
      if (type == 1 && rdlen == 4) return true;
      p += rdlen;
    }
    return false;
  } catch (_) {
    return false;
  }
}

/// A DNS-over-HTTPS query straight to [server] over TLS.
Future<bool> radarDohWorks({
  String server = '1.1.1.1',
  int timeoutMs = 6000,
  RadarAbort? abort,
}) async {
  final id = Random.secure().nextInt(65536);
  final query = radarDnsQuery(id, 'www.google.com', 1);
  RadarConn? conn;
  try {
    conn = await openRawTcp(server, 443, timeoutMs: timeoutMs, abort: abort);
    await conn.secure(server, timeout: Duration(milliseconds: timeoutMs));
    final head = 'POST /dns-query HTTP/1.1\r\n'
        'Host: $server\r\n'
        'accept: application/dns-message\r\n'
        'content-type: application/dns-message\r\n'
        'content-length: ${query.length}\r\n'
        'connection: close\r\n\r\n';
    conn.write(ascii.encode(head));
    conn.write(query);
    final resp = await readRadarHttp(
      conn,
      maxBody: 4096,
      timeout: Duration(milliseconds: timeoutMs),
    );
    return resp.code == 200 && radarDohAnswerOk(resp.body, id);
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return false;
  } finally {
    conn?.destroy();
  }
}

/// Seconds between the phone's clock and the server's `Date` header.
int? radarClockSkewSeconds(String? dateHeader, {DateTime? now}) {
  if (dateHeader == null || dateHeader.trim().isEmpty) return null;
  try {
    final server = HttpDate.parse(dateHeader.trim());
    return (now ?? DateTime.now()).difference(server).inSeconds;
  } catch (_) {
    return null;
  }
}

// ---- address helpers ---------------------------------------------------------

/// True for addresses a resolver should never hand out for a public site:
/// private, loopback, link-local, CGNAT, documentation and multicast ranges.
bool radarIsBogon(String ip) {
  final addr = InternetAddress.tryParse(ip.trim());
  if (addr == null) return false;
  final raw = addr.rawAddress;
  if (raw.length == 4) {
    final a = raw[0], b = raw[1], c = raw[2];
    if (a == 0 || a == 10 || a == 127) return true;
    if (a == 169 && b == 254) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    if (a == 100 && b >= 64 && b <= 127) return true;
    if (a == 192 && b == 0 && (c == 0 || c == 2)) return true;
    if (a == 192 && b == 0 && c == 2) return true;
    if (a == 198 && (b == 18 || b == 19)) return true;
    if (a == 198 && b == 51 && c == 100) return true;
    if (a == 203 && b == 0 && c == 113) return true;
    if (a >= 224) return true;
    return false;
  }
  if (raw.length == 16) {
    var first10Zero = true;
    for (var i = 0; i < 10; i++) {
      if (raw[i] != 0) {
        first10Zero = false;
        break;
      }
    }
    if (first10Zero && raw[10] == 0xFF && raw[11] == 0xFF) {
      return radarIsBogon(
        InternetAddress.fromRawAddress(
          Uint8List.fromList(raw.sublist(12)),
        ).address,
      );
    }
    var allZero = true;
    for (var i = 0; i < 16; i++) {
      if (raw[i] != 0) {
        allZero = false;
        break;
      }
    }
    if (allZero) return true;
    var first15Zero = true;
    for (var i = 0; i < 15; i++) {
      if (raw[i] != 0) {
        first15Zero = false;
        break;
      }
    }
    if (first15Zero && raw[15] == 1) return true;
    if ((raw[0] & 0xFE) == 0xFC) return true; // fc00::/7 unique local
    if (raw[0] == 0xFE && (raw[1] & 0xC0) == 0x80) return true; // fe80::/10
    if (raw[0] == 0xFF) return true; // multicast
    if (raw[0] == 0x20 &&
        raw[1] == 0x01 &&
        raw[2] == 0x0D &&
        raw[3] == 0xB8) {
      return true; // 2001:db8::/32 documentation
    }
    // Only global unicast (2000::/3) is acceptable for a public site.
    if ((raw[0] & 0xE0) != 0x20) return true;
    return false;
  }
  return false;
}

// ---- UDP probes --------------------------------------------------------------

/// Sends one UDP datagram to [address]:[port] and returns the first reply,
/// or null on timeout. Closes the socket either way.
Future<Uint8List?> radarUdpExchange(
  Uint8List query,
  InternetAddress address,
  int port, {
  int timeoutMs = 2000,
  RadarAbort? abort,
}) async {
  abort?.check();
  RawDatagramSocket? socket;
  StreamSubscription<RawSocketEvent>? sub;
  try {
    final bindAddress = address.type == InternetAddressType.IPv6
        ? InternetAddress.anyIPv6
        : InternetAddress.anyIPv4;
    socket = await RawDatagramSocket.bind(bindAddress, 0);
    if (abort?.aborted ?? false) throw const RadarAborted();
    final completer = Completer<Uint8List?>();
    sub = socket.listen(
      (event) {
        if (event == RawSocketEvent.read) {
          final d = socket?.receive();
          if (d != null && !completer.isCompleted) {
            completer.complete(Uint8List.fromList(d.data));
          }
        }
      },
      onError: (Object _) {
        if (!completer.isCompleted) completer.complete(null);
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    unawaited(abort?.whenAborted.then((_) {
      if (!completer.isCompleted) completer.complete(null);
    }));
    socket.send(query, address, port);
    final res = await completer.future.timeout(
      Duration(milliseconds: timeoutMs),
      onTimeout: () => null,
    );
    if (abort?.aborted ?? false) throw const RadarAborted();
    return res;
  } catch (e) {
    if (e is RadarAborted) rethrow;
    return null;
  } finally {
    try {
      await sub?.cancel();
    } catch (_) {}
    socket?.close();
  }
}

Uint8List radarStunRequest(Uint8List token) {
  final b = BytesBuilder();
  b.add([0x00, 0x01, 0x00, 0x00, 0x21, 0x12, 0xA4, 0x42]);
  b.add(token);
  return b.toBytes();
}

bool radarStunOk(Uint8List? d, Uint8List token) {
  if (d == null || d.length < 20) return false;
  if (d[0] != 0x01 || d[1] != 0x01) return false;
  if (d[4] != 0x21 || d[5] != 0x12 || d[6] != 0xA4 || d[7] != 0x42) {
    return false;
  }
  for (var i = 0; i < 12; i++) {
    if (d[8 + i] != token[i]) return false;
  }
  return true;
}

Future<bool> radarStunProbe(
  InternetAddress address,
  int port, {
  int timeoutMs = 2000,
  RadarAbort? abort,
}) async {
  final rnd = Random.secure();
  final token = Uint8List.fromList(List<int>.generate(12, (_) => rnd.nextInt(256)));
  final resp = await radarUdpExchange(
    radarStunRequest(token),
    address,
    port,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  return radarStunOk(resp, token);
}

/// `whoami.cloudflare` in the CHAOS class, asked of 1.1.1.1: only Cloudflare's
/// own resolver answers it, with the asker's address as text. An operator's
/// resolver standing in for 1.1.1.1 cannot, so a valid answer proves the
/// datagram really crossed the border.
Uint8List radarWhoamiQuery(int id) {
  final b = BytesBuilder();
  b.add([(id >> 8) & 0xFF, id & 0xFF, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in 'whoami.cloudflare'.split('.')) {
    b.addByte(label.length);
    b.add(ascii.encode(label));
  }
  b.add([0, 0, 16, 0, 3]);
  return b.toBytes();
}

bool radarWhoamiOk(Uint8List? b, int id) {
  if (b == null) return false;
  try {
    int u16(int i) => ((b[i] & 0xFF) << 8) | (b[i + 1] & 0xFF);
    if (b.length < 12 ||
        u16(0) != id ||
        (u16(2) & 0x8000) == 0 ||
        (u16(2) & 15) != 0 ||
        u16(6) == 0) {
      return false;
    }
    var p = 12;
    void skip() {
      while (true) {
        if (p >= b.length) throw const FormatException('dns name');
        final n = b[p] & 0xFF;
        if (n == 0) {
          p++;
          return;
        }
        if ((n & 0xC0) == 0xC0) {
          p += 2;
          return;
        }
        p += n + 1;
      }
    }

    final qd = u16(4);
    for (var i = 0; i < qd; i++) {
      skip();
      p += 4;
    }
    skip();
    if (p + 10 > b.length) return false;
    final type = u16(p);
    final len = u16(p + 8);
    p += 10;
    if (type != 16 || len < 2) return false;
    if (p >= b.length) return false;
    final l = b[p] & 0xFF;
    final end = min<int>(p + 1 + min<int>(l, len - 1), b.length);
    final t = ascii.decode(b.sublist(p + 1, end), allowInvalid: true);
    return RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(t) ||
        (t.contains(':') && RegExp(r'^[0-9a-fA-F:]+$').hasMatch(t));
  } catch (_) {
    return false;
  }
}

Future<bool> radarWhoamiProbe({
  int timeoutMs = 2000,
  RadarAbort? abort,
}) async {
  final id = Random.secure().nextInt(65536);
  final resp = await radarUdpExchange(
    radarWhoamiQuery(id),
    InternetAddress('1.1.1.1'),
    53,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  return radarWhoamiOk(resp, id);
}

Uint8List radarQuicProbePacket(
  Uint8List dcid, {
  int size = 1200,
  int version = 0x0A0A0A0A,
}) {
  final b = BytesBuilder();
  b.addByte(0xC0);
  b.add([
    (version >> 24) & 0xFF,
    (version >> 16) & 0xFF,
    (version >> 8) & 0xFF,
    version & 0xFF,
  ]);
  b.addByte(dcid.length);
  b.add(dcid);
  b.addByte(0);
  while (b.length < size) {
    b.addByte(0);
  }
  return b.toBytes();
}

/// A QUIC Version Negotiation reply echoing our DCID as its SCID.
bool radarQuicVnOk(Uint8List? d, Uint8List dcid) {
  if (d == null || d.length < 7) return false;
  if ((d[0] & 0x80) == 0) return false;
  if (d[1] != 0 || d[2] != 0 || d[3] != 0 || d[4] != 0) return false;
  final dcil = d[5];
  if (dcil > 20) return false;
  var p = 6 + dcil;
  if (p >= d.length) return false;
  final scil = d[p++];
  if (scil > 20) return false;
  if (p + scil + 4 > d.length) return false;
  if (scil != dcid.length) return false;
  for (var i = 0; i < scil; i++) {
    if (d[p + i] != dcid[i]) return false;
  }
  p += scil;
  final rest = d.length - p;
  return rest >= 4 && rest % 4 == 0;
}

Future<bool> radarQuicProbe(
  InternetAddress address,
  int port, {
  int timeoutMs = 2000,
  RadarAbort? abort,
}) async {
  final rnd = Random.secure();
  final dcid = Uint8List.fromList(List<int>.generate(8, (_) => rnd.nextInt(256)));
  final resp = await radarUdpExchange(
    radarQuicProbePacket(dcid),
    address,
    port,
    timeoutMs: timeoutMs,
    abort: abort,
  );
  return radarQuicVnOk(resp, dcid);
}

int? radarMedian(List<int> v) {
  if (v.isEmpty) return null;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

int? radarP95(List<int> v) {
  if (v.isEmpty) return null;
  final s = [...v]..sort();
  return s[((s.length - 1) * 95) ~/ 100];
}
