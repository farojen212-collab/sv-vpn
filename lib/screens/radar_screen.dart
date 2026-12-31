import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../services/radar/radar_controller.dart';
import '../services/radar/radar_models.dart';
import '../services/radar/radar_score.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/ambient_background.dart';
import '../widgets/common.dart';

/// SV VPN's Internet Radar screen: «on this internet, which of the app's ways
/// really work, and which is best?»
///
/// The layout and wording mirror MLM Scout's screen (Original developer:
/// mlmvpn — https://github.com/mlmvpn, GPL-3.0), wired to SV VPN's real
/// engines and the [RadarController] in `services/radar/`.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.app});

  final AppState app;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen>
    with SingleTickerProviderStateMixin {
  RadarController get _ctrl => widget.app.radar;

  late final AnimationController _sweep;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _ctrl.addListener(_onCtrlChanged);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _ctrl.running) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onCtrlChanged);
    _clock?.cancel();
    _sweep.dispose();
    super.dispose();
  }

  void _onCtrlChanged() {
    if (!mounted) return;
    _syncAnimation();
  }

  void _syncAnimation() {
    if (!mounted) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _sweep.stop();
      _sweep.value = 0;
      return;
    }
    final target = _ctrl.running && !_ctrl.stopping
        ? const Duration(milliseconds: 1800)
        : const Duration(milliseconds: 3600);
    if (_sweep.duration != target) {
      _sweep.duration = target;
    }
    if (!_sweep.isAnimating) _sweep.repeat();
  }

  // ---- actions --------------------------------------------------------------

  Future<void> _infoDialog({
    required String title,
    required String message,
    String confirmLabel = 'باشه',
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  /// Starts a run (or a single method's retest), after asking about pausing
  /// the app's own connection and explaining anything in the way.
  Future<void> _startFlow({RadarRun? resume, String? retestMethod}) async {
    final ctrl = _ctrl;
    if (ctrl.running) return;
    if (ctrl.restoring) {
      showAppSnack(
        context,
        'اتصال قبلی در حال وصل‌شدن است؛ چند لحظه صبر کن.',
      );
      return;
    }
    final chk = await ctrl.check();
    if (!mounted) return;
    var pauseApproved = false;
    switch (chk.kind) {
      case RadarCheckKind.scanning:
        return;
      case RadarCheckKind.foreignVpn:
        await _infoDialog(
          title: 'یک VPN دیگر روشن است',
          message:
              'رادار باید خط واقعی اینترنت را ببیند، پس هیچ VPNی نباید روشن باشد. '
              'لطفاً VPN یا برنامهٔ دیگری را که روشن است خاموش کن و دوباره بزن.',
        );
        return;
      case RadarCheckKind.offline:
        showAppSnack(
          context,
          'اینترنت وصل نیست؛ اول اتصال اینترنت گوشی را روشن کن.',
          error: true,
        );
        return;
      case RadarCheckKind.ourVpn:
        final label = chk.label ?? 'VPN';
        final ok = await confirmAction(
          context,
          title: 'قطع موقت اتصال',
          message:
              'برای اینکه رادار ببیند کدام روش روی اینترنت واقعی گوشی کار می‌کند، '
              'اتصال «$label» در طول بررسی موقتاً قطع می‌شود و در پایان دوباره وصل می‌شود.'
              '\n\nدر این مدت اینترنت گوشی بدون VPN است.',
          confirmLabel: 'قطع موقت و شروع',
        );
        if (!mounted || !ok) return;
        pauseApproved = true;
      case RadarCheckKind.ok:
        break;
    }
    bool started;
    if (retestMethod != null) {
      started = await ctrl.retest(retestMethod, pauseApproved: pauseApproved);
    } else {
      started = ctrl.start(resume: resume, pauseApproved: pauseApproved);
    }
    if (!started && mounted) {
      showAppSnack(context, 'بررسی شروع نشد؛ دوباره تلاش کن.', error: true);
    }
  }

  Future<void> _confirmStop() async {
    final ctrl = _ctrl;
    if (!ctrl.running || ctrl.stopping) return;
    final ok = await confirmAction(
      context,
      title: 'توقف بررسی؟',
      message:
          'بررسی نیمه‌کاره می‌ماند، ولی هر نتیجه‌ای که تا حالا به دست آمده نگه داشته می‌شود '
          'و می‌توانی بعداً «ادامهٔ بررسی» را بزنی.',
      confirmLabel: 'توقف و نگه‌داشتن نتایج',
    );
    if (!mounted || !ok) return;
    ctrl.stop();
  }

  // ---- dialogs --------------------------------------------------------------

  Future<void> _showHistory() async {
    final ctrl = _ctrl;
    if (ctrl.running) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final runs = ctrl.history;
          return AlertDialog(
            title: const Text('تاریخچهٔ بررسی‌ها'),
            content: SizedBox(
              width: double.maxFinite,
              child: runs.isEmpty
                  ? const Text('هنوز بررسی‌ای انجام نشده است.')
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'پنج بررسی آخر نگه داشته می‌شود؛ نتیجهٔ هر شبکه فقط '
                            'به همان شبکه نسبت داده می‌شود.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 10),
                          for (final r in runs)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _HistoryTile(
                                run: r,
                                now: now,
                                selected: r.id == ctrl.run?.id,
                                isCurrentNetwork:
                                    r.netKey == ctrl.run?.netKey && r.netKey.isNotEmpty,
                                onTap: () {
                                  Navigator.of(dialogContext).pop();
                                  ctrl.show(r);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('بستن'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showLineDetails(LineFacts l) async {
    String tri(RadarTri? t, {String yes = 'بله', String no = 'خیر'}) =>
        switch (t) {
          null => '—',
          RadarTri.yes => yes,
          RadarTri.no => no,
          RadarTri.unknown => 'نامشخص',
        };
    String fam(FamState? f, int? ms) => switch (f) {
          null => '—',
          FamState.works => 'کار می‌کند${ms == null ? '' : ' · $ms ms'}',
          FamState.broken => 'کار نمی‌کند${ms == null ? '' : ' · $ms ms'}',
          FamState.none => 'ندارد',
        };
    String b(bool? v, {String yes = 'بله', String no = 'خیر'}) =>
        v == null ? '—' : (v ? yes : no);

    final tcp = (l.tcpOk == null || l.tcpTotal == null)
        ? '—'
        : '${l.tcpOk} از ${l.tcpTotal}${l.tcpMs == null ? '' : ' · میانگین ${l.tcpMs} ms'}';

    final rows = <(String, String)>[
      ('شبکه', l.netType == null ? '—' : radarNetLabel(l)),
      if (l.operator != null) ('اپراتور', l.operator!),
      ('دادهٔ همراه', b(l.metered)),
      ('اعتبارسنجی‌شده توسط سیستم', b(l.validated)),
      ('صفحهٔ ورود (Captive)', b(l.captive, yes: 'دارد', no: 'ندارد')),
      ('DNS خصوصی', b(l.privateDns, yes: 'فعال', no: 'خاموش')),
      ('دسترسی بین‌المللی', tri(l.intl, yes: 'باز', no: 'بسته')),
      ('دسترسی داخلی', tri(l.domestic, yes: 'باز', no: 'بسته')),
      ('IPv4', fam(l.v4, l.v4Ms)),
      ('IPv6', fam(l.v6, l.v6Ms)),
      ('TCP به سرورهای خارجی', tcp),
      (
        'UDP',
        tri(l.udp, yes: 'باز', no: 'بسته') +
            (l.udpWhy == null ? '' : '\n${l.udpWhy}'),
      ),
      ('QUIC', tri(l.quic, yes: 'کار می‌کند', no: 'بسته')),
      ('زمان پاسخ DNS', formatMs(l.dnsMs) ?? '—'),
      ('دستکاری DNS', tri(l.dnsTampered, yes: 'دستکاری‌شده', no: 'سالم')),
      ('DNS رمزنگاری‌شده (DoH)', tri(l.doh, yes: 'کار می‌کند', no: 'کار نمی‌کند')),
      ('زمان دست‌دهی TLS', formatMs(l.tlsMs) ?? '—'),
      ('فیلتر بر اساس نام سایت (SNI)', tri(l.sniFilter, yes: 'دارد', no: 'ندارد')),
      ('HTTP ساده', tri(l.http, yes: 'جواب داد', no: 'جواب نداد')),
      ('دستکاری HTTP ساده', tri(l.httpTampered, yes: 'دستکاری‌شده', no: 'سالم')),
      ('HTTPS', tri(l.https, yes: 'کار می‌کند', no: 'کار نمی‌کند')),
      ('تأخیر خط (TCP)', formatMs(l.rttMs) ?? '—'),
      (
        'اختلاف ساعت گوشی',
        l.clockSkewS == null ? '—' : '${l.clockSkewS} ثانیه',
      ),
      ('سرعت مستقیم خط', formatMbps(l.mbps) ?? '—'),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('جزئیات اینترنت شما'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            r.$1,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            r.$2,
                            textAlign: TextAlign.left,
                            style: const TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'این‌ها فقط در طول بررسی و مستقیم روی خط اندازه‌گیری می‌شوند. '
                  'هیچ آدرس IP، نام Wi‑Fi یا جواب DNS ذخیره نمی‌شود؛ «—» یعنی اندازه‌گیری نشده.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 11, height: 1.7),
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMethodDetail(String methodId) async {
    final ctrl = _ctrl;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final run = ctrl.run;
          final m = run?.methods[methodId];
          if (run == null || m == null) {
            return AlertDialog(
              title: Text(radarMethodTitle(methodId)),
              content: const Text('این روش هنوز در بررسی‌ای شرکت نکرده است.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('بستن'),
                ),
              ],
            );
          }
          final summary = _summaryFor(ctrl, run);
          final v = m.best;
          final n = v?.numbers ?? const RadarNumbers();
          final canRetest = !ctrl.running &&
              !ctrl.restoring &&
              run.finishedAt != null;
          final history = ctrl.historyFor(
            run.netKey,
            excludeRunId: run.id,
          )[methodId];
          final score = summary.scores[methodId];
          final title = radarMethodTitle(methodId);

          final stats = <(String, String)>[
            if (v != null && v.label.isNotEmpty && v.label != title)
              ('حالت', v.label),
            ('زمان اتصال', formatMs(n.connectMs) ?? '—'),
            ('تأخیر (میانهٔ HTTPS)', formatMs(n.latencyMs) ?? '—'),
            ('پراکندگی P95', formatMs(n.latencyP95Ms) ?? '—'),
            ('پایداری', formatStability(n) ?? '—'),
            (
              'سرعت نمونه',
              n.mbps != null
                  ? '${formatMbps(n.mbps)}${n.speedApprox ? ' (تقریبی)' : ''}'
                  : (n.speedAttempted ? 'اندازه‌گیری نشد' : '—'),
            ),
            (
              'کشور خروجی',
              n.exitCountry == null ? '—' : countryLabel(n.exitCountry),
            ),
            if (radarMethodInfo(methodId)?.kind != RadarMethodKind.antisanction)
              (
                'سایت فیلترشده (یوتیوب)',
                switch (n.filtered) {
                  RadarTri.yes => 'باز شد',
                  RadarTri.no => 'باز نشد',
                  RadarTri.unknown => 'نامشخص',
                },
              ),
            if (n.speedBytes != null)
              ('دادهٔ رد شده', formatBytes(n.speedBytes!)),
            if (v != null)
              (
                'شاهد',
                v.full ? 'دادهٔ واقعی' : 'فقط دست‌دهی',
              ),
          ];

          return AlertDialog(
            title: Row(
              children: [
                _MethodIcon(methodId: methodId, size: 34, iconSize: 18),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                _RadarStatusChip(status: m.status),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (m.step != null && !m.status.finished)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${radarStepLabel(m.step)}'
                          '${m.stepNote == null ? '' : ' · ${m.stepNote}'}',
                          style: const TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.cyan,
                          ),
                        ),
                      ),
                    if (m.reason != null && m.reason!.trim().isNotEmpty)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _statusColor(m.status).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _statusColor(m.status).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          m.reason!,
                          style: const TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 12,
                            height: 1.6,
                          ),
                        ),
                      ),
                    if (v?.failedAt != null && !m.status.healthy)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'متوقف در مرحلهٔ: ${radarStepLabel(v!.failedAt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    LayoutBuilder(
                      builder: (context, cons) {
                        final w = (cons.maxWidth - 8) / 2;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in stats)
                              SizedBox(
                                width: w,
                                child: _DetailStat(label: s.$1, value: s.$2),
                              ),
                          ],
                        );
                      },
                    ),
                    if (score != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(
                            Icons.stars_rounded,
                            size: 16,
                            color: AppColors.primaryBright,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'امتیاز این روش در این بررسی: '
                              '${score.toStringAsFixed(0)} از ۱۰۰ (نسبت به بهترین‌های همین بررسی)',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (m.variants.length > 1) ...[
                      const SizedBox(height: 12),
                      Text(
                        'حالت‌های آزمایش‌شده',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      for (final x in m.variants)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      x.label.isEmpty
                                          ? radarStatusLabel(x.status)
                                          : '${x.label} · ${radarStatusLabel(x.status)}',
                                      style: const TextStyle(
                                        fontFamily: 'Vazirmatn',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (x.reason != null &&
                                        x.reason!.isNotEmpty)
                                      Text(
                                        x.reason!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 11),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                    if (history != null && history.runs > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'روی این شبکه در بررسی‌های قبلی: '
                          '${history.ok} از ${history.runs} بار کار کرده است.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontSize: 11.5),
                        ),
                      ),
                    Text(
                      'عدد ندیده یعنی اندازه‌گیری نشده؛ «—» هیچ‌وقت صفر نیست. '
                      'تأخیر از میانهٔ درخواست‌های کوچک HTTPS است، نه پینگ ICMP. '
                      'نمونهٔ سرعت کوتاه است (۱ مگابایت، روی دادهٔ همراه ۵۱۲ کیلوبایت) و '
                      'سرعت کامل خط را نشان نمی‌دهد.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11, height: 1.7),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('بستن'),
              ),
              FilledButton.icon(
                onPressed: canRetest
                    ? () {
                        Navigator.of(dialogContext).pop();
                        _startFlow(retestMethod: methodId);
                      }
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('دوباره تست کن'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---- build ----------------------------------------------------------------

  RadarSummaryData _summaryFor(RadarController ctrl, RadarRun run) {
    return radarBuildSummary(
      methods: run.methods.values,
      info: radarMethodInfo,
      lineV4: run.line.v4 != FamState.none,
      lineV6: run.line.v6 != FamState.none,
      history: ctrl.historyFor(run.netKey, excludeRunId: run.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _ctrl,
      builder: (context, _) {
        final ctrl = _ctrl;
        final run = ctrl.run;
        final running = ctrl.running;
        final restoring = ctrl.restoring;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final elapsed = run != null && run.finishedAt != null
            ? run.finishedAt! - run.startedAt
            : (ctrl.startedAt > 0 ? nowMs - ctrl.startedAt : 0);

        return PopScope(
          canPop: !running,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmStop();
          },
          child: Scaffold(
            backgroundColor: AppColors.bg,
            body: Stack(
              children: [
                Positioned.fill(
                  child: AmbientBackground(
                    colors: running
                        ? const [
                            Color(0x665B5BF6),
                            Color(0x5522D3EE),
                            Color(0x553B82F6),
                            Color(0x4DF59E0B),
                            Color(0x12FFFFFF),
                          ]
                        : const [
                            Color(0x664A7DFF),
                            Color(0x557C3AED),
                            Color(0x5538BDF8),
                            Color(0x4D22D3EE),
                            Color(0x12FFFFFF),
                          ],
                  ),
                ),
                SafeArea(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      28 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      _buildHeader(context, ctrl),
                      const SizedBox(height: 6),
                      _RadarStage(
                        animation: _sweep,
                        running: running && !ctrl.stopping,
                        progress:
                            running && ctrl.tasksTotal > 0
                                ? ctrl.tasksDone / ctrl.tasksTotal
                                : null,
                      ),
                      const SizedBox(height: 6),
                      if (restoring)
                        _RestoringCard(label: ctrl.restoringLabel)
                      else if (running)
                        _ProgressCard(
                          done: ctrl.tasksDone,
                          total: ctrl.tasksTotal,
                          elapsedMs: elapsed,
                          stopping: ctrl.stopping,
                          lineDown: ctrl.lineDown,
                          onStop: _confirmStop,
                        )
                      else
                        _StartSection(
                          hasRun: run != null,
                          onStart: () => _startFlow(),
                        ),
                      if (run != null) ...[
                        const SizedBox(height: 14),
                        _RunMetaRow(run: run, summary: _summaryFor(ctrl, run)),
                        if (run.partial && !running) ...[
                          const SizedBox(height: 10),
                          _PartialCard(
                            run: run,
                            onContinue: restoring
                                ? null
                                : () => _startFlow(resume: run),
                          ),
                        ],
                        if (run.pausedLabel != null &&
                            run.finishedAt != null &&
                            !run.restored &&
                            !restoring) ...[
                          const SizedBox(height: 10),
                          _RestoreNotice(label: run.pausedLabel!),
                        ],
                        const SizedBox(height: 14),
                        _LineCard(
                          line: run.line,
                          live: running,
                          onDetails: () => _showLineDetails(run.line),
                        ),
                        ..._buildResults(context, ctrl, run),
                      ] else if (!running) ...[
                        const SizedBox(height: 14),
                        const _IntroCard(),
                      ],
                      const SizedBox(height: 18),
                      const _FootnoteCard(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, RadarController ctrl) {
    return Row(
      children: [
        _GlassIconButton(
          icon: Icons.arrow_forward_rounded,
          tooltip: 'بازگشت',
          onTap: () {
            if (ctrl.running) {
              _confirmStop();
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'رادار اینترنت',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 22,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                'کدام روش روی اینترنت شما کار می‌کند؟',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (ctrl.hasHistory)
          _GlassIconButton(
            icon: Icons.history_rounded,
            tooltip: 'تاریخچهٔ بررسی‌ها',
            onTap: ctrl.running ? null : _showHistory,
          ),
      ],
    );
  }

  List<Widget> _buildResults(
    BuildContext context,
    RadarController ctrl,
    RadarRun run,
  ) {
    final methods = run.methods;
    final summary = _summaryFor(ctrl, run);
    final out = <Widget>[];

    // Named choices: best tunnel, then the small picks.
    final named = <String>{
      ?summary.best,
      ?summary.fastest,
      ?summary.lowestLatency,
      ?summary.mostStable,
      ?summary.unfilterBest,
      ?summary.antisanctionBest,
    };
    final picks = <_PickData>[];
    if (summary.fastest != null) {
      final m = methods[summary.fastest];
      final v = formatMbps(m?.best?.numbers.mbps);
      if (m != null && v != null) {
        picks.add(
          _PickData(
            title: 'سریع‌ترین',
            methodId: m.id,
            value: v,
            icon: Icons.speed_rounded,
            colors: const [Color(0xFF2563EB), Color(0xFF22D3EE)],
          ),
        );
      }
    }
    if (summary.lowestLatency != null) {
      final m = methods[summary.lowestLatency];
      final v = formatMs(m?.best?.numbers.latencyMs);
      if (m != null && v != null) {
        picks.add(
          _PickData(
            title: 'کم‌ترین تأخیر',
            methodId: m.id,
            value: v,
            icon: Icons.timer_outlined,
            colors: const [Color(0xFF7C3AED), Color(0xFFA78BFA)],
          ),
        );
      }
    }
    if (summary.mostStable != null) {
      final m = methods[summary.mostStable];
      final n = m?.best?.numbers;
      final v = n == null ? null : formatStability(n);
      if (m != null && v != null) {
        picks.add(
          _PickData(
            title: 'پایدارترین',
            methodId: m.id,
            value: v,
            icon: Icons.verified_rounded,
            colors: const [Color(0xFF059669), Color(0xFF34D399)],
          ),
        );
      }
    }

    if (summary.best != null) {
      final bestMethod = methods[summary.best!];
      if (bestMethod != null) {
        out.add(const SizedBox(height: 6));
        out.add(
          const SectionTitle(
            'بهترین انتخاب برای اینترنت شما',
            subtitle: 'بر اساس دادهٔ واقعی همین بررسی، روی همین شبکه',
          ),
        );
        out.add(
          _BestChoiceCard(
            methodId: bestMethod.id,
            method: bestMethod,
            score: summary.scores[bestMethod.id],
            onTap: () => _showMethodDetail(bestMethod.id),
          ),
        );
        if (picks.isNotEmpty) {
          out.add(const SizedBox(height: 10));
          out.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < picks.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _PickTile(
                        data: picks[i],
                        method: methods[picks[i].methodId],
                        onTap: () => _showMethodDetail(picks[i].methodId),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
      }
    } else if (summary.unfilterBest == null &&
        summary.antisanctionBest == null) {
      final anyHealthy = methods.values.any((m) => m.status.healthy);
      final anyFinished = methods.values.any(
        (m) => m.status.finished && m.status != RadarStatus.waiting,
      );
      if (anyFinished) {
        out.add(const SizedBox(height: 6));
        out.add(const SectionTitle('نتیجهٔ بررسی'));
        out.add(
          AppCard(
            borderColor: (anyHealthy ? AppColors.warning : AppColors.muted)
                .withValues(alpha: 0.35),
            gradient: LinearGradient(
              colors: [
                (anyHealthy ? AppColors.warning : AppColors.muted)
                    .withValues(alpha: 0.10),
                Colors.white.withValues(alpha: 0.02),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  anyHealthy
                      ? Icons.warning_amber_rounded
                      : Icons.search_off_rounded,
                  color: anyHealthy ? AppColors.warning : AppColors.muted,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    anyHealthy
                        ? 'روشی که کامل و سالم کار کند پیدا نشد؛ روش‌های «ضعیف» با دلیلشان پایین‌تر آمده‌اند.'
                        : 'هنوز روشی پیدا نشد که روی این خط واقعاً داده رد کند. دلیل هر روش پایین‌تر آمده است.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(height: 1.7),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    if (summary.unfilterBest != null) {
      final m = methods[summary.unfilterBest];
      if (m != null) {
        out.add(const SizedBox(height: 10));
        out.add(
          _AltBestCard(
            title: 'بهترین برای باز کردن سایت‌های فیلترشده بدون عوض کردن آدرس',
            methodId: m.id,
            method: m,
            score: summary.scores[m.id],
            onTap: () => _showMethodDetail(m.id),
          ),
        );
      }
    }
    if (summary.antisanctionBest != null) {
      final m = methods[summary.antisanctionBest];
      if (m != null) {
        out.add(const SizedBox(height: 10));
        out.add(
          _AltBestCard(
            title: 'بهترین برای دور زدن تحریم‌ها',
            methodId: m.id,
            method: m,
            score: summary.scores[m.id],
            onTap: () => _showMethodDetail(m.id),
          ),
        );
      }
    }

    // The fold sections: everything not already named above.
    final activeIds = _orderedIds(
      methods.values
          .where(
            (m) =>
                m.status == RadarStatus.checking ||
                m.status == RadarStatus.waiting,
          )
          .map((m) => m.id),
    );
    final otherHealthy = _orderedIds(
      summary.otherHealthy.where((id) => !named.contains(id)),
    );
    final failed = _orderedIds(summary.failed);
    final setup = _orderedIds(summary.setup);
    final other = _orderedIds([...summary.other, ...summary.upcoming]);

    Widget fold({
      required String key,
      required String title,
      required IconData icon,
      required Color color,
      required List<String> ids,
      required bool initiallyOpen,
    }) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: _FoldSection(
          key: ValueKey(key),
          title: title,
          icon: icon,
          color: color,
          count: ids.length,
          initiallyOpen: initiallyOpen,
          children: [
            for (final id in ids)
              if (methods[id] != null)
                _MethodRow(
                  m: methods[id]!,
                  onTap: () => _showMethodDetail(id),
                ),
          ],
        ),
      );
    }

    if (otherHealthy.isNotEmpty) {
      out.add(
        fold(
          key: 'healthy',
          title: 'روش‌های سالم دیگر',
          icon: Icons.check_circle_rounded,
          color: AppColors.success,
          ids: otherHealthy,
          initiallyOpen: true,
        ),
      );
    }
    if (activeIds.isNotEmpty) {
      out.add(
        fold(
          key: 'active',
          title: 'در حال بررسی و در انتظار',
          icon: Icons.hourglass_top_rounded,
          color: AppColors.cyan,
          ids: activeIds,
          initiallyOpen: true,
        ),
      );
    }
    if (failed.isNotEmpty) {
      out.add(
        fold(
          key: 'failed',
          title: 'کار نمی‌کنند',
          icon: Icons.cancel_rounded,
          color: AppColors.danger,
          ids: failed,
          initiallyOpen: false,
        ),
      );
    }
    if (setup.isNotEmpty) {
      out.add(
        fold(
          key: 'setup',
          title: 'راه‌اندازی نشده',
          icon: Icons.settings_suggest_rounded,
          color: AppColors.accent,
          ids: setup,
          initiallyOpen: false,
        ),
      );
    }
    if (other.isNotEmpty) {
      out.add(
        fold(
          key: 'other',
          title: 'مناسب این خط نیست / نامشخص',
          icon: Icons.help_outline_rounded,
          color: AppColors.muted,
          ids: other,
          initiallyOpen: false,
        ),
      );
    }
    return out;
  }
}

// ---- helpers ----------------------------------------------------------------

int _methodIndex(String id) {
  final i = kRadarMethods.indexWhere((m) => m.id == id);
  return i < 0 ? kRadarMethods.length : i;
}

List<String> _orderedIds(Iterable<String> ids) {
  final list = ids.toSet().toList();
  list.sort((a, b) => _methodIndex(a).compareTo(_methodIndex(b)));
  return list;
}

Color _statusColor(RadarStatus s) => switch (s) {
      RadarStatus.works => AppColors.success,
      RadarStatus.weak => AppColors.warning,
      RadarStatus.failed => AppColors.danger,
      RadarStatus.checking => AppColors.cyan,
      RadarStatus.waiting => AppColors.primaryBright,
      RadarStatus.needsSetup ||
      RadarStatus.notInstalled ||
      RadarStatus.onDemand =>
        AppColors.accent,
      RadarStatus.upcoming ||
      RadarStatus.notApplicable ||
      RadarStatus.cancelled ||
      RadarStatus.inconclusive ||
      RadarStatus.serviceDown =>
        AppColors.muted,
    };

String _endReasonLabel(RadarEndReason? end) => switch (end) {
      RadarEndReason.done => 'کامل',
      RadarEndReason.stopped => 'متوقف شد',
      RadarEndReason.networkChanged => 'شبکه عوض شد',
      RadarEndReason.lineDown => 'اینترنت قطع شد',
      RadarEndReason.vpnStarted => 'یک VPN روشن شد',
      RadarEndReason.interrupted => 'بررسی نیمه‌کاره ماند',
      null => 'در جریان',
    };

IconData _methodIcon(String id) => switch (id) {
      'warp' => Icons.cloud_rounded,
      'psiphon' => Icons.vpn_lock_rounded,
      'singbox' => Icons.dns_rounded,
      'openvpn' => Icons.vpn_key_rounded,
      'urnetwork' => Icons.hub_rounded,
      'lantern' => Icons.wb_twilight_rounded,
      'geph' => Icons.blur_on_rounded,
      'tor' => Icons.privacy_tip_rounded,
      _ => Icons.security_rounded,
    };

List<Color> _methodColors(String id) => switch (id) {
      'warp' => const [Color(0xFFF6821F), Color(0xFFFB923C)],
      'psiphon' => const [Color(0xFFE5533D), Color(0xFFC93A2B)],
      'singbox' => const [Color(0xFF0EA5E9), Color(0xFF22D3EE)],
      'openvpn' => const [Color(0xFF6D28D9), Color(0xFF8B5CF6)],
      'urnetwork' => const [Color(0xFF4338CA), Color(0xFF818CF8)],
      'lantern' => const [Color(0xFFEA580C), Color(0xFFFB923C)],
      'geph' => const [Color(0xFF0D9488), Color(0xFF2DD4BF)],
      'tor' => const [Color(0xFF7C3AED), Color(0xFFA78BFA)],
      _ => const [Color(0xFF334155), Color(0xFF64748B)],
    };

String _kindLabel(RadarMethodKind kind) => switch (kind) {
      RadarMethodKind.tunnel => 'تونل — همهٔ ترافیک از آن رد می‌شود',
      RadarMethodKind.unfilter => 'باز کردن سایت‌های فیلترشده بدون عوض کردن آدرس',
      RadarMethodKind.antisanction => 'دور زدن تحریم‌ها',
    };

// ---- widgets -----------------------------------------------------------------

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Ink(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [AppColors.glassTop, AppColors.glassBottom],
                ),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadarStage extends StatelessWidget {
  const _RadarStage({
    required this.animation,
    required this.running,
    required this.progress,
  });

  final Animation<double> animation;
  final bool running;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final accent = running ? AppColors.cyan : AppColors.primaryBright;
    return SizedBox(
      height: 232,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, _) => CustomPaint(
                painter: _RadarPainter(
                  progress: animation.value,
                  active: running,
                  color: AppColors.primary,
                  accent: AppColors.cyan,
                ),
              ),
            ),
          ),
          Container(
            width: 86,
            height: 86,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: running
                    ? const [Color(0xFF8AB4F8), Color(0xFF5F8FDB)]
                    : const [Color(0xFF2A2930), Color(0xFF1C1B1F)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.24),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: running ? 0.55 : 0.22),
                  blurRadius: running ? 34 : 22,
                  spreadRadius: running ? 2 : 0,
                ),
              ],
            ),
            child: const Icon(
              Icons.radar_rounded,
              color: Colors.white,
              size: 40,
            ),
          ),
          if (progress != null)
            Positioned(
              bottom: 8,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Text(
                  '${(progress!.clamp(0.0, 1.0) * 100).round()}٪',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.progress,
    required this.active,
    required this.color,
    required this.accent,
  });

  final double progress; // 0..1
  final bool active;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 8;
    if (r <= 0) return;

    // Concentric rings.
    for (final f in const [0.36, 0.67, 1.0]) {
      canvas.drawCircle(
        center,
        r * f,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: f == 1.0 ? 0.16 : 0.10),
      );
    }
    // Small ticks on the outer ring.
    final tick = Paint()
      ..color = Colors.white.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (r * 0.93), center + dir * r, tick);
    }

    // Sweep wedge and its leading edge.
    final sweepWidth = 1.35; // radians
    final angle = progress * 2 * math.pi;
    final sweepColor = active ? accent : color;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final rect = Rect.fromCircle(center: Offset.zero, radius: r);
    final wedge = Path()
      ..moveTo(0, 0)
      ..arcTo(rect, 0, sweepWidth, false)
      ..close();
    canvas.drawPath(
      wedge,
      Paint()
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: sweepWidth,
          colors: [
            sweepColor.withValues(alpha: 0.0),
            sweepColor.withValues(alpha: active ? 0.30 : 0.13),
          ],
        ).createShader(rect),
    );
    canvas.drawLine(
      Offset.zero,
      Offset(math.cos(sweepWidth), math.sin(sweepWidth)) * r,
      Paint()
        ..color = sweepColor.withValues(alpha: active ? 0.55 : 0.24)
        ..strokeWidth = 1.4,
    );
    canvas.restore();

    // Blips that light up as the sweep passes.
    if (active) {
      const blips = [(0.8, 0.56), (2.45, 0.80), (4.3, 0.42), (5.6, 0.70)];
      for (final b in blips) {
        final phase = ((angle - b.$1) % (2 * math.pi)) / (2 * math.pi);
        final a = math.pow(1 - phase, 4).toDouble() * 0.95;
        if (a < 0.03) continue;
        final dir = Offset(math.cos(b.$1), math.sin(b.$1));
        final pos = center + dir * (r * b.$2);
        canvas.drawCircle(
          pos,
          9,
          Paint()
            ..color = accent.withValues(alpha: a * 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
        canvas.drawCircle(
          pos,
          2.6,
          Paint()..color = Colors.white.withValues(alpha: a),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.active != active ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent;
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.done,
    required this.total,
    required this.elapsedMs,
    required this.stopping,
    required this.lineDown,
    required this.onStop,
  });

  final int done;
  final int total;
  final int elapsedMs;
  final bool stopping;
  final bool lineDown;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final value = total > 0 ? (done / total).clamp(0.0, 1.0) : null;
    final percent = value == null ? null : (value * 100).round();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      borderColor: AppColors.cyan.withValues(alpha: 0.30),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 58,
                height: 58,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 58,
                      height: 58,
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 5,
                        strokeCap: StrokeCap.round,
                        backgroundColor: Colors.white.withValues(alpha: 0.10),
                        color: AppColors.cyan,
                      ),
                    ),
                    Text(
                      percent == null ? '…' : '$percent٪',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stopping
                          ? 'در حال توقف…'
                          : 'در حال بررسی روش‌ها…',
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      total > 0
                          ? 'گام $done از $total · ${formatMmss(elapsedMs)}'
                          : 'آماده‌سازی… · ${formatMmss(elapsedMs)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (lineDown) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    color: AppColors.warning,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'اینترنت قطع شد؛ صبر تا برگردد…',
                      style: TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: stopping ? null : onStop,
              icon: const Icon(Icons.stop_circle_outlined, size: 19),
              label: const Text('توقف و نگه‌داشتن نتایج'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.warning,
                side: BorderSide(
                  color: AppColors.warning.withValues(alpha: 0.40),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RestoringCard extends StatelessWidget {
  const _RestoringCard({required this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      borderColor: AppColors.primary.withValues(alpha: 0.32),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'در حال بازگرداندن اتصال…',
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label == null || label!.isEmpty
                      ? 'اتصال قبلی دوباره وصل می‌شود.'
                      : 'اتصال «$label» دوباره وصل می‌شود.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StartSection extends StatelessWidget {
  const _StartSection({required this.hasRun, required this.onStart});

  final bool hasRun;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: _GradientButton(
            label: hasRun ? 'بررسی دوباره' : 'شروع بررسی',
            icon: Icons.radar_rounded,
            colors: const [Color(0xFF8AB4F8), Color(0xFF5F8FDB)],
            onTap: onStart,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'چند دقیقه طول می‌کشد؛ هر وقت خواستی می‌توانی متوقفش کنی و نتیجه‌ها بماند.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Ink(
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: enabled
                    ? colors
                    : const [Color(0xFF2A2930), Color(0xFF1F1E23)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: colors.first.withValues(alpha: 0.42),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white, size: 21),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RunMetaRow extends StatelessWidget {
  const _RunMetaRow({required this.run, required this.summary});

  final RadarRun run;
  final RadarSummaryData summary;

  @override
  Widget build(BuildContext context) {
    final net = run.netLabel.trim().isEmpty ? 'شبکه' : run.netLabel;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _MetaPill(
          icon: Icons.wifi_rounded,
          label: net,
          color: AppColors.primaryBright,
        ),
        if (run.finishedAt != null)
          _MetaPill(
            icon: Icons.schedule_rounded,
            label:
                '${formatAgo(run.finishedAt!)} · ${formatMmss(run.finishedAt! - run.startedAt)}',
            color: AppColors.muted,
          ),
        if (run.finishedAt != null && !run.partial)
          const _MetaPill(
            icon: Icons.task_alt_rounded,
            label: 'کامل',
            color: AppColors.success,
          ),
        if (run.partial)
          _MetaPill(
            icon: Icons.pie_chart_outline_rounded,
            label: _endReasonLabel(run.end),
            color: AppColors.warning,
          ),
        if (run.restored && run.pausedLabel != null)
          _MetaPill(
            icon: Icons.link_rounded,
            label: 'اتصال «${run.pausedLabel}» برگشت',
            color: AppColors.success,
          ),
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _PartialCard extends StatelessWidget {
  const _PartialCard({required this.run, required this.onContinue});

  final RadarRun run;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final reason = _endReasonLabel(run.end);
    return AppCard(
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          AppColors.warning.withValues(alpha: 0.12),
          Colors.white.withValues(alpha: 0.02),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'بررسی کامل نشد — $reason\n'
                  'هر نتیجه‌ای که تا اینجا به دست آمده معتبر است و نگه داشته می‌شود.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(height: 1.7),
                ),
              ),
            ],
          ),
          if (onContinue != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                onPressed: onContinue,
                icon: const Icon(Icons.play_arrow_rounded, size: 19),
                label: const Text('ادامهٔ بررسی'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.warning.withValues(alpha: 0.18),
                  foregroundColor: AppColors.warning,
                  minimumSize: const Size(48, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RestoreNotice extends StatelessWidget {
  const _RestoreNotice({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      borderColor: AppColors.warning.withValues(alpha: 0.32),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          const Icon(
            Icons.link_off_rounded,
            color: AppColors.warning,
            size: 19,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'اتصال «$label» بعد از بررسی خودکار وصل نشد؛ از صفحهٔ اصلی دوباره وصل شو.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.live,
    required this.onDetails,
  });

  final LineFacts line;
  final bool live;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final chips = lineChips(line);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF0EA5E9), Color(0xFF22D3EE)],
                  ),
                ),
                child: const Icon(
                  Icons.wifi_tethering_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'اینترنت شما',
                      style: TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      live
                          ? 'اندازه‌گیری مستقیم خط، هم‌زمان با بررسی…'
                          : 'آنچه خط واقعی گوشی می‌تواند و نمی‌تواند',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onDetails,
                child: const Text('جزئیات'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in chips) _LineChipView(data: c),
            ],
          ),
        ],
      ),
    );
  }
}

class _LineChipView extends StatelessWidget {
  const _LineChipView({required this.data});

  final LineChipData data;

  @override
  Widget build(BuildContext context) {
    final pending = data.pending;
    final value = data.value ?? '—';
    final color = pending
        ? AppColors.muted
        : data.good == true
            ? AppColors.success
            : data.good == false
                ? AppColors.danger
                : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            data.label,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _BestChoiceCard extends StatelessWidget {
  const _BestChoiceCard({
    required this.methodId,
    required this.method,
    required this.score,
    required this.onTap,
  });

  final String methodId;
  final RadarMethodResult method;
  final double? score;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final line = radarMethodLine(method);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      radius: 24,
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          AppColors.success.withValues(alpha: 0.20),
          AppColors.primary.withValues(alpha: 0.10),
        ],
      ),
      borderColor: AppColors.success.withValues(alpha: 0.45),
      child: Row(
        children: [
          _MethodIcon(methodId: methodId, size: 48, iconSize: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.workspace_premium_rounded,
                      size: 16,
                      color: AppColors.success,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        radarMethodTitle(methodId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (score != null) ...[
                      const SizedBox(width: 8),
                      InfoBadge(
                        label: '${score!.toStringAsFixed(0)} از ۱۰۰',
                        icon: Icons.stars_rounded,
                        color: AppColors.primaryBright,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  line.isEmpty ? radarStatusLabel(method.status) : line,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 11.5),
                ),
                const SizedBox(height: 2),
                Text(
                  _kindLabel(
                    radarMethodInfo(methodId)?.kind ?? RadarMethodKind.tunnel,
                  ),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 10.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 15,
            color: AppColors.muted,
          ),
        ],
      ),
    );
  }
}

class _AltBestCard extends StatelessWidget {
  const _AltBestCard({
    required this.title,
    required this.methodId,
    required this.method,
    required this.score,
    required this.onTap,
  });

  final String title;
  final String methodId;
  final RadarMethodResult method;
  final double? score;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      radius: 20,
      borderColor: AppColors.cyan.withValues(alpha: 0.35),
      child: Row(
        children: [
          _MethodIcon(methodId: methodId, size: 40, iconSize: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 10.5),
                ),
                const SizedBox(height: 2),
                Text(
                  radarMethodTitle(methodId),
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (score != null)
            InfoBadge(
              label: '${score!.toStringAsFixed(0)} از ۱۰۰',
              color: AppColors.primaryBright,
            ),
        ],
      ),
    );
  }
}

class _PickData {
  const _PickData({
    required this.title,
    required this.methodId,
    required this.value,
    required this.icon,
    required this.colors,
  });

  final String title;
  final String methodId;
  final String value;
  final IconData icon;
  final List<Color> colors;
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.data,
    required this.method,
    required this.onTap,
  });

  final _PickData data;
  final RadarMethodResult? method;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      radius: 18,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: data.colors,
                  ),
                ),
                child: Icon(data.icon, color: Colors.white, size: 15),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  data.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            radarMethodTitle(data.methodId),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            data.value,
            textDirection: TextDirection.ltr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.primaryBright,
            ),
          ),
        ],
      ),
    );
  }
}

class _FoldSection extends StatefulWidget {
  const _FoldSection({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.count,
    required this.initiallyOpen,
    required this.children,
  });

  final String title;
  final IconData icon;
  final Color color;
  final int count;
  final bool initiallyOpen;
  final List<Widget> children;

  @override
  State<_FoldSection> createState() => _FoldSectionState();
}

class _FoldSectionState extends State<_FoldSection> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final kids = widget.children;
    return AppCard(
      padding: EdgeInsets.zero,
      radius: 20,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Icon(widget.icon, size: 19, color: widget.color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: widget.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${widget.count}',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: widget.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _open
                  ? Column(
                      children: [
                        for (var i = 0; i < kids.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 14,
                              endIndent: 14,
                              color: Colors.white.withValues(alpha: 0.07),
                            ),
                          kids[i],
                        ],
                        const SizedBox(height: 4),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _MethodIcon extends StatelessWidget {
  const _MethodIcon({
    required this.methodId,
    this.size = 40,
    this.iconSize = 20,
  });

  final String methodId;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final colors = _methodColors(methodId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.33),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: colors,
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.32),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Icon(_methodIcon(methodId), color: Colors.white, size: iconSize),
    );
  }
}

class _MethodRow extends StatelessWidget {
  const _MethodRow({required this.m, required this.onTap});

  final RadarMethodResult m;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    var subtitle = radarMethodLine(m);
    if (subtitle.trim().isEmpty) {
      subtitle = switch (m.status) {
        RadarStatus.waiting => 'در انتظار نوبت',
        RadarStatus.checking => radarStepLabel(m.step),
        _ => '',
      };
    }
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            _MethodIcon(methodId: m.id, size: 38, iconSize: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    radarMethodTitle(m.id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11, height: 1.5),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _RadarStatusChip(status: m.status),
          ],
        ),
      ),
    );
  }
}

class _RadarStatusChip extends StatelessWidget {
  const _RadarStatusChip({required this.status});

  final RadarStatus status;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    final busy = status == RadarStatus.checking;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 9,
              height: 9,
              child: CircularProgressIndicator(strokeWidth: 1.6, color: color),
            )
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Text(
            radarStatusLabel(status),
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailStat extends StatelessWidget {
  const _DetailStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.run,
    required this.now,
    required this.selected,
    required this.isCurrentNetwork,
    required this.onTap,
  });

  final RadarRun run;
  final int now;
  final bool selected;
  final bool isCurrentNetwork;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final works = run.methods.values
        .where((m) => m.status == RadarStatus.works)
        .length;
    final total = run.methods.length;
    final when = formatAgo(run.finishedAt ?? run.startedAt, now: now);
    final net = run.netLabel.trim().isEmpty ? 'شبکه' : run.netLabel;
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.12)
          : Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.4)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: AppColors.primary.withValues(alpha: 0.16),
                ),
                child: const Icon(
                  Icons.radar_rounded,
                  size: 19,
                  color: AppColors.primaryBright,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            net,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (run.partial) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'نیمه‌کاره',
                              style: TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.warning,
                              ),
                            ),
                          ),
                        ],
                        if (!isCurrentNetwork) ...[
                          const SizedBox(width: 6),
                          const Text(
                            'شبکهٔ دیگر',
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 9.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$when · $works روش سالم از $total'
                      '${run.partial ? ' · ${_endReasonLabel(run.end)}' : ''}',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 14,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(height: 1.7);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF4F46E5), Color(0xFF22D3EE)],
                  ),
                ),
                child: const Icon(
                  Icons.radar_rounded,
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'اینترنت شما چه شکلی است؟',
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'رادار یک بار خط اینترنت واقعی گوشی را بررسی می‌کند و می‌گوید کدام '
            'روش‌های SV VPN — هسته‌های داخلی رایگان (WARP، سایفون توربو، Tor، Geph، '
            'URnetwork، Lantern)، سرور فعال sing-box و OpenVPN — روی همین خط '
            'واقعاً داده رد می‌کنند، کدام کند یا ناپایدارند و کدام کار نمی‌کنند.',
            style: small,
          ),
          const SizedBox(height: 10),
          const _IntroBullet(
            icon: Icons.link_off_rounded,
            text:
                'اگر اتصال خود SV VPN روشن باشد، با اجازهٔ تو موقتاً قطع می‌شود و '
                'در پایان دوباره وصل می‌شود.',
          ),
          const _IntroBullet(
            icon: Icons.verified_rounded,
            text:
                'برای هر روش یک نمونهٔ واقعی رد می‌شود: باز شدن سایت، پایداری، '
                'تأخیر، کشور خروجی و یک نمونهٔ کوتاه سرعت.',
          ),
          const _IntroBullet(
            icon: Icons.data_usage_rounded,
            text:
                'نمونهٔ سرعت هر روش حدود ۱ مگابایت است (روی دادهٔ همراه ۵۱۲ کیلوبایت) '
                'و سرعت کامل خط را نشان نمی‌دهد.',
          ),
          const _IntroBullet(
            icon: Icons.privacy_tip_outlined,
            text:
                'هیچ آدرس IP، نام Wi‑Fi یا شناسه‌ای ذخیره نمی‌شود؛ فقط نتیجه‌ها و '
                'نام شبکه («Wi-Fi» یا نام اپراتور) نگه داشته می‌شود.',
          ),
        ],
      ),
    );
  }
}

class _IntroBullet extends StatelessWidget {
  const _IntroBullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, size: 16, color: AppColors.cyan),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(fontSize: 11.5, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _FootnoteCard extends StatelessWidget {
  const _FootnoteCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.primary.withValues(alpha: 0.06),
      borderColor: AppColors.primary.withValues(alpha: 0.22),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.fact_check_outlined,
            color: AppColors.primaryBright,
            size: 19,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'عدد ندیده یعنی اندازه‌گیری نشده؛ «—» هیچ‌وقت صفر نیست. '
              'نتیجه‌ها به همان شبکه‌ای که رویش اندازه‌گیری شده‌اند گره می‌خورند: '
              'با عوض شدن Wi‑Fi یا اپراتور، بررسی قبلی پاک نمی‌شود ولی برای شبکهٔ جدید '
              'یک بررسی تازه لازم است. رادار فقط چیزی را می‌گوید که واقعاً اندازه گرفته باشد؛ '
              'اگر نتوانست، صادقانه «نامشخص» می‌ماند.\n\n'
              'رادار اینترنت با الهام و اقتباس از MLM Scout در MLM VPN ساخته شده است — '
              'Original developer: mlmvpn — https://github.com/mlmvpn/mlmvpn_android',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(height: 1.75, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}
