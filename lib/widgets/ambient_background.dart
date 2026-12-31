import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The app-wide "drifting lights" backdrop: slow-moving radial gradient
/// lights over a deep navy base, painted on a low-frequency clock so the rest
/// of the widget tree never rebuilds while it moves.
///
/// The visual idea (soft lights wandering on value noise, cross-fading
/// palettes) is inspired by MLM VPN's home environment. Original developer:
/// mlmvpn — https://github.com/mlmvpn
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, required this.colors});

  /// Base colours of the lights (alpha included). Usually 4 coloured lights
  /// followed by a faint white highlight.
  final List<Color> colors;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final ValueNotifier<double> _clock;
  Timer? _timer;
  DateTime? _origin;
  double _clockAtStart = 0;
  bool _active = false;
  late final AnimationController _fade;
  late List<Color> _from;
  late List<Color> _to;
  late final Listenable _repaint;

  // One drift cycle spans this many wall-clock milliseconds.
  static const double _cycleMs = 180000;
  static const double _cycle = 60;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = ValueNotifier<double>(0);
    _from = List<Color>.of(widget.colors);
    _to = List<Color>.of(widget.colors);
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
      value: 1,
    );
    _repaint = Listenable.merge([_clock, _fade]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final visible = TickerMode.valuesOf(context).enabled;
    _active = visible && !reduceMotion;
    if (_active) {
      _startTicker();
    } else {
      _stopTicker();
    }
  }

  @override
  void didUpdateWidget(covariant AmbientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.colors.length != widget.colors.length ||
        !_sameColors(oldWidget.colors, widget.colors)) {
      // Start from whatever is currently on screen so a palette change never
      // snaps. If the previous cross-fade was mid-way, interpolate from it.
      _from = List<Color>.generate(widget.colors.length, (i) {
        final prev = i < oldWidget.colors.length ? oldWidget.colors[i] : widget.colors[i];
        return _ledColor(i, _from, _to, _fade.value, prev);
      });
      _to = List<Color>.of(widget.colors);
      _fade.forward(from: 0);
    }
  }

  static bool _sameColors(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Color _ledColor(
    int i,
    List<Color> from,
    List<Color> to,
    double t,
    Color fallback,
  ) {
    final a = i < from.length ? from[i] : fallback;
    final b = i < to.length ? to[i] : a;
    return Color.lerp(a, b, Curves.easeInOut.transform(t.clamp(0.0, 1.0))) ?? b;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
          TickerMode.valuesOf(context).enabled) {
        _active = true;
        _startTicker();
      }
    } else {
      _stopTicker();
    }
  }

  void _startTicker() {
    if (!mounted || _timer != null) return;
    _origin = DateTime.now();
    _clockAtStart = _clock.value;
    _timer = Timer.periodic(const Duration(milliseconds: 64), (_) {
      final origin = _origin;
      if (origin == null) return;
      final elapsed = DateTime.now().difference(origin).inMilliseconds;
      _clock.value = _clockAtStart + elapsed * (_cycle / _cycleMs);
    });
  }

  void _stopTicker() {
    _timer?.cancel();
    _timer = null;
    _origin = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTicker();
    _fade.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF15151A), AppColors.bg, Color(0xFF0B0B0D)],
            stops: [0.0, 0.45, 1.0],
          ),
        ),
        child: CustomPaint(
          painter: _DriftingLightsPainter(
            clock: _clock,
            fade: _fade,
            from: _from,
            to: _to,
            repaint: _repaint,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _DriftingLightsPainter extends CustomPainter {
  _DriftingLightsPainter({
    required this.clock,
    required this.fade,
    required this.from,
    required this.to,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ValueNotifier<double> clock;
  final AnimationController fade;
  final List<Color> from;
  final List<Color> to;

  static const List<double> _fadeStops = [
    0.00,
    0.25,
    0.45,
    0.62,
    0.78,
    0.90,
    1.00,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final time = clock.value;
    final t = Curves.easeInOut.transform(fade.value.clamp(0.0, 1.0));
    final count = to.length;
    final minSide = math.min(size.width, size.height);
    final white = Colors.white.withValues(alpha: 0.0);

    // Offscreen layer only needed for the top fade mask.
    canvas.saveLayer(Offset.zero & size, Paint());
    for (var i = 0; i < count; i++) {
      final seed = i * 41.0;
      final x = _noise(time * 0.55 + seed);
      final y = _noise(time * 0.40 + seed + 13.0);
      final swell = _noise(time * 0.30 + seed + 29.0);

      final center = Offset(
        size.width * (-0.25 + 1.5 * x),
        size.height * (0.05 + 1.05 * y),
      );
      final isHighlight = i == count - 1 && count > 1;
      final radius =
          minSide * (0.62 + 0.28 * swell) * (isHighlight ? 0.72 : 1.0);
      final base = i < from.length ? from[i] : to[i];
      final target = i < to.length ? to[i] : base;
      final color = Color.lerp(base, target, t) ?? target;
      if (color.a <= 0.001) continue;

      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    // Dissolve the wash upward so there is no hard edge where it begins.
    final fadePaint = Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          white,
          Colors.black.withValues(alpha: 0.08),
          Colors.black.withValues(alpha: 0.22),
          Colors.black.withValues(alpha: 0.45),
          Colors.black.withValues(alpha: 0.72),
          Colors.black.withValues(alpha: 0.9),
          Colors.black,
        ],
        stops: _fadeStops,
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, fadePaint);
    canvas.restore();
  }

  static double _noise(double t) {
    final i = t.floorToDouble();
    final f = t - i;
    final eased = f * f * (3.0 - 2.0 * f);
    return _hash(i) * (1.0 - eased) + _hash(i + 1.0) * eased;
  }

  static double _hash(double n) {
    final x = math.sin(n * 12.9898) * 43758.5453;
    return (x - x.floorToDouble()).abs();
  }

  @override
  bool shouldRepaint(covariant _DriftingLightsPainter oldDelegate) {
    return oldDelegate.from != from || oldDelegate.to != to;
  }
}
