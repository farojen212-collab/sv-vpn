import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/radar/radar_net.dart';
import 'package:takvpn/services/radar/socks_relay.dart';

Future<ServerSocket> _serve(Future<void> Function(Socket) handler) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    socket.done.catchError((Object _) {});
    unawaited(handler(socket).catchError((Object _) {}));
  });
  return server;
}

class _SockReader {
  _SockReader(Socket socket) : _it = StreamIterator<List<int>>(socket);

  final StreamIterator<List<int>> _it;
  final List<int> _buf = [];
  int _pos = 0;

  Future<Uint8List> readExact(int n) async {
    while (_buf.length - _pos < n) {
      if (!await _it.moveNext()) throw StateError('unexpected eof');
      _buf.addAll(_it.current);
    }
    final out = Uint8List.fromList(_buf.sublist(_pos, _pos + n));
    _pos += n;
    if (_pos > 4096) {
      _buf.removeRange(0, _pos);
      _pos = 0;
    }
    return out;
  }

  Future<void> cancel() => _it.cancel();
}

Future<void> _readGreeting(_SockReader r, Socket s) async {
  final greet = await r.readExact(3);
  expect(greet, [0x05, 0x01, 0x00]);
  s.add(const [0x05, 0x00]);
  await s.flush();
}

Future<(String host, int port, int atyp)> _readRequest(
  _SockReader r,
  Socket s,
) async {
  final head = await r.readExact(4);
  expect(head[0], 0x05);
  expect(head[1], 0x01);
  expect(head[2], 0x00);
  final atyp = head[3];
  String host;
  if (atyp == 0x01) {
    final raw = await r.readExact(4);
    host = InternetAddress.fromRawAddress(raw).address;
  } else if (atyp == 0x04) {
    final raw = await r.readExact(16);
    host = InternetAddress.fromRawAddress(raw).address;
  } else if (atyp == 0x03) {
    final len = (await r.readExact(1))[0];
    host = ascii.decode(await r.readExact(len));
  } else {
    throw StateError('bad atyp $atyp');
  }
  final pb = await r.readExact(2);
  final port = (pb[0] << 8) | pb[1];
  return (host, port, atyp);
}

void main() {
  group('socks5Connect', () {
    test('resolves the target name at the far end and relays data', () async {
      final seen = Completer<(String, int)>();
      final server = await _serve((s) async {
        final r = _SockReader(s);
        await _readGreeting(r, s);
        final req = await _readRequest(r, s);
        expect(req.$3, 0x03);
        if (!seen.isCompleted) seen.complete((req.$1, req.$2));
        // Success with a domain-name bound address (longer than IPv4).
        s.add([0x05, 0x00, 0x00, 0x03, 0x04, ...ascii.encode('bind'), 0, 80]);
        await s.flush();
        final msg = await r.readExact(4);
        s.add(msg);
        await s.flush();
        await s.close();
        await r.cancel();
      });
      addTearDown(() => server.close());

      final conn = await openViaSocks5(
        server.port,
        'example.test',
        8080,
        timeoutMs: 3000,
      );
      addTearDown(conn.destroy);
      conn.write(ascii.encode('ping'));
      expect(await conn.readExact(4, timeout: const Duration(seconds: 3)),
          ascii.encode('ping'));
      expect(await seen.future, ('example.test', 8080));
    });

    test('sends IPv4 and IPv6 literals with their own address types', () async {
      for (final (host, atyp) in [
        ('127.0.0.1', 0x01),
        ('2001:db8::1', 0x04),
      ]) {
        final server = await _serve((s) async {
          final r = _SockReader(s);
          await _readGreeting(r, s);
          final req = await _readRequest(r, s);
          expect(req.$1, host);
          expect(req.$2, 443);
          expect(req.$3, atyp);
          if (atyp == 0x01) {
            s.add([0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 80]);
          } else {
            s.add([0x05, 0x00, 0x00, 0x04, ...List<int>.filled(16, 0), 0, 80]);
          }
          await s.flush();
        });
        addTearDown(() => server.close());

        final conn = await openRawTcp(
          '127.0.0.1',
          server.port,
          timeoutMs: 3000,
        );
        try {
          await socks5Connect(conn, host, 443, timeoutMs: 3000);
        } finally {
          conn.destroy();
        }
      }
    });

    Future<void> rejectWith(
      Future<void> Function(_SockReader r, Socket s) reply,
      Matcher matcher,
    ) async {
      final server = await _serve((s) async {
        final r = _SockReader(s);
        await reply(r, s);
        await s.flush();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      try {
        await expectLater(
          socks5Connect(conn, 'example.test', 80, timeoutMs: 3000),
          throwsA(matcher),
        );
      } finally {
        conn.destroy();
      }
    }

    test('rejects a bad greeting version', () async {
      await rejectWith(
        (r, s) async {
          await r.readExact(3);
          s.add(const [0x04, 0x00]);
        },
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('bad greeting version'),
        ),
      );
    });

    test('rejects a proxy that refuses no-auth', () async {
      await rejectWith(
        (r, s) async {
          await r.readExact(3);
          s.add(const [0x05, 0xFF]);
        },
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('no-auth method rejected'),
        ),
      );
    });

    test('reports a refused CONNECT', () async {
      await rejectWith(
        (r, s) async {
          await _readGreeting(r, s);
          await _readRequest(r, s);
          s.add(const [0x05, 0x05, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        },
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('connect refused (code 5)'),
        ),
      );
    });

    test('rejects a bad reply version', () async {
      await rejectWith(
        (r, s) async {
          await _readGreeting(r, s);
          await _readRequest(r, s);
          s.add(const [0x04, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        },
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('bad reply version'),
        ),
      );
    });

    test('rejects an unknown bound address type', () async {
      await rejectWith(
        (r, s) async {
          await _readGreeting(r, s);
          await _readRequest(r, s);
          s.add(const [0x05, 0x00, 0x00, 0x09, 0, 0]);
        },
        isA<Socks5Exception>().having(
          (e) => e.message,
          'message',
          contains('bad address type 9'),
        ),
      );
    });
  });

  group('RadarConn', () {
    test('reads lines, exact bytes and chunks across packets', () async {
      final server = await _serve((s) async {
        s.add(ascii.encode('line1\r\nli'));
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        s.add(ascii.encode('ne2\nrest'));
        await s.flush();
        await s.close();
      });
      addTearDown(() => server.close());

      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      addTearDown(conn.destroy);
      expect(
        await conn.readLine(timeout: const Duration(seconds: 3)),
        'line1',
      );
      expect(
        await conn.readLine(timeout: const Duration(seconds: 3)),
        'line2',
      );
      expect(
        await conn.readExact(4, timeout: const Duration(seconds: 3)),
        ascii.encode('rest'),
      );
      expect(
        await conn.readLine(timeout: const Duration(seconds: 3)),
        isNull,
      );
      expect(
        await conn.readChunk(8, timeout: const Duration(seconds: 3)),
        isNull,
      );
      await expectLater(
        conn.readExact(1, timeout: const Duration(seconds: 3)),
        throwsA(isA<RadarEof>()),
      );
    });

    test('returns a final partial line when the peer closes', () async {
      final server = await _serve((s) async {
        s.add(ascii.encode('tail\r'));
        await s.flush();
        await s.close();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      addTearDown(conn.destroy);
      expect(
        await conn.readLine(timeout: const Duration(seconds: 3)),
        'tail',
      );
    });

    test('times out when the peer stays silent', () async {
      final server = await _serve((s) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        await s.close();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      addTearDown(conn.destroy);
      await expectLater(
        conn.readExact(1, timeout: const Duration(milliseconds: 120)),
        throwsA(isA<TimeoutException>()),
      );
      // The connection still works after a timeout on an empty read.
      expect(conn.isDestroyed, isFalse);
    });

    test('guards the maximum line length', () async {
      final server = await _serve((s) async {
        s.add(ascii.encode('0123456789\r\n'));
        await s.flush();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      addTearDown(conn.destroy);
      await expectLater(
        conn.readLine(maxLen: 5, timeout: const Duration(seconds: 3)),
        throwsA(isA<FormatException>()),
      );
    });

    test('destroy wakes a blocked reader', () async {
      final server = await _serve((s) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        await s.close();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      final pending = conn.readExact(4, timeout: const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      conn.destroy();
      await expectLater(pending, throwsA(isA<RadarAborted>()));
      expect(conn.isDestroyed, isTrue);
      expect(
        () => conn.write(const [1]),
        throwsA(isA<SocketException>()),
      );
    });

    test('RadarAbort cancels connections and pending reads', () async {
      final server = await _serve((s) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        await s.close();
      });
      addTearDown(() => server.close());

      final abort = RadarAbort();
      final conn = await openRawTcp(
        '127.0.0.1',
        server.port,
        timeoutMs: 3000,
        abort: abort,
      );
      final pending = conn.readChunk(4, timeout: const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      abort.abort();
      await expectLater(pending, throwsA(isA<RadarAborted>()));

      await expectLater(
        openRawTcp(
          '127.0.0.1',
          server.port,
          timeoutMs: 3000,
          abort: abort,
        ),
        throwsA(isA<RadarAborted>()),
      );
    });
  });

  group('resolveRadarHost', () {
    test('passes IP literals straight through', () async {
      final a = await resolveRadarHost('127.0.0.1');
      expect(a.address, '127.0.0.1');
      final b = await resolveRadarHost('2001:db8::1');
      expect(b.type, InternetAddressType.IPv6);
    });

    test('resolves localhost and honours a pre-aborted token', () async {
      final a = await resolveRadarHost('localhost', timeoutMs: 3000);
      expect(a.type, InternetAddressType.IPv4);
      final abort = RadarAbort()..abort();
      await expectLater(
        resolveRadarHost('example.test', abort: abort),
        throwsA(isA<RadarAborted>()),
      );
    });
  });

  group('readRadarHttp', () {
    Future<RadarResp> fetch(
      List<int> response, {
      int maxBody = 16 * 1024,
    }) async {
      final server = await _serve((s) async {
        s.add(response);
        await s.flush();
        await s.close();
      });
      addTearDown(() => server.close());
      final conn = await openRawTcp('127.0.0.1', server.port, timeoutMs: 3000);
      try {
        return await readRadarHttp(
          conn,
          maxBody: maxBody,
          timeout: const Duration(seconds: 3),
        );
      } finally {
        conn.destroy();
      }
    }

    test('parses a 204 with headers and no body', () async {
      final resp = await fetch(ascii.encode(
        'HTTP/1.1 204 No Content\r\n'
        'Date: Wed, 30 Dec 2026 12:00:00 GMT\r\n'
        'X-Test: yes\r\n'
        '\r\n',
      ));
      expect(resp.code, 204);
      expect(resp.headers['date'], 'Wed, 30 Dec 2026 12:00:00 GMT');
      expect(resp.headers['x-test'], 'yes');
      expect(resp.body, isEmpty);
    });

    test('reads Content-Length bodies and caps them at maxBody', () async {
      final full = await fetch(ascii.encode(
        'HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\nhello world',
      ));
      expect(full.code, 200);
      expect(utf8.decode(full.body), 'hello world');

      final capped = await fetch(
        ascii.encode(
          'HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\nhello world',
        ),
        maxBody: 5,
      );
      expect(utf8.decode(capped.body), 'hello');
    });

    test('decodes chunked bodies and stops at the terminator', () async {
      final resp = await fetch(ascii.encode(
        'HTTP/1.1 200 OK\r\n'
        'Transfer-Encoding: chunked\r\n'
        '\r\n'
        '5;ext=1\r\nhello\r\n'
        '6\r\n world\r\n'
        '0\r\n'
        '\r\n',
      ));
      expect(resp.code, 200);
      expect(utf8.decode(resp.body), 'hello world');
    });

    test('caps chunked bodies at maxBody', () async {
      final resp = await fetch(
        ascii.encode(
          'HTTP/1.1 200 OK\r\n'
          'Transfer-Encoding: chunked\r\n'
          '\r\n'
          '5\r\nhello\r\n'
          '6\r\n world\r\n'
          '0\r\n'
          '\r\n',
        ),
        maxBody: 7,
      );
      expect(utf8.decode(resp.body), 'hello w');
    });

    test('reads until close when no length is given', () async {
      final resp = await fetch(ascii.encode(
        'HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nabc',
      ));
      expect(utf8.decode(resp.body), 'abc');
    });

    test('rejects a non-HTTP response and empty EOF', () async {
      await expectLater(
        fetch(ascii.encode('SSH-2.0-OpenSSH\r\n')),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        fetch(const []),
        throwsA(isA<RadarEof>()),
      );
    });
  });
}
