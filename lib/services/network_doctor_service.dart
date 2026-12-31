import 'dart:async';
import 'dart:io';

/// One TCP + TLS reachability and latency sample. [tcpMs] / [tlsMs] are null
/// when the phase did not succeed; [ok] is true only when both succeeded.
class DoctorSample {
  const DoctorSample({
    required this.ip,
    this.tcpMs,
    this.tlsMs,
    this.error,
  });

  final String ip;
  final int? tcpMs;
  final int? tlsMs;
  final String? error;

  bool get ok => tcpMs != null && tlsMs != null;
  int? get totalMs => ok ? tcpMs! + tlsMs! : null;
}

/// Aggregate of several real probes against one target. Numbers that could
/// not be measured stay null so the UI can print `—` instead of a fake zero.
class DoctorTargetResult {
  DoctorTargetResult({
    required this.name,
    required this.host,
    required this.port,
    required this.tlsHost,
    required this.samples,
    required this.addresses,
    this.dnsMs,
    this.lookupError,
  });

  final String name;
  final String host;
  final int port;
  final String tlsHost;
  final List<DoctorSample> samples;
  final List<String> addresses;
  int? dnsMs;
  String? lookupError;

  int get attempts => samples.length;
  int get successes => samples.where((s) => s.ok).length;
  int get failures => attempts - successes;
  double? get lossPercent =>
      attempts == 0 ? null : failures * 100.0 / attempts;

  List<int> get _totals =>
      samples.where((s) => s.ok).map((s) => s.totalMs!).toList();

  int? get minMs => _totals.isEmpty ? null : _totals.reduce((a, b) => a < b ? a : b);
  int? get maxMs => _totals.isEmpty ? null : _totals.reduce((a, b) => a > b ? a : b);
  double? get avgMs => _totals.isEmpty
      ? null
      : _totals.reduce((a, b) => a + b) / _totals.length;

  /// Mean absolute difference between consecutive successful probes.
  double? get jitterMs {
    final totals = _totals;
    if (totals.length < 2) return null;
    var sum = 0.0;
    for (var i = 1; i < totals.length; i++) {
      sum += (totals[i] - totals[i - 1]).abs();
    }
    return sum / (totals.length - 1);
  }
}

class DoctorTarget {
  const DoctorTarget({
    required this.name,
    required this.host,
    this.port = 443,
    String? tlsHost,
  }) : tlsHost = tlsHost ?? host;

  final String name;
  final String host;
  final int port;
  final String tlsHost;
}

/// Built-in targets, all real Cloudflare/Internet endpoints. TLS certificates
/// are verified against [DoctorTarget.tlsHost].
const List<DoctorTarget> kDefaultDoctorTargets = [
  DoctorTarget(
    name: 'Cloudflare DNS 1.1.1.1',
    host: '1.1.1.1',
    tlsHost: 'cloudflare.com',
  ),
  DoctorTarget(
    name: 'Cloudflare DNS 1.0.0.1',
    host: '1.0.0.1',
    tlsHost: 'cloudflare.com',
  ),
  DoctorTarget(
    name: 'Cloudflare Edge (cloudflare.com)',
    host: 'cloudflare.com',
  ),
  DoctorTarget(
    name: 'Cloudflare Speed (speed.cloudflare.com)',
    host: 'speed.cloudflare.com',
  ),
  DoctorTarget(
    name: 'WARP API (api.cloudflareclient.com)',
    host: 'api.cloudflareclient.com',
  ),
  DoctorTarget(
    name: 'Google DNS (dns.google)',
    host: 'dns.google',
  ),
];

class IpScanResult {
  const IpScanResult({
    required this.ip,
    required this.tcpMs,
    required this.tlsMs,
  });

  final String ip;
  final int tcpMs;
  final int tlsMs;
  int get totalMs => tcpMs + tlsMs;
}

class IpScanSummary {
  const IpScanSummary({
    required this.results,
    required this.tested,
    required this.failed,
    required this.cancelled,
    required this.total,
  });

  final List<IpScanResult> results;
  final int tested;
  final int failed;
  final bool cancelled;
  final int total;
}

/// Network diagnostics service: real TCP + TLS handshakes and DNS lookups
/// (no ICMP, no fake numbers). Used by the Cloudflare Doctor / Clean-IP scan
/// and by the Game Booster latency probes.
class NetworkDoctorService {
  const NetworkDoctorService();

  /// Parses an IPv4 CIDR (`104.16.0.0/24`) or a three-octet prefix
  /// (`104.16.0`) into host addresses. Prefix lengths smaller than /24 are
  /// rejected to keep a mobile scan bounded (at most 256 addresses; for /31
  /// and /32 every address is included, otherwise network and broadcast are
  /// skipped).
  static List<String> expandIpv4Range(String input) {
    var raw = input.trim();
    if (raw.isEmpty) throw const FormatException('محدودهٔ IP خالی است.');
    if (!raw.contains('/')) raw = '$raw.0/24';
    final parts = raw.split('/');
    if (parts.length != 2) throw const FormatException('ساختار CIDR معتبر نیست.');
    final octets = parts[0].split('.');
    if (octets.length != 4) {
      throw const FormatException('آدرس IPv4 باید چهار بخش داشته باشد.');
    }
    final values = <int>[];
    for (final octet in octets) {
      final v = int.tryParse(octet);
      if (v == null || v < 0 || v > 255) {
        throw const FormatException('بخش‌های IPv4 باید بین 0 تا 255 باشند.');
      }
      values.add(v);
    }
    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix < 24 || prefix > 32) {
      throw const FormatException(
        'پیشوند باید بین /24 تا /32 باشد (حداکثر ۲۵۶ آدرس برای هر اسکن).',
      );
    }
    final base = (values[0] << 24) | (values[1] << 16) | (values[2] << 8) | values[3];
    final hostBits = 32 - prefix;
    final size = 1 << hostBits;
    final mask = hostBits == 32 ? 0 : (~((1 << hostBits) - 1)) & 0xFFFFFFFF;
    final network = base & mask;
    final first = (prefix <= 30) ? 1 : 0;
    final last = (prefix <= 30) ? size - 1 : size;
    final out = <String>[];
    for (var i = first; i < last; i++) {
      final n = network + i;
      out.add('${(n >> 24) & 255}.${(n >> 16) & 255}.${(n >> 8) & 255}.${n & 255}');
    }
    return out;
  }

  static String _describeError(Object e) {
    if (e is TimeoutException) return 'مهلت تمام شد';
    if (e is HandshakeException) return 'خطای TLS/گواهی';
    if (e is SocketException) return 'اتصال برقرار نشد';
    return e.toString();
  }

  /// One real TCP connect followed by a TLS handshake (SNI = [tlsHost]).
  Future<DoctorSample> probe(
    String host,
    int port, {
    String? tlsHost,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    Socket? tcp;
    SecureSocket? tls;
    final tcpWatch = Stopwatch();
    final tlsWatch = Stopwatch();
    try {
      final lookup = await InternetAddress.lookup(host).timeout(timeout);
      final address = lookup.first;
      tcpWatch.start();
      tcp = await Socket.connect(address, port, timeout: timeout);
      tcpWatch.stop();
      tlsWatch.start();
      final rawSocket = tcp;
      tcp = null;
      final secure = await SecureSocket.secure(
        rawSocket,
        host: tlsHost ?? host,
      ).timeout(
        timeout,
        onTimeout: () {
          rawSocket.destroy();
          throw TimeoutException('TLS handshake timed out');
        },
      );
      tlsWatch.stop();
      tls = secure;
      return DoctorSample(
        ip: address.address,
        tcpMs: tcpWatch.elapsedMilliseconds,
        tlsMs: tlsWatch.elapsedMilliseconds,
      );
    } catch (e) {
      return DoctorSample(
        ip: host,
        tcpMs: tcpWatch.isRunning || tcpWatch.elapsedMilliseconds > 0
            ? (tcpWatch.isRunning ? null : tcpWatch.elapsedMilliseconds)
            : null,
        tlsMs: null,
        error: _describeError(e),
      );
    } finally {
      tls?.destroy();
      tcp?.destroy();
    }
  }

  /// Runs [rounds] probes per target concurrently across targets. [dnsMs] is
  /// measured once per target with a real resolver lookup.
  Future<List<DoctorTargetResult>> runDoctor({
    List<DoctorTarget> targets = kDefaultDoctorTargets,
    int rounds = 3,
    Duration timeout = const Duration(seconds: 5),
    bool Function()? isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final total = targets.length * rounds;
    var done = 0;
    Future<DoctorTargetResult> runOne(DoctorTarget target) async {
      final samples = <DoctorSample>[];
      for (var i = 0; i < rounds; i++) {
        if (isCancelled?.call() ?? false) break;
        final sample = await probe(
          target.host,
          target.port,
          tlsHost: target.tlsHost,
          timeout: timeout,
        );
        samples.add(sample);
        done++;
        onProgress?.call(done, total);
        if (isCancelled?.call() ?? false) break;
      }
      int? dnsMs;
      List<String> addresses = const [];
      String? lookupError;
      final lookupWatch = Stopwatch()..start();
      try {
        final list = await InternetAddress.lookup(target.host).timeout(timeout);
        lookupWatch.stop();
        dnsMs = lookupWatch.elapsedMilliseconds;
        addresses = list.map((a) => a.address).toList(growable: false);
      } catch (e) {
        lookupWatch.stop();
        lookupError = _describeError(e);
      }
      return DoctorTargetResult(
        name: target.name,
        host: target.host,
        port: target.port,
        tlsHost: target.tlsHost,
        samples: samples,
        addresses: addresses,
        dnsMs: dnsMs,
        lookupError: lookupError,
      );
    }

    return Future.wait(targets.map(runOne));
  }

  /// Bounded real TCP+TLS scan of public IPv4 addresses. Only successful TLS
  /// handshakes against [tlsHost] are reported as clean/reachable.
  Future<IpScanSummary> scanRange({
    required String range,
    int port = 443,
    String tlsHost = 'cloudflare.com',
    Duration timeout = const Duration(milliseconds: 1500),
    int concurrency = 16,
    bool Function()? isCancelled,
    void Function(int done, int total, int ok)? onProgress,
  }) async {
    final ips = expandIpv4Range(range);
    final results = <IpScanResult>[];
    var next = 0;
    var done = 0;
    var failed = 0;
    var cancelled = false;
    final workerCount = concurrency.clamp(1, 32) < ips.length
        ? concurrency.clamp(1, 32)
        : ips.length;
    if (workerCount == 0) {
      return IpScanSummary(
        results: const [],
        tested: 0,
        failed: 0,
        cancelled: false,
        total: 0,
      );
    }
    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() ?? false) {
          cancelled = true;
          return;
        }
        final index = next;
        if (index >= ips.length) return;
        next++;
        final ip = ips[index];
        final ok = await _scanOne(
          ip,
          port,
          tlsHost,
          timeout,
          (result) => results.add(result),
        );
        done++;
        if (!ok) failed++;
        onProgress?.call(done, ips.length, results.length);
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    results.sort((a, b) => a.totalMs.compareTo(b.totalMs));
    return IpScanSummary(
      results: results,
      tested: done,
      failed: failed,
      cancelled: cancelled || (isCancelled?.call() ?? false),
      total: ips.length,
    );
  }

  Future<bool> _scanOne(
    String ip,
    int port,
    String tlsHost,
    Duration timeout,
    void Function(IpScanResult) onResult,
  ) async {
    Socket? tcp;
    SecureSocket? tls;
    final tcpWatch = Stopwatch();
    final tlsWatch = Stopwatch();
    try {
      tcpWatch.start();
      tcp = await Socket.connect(ip, port, timeout: timeout);
      tcpWatch.stop();
      final rawSocket = tcp;
      tcp = null;
      tlsWatch.start();
      final secure = await SecureSocket.secure(
        rawSocket,
        host: tlsHost,
      ).timeout(
        timeout,
        onTimeout: () {
          rawSocket.destroy();
          throw TimeoutException('TLS handshake timed out');
        },
      );
      tlsWatch.stop();
      tls = secure;
      onResult(
        IpScanResult(
          ip: ip,
          tcpMs: tcpWatch.elapsedMilliseconds,
          tlsMs: tlsWatch.elapsedMilliseconds,
        ),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      tls?.destroy();
      tcp?.destroy();
    }
  }

  /// Real TCP connect latency to [host]:[port] (used for game endpoints and
  /// custom targets). Returns null when the connection fails.
  Future<int?> tcpPing(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    Socket? socket;
    final watch = Stopwatch();
    try {
      final lookup = await InternetAddress.lookup(host).timeout(timeout);
      watch.start();
      socket = await Socket.connect(lookup.first, port, timeout: timeout);
      watch.stop();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }
}
