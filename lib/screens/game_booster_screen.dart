import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/game_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';
import 'routing_settings_screen.dart';

/// Game Booster: real TCP latency to game endpoints + real UDP DNS race over
/// MLM VPN's resolver list, and one-tap applying the winning resolver to
/// sing-box's routing rules.
class GameBoosterScreen extends StatefulWidget {
  const GameBoosterScreen({super.key, required this.app});

  final AppState app;

  @override
  State<GameBoosterScreen> createState() => _GameBoosterScreenState();
}

class _GameBoosterScreenState extends State<GameBoosterScreen> {
  static const _dnsRace = DnsRaceService();
  static const _gameProbe = GameProbeService();

  final _singBox = SingBox.instance;

  String _gameId = 'pubg';
  DnsCategory? _category;

  bool _pinging = false;
  bool _pingCancel = false;
  int _pingDone = 0;
  int _pingTotal = 0;
  List<GamePingResult>? _pingResults;

  bool _racing = false;
  bool _raceCancel = false;
  List<DnsRaceResult>? _raceResults;
  String? _selectedDnsIp;
  List<String> _currentDns = const [];
  bool _applying = false;

  GameInfo get _game => kGames.firstWhere((g) => g.id == _gameId);

  @override
  void initState() {
    super.initState();
    _loadCurrentDns();
  }

  Future<void> _loadCurrentDns() async {
    try {
      final rules = await _singBox.getRoutingRules();
      if (!mounted) return;
      setState(() => _currentDns = rules.dnsServers);
    } catch (_) {
      // Rules are optional; leave the list empty.
    }
  }

  Future<void> _runPing() async {
    if (_pinging) return;
    setState(() {
      _pinging = true;
      _pingCancel = false;
      _pingDone = 0;
      _pingResults = null;
      final endpoints = _game.servers.fold<int>(
        0,
        (sum, s) => sum + (s.endpoints.length > 2 ? 2 : s.endpoints.length),
      );
      _pingTotal = endpoints * 3;
    });
    final results = await _gameProbe.pingGame(
      _game,
      probes: 3,
      isCancelled: () => _pingCancel,
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() {
          _pingDone = done;
          _pingTotal = total;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _pinging = false;
      _pingResults = results;
    });
  }

  Future<void> _runRace() async {
    if (_racing) return;
    final servers = _category == null
        ? kGameDnsServers
        : kGameDnsServers.where((s) => s.category == _category).toList();
    final domain = _game.servers.first.endpoints.first;
    setState(() {
      _racing = true;
      _raceCancel = false;
      _raceResults = null;
      _selectedDnsIp = null;
    });
    final results = await _dnsRace.race(
      servers: servers,
      domain: domain,
    );
    if (!mounted || _raceCancel) return;
    String? fastest;
    for (final r in results) {
      if (r.ok) {
        fastest = r.server.ip;
        break;
      }
    }
    setState(() {
      _racing = false;
      _raceResults = results;
      _selectedDnsIp = fastest;
    });
  }

  Future<void> _applyDns() async {
    final ip = _selectedDnsIp;
    if (ip == null || _applying) return;
    setState(() => _applying = true);
    try {
      final current = await _singBox.getRoutingRules();
      final next = current.copyWith(dnsServers: [ip]);
      await _singBox.saveRoutingRules(next);
      if (!mounted) return;
      setState(() {
        _applying = false;
        _currentDns = [ip];
      });
      final embeddedActive = widget.app.embedded.isActive;
      showAppSnack(
        context,
        embeddedActive
            ? 'DNS انتخاب‌شده ($ip) ذخیره شد. اتصال داخلی فعلی آن را هنگام اتصال بعدی اعمال می‌کند.'
            : _singBox.status.isActive
                ? 'DNS انتخاب‌شده ($ip) ذخیره و روی تونل فعال اعمال شد.'
                : 'DNS انتخاب‌شده ($ip) ذخیره شد و در اتصال بعدی اعمال می‌شود.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _applying = false);
      showAppSnack(context, 'ذخیرهٔ DNS ممکن نشد: $e', error: true);
    }
  }

  Future<void> _openSmartRouting() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoutingSettingsScreen(app: widget.app),
      ),
    );
    await _loadCurrentDns();
  }

  Widget _gameSelector() {
    return DropdownButtonFormField<String>(
      initialValue: _gameId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'بازی',
        prefixIcon: Icon(Icons.sports_esports_rounded),
      ),
      items: [
        for (final game in kGames)
          DropdownMenuItem(
            value: game.id,
            child: Text(
              '$game.emoji  ${game.name}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 13,
              ),
            ),
          ),
      ],
      onChanged: _pinging || _racing
          ? null
          : (value) {
              if (value == null) return;
              setState(() {
                _gameId = value;
                _pingResults = null;
                _raceResults = null;
                _selectedDnsIp = null;
              });
            },
    );
  }

  String _ms(num? value) => value == null ? '—' : '${value.round()} ms';

  @override
  Widget build(BuildContext context) {
    final game = _game;
    final domain = game.servers.first.endpoints.first;
    final pingProgress = _pingTotal == 0 ? null : _pingDone / _pingTotal;
    final raceServers = _category == null
        ? kGameDnsServers
        : kGameDnsServers.where((s) => s.category == _category).toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              SubScreenHeader(
                title: 'بوستر بازی',
                subtitle: 'پینگ واقعی مسیر بازی و رقابت DNS',
                trailing: IconButton(
                  tooltip: 'تقسیم برنامه‌ها و مسیریابی',
                  onPressed: _openSmartRouting,
                  icon: const Icon(Icons.tune_rounded),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'این ابزار به سرورهای واقعی بازی TCP وصل می‌شود و DNSهای واقعی را با UDP رقابت می‌دهد. هیچ عدد یا «بوست» ساختگی نمایش داده نمی‌شود؛ اگر شبکه‌ات UDP/53 را ببندد، نتیجه صادقانه ناموفق است.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    _gameSelector(),
                    const SizedBox(height: 10),
                    Text(
                      'بستهٔ بازی: ${game.packageName}${game.alternatePackages.isEmpty ? '' : ' • ${game.alternatePackages.join('، ')}'}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in game.servers)
                          InfoBadge(
                            label:
                                '${s.regionLabel}: ${s.endpoints.first}:${s.port}',
                            icon: Icons.language_rounded,
                            color: AppColors.cyan,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_pinging) ...[
                      LinearProgressIndicator(
                        value: pingProgress,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'در حال اندازه‌گیری پینگ… $_pingDone از $_pingTotal اتصال',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _pinging ? null : _runPing,
                            icon: _pinging
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : const Icon(Icons.speed_rounded),
                            label: Text(
                              _pinging
                                  ? 'در حال تست…'
                                  : _pingResults == null
                                      ? 'تست پینگ مسیر بازی'
                                      : 'تست دوباره',
                            ),
                          ),
                        ),
                        if (_pinging) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () =>
                                setState(() => _pingCancel = true),
                            child: const Text('توقف'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (_pingResults != null) ...[
                const SizedBox(height: 14),
                const SectionTitle(
                  'نتیجهٔ پینگ مسیر بازی',
                  subtitle: '۳ اتصال TCP واقعی به هر نقطهٔ پایانی',
                ),
                if (_pingResults!.isEmpty)
                  Text(
                    'اندازه‌گیری کامل نشد.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                for (final r in _pingResults!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(13),
                      radius: 16,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    InfoBadge(
                                      label: r.regionLabel,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${r.host}:${r.port}',
                                        textDirection: TextDirection.ltr,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          color: AppColors.onSurface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'موفق ${r.successes}/${r.attempts}${r.successes == 0 ? ' — مسیر در دسترس نبود' : ''}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                r.minMs == null ? '—' : '$r.minMs ms',
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: r.minMs == null
                                      ? AppColors.danger
                                      : r.minMs! < 150
                                          ? AppColors.success
                                          : r.minMs! < 300
                                              ? AppColors.warning
                                              : AppColors.danger,
                                ),
                              ),
                              Text(
                                'کمینه • میانگین ${_ms(r.avgMs)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.dns_rounded,
                          color: AppColors.primary,
                          size: 21,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'رقابت DNS (برای $domain)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'همهٔ سرورهای DNS هم‌زمان یک پرس‌وجوی واقعی A برای دامنهٔ بازی می‌فرستند؛ سریع‌ترین پاسخ درست برنده است. DNSهای 10.202.x.x فقط روی شبکهٔ اپراتور مربوط جواب می‌دهند.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OptionChip(
                          label: 'همه (${kGameDnsServers.length})',
                          selected: _category == null,
                          onTap: _racing
                              ? () {}
                              : () => setState(() => _category = null),
                        ),
                        for (final cat in DnsCategory.values)
                          OptionChip(
                            label:
                                '${cat.label} (${kGameDnsServers.where((s) => s.category == cat).length})',
                            selected: _category == cat,
                            onTap: _racing
                                ? () {}
                                : () => setState(() => _category = cat),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_racing) ...[
                      const LinearProgressIndicator(
                        minHeight: 6,
                        borderRadius: BorderRadius.all(Radius.circular(99)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'در حال رقابت ${raceServers.length} سرور DNS…',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _racing ? null : _runRace,
                            icon: _racing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : const Icon(Icons.bolt_rounded),
                            label: Text(
                              _racing
                                  ? 'در حال رقابت…'
                                  : _raceResults == null
                                      ? 'شروع رقابت DNS'
                                      : 'رقابت دوباره',
                            ),
                          ),
                        ),
                        if (_racing) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _raceCancel = true;
                              _racing = false;
                            }),
                            child: const Text('توقف'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (_raceResults != null) ...[
                const SizedBox(height: 14),
                SectionTitle(
                  'نتیجهٔ رقابت DNS',
                  subtitle:
                      '${_raceResults!.where((r) => r.ok).length} پاسخ موفق از ${_raceResults!.length} سرور',
                ),
                for (var i = 0; i < _raceResults!.length; i++)
                  _DnsResultCard(
                    result: _raceResults![i],
                    selected: _raceResults![i].ok &&
                        _selectedDnsIp == _raceResults![i].server.ip,
                    onSelect: _raceResults![i].ok
                        ? () => setState(
                              () => _selectedDnsIp = _raceResults![i].server.ip,
                            )
                        : null,
                  ),
                const SizedBox(height: 10),
                AppCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.settings_ethernet_rounded,
                            size: 20,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'DNS فعلی sing-box: ${_currentDns.isEmpty ? 'پیش‌فرض (https://1.1.1.1/dns-query)' : _currentDns.join('، ')}',
                              style: const TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'با اعمال DNS انتخاب‌شده، سرور DNS راه دور در قوانین مسیریابی sing-box جایگزین می‌شود. این کار روی پینگ بازی «معجزه» نمی‌کند؛ فقط resolve نام دامنه‌ها را از آن سرور انجام می‌دهد. برای مسیریابی هوشمند و تقسیم برنامه‌ها از دکمهٔ تنظیمات بالا استفاده کن.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              _selectedDnsIp == null || _applying ? null : _applyDns,
                          icon: _applying
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                  ),
                                )
                              : const Icon(Icons.check_circle_rounded),
                          label: Text(
                            _selectedDnsIp == null
                                ? 'هیچ DNS سالمی برای اعمال نیست'
                                : 'اعمال DNS $_selectedDnsIp در sing-box',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DnsResultCard extends StatelessWidget {
  const _DnsResultCard({
    required this.result,
    required this.selected,
    required this.onSelect,
  });

  final DnsRaceResult result;
  final bool selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final server = result.server;
    final ok = result.ok;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? AppColors.primary.withValues(alpha: 0.13)
            : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onSelect,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  !ok
                      ? Icons.cancel_outlined
                      : selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                  color: !ok
                      ? AppColors.danger
                      : selected
                          ? AppColors.primary
                          : AppColors.muted,
                  size: 21,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${server.name} • ${server.ip}',
                              textDirection: TextDirection.ltr,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InfoBadge(
                            label: server.category.label,
                            color: server.category == DnsCategory.gamingIr
                                ? AppColors.warning
                                : server.category == DnsCategory.bypassIr
                                    ? AppColors.cyan
                                    : AppColors.success,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      if (ok)
                        Text(
                          result.addresses.isEmpty
                              ? 'پاسخ معتبر بدون رکورد A (NODATA)'
                              : 'پاسخ: ${result.addresses.join('، ')}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.5,
                            color: AppColors.mutedStrong,
                          ),
                        )
                      else
                        Text(
                          result.error ?? 'ناموفق',
                          style: const TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  ok ? '${result.ms ?? '—'} ms' : '—',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: !ok
                        ? AppColors.muted
                        : (result.ms ?? 9999) < 80
                            ? AppColors.success
                            : (result.ms ?? 9999) < 250
                                ? AppColors.warning
                                : AppColors.danger,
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
