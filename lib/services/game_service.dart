import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'network_doctor_service.dart';

enum DnsCategory { gamingIr, bypassIr, publicIntl }

extension DnsCategoryInfo on DnsCategory {
  String get label => switch (this) {
        DnsCategory.gamingIr => 'گیمینگ ایران',
        DnsCategory.bypassIr => 'بایپس ایران',
        DnsCategory.publicIntl => 'بین‌المللی',
      };
}

/// Real DNS resolvers (ported from MLM VPN's GameDnsList; original developer:
/// mlmvpn). 10.202.x.x resolvers are operator-internal and only answer on the
/// matching mobile network.
class GameDnsServer {
  const GameDnsServer(this.ip, this.name, this.category);

  final String ip;
  final String name;
  final DnsCategory category;
}

const List<GameDnsServer> kGameDnsServers = [
  GameDnsServer('10.202.10.10', 'RadarGame-1', DnsCategory.gamingIr),
  GameDnsServer('10.202.10.11', 'RadarGame-2', DnsCategory.gamingIr),
  GameDnsServer('78.157.42.100', 'Electro-1', DnsCategory.gamingIr),
  GameDnsServer('78.157.42.101', 'Electro-2', DnsCategory.gamingIr),
  GameDnsServer('78.157.32.202', 'Electro-Verified', DnsCategory.gamingIr),
  GameDnsServer('178.22.122.111', 'Shecan-1', DnsCategory.bypassIr),
  GameDnsServer('185.51.200.2', 'Shecan-2', DnsCategory.bypassIr),
  GameDnsServer('178.22.122.100', 'Shecan-Classic-1', DnsCategory.bypassIr),
  GameDnsServer('178.22.122.101', 'Shecan-Alt-1', DnsCategory.bypassIr),
  GameDnsServer('185.51.200.1', 'Shecan-Alt-2', DnsCategory.bypassIr),
  GameDnsServer('10.202.10.202', '403-1', DnsCategory.bypassIr),
  GameDnsServer('10.202.10.102', '403-2', DnsCategory.bypassIr),
  GameDnsServer('185.55.226.26', 'Begzar-1', DnsCategory.bypassIr),
  GameDnsServer('185.55.225.25', 'Begzar-2', DnsCategory.bypassIr),
  GameDnsServer('1.1.1.1', 'Cloudflare', DnsCategory.publicIntl),
  GameDnsServer('8.8.8.8', 'Google', DnsCategory.publicIntl),
  GameDnsServer('9.9.9.9', 'Quad9', DnsCategory.publicIntl),
];

class GameServer {
  const GameServer(this.region, this.endpoints, this.port);

  final String region;
  final List<String> endpoints;
  final int port;

  String get regionLabel => switch (region) {
        'ME' => 'خاورمیانه',
        'EU' => 'اروپا',
        'AS' => 'آسیا',
        _ => region,
      };
}

class GameInfo {
  const GameInfo({
    required this.id,
    required this.name,
    required this.packageName,
    required this.emoji,
    required this.servers,
    this.alternatePackages = const [],
  });

  final String id;
  final String name;
  final String packageName;
  final List<String> alternatePackages;
  final String emoji;
  final List<GameServer> servers;
}

/// Real game endpoints from MLM VPN's GameDatabase (original developer:
/// mlmvpn). Hostnames are resolved/connected as-is; nothing is hardcoded fake.
const List<GameInfo> kGames = [
  GameInfo(
    id: 'codm',
    name: 'Call of Duty Mobile',
    packageName: 'com.activision.callofduty.shooter',
    alternatePackages: ['com.garena.game.codm'],
    emoji: '🔫',
    servers: [
      GameServer(
        'ME',
        ['profile.callofduty.com', 'cod.activision.com'],
        443,
      ),
      GameServer('EU', ['profile.callofduty.com', 'callofduty.com'], 443),
    ],
  ),
  GameInfo(
    id: 'pubg',
    name: 'PUBG Mobile',
    packageName: 'com.tencent.ig',
    alternatePackages: [
      'com.pubg.krmobile',
      'com.rekoo.pubgm',
      'com.pubg.imobile',
    ],
    emoji: '🪖',
    servers: [
      GameServer('ME', ['pubgmobile.com', 'www.pubgmobile.com'], 443),
      GameServer('EU', ['pubgmobile.com'], 443),
    ],
  ),
  GameInfo(
    id: 'fifamobile',
    name: 'EA SPORTS FC Mobile',
    packageName: 'com.ea.gp.fifamobile',
    emoji: '⚽',
    servers: [
      GameServer('ME', ['fifa.ea.com', 'accounts.ea.com'], 443),
      GameServer('EU', ['fifa.ea.com'], 443),
    ],
  ),
  GameInfo(
    id: 'rise',
    name: 'Project R.I.S.E',
    packageName: 'com.levelinfinite.projectrise',
    alternatePackages: [
      'com.tencent.projectrise',
      'com.levelinfinite.rise',
    ],
    emoji: '🛰️',
    servers: [
      GameServer(
        'ME',
        ['projectrise.levelinfinite.com', 'levelinfinite.com'],
        443,
      ),
      GameServer(
        'EU',
        ['levelinfinite.com', 'projectrise.levelinfinite.com'],
        443,
      ),
    ],
  ),
  GameInfo(
    id: 'mlbb',
    name: 'Mobile Legends',
    packageName: 'com.mobile.legends',
    emoji: '⚔️',
    servers: [
      GameServer('ME', ['moba.mobilelegends.com', 'api.mobilelegends.com'], 443),
      GameServer('AS', ['api.mobilelegends.com', 'moba.mobilelegends.com'], 443),
    ],
  ),
  GameInfo(
    id: 'freefire',
    name: 'Free Fire',
    packageName: 'com.dts.freefireth',
    alternatePackages: ['com.dts.freefiremax'],
    emoji: '🔥',
    servers: [
      GameServer('ME', ['auth.garena.com', 'connect.garena.com'], 443),
      GameServer('AS', ['connect.garena.com', 'auth.garena.com'], 443),
    ],
  ),
  GameInfo(
    id: 'clashroyale',
    name: 'Clash Royale',
    packageName: 'com.supercell.clashroyale',
    emoji: '👑',
    servers: [
      GameServer('EU', ['game.clashroyaleapp.com'], 9339),
    ],
  ),
  GameInfo(
    id: 'clashofclans',
    name: 'Clash of Clans',
    packageName: 'com.supercell.clashofclans',
    emoji: '🏰',
    servers: [
      GameServer('EU', ['game.clashofclans.com'], 9339),
    ],
  ),
  GameInfo(
    id: 'genshin',
    name: 'Genshin Impact',
    packageName: 'com.miHoYo.GenshinImpact',
    emoji: '🌟',
    servers: [
      GameServer(
        'AS',
        ['dispatchosglobal.yuanshen.com', 'osasiadispatch.yuanshen.com'],
        443,
      ),
      GameServer('EU', ['oseurodispatch.yuanshen.com'], 443),
    ],
  ),
  GameInfo(
    id: 'brawlstars',
    name: 'Brawl Stars',
    packageName: 'com.supercell.brawlstars',
    emoji: '💥',
    servers: [
      GameServer('EU', ['game.brawlstarsgame.com'], 9339),
    ],
  ),
  GameInfo(
    id: 'bloodstrike',
    name: 'Blood Strike',
    packageName: 'com.netease.newspike.na',
    alternatePackages: ['com.netease.newspike.gl'],
    emoji: '🩸',
    servers: [
      GameServer('ME', ['bloodstrike.com', 'www.bloodstrike.com'], 443),
      GameServer('EU', ['bloodstrike.com'], 443),
    ],
  ),
  GameInfo(
    id: 'stumbleguys',
    name: 'Stumble Guys',
    packageName: 'com.kitkagames.fallbuddies',
    emoji: '🏃',
    servers: [
      GameServer('ME', ['stumbleguys.com', 'api.stumbleguys.com'], 443),
      GameServer('EU', ['stumbleguys.com'], 443),
    ],
  ),
  GameInfo(
    id: 'apexmobile',
    name: 'Apex Legends Mobile',
    packageName: 'com.ea.gp.apexlegendsmobilefps',
    emoji: '🎯',
    servers: [
      GameServer('ME', ['apexlegendsmobile.com', 'accounts.ea.com'], 443),
      GameServer('EU', ['apexlegendsmobile.com'], 443),
    ],
  ),
  GameInfo(
    id: 'efootball',
    name: 'eFootball',
    packageName: 'jp.konami.pesam',
    emoji: '⚽',
    servers: [
      GameServer('ME', ['efootball-web.konami.net', 'www.konami.com'], 443),
      GameServer('EU', ['efootball-web.konami.net'], 443),
    ],
  ),
  GameInfo(
    id: 'roblox',
    name: 'Roblox',
    packageName: 'com.roblox.client',
    emoji: '🧱',
    servers: [
      GameServer('ME', ['gamejoin.roblox.com', 'clientsettings.roblox.com'], 443),
      GameServer('EU', ['gamejoin.roblox.com'], 443),
    ],
  ),
];

/// Minimal RFC 1035 DNS wire-format helpers (A queries over UDP).
class DnsWire {
  /// Builds a recursive A query for [domain]. Label lengths are limited to 63
  /// and the full name to 253 characters.
  static Uint8List buildAQuery(String domain, {required int id}) {
    final clean = domain.trim().toLowerCase();
    if (clean.isEmpty) throw const FormatException('دامنه خالی است.');
    final labels = clean.split('.');
    final bytes = BytesBuilder();
    bytes.add([(id >> 8) & 0xFF, id & 0xFF, 0x01, 0x00]);
    bytes.add([0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
    var total = 0;
    for (final label in labels) {
      if (label.isEmpty) throw const FormatException('دامنهٔ نامعتبر است.');
      final encoded = utf8.encode(label);
      if (encoded.length > 63) {
        throw const FormatException('برچسب دامنه بیش از ۶۳ بایت است.');
      }
      total += encoded.length + 1;
      if (total > 253) throw const FormatException('دامنه بیش از ۲۵۳ بایت است.');
      bytes.addByte(encoded.length);
      bytes.add(encoded);
    }
    bytes.addByte(0);
    bytes.add([0x00, 0x01, 0x00, 0x01]); // QTYPE=A, QCLASS=IN
    return bytes.toBytes();
  }

  static int _skipName(Uint8List data, int offset) {
    var pos = offset;
    var steps = 0;
    int? end;
    while (pos < data.length) {
      if (++steps > 128) throw const FormatException('نام DNS بیش از حد طولانی است.');
      final len = data[pos];
      if (len == 0) {
        return end ?? (pos + 1);
      }
      if ((len & 0xC0) == 0xC0) {
        if (pos + 1 >= data.length) {
          throw const FormatException('اشاره‌گر فشرده‌سازی ناقص است.');
        }
        return end ?? (pos + 2);
      }
      if ((len & 0xC0) != 0) {
        throw const FormatException('برچسب DNS نامعتبر است.');
      }
      pos += 1 + len;
      if (pos > data.length) {
        throw const FormatException('پیام DNS ناقص است.');
      }
    }
    throw const FormatException('پیام DNS ناقص است.');
  }

  /// Parses a DNS response. Returns the A-record IPv4 addresses (may be
  /// empty for NODATA) or throws [FormatException] for malformed packets.
  /// [expectedId] and [expectedDomain] are optional sanity checks.
  static List<String> parseAResponse(
    Uint8List data, {
    int? expectedId,
    String? expectedDomain,
  }) {
    if (data.length < 12) throw const FormatException('پاسخ DNS کوتاه است.');
    final id = (data[0] << 8) | data[1];
    if (expectedId != null && id != expectedId) {
      throw const FormatException('شناسهٔ پاسخ DNS مطابقت ندارد.');
    }
    final flags = (data[2] << 8) | data[3];
    if ((flags & 0x8000) == 0) {
      throw const FormatException('بسته یک پاسخ DNS نیست.');
    }
    final rcode = flags & 0x000F;
    if (rcode != 0) {
      throw FormatException('DNS با کد خطای $rcode پاسخ داد.');
    }
    final qdcount = (data[4] << 8) | data[5];
    final ancount = (data[6] << 8) | data[7];
    var pos = 12;
    for (var i = 0; i < qdcount; i++) {
      final nameStart = pos;
      pos = _skipName(data, pos);
      if (expectedDomain != null) {
        final decoded = _decodeName(data, nameStart);
        if (decoded.toLowerCase() != expectedDomain.toLowerCase()) {
          throw const FormatException('نام در پاسخ DNS مطابقت ندارد.');
        }
      }
      if (pos + 4 > data.length) {
        throw const FormatException('بخش سؤال DNS ناقص است.');
      }
      pos += 4; // QTYPE + QCLASS
    }
    final out = <String>[];
    final seen = <String>{};
    for (var i = 0; i < ancount; i++) {
      pos = _skipName(data, pos);
      if (pos + 10 > data.length) {
        throw const FormatException('بخش پاسخ DNS ناقص است.');
      }
      final type = (data[pos] << 8) | data[pos + 1];
      final klass = (data[pos + 2] << 8) | data[pos + 3];
      final rdlength = (data[pos + 8] << 8) | data[pos + 9];
      pos += 10;
      if (pos + rdlength > data.length) {
        throw const FormatException('دادهٔ پاسخ DNS ناقص است.');
      }
      if (type == 1 && klass == 1 && rdlength == 4) {
        final ip = '${data[pos]}.${data[pos + 1]}.${data[pos + 2]}.${data[pos + 3]}';
        if (seen.add(ip)) out.add(ip);
      }
      pos += rdlength;
    }
    return out;
  }

  static String _decodeName(Uint8List data, int offset) {
    final labels = <String>[];
    var pos = offset;
    var jumps = 0;
    while (pos < data.length) {
      if (++jumps > 128) break;
      final len = data[pos];
      if (len == 0) break;
      if ((len & 0xC0) == 0xC0) {
        if (pos + 1 >= data.length) break;
        final ptr = ((len & 0x3F) << 8) | data[pos + 1];
        if (ptr >= data.length || ptr == offset) break;
        pos = ptr;
        continue;
      }
      if ((len & 0xC0) != 0) break;
      pos++;
      if (pos + len > data.length) break;
      labels.add(utf8.decode(data.sublist(pos, pos + len), allowMalformed: true));
      pos += len;
    }
    return labels.join('.');
  }
}

class DnsRaceResult {
  const DnsRaceResult({
    required this.server,
    required this.ok,
    required this.ms,
    required this.addresses,
    this.error,
  });

  final GameDnsServer server;
  final bool ok;
  final int? ms;
  final List<String> addresses;
  final String? error;
}

/// Performs real UDP DNS races against the configured servers.
class DnsRaceService {
  const DnsRaceService();

  Future<DnsRaceResult> query({
    required GameDnsServer server,
    required String domain,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    RawDatagramSocket? socket;
    final watch = Stopwatch();
    try {
      final address = InternetAddress(server.ip, type: InternetAddressType.IPv4);
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final id = Random.secure().nextInt(0xFFFF);
      final packet = DnsWire.buildAQuery(domain, id: id);
      final completer = Completer<Uint8List?>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        if (datagram.data.length >= 2 &&
            ((datagram.data[0] << 8) | datagram.data[1]) == id) {
          completer.complete(datagram.data);
        }
      });
      watch.start();
      socket.send(packet, address, 53);
      Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(null);
      });
      final data = await completer.future;
      watch.stop();
      await sub.cancel();
      if (data == null) {
        return DnsRaceResult(
          server: server,
          ok: false,
          ms: null,
          addresses: const [],
          error: 'پاسخی در مهلت ${timeout.inMilliseconds} میلی‌ثانیه نرسید',
        );
      }
      final addresses = DnsWire.parseAResponse(
        Uint8List.fromList(data),
        expectedId: id,
        expectedDomain: domain,
      );
      return DnsRaceResult(
        server: server,
        ok: true,
        ms: watch.elapsedMilliseconds,
        addresses: addresses,
      );
    } catch (e) {
      watch.stop();
      return DnsRaceResult(
        server: server,
        ok: false,
        ms: null,
        addresses: const [],
        error: e is FormatException ? e.message : 'پرس‌وجوی DNS ناموفق بود',
      );
    } finally {
      socket?.close();
    }
  }

  Future<List<DnsRaceResult>> race({
    required List<GameDnsServer> servers,
    required String domain,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    final results = await Future.wait(
      servers.map((s) => query(server: s, domain: domain, timeout: timeout)),
    );
    const rank = {
      DnsCategory.gamingIr: 0,
      DnsCategory.bypassIr: 1,
      DnsCategory.publicIntl: 2,
    };
    results.sort((a, b) {
      if (a.ok != b.ok) return a.ok ? -1 : 1;
      if (a.ok && b.ok) {
        final ms = (a.ms ?? 1 << 30).compareTo(b.ms ?? 1 << 30);
        if (ms != 0) return ms;
      }
      final cat = (rank[a.server.category] ?? 9)
          .compareTo(rank[b.server.category] ?? 9);
      if (cat != 0) return cat;
      return a.server.name.compareTo(b.server.name);
    });
    return results;
  }
}

class GamePingResult {
  const GamePingResult({
    required this.region,
    required this.host,
    required this.port,
    required this.samples,
  });

  final String region;
  final String host;
  final int port;
  final List<int?> samples;

  int get successes => samples.where((s) => s != null).length;
  int get attempts => samples.length;
  int? get minMs {
    final ok = samples.whereType<int>().toList();
    if (ok.isEmpty) return null;
    return ok.reduce((a, b) => a < b ? a : b);
  }

  double? get avgMs {
    final ok = samples.whereType<int>().toList();
    if (ok.isEmpty) return null;
    return ok.reduce((a, b) => a + b) / ok.length;
  }

  String get regionLabel => switch (region) {
        'ME' => 'خاورمیانه',
        'EU' => 'اروپا',
        'AS' => 'آسیا',
        _ => region,
      };
}

/// Real TCP latency probes to game endpoints and DNS resolvers.
class GameProbeService {
  const GameProbeService({this.doctor = const NetworkDoctorService()});

  final NetworkDoctorService doctor;

  Future<List<GamePingResult>> pingGame(
    GameInfo game, {
    int probes = 3,
    Duration timeout = const Duration(seconds: 4),
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final targets = <(String, String, int)>[];
    for (final server in game.servers) {
      for (final host in server.endpoints.take(2)) {
        targets.add((server.region, host, server.port));
      }
    }
    final total = targets.length * probes;
    var done = 0;
    final results = <GamePingResult>[];
    for (final target in targets) {
      final samples = <int?>[];
      for (var i = 0; i < probes; i++) {
        if (isCancelled?.call() ?? false) break;
        final ms = await doctor.tcpPing(target.$2, target.$3, timeout: timeout);
        samples.add(ms);
        done++;
        onProgress?.call(done, total);
      }
      results.add(
        GamePingResult(
          region: target.$1,
          host: target.$2,
          port: target.$3,
          samples: samples,
        ),
      );
      if (isCancelled?.call() ?? false) break;
    }
    return results;
  }
}
