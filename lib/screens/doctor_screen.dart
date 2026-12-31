import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/native_bridge.dart';
import '../services/network_doctor_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

/// Cloudflare Doctor + Clean-IP scanner. Every number comes from a real DNS
/// lookup, TCP connect or TLS handshake executed on this device.
class DoctorScreen extends StatefulWidget {
  const DoctorScreen({super.key});

  @override
  State<DoctorScreen> createState() => _DoctorScreenState();
}

class _DoctorScreenState extends State<DoctorScreen> {
  static const _service = NetworkDoctorService();

  int _mode = 0; // 0 = doctor, 1 = clean-IP scan

  // Doctor state.
  final List<DoctorTarget> _targets = List.of(kDefaultDoctorTargets);
  bool _doctorRunning = false;
  bool _doctorCancel = false;
  int _doctorDone = 0;
  int _doctorTotal = 0;
  List<DoctorTargetResult>? _doctorResults;
  DateTime? _doctorAt;

  // Custom target.
  final _customHost = TextEditingController();
  final _customPort = TextEditingController(text: '443');

  // Clean-IP scan state.
  final _range = TextEditingController(text: '104.16.0.0/24');
  final _scanPort = TextEditingController(text: '443');
  final _tlsHost = TextEditingController(text: 'cloudflare.com');
  bool _scanRunning = false;
  bool _scanCancel = false;
  int _scanDone = 0;
  int _scanTotal = 0;
  int _scanOk = 0;
  IpScanSummary? _scanSummary;

  @override
  void dispose() {
    _customHost.dispose();
    _customPort.dispose();
    _range.dispose();
    _scanPort.dispose();
    _tlsHost.dispose();
    super.dispose();
  }

  Future<void> _runDoctor({bool reset = true}) async {
    if (_doctorRunning) return;
    setState(() {
      _doctorRunning = true;
      _doctorCancel = false;
      _doctorDone = 0;
      _doctorTotal = _targets.length * 3;
      if (reset) _doctorResults = null;
    });
    try {
      final results = await _service.runDoctor(
        targets: List.of(_targets),
        rounds: 3,
        isCancelled: () => _doctorCancel,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _doctorDone = done;
            _doctorTotal = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _doctorResults = results;
        _doctorRunning = false;
        _doctorAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _doctorRunning = false);
      showAppSnack(context, 'اجرای دکتر ممکن نشد: $e', error: true);
    }
  }

  Future<void> _runScan() async {
    if (_scanRunning) return;
    final port = int.tryParse(_scanPort.text.trim()) ?? 443;
    if (port < 1 || port > 65535) {
      showAppSnack(context, 'پورت باید بین 1 تا 65535 باشد.', error: true);
      return;
    }
    final tlsHost = _tlsHost.text.trim();
    if (tlsHost.isEmpty) {
      showAppSnack(context, 'نام میزبان TLS (SNI) را وارد کن.', error: true);
      return;
    }
    List<String> ips;
    try {
      ips = NetworkDoctorService.expandIpv4Range(_range.text);
    } on FormatException catch (e) {
      showAppSnack(context, e.message, error: true);
      return;
    }
    setState(() {
      _scanRunning = true;
      _scanCancel = false;
      _scanDone = 0;
      _scanTotal = ips.length;
      _scanOk = 0;
      _scanSummary = null;
    });
    try {
      final summary = await _service.scanRange(
        range: _range.text,
        port: port,
        tlsHost: tlsHost,
        timeout: const Duration(milliseconds: 1500),
        concurrency: 16,
        isCancelled: () => _scanCancel,
        onProgress: (done, total, ok) {
          if (!mounted) return;
          setState(() {
            _scanDone = done;
            _scanTotal = total;
            _scanOk = ok;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _scanSummary = summary;
        _scanRunning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanRunning = false);
      showAppSnack(context, 'اسکن ممکن نشد: $e', error: true);
    }
  }

  void _addCustomTarget() {
    final rawHost = _customHost.text.trim();
    if (rawHost.isEmpty) {
      showAppSnack(context, 'آدرس میزبان را وارد کن (مثل example.com).', error: true);
      return;
    }
    final port = int.tryParse(_customPort.text.trim()) ?? 443;
    if (port < 1 || port > 65535) {
      showAppSnack(context, 'پورت معتبر نیست.', error: true);
      return;
    }
    if (_targets.any((t) => t.host == rawHost && t.port == port)) {
      showAppSnack(context, 'این هدف از قبل در لیست است.');
      return;
    }
    setState(() {
      _targets.add(
        DoctorTarget(
          name: '$rawHost:$port',
          host: rawHost,
          port: port,
        ),
      );
      _customHost.clear();
    });
  }

  Future<void> _openCloudflareRanges() async {
    final ok = await NativeBridge.openUrl('https://www.cloudflare.com/ips-v4/');
    if (!ok && mounted) {
      showAppSnack(context, 'باز کردن لینک ممکن نشد.', error: true);
    }
  }

  String _ms(num? value) => value == null ? '—' : '${value.round()} ms';
  Widget _metric(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color ?? AppColors.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDoctor() {
    final results = _doctorResults;
    final progress = _doctorTotal == 0 ? null : _doctorDone / _doctorTotal;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
      children: [
        SubScreenHeader(
          title: 'دکتر کلودفلر',
          subtitle: 'تست واقعی DNS، TCP و TLS روی مسیر اینترنت تو',
          trailing: _doctorRunning
              ? IconButton(
                  tooltip: 'توقف',
                  onPressed: () => setState(() => _doctorCancel = true),
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: AppColors.warning,
                  ),
                )
              : IconButton(
                  tooltip: 'اجرای دوباره',
                  onPressed: () => _runDoctor(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
        ),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'این ابزار به هر هدف ۳ بار واقعاً وصل می‌شود: زمانresolve شدن نام (DNS)، زمان برقراری TCP و زمان دست‌دهی TLS با بررسی گواهی. اگر قسمتی اندازه‌گیری نشود، «—» نمایش داده می‌شود؛ عدد صفر جعلی وجود ندارد.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customHost,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'هدف دلخواه (host)',
                        hintText: 'example.com',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 86,
                    child: TextField(
                      controller: _customPort,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'پورت'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'افزودن هدف',
                    onPressed: _doctorRunning ? null : _addCustomTarget,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_doctorRunning) ...[
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(99),
                ),
                const SizedBox(height: 8),
                Text(
                  'در حال اندازه‌گیری… $_doctorDone از $_doctorTotal نمونه',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _doctorRunning ? null : () => _runDoctor(),
                  icon: _doctorRunning
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    _doctorRunning
                        ? 'در حال بررسی…'
                        : results == null
                            ? 'شروع بررسی'
                            : 'بررسی دوباره',
                  ),
                ),
              ),
              if (_doctorAt != null && results != null) ...[
                const SizedBox(height: 8),
                Text(
                  'آخرین اجرا: ${_doctorAt!.hour.toString().padLeft(2, '0')}:${_doctorAt!.minute.toString().padLeft(2, '0')}:${_doctorAt!.second.toString().padLeft(2, '0')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (results != null && results.isNotEmpty) ...[
          const SectionTitle(
            'نتیجهٔ اهداف',
            subtitle: 'میانگین TCP + TLS، نوسان (جیتر) و درصد افت',
          ),
          for (final r in results) _TargetResultCard(result: r),
        ] else if (!_doctorRunning)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: EmptyState(
              icon: Icons.health_and_safety_rounded,
              title: 'هنوز بررسی نشده',
              message:
                  'دکمهٔ «شروع بررسی» را بزن تا وضعیت واقعی مسیر Cloudflare و اینترنتت اندازه‌گیری شود.',
            ),
          ),
      ],
    );
  }

  Widget _buildScan() {
    final summary = _scanSummary;
    final progress = _scanTotal == 0 ? null : _scanDone / _scanTotal;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
      children: [
        SubScreenHeader(
          title: 'اسکن IP تمیز',
          subtitle: 'اسکن واقعی TCP + TLS روی محدودهٔ IPv4 (حداکثر /24)',
          trailing: _scanRunning
              ? IconButton(
                  tooltip: 'توقف اسکن',
                  onPressed: () => setState(() => _scanCancel = true),
                  icon: const Icon(
                    Icons.stop_circle_outlined,
                    color: AppColors.warning,
                  ),
                )
              : null,
        ),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'هر آدرس با اتصال TCP به پورت مشخص و سپس دست‌دهی TLS با SNI وارد‌شده آزمایش می‌شود. فقط دست‌دهی موفق TLS گزارش می‌شود؛ آدرس‌هایی که فقط پورت باز دارند ولی TLS معتبر ندارند «سالم» حساب نمی‌شوند. پیش‌فرض یک محدودهٔ عمومی Cloudflare است؛ لیست رسمی CIDRها را از cloudflare.com/ips-v4 بردار.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _openCloudflareRanges,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('لیست رسمی محدوده‌های Cloudflare'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _range,
                textDirection: TextDirection.ltr,
                enabled: !_scanRunning,
                decoration: const InputDecoration(
                  labelText: 'محدودهٔ IPv4',
                  hintText: '104.16.0.0/24',
                  helperText: 'CIDR با پیشوند /24 تا /32 یا سه بخش اول مثل 104.16.0',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _scanPort,
                      enabled: !_scanRunning,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'پورت'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _tlsHost,
                      enabled: !_scanRunning,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'SNI / میزبان TLS',
                        helperText: 'گواهی برای این نام بررسی می‌شود',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_scanRunning) ...[
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(99),
                ),
                const SizedBox(height: 8),
                Text(
                  '$_scanDone از $_scanTotal آدرس — $_scanOk سالم',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _scanRunning ? null : _runScan,
                  icon: _scanRunning
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        )
                      : const Icon(Icons.radar_rounded),
                  label: Text(
                    _scanRunning
                        ? 'در حال اسکن…'
                        : summary == null
                            ? 'شروع اسکن'
                            : 'اسکن دوباره',
                  ),
                ),
              ),
            ],
          ),
        ),
        if (summary != null) ...[
          const SizedBox(height: 14),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: _metric(
                    'آزمایش‌شده',
                    '${summary.tested}',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _metric(
                    'سالم (TLS معتبر)',
                    '${summary.results.length}',
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _metric(
                    'ناموفق',
                    '${summary.failed}',
                    color: summary.failed > 0 ? AppColors.warning : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (summary.cancelled)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'اسکن پیش از پایان متوقف شد؛ نتایج زیر مربوط به آدرس‌های آزمایش‌شده است.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.warning),
              ),
            ),
          if (summary.results.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'هیچ IP سالمی پیدا نشد',
                message:
                    'در این محدوده هیچ آدرسی TCP و TLS معتبر با SNI وارد‌شده نداشت. محدوده یا پورت/SNI را عوض کن؛ ممکن است این شبکه UDP/TCP یا آن محدوده را فیلتر کرده باشد.',
              ),
            )
          else ...[
            SectionTitle(
              'IPهای سالم (${summary.results.length})',
              subtitle: 'مرتب‌شده بر اساس کمترین زمان TCP + TLS',
              trailing: IconButton(
                tooltip: 'اشتراک‌گذاری نتایج',
                onPressed: () {
                  final lines = summary.results
                      .map((r) =>
                          '${r.ip}:443  TCP ${r.tcpMs}ms  TLS ${r.tlsMs}ms  total ${r.totalMs}ms')
                      .join('\n');
                  NativeBridge.shareText(
                    'SV VPN — Clean IP scan\n${_range.text.trim()} (port ${_scanPort.text.trim()}, SNI ${_tlsHost.text.trim()})\n\n$lines',
                    subject: 'SV VPN Clean IP',
                  );
                },
                icon: const Icon(Icons.ios_share_rounded, size: 19),
              ),
            ),
            for (final r in summary.results)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  radius: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          r.ip,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.onSurface,
                          ),
                        ),
                      ),
                      _metric('TCP', _ms(r.tcpMs)),
                      const SizedBox(width: 6),
                      _metric('TLS', _ms(r.tlsMs)),
                      const SizedBox(width: 6),
                      _metric(
                        'مجموع',
                        _ms(r.totalMs),
                        color: AppColors.success,
                      ),
                      IconButton(
                        tooltip: 'کپی IP',
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: r.ip));
                          if (mounted) {
                            showAppSnack(context, 'IP کپی شد: ${r.ip}');
                          }
                        },
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 17,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: OptionChip(
                        label: 'دکتر کلودفلر',
                        icon: Icons.health_and_safety_rounded,
                        selected: _mode == 0,
                        onTap: () => setState(() => _mode = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OptionChip(
                        label: 'اسکن IP تمیز',
                        icon: Icons.radar_rounded,
                        selected: _mode == 1,
                        onTap: () => setState(() => _mode = 1),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _mode == 0 ? _buildDoctor() : _buildScan()),
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetResultCard extends StatelessWidget {
  const _TargetResultCard({required this.result});

  final DoctorTargetResult result;

  @override
  Widget build(BuildContext context) {
    final successes = result.successes;
    final anyOk = successes > 0;
    final color = !anyOk
        ? AppColors.danger
        : (result.lossPercent ?? 0) > 0
            ? AppColors.warning
            : AppColors.success;
    String? firstError;
    for (final sample in result.samples) {
      if (!sample.ok && sample.error != null) {
        firstError = sample.error;
        break;
      }
    }
    String ms(num? v) => v == null ? '—' : '${v.round()} ms';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.name,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${result.host}:${result.port} • TLS SNI: ${result.tlsHost}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: anyOk
                      ? (result.lossPercent == 0
                          ? 'سالم'
                          : '${result.lossPercent!.round()}٪ افت')
                      : 'ناموفق',
                  color: color,
                  dot: false,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'موفق ${result.successes}/${result.attempts}',
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'DNS ${result.dnsMs == null ? '—' : '${result.dnsMs} ms'}',
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'میانگین ${ms(result.avgMs)}',
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'کمینه ${ms(result.minMs)} / بیشینه ${ms(result.maxMs)}',
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'جیتر ${result.jitterMs == null ? '—' : '${result.jitterMs!.toStringAsFixed(1)} ms'}',
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (result.addresses.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'IPهای resolveشده: ${result.addresses.take(4).join('، ')}',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: AppColors.muted,
                  ),
                ),
              ),
            if (result.lookupError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'DNS: ${result.lookupError}',
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 11,
                    color: AppColors.warning,
                  ),
                ),
              ),
            if (firstError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'خطای نمونه: $firstError',
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 11,
                    color: AppColors.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
