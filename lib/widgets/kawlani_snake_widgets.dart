import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../screens/settings_screen.dart';

class _SnakePalette {
  final Color light;
  final Color mid;
  final Color dark;
  final Color eye;

  const _SnakePalette({
    required this.light,
    required this.mid,
    required this.dark,
    required this.eye,
  });

  factory _SnakePalette.fromAccent(Color accent, {bool boost = false}) {
    if (boost) {
      return const _SnakePalette(
        light: Color(0xFFEF4444),
        mid: Color(0xFF991B1B),
        dark: Color(0xFF450A0A),
        eye: Color(0xFFFEF08A),
      );
    }
    final hsl = HSLColor.fromColor(accent);
    final midColor = hsl
        .withLightness((hsl.lightness * 0.52).clamp(0.12, 0.38))
        .toColor();
    final darkColor = hsl
        .withLightness((hsl.lightness * 0.24).clamp(0.05, 0.18))
        .toColor();
    return _SnakePalette(
      light: accent,
      mid: midColor,
      dark: darkColor,
      eye: const Color(0xFFFACC15),
    );
  }
}

void paintSolidViperBody(
  Canvas canvas,
  List<Offset> points,
  double maxRadius,
  _SnakePalette pal, {
  double opacity = 1.0,
}) {
  if (points.length < 2) return;

  final corePaint = Paint()
    ..color = pal.dark.withValues(alpha: opacity)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;

  for (int i = 1; i < points.length; i++) {
    final t = i / (points.length - 1);
    final r = math.max(
        1.3, math.pow(math.sin(t * math.pi * 0.88), 0.65).toDouble() * maxRadius);
    corePaint.strokeWidth = r * 1.95;
    canvas.drawLine(points[i - 1], points[i], corePaint);
  }

  final scaleStroke = Paint()
    ..color = Colors.black.withValues(alpha: 0.45 * opacity)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.7;

  for (int i = 0; i < points.length; i++) {
    final p = points[i];
    final t = i / (points.length - 1);
    final r = math.max(
        1.3, math.pow(math.sin(t * math.pi * 0.88), 0.65).toDouble() * maxRadius);

    final double angle;
    if (i < points.length - 1) {
      angle = math.atan2(points[i + 1].dy - p.dy, points[i + 1].dx - p.dx);
    } else {
      angle = math.atan2(p.dy - points[i - 1].dy, p.dx - points[i - 1].dx);
    }

    canvas.save();
    canvas.translate(p.dx, p.dy);
    canvas.rotate(angle);

    final isStripe = (i ~/ 3) % 2 == 0;
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.35),
        radius: 1.2,
        colors: [
          (isStripe ? pal.light : pal.mid).withValues(alpha: opacity),
          (isStripe ? pal.mid : pal.dark).withValues(alpha: opacity),
          const Color(0xFF010302).withValues(alpha: opacity),
        ],
        stops: const [0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.25));

    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 2.6, height: r * 2.0),
      bodyPaint,
    );

    final chevron = Path()
      ..moveTo(-r * 0.3, -r * 0.8)
      ..lineTo(r * 0.5, 0)
      ..lineTo(-r * 0.3, r * 0.8);
    canvas.drawPath(chevron, scaleStroke);

    canvas.restore();
  }
}

void paintRealViperHead(
  Canvas canvas,
  Offset pos,
  double angle,
  double size,
  double tonguePhase,
  _SnakePalette pal, {
  double opacity = 1.0,
  bool aggressive = true,
}) {
  canvas.save();
  canvas.translate(pos.dx, pos.dy);
  canvas.rotate(angle);

  final flick = math.sin(tonguePhase);
  if (flick > -0.25) {
    final tLen = size * (1.0 + 0.6 * flick);
    final tonguePaint = Paint()
      ..color = const Color(0xFFEF4444).withValues(alpha: opacity)
      ..strokeWidth = math.max(1.1, size * 0.16)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..moveTo(size * 1.05, 0)
      ..lineTo(size * 1.05 + tLen, 0)
      ..lineTo(size * 1.05 + tLen + size * 0.4, -size * 0.3)
      ..moveTo(size * 1.05 + tLen, 0)
      ..lineTo(size * 1.05 + tLen + size * 0.4, size * 0.3);
    canvas.drawPath(path, tonguePaint);
  }

  if (aggressive) {
    final fangPaint = Paint()
      ..color = const Color(0xFFF8FAFC).withValues(alpha: opacity);
    final leftFang = Path()
      ..moveTo(size * 0.92, -size * 0.28)
      ..lineTo(size * 1.42, -size * 0.15)
      ..lineTo(size * 1.0, -size * 0.11)
      ..close();
    final rightFang = Path()
      ..moveTo(size * 0.92, size * 0.28)
      ..lineTo(size * 1.42, size * 0.15)
      ..lineTo(size * 1.0, size * 0.11)
      ..close();
    canvas.drawPath(leftFang, fangPaint);
    canvas.drawPath(rightFang, fangPaint);
  }

  final headPath = Path()
    ..moveTo(size * 1.52, 0)
    ..quadraticBezierTo(size * 0.48, -size * 1.22, -size * 0.9, -size * 0.9)
    ..quadraticBezierTo(-size * 0.6, 0, -size * 0.9, size * 0.9)
    ..quadraticBezierTo(size * 0.48, size * 1.22, size * 1.52, 0)
    ..close();

  final headPaint = Paint()
    ..shader = RadialGradient(
      center: const Alignment(0.2, -0.2),
      radius: 1.5,
      colors: [
        pal.light.withValues(alpha: opacity),
        pal.mid.withValues(alpha: opacity),
        pal.dark.withValues(alpha: opacity),
      ],
      stops: const [0.0, 0.6, 1.0],
    ).createShader(Rect.fromCircle(center: Offset.zero, radius: size * 1.5));

  canvas.drawPath(headPath, headPaint);

  for (final side in [-1.0, 1.0]) {
    final ex = size * 0.32;
    final ey = side * size * 0.52;
    canvas.save();
    canvas.translate(ex, ey);
    canvas.rotate(side * 0.24);
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset.zero, width: size * 0.48, height: size * 0.3),
      Paint()..color = pal.eye.withValues(alpha: opacity),
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: const Offset(0.3, 0), width: size * 0.1, height: size * 0.28),
      Paint()..color = Colors.black.withValues(alpha: opacity),
    );
    canvas.restore();
  }

  canvas.restore();
}

/// 1. شريط التقدم بالأنبوب الزجاجي النحيف
class KawlaniSnakeSeekBar extends StatefulWidget {
  final double progress;
  final ValueChanged<double> onSeekRatio;
  final bool isPlaying;

  const KawlaniSnakeSeekBar({
    super.key,
    required this.progress,
    required this.onSeekRatio,
    this.isPlaying = true,
  });

  @override
  State<KawlaniSnakeSeekBar> createState() => _KawlaniSnakeSeekBarState();
}

class _KawlaniSnakeSeekBarState extends State<KawlaniSnakeSeekBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ticker;
  double? _dragRatio;
  DateTime _lastEngineSeek = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    if (widget.isPlaying) _ticker.repeat();
  }

  @override
  void didUpdateWidget(covariant KawlaniSnakeSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldAnimate = widget.isPlaying || _dragRatio != null;
    if (shouldAnimate && !_ticker.isAnimating) {
      _ticker.repeat();
    } else if (!shouldAnimate && _ticker.isAnimating) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _calcRatio(Offset localPos, double width) {
    const pad = 10.0;
    final usable = (width - pad * 2).clamp(1.0, width);
    return ((localPos.dx - pad) / usable).clamp(0.0, 1.0);
  }

  void _onDragUpdate(Offset localPos, double width) {
    final ratio = _calcRatio(localPos, width);
    if (!_ticker.isAnimating) _ticker.repeat();
    setState(() => _dragRatio = ratio);

    final now = DateTime.now();
    if (now.difference(_lastEngineSeek).inMilliseconds >= 90) {
      _lastEngineSeek = now;
      widget.onSeekRatio(ratio);
    }
  }

  void _onDragEnd() {
    final finalRatio = _dragRatio;
    if (finalRatio != null) {
      widget.onSeekRatio(finalRatio);
    }
    setState(() => _dragRatio = null);
    if (!widget.isPlaying && _ticker.isAnimating) {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final effectiveProgress = (_dragRatio ?? widget.progress).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final ratio = _calcRatio(d.localPosition, w);
            widget.onSeekRatio(ratio);
            setState(() => _dragRatio = null);
          },
          onHorizontalDragStart: (d) => _onDragUpdate(d.localPosition, w),
          onHorizontalDragUpdate: (d) => _onDragUpdate(d.localPosition, w),
          onHorizontalDragEnd: (_) => _onDragEnd(),
          onHorizontalDragCancel: _onDragEnd,
          child: SizedBox(
            height: 28,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: _ticker,
              builder: (context, _) {
                return CustomPaint(
                  painter: _GlassTubeSnakePainter(
                    progress: effectiveProgress,
                    phase: _ticker.value * 2 * math.pi * 3,
                    accent: accent,
                    isDragging: _dragRatio != null,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _GlassTubeSnakePainter extends CustomPainter {
  final double progress;
  final double phase;
  final Color accent;
  final bool isDragging;

  _GlassTubeSnakePainter({
    required this.progress,
    required this.phase,
    required this.accent,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 8.0;
    const tubeH = 17.0;
    final y0 = (size.height - tubeH) / 2;
    final tubeW = (size.width - pad * 2).clamp(1.0, size.width);
    final tubeRect = Rect.fromLTWH(pad, y0, tubeW, tubeH);
    final rrect = RRect.fromRectAndRadius(tubeRect, const Radius.circular(9));
    final pal = _SnakePalette.fromAccent(accent);

    canvas.drawRRect(
      rrect,
      Paint()..color = Colors.white.withValues(alpha: 0.06),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = accent.withValues(alpha: 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    canvas.save();
    canvas.clipRRect(rrect);

    final usableW = (tubeW - 18.0).clamp(16.0, tubeW);
    final length = math.max(18.0, usableW * progress);
    final count = math.max(12, (length / 2.6).floor());
    final midY = size.height / 2;
    final pts = <Offset>[];

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final x = pad + 6.0 + length * t;
      final env = math.sin(t * math.pi * 0.9);
      final wave = math.sin(x * 0.16 - phase) * 3.1 * env;
      pts.add(Offset(x, midY + wave));
    }

    paintSolidViperBody(canvas, pts, isDragging ? 4.4 : 3.8, pal);

    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(
      canvas,
      head,
      angle,
      isDragging ? 6.0 : 5.2,
      phase * 1.5,
      pal,
      aggressive: isDragging,
    );

    canvas.drawRect(
      Rect.fromLTWH(pad, y0, tubeW, tubeH * 0.42),
      Paint()..color = Colors.white.withValues(alpha: 0.12),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassTubeSnakePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.phase != phase ||
        oldDelegate.accent != accent ||
        oldDelegate.isDragging != isDragging;
  }
}

/// 2. الأفعى الصغيرة الشفافة لدرجات السرعة
class KawlaniMiniSpeedSnake extends StatefulWidget {
  final double speedMultiplier;
  final bool isActive;

  const KawlaniMiniSpeedSnake({
    super.key,
    required this.speedMultiplier,
    required this.isActive,
  });

  @override
  State<KawlaniMiniSpeedSnake> createState() => _KawlaniMiniSpeedSnakeState();
}

class _KawlaniMiniSpeedSnakeState extends State<KawlaniMiniSpeedSnake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return SizedBox(
      width: 58,
      height: 22,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _MiniSpeedSnakePainter(
              phase: _ctrl.value * 2 * math.pi * (widget.speedMultiplier * 2.2),
              accent: accent,
              isActive: widget.isActive,
            ),
          );
        },
      ),
    );
  }
}

class _MiniSpeedSnakePainter extends CustomPainter {
  final double phase;
  final Color accent;
  final bool isActive;

  _MiniSpeedSnakePainter({
    required this.phase,
    required this.accent,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = _SnakePalette.fromAccent(accent);
    final opacity = isActive ? 0.88 : 0.32;
    final len = isActive ? 46.0 : 38.0;
    final cx = size.width / 2;
    final cy = size.height / 2;
    const count = 18;
    final pts = <Offset>[];

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final x = cx - len / 2 + len * t;
      final y = cy +
          math.sin(t * 10 - phase) *
              (isActive ? 3.4 : 2.5) *
              math.sin(t * math.pi);
      pts.add(Offset(x, y));
    }

    paintSolidViperBody(canvas, pts, isActive ? 3.0 : 2.3, pal, opacity: opacity);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(
      canvas,
      head,
      angle,
      isActive ? 4.4 : 3.5,
      phase * 1.3,
      pal,
      opacity: opacity,
      aggressive: isActive,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniSpeedSnakePainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.accent != accent ||
        oldDelegate.isActive != isActive;
  }
}

/// 3. حلقة الأنبوب الزجاجي الدائري للصوتيات
/// 3. حلقة الأنبوب الزجاجي الدائري للصوتيات مع عرض الصورة المصغرة في الخلفية
class KawlaniSnakeAudioDisc extends StatefulWidget {
  final bool isPlaying;
  final String title;
  final Uint8List? thumbnailBytes;

  const KawlaniSnakeAudioDisc({
    super.key,
    required this.isPlaying,
    required this.title,
    this.thumbnailBytes,
  });

  @override
  State<KawlaniSnakeAudioDisc> createState() => _KawlaniSnakeAudioDiscState();
}

class _KawlaniSnakeAudioDiscState extends State<KawlaniSnakeAudioDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant KawlaniSnakeAudioDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return SizedBox(
      width: 245,
      height: 245,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.thumbnailBytes != null)
            ClipOval(
              child: SizedBox(
                width: 146,
                height: 146,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(
                      widget.thumbnailBytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                    Container(
                      color: Colors.black.withValues(alpha: 0.48),
                    ),
                  ],
                ),
              ),
            ),
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              return CustomPaint(
                size: const Size(245, 245),
                painter: _SnakeMouseChasePainter(
                  phase: _ctrl.value * 2 * math.pi,
                  accent: accent,
                ),
              );
            },
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, color: accent, size: 28),
              const SizedBox(height: 6),
              const Text(
                'KAWLANI AUDIO',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                  letterSpacing: 1.0,
                  shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.isPlaying ? 'Playing' : 'Paused',
                style: TextStyle(
                  color: accent,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SnakeMouseChasePainter extends CustomPainter {
  final double phase;
  final Color accent;

  _SnakeMouseChasePainter({required this.phase, required this.accent});

  void _paintMouse(Canvas canvas, Offset pos, double angle) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angle);

    final tailPath = Path()
      ..moveTo(-8, 0)
      ..cubicTo(-13, -5, -18, 5, -22, -1);
    canvas.drawPath(
      tailPath,
      Paint()
        ..color = const Color(0xFFF472B6)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    final bodyPath = Path()
      ..moveTo(9.5, 0)
      ..quadraticBezierTo(3, -6.5, -7, -4.8)
      ..quadraticBezierTo(-9, 0, -7, 4.8)
      ..quadraticBezierTo(3, 6.5, 9.5, 0)
      ..close();
    canvas.drawPath(bodyPath, Paint()..color = const Color(0xFFCBD5E1));

    for (final side in [-1.0, 1.0]) {
      canvas.drawCircle(
        Offset(1.5, side * 5.5),
        3.1,
        Paint()..color = const Color(0xFF94A3B8),
      );
      canvas.drawCircle(
        Offset(1.8, side * 5.5),
        1.8,
        Paint()..color = const Color(0xFFFDA4AF),
      );
    }

    canvas.drawCircle(
        const Offset(4.8, -2.0), 1.1, Paint()..color = const Color(0xFF020617));
    canvas.drawCircle(
        const Offset(4.8, 2.0), 1.1, Paint()..color = const Color(0xFF020617));
    canvas.drawCircle(
        const Offset(9.3, 0), 1.3, Paint()..color = const Color(0xFFFB7185));

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.35;
    final pal = _SnakePalette.fromAccent(accent);

    canvas.drawCircle(
      center,
      baseR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 24,
    );
    canvas.drawCircle(
      center,
      baseR - 12,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      center,
      baseR + 12,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final mouseAngle = phase % (math.pi * 2);
    final snakeHeadAngle = (mouseAngle - 0.65 + math.pi * 2) % (math.pi * 2);
    const snakeSpan = 1.5;
    const steps = 64;

    final chains = <List<({Offset pos, bool isHead})>>[];
    var currentChain = <({Offset pos, bool isHead})>[];

    for (int i = 0; i <= steps; i++) {
      final frac = i / steps;
      final a =
          (snakeHeadAngle - snakeSpan * (1 - frac) + math.pi * 4) % (math.pi * 2);
      final inTunnel = a > math.pi * 0.35 && a < math.pi * 0.65;
      if (inTunnel) {
        if (currentChain.length > 1) chains.add(currentChain);
        currentChain = [];
        continue;
      }
      final slither =
          math.sin(frac * 15 - phase * 6) * 3.2 * math.sin(frac * math.pi);
      final r = baseR + slither;
      currentChain.add((
        pos: Offset(
          center.dx + math.cos(a) * r,
          center.dy + math.sin(a) * r,
        ),
        isHead: i == steps,
      ));
    }
    if (currentChain.length > 1) chains.add(currentChain);

    for (final chain in chains) {
      final pts = chain.map((e) => e.pos).toList();
      paintSolidViperBody(canvas, pts, 5.4, pal);
      if (chain.last.isHead) {
        final head = pts.last;
        final neck = pts[pts.length - 2];
        final ang = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
        paintRealViperHead(canvas, head, ang, 7.6, phase * 10, pal);
      }
    }

    final mouseInTunnel =
        mouseAngle > math.pi * 0.35 && mouseAngle < math.pi * 0.65;
    if (!mouseInTunnel) {
      final mx = center.dx + math.cos(mouseAngle) * baseR;
      final my = center.dy + math.sin(mouseAngle) * baseR;
      _paintMouse(canvas, Offset(mx, my), mouseAngle + math.pi / 2);
    }

    final tunnelRect = Rect.fromCircle(center: center, radius: baseR);
    canvas.drawArc(
      tunnelRect,
      math.pi * 0.36,
      math.pi * 0.28,
      false,
      Paint()
        ..color = const Color(0xFF040605)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 27,
    );
    canvas.drawArc(
      tunnelRect,
      math.pi * 0.36,
      math.pi * 0.28,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _SnakeMouseChasePainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.accent != accent;
  }
}

/// 4. أفعى داخل إناء زجاجي للصوت والإضاءة (HUD)
class KawlaniSnakeVessel extends StatefulWidget {
  final IconData icon;
  final String label;
  final double ratio;
  final bool isBoost;

  const KawlaniSnakeVessel({
    super.key,
    required this.icon,
    required this.label,
    required this.ratio,
    this.isBoost = false,
  });

  @override
  State<KawlaniSnakeVessel> createState() => _KawlaniSnakeVesselState();
}

class _KawlaniSnakeVesselState extends State<KawlaniSnakeVessel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: widget.isBoost
              ? Colors.redAccent.withValues(alpha: 0.75)
              : accent.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.icon,
            color: widget.isBoost ? Colors.redAccent : accent,
            size: 20,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 52,
            height: 124,
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (context, _) {
                return CustomPaint(
                  painter: _SnakeVesselPainter(
                    ratio: widget.ratio.clamp(0.0, 1.0),
                    phase: _ctrl.value * 2 * math.pi,
                    accent: accent,
                    isBoost: widget.isBoost,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.label,
            style: TextStyle(
              color: widget.isBoost ? Colors.redAccent : Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _SnakeVesselPainter extends CustomPainter {
  final double ratio;
  final double phase;
  final Color accent;
  final bool isBoost;

  _SnakeVesselPainter({
    required this.ratio,
    required this.phase,
    required this.accent,
    required this.isBoost,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = _SnakePalette.fromAccent(accent, boost: isBoost);
    final vesselRect = Rect.fromLTWH(4, 2, size.width - 8, size.height - 4);
    final rrect = RRect.fromRectAndRadius(vesselRect, const Radius.circular(22));

    canvas.drawRRect(
      rrect,
      Paint()..color = Colors.white.withValues(alpha: 0.06),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = isBoost
            ? Colors.redAccent.withValues(alpha: 0.8)
            : Colors.white.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    canvas.save();
    canvas.clipRRect(rrect);

    final bottomY = vesselRect.bottom - 10;
    final topLimitY = vesselRect.top + 18;
    final fillHeight = math.max(14.0, (bottomY - topLimitY) * ratio);
    final headY = bottomY - fillHeight;

    canvas.drawRect(
      Rect.fromLTRB(
          vesselRect.left, headY, vesselRect.right, vesselRect.bottom),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            pal.light.withValues(alpha: 0.22),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTRB(
            vesselRect.left, headY, vesselRect.right, vesselRect.bottom)),
    );

    const count = 48;
    final cx = size.width / 2;
    final pts = <Offset>[];

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final y = bottomY - fillHeight * t;
      final coilAmp =
          (vesselRect.width * 0.26) * math.sin(t * math.pi * 0.92 + 0.15);
      final x = cx + math.sin(t * 14 - phase * 2) * coilAmp;
      pts.add(Offset(x, y));
    }

    paintSolidViperBody(canvas, pts, 5.2, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(
      canvas,
      head,
      angle,
      7.0,
      phase * 3,
      pal,
      aggressive: isBoost || ratio > 0.65,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SnakeVesselPainter oldDelegate) {
    return oldDelegate.ratio != ratio ||
        oldDelegate.phase != phase ||
        oldDelegate.accent != accent ||
        oldDelegate.isBoost != isBoost;
  }
}

/// 5. مؤشر تحميل دائري بالأفعى
class KawlaniSnakeLoader extends StatefulWidget {
  final double size;
  const KawlaniSnakeLoader({super.key, this.size = 56});

  @override
  State<KawlaniSnakeLoader> createState() => _KawlaniSnakeLoaderState();
}

class _KawlaniSnakeLoaderState extends State<KawlaniSnakeLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _SnakeLoaderPainter(
              phase: _ctrl.value * 2 * math.pi,
              accent: accent,
            ),
          );
        },
      ),
    );
  }
}

class _SnakeLoaderPainter extends CustomPainter {
  final double phase;
  final Color accent;

  _SnakeLoaderPainter({required this.phase, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.35;
    final pal = _SnakePalette.fromAccent(accent);

    const arcSpan = math.pi * 1.55;
    const count = 36;
    final pts = <Offset>[];

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final a = phase + t * arcSpan;
      final slither =
          math.sin(t * 10 - phase * 2) * 2.2 * math.sin(t * math.pi);
      final r = baseR + slither;
      pts.add(Offset(
        center.dx + math.cos(a) * r,
        center.dy + math.sin(a) * r,
      ));
    }

    paintSolidViperBody(canvas, pts, 3.6, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(canvas, head, angle, 5.2, phase * 2, pal);
  }

  @override
  bool shouldRepaint(covariant _SnakeLoaderPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.accent != accent;
  }
}

/// 6. حاوية دائرية/مستديرة بإطار أفعواني متوهج للأزرار ورسائل الحالة (HUD)
class KawlaniSnakeButtonVessel extends StatefulWidget {
  final Widget child;
  final double width;
  final double height;
  final double borderRadius;
  final bool isAnimating;
  final double borderWidth;
  final Color backgroundColor;

  const KawlaniSnakeButtonVessel({
    super.key,
    required this.child,
    required this.width,
    required this.height,
    required this.borderRadius,
    this.isAnimating = false,
    this.borderWidth = 1.4,
    this.backgroundColor = Colors.black54,
  });

  @override
  State<KawlaniSnakeButtonVessel> createState() =>
      _KawlaniSnakeButtonVesselState();
}

class _KawlaniSnakeButtonVesselState extends State<KawlaniSnakeButtonVessel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    if (widget.isAnimating) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant KawlaniSnakeButtonVessel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isAnimating && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isAnimating && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: widget.backgroundColor,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(
              color: widget.isAnimating
                  ? accent
                  : accent.withValues(alpha: 0.42),
              width: widget.borderWidth,
            ),
            boxShadow: widget.isAnimating
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.35),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: widget.child,
        );
      },
    );
  }
}

/// 7. شعار دائري ثابت بالأفعى وعلامة المشغل (للشريط العلوي وللزر العائم بدون دوران)
class KawlaniCircularViperEmblem extends StatelessWidget {
  final double size;
  final bool isFab;

  const KawlaniCircularViperEmblem({
    super.key,
    this.size = 42,
    this.isFab = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StaticCircularViperPainter(
          accent: accent,
          isFab: isFab,
        ),
      ),
    );
  }
}

class _StaticCircularViperPainter extends CustomPainter {
  final Color accent;
  final bool isFab;

  _StaticCircularViperPainter({
    required this.accent,
    required this.isFab,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = _SnakePalette.fromAccent(accent);
    final c = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final bgPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.3),
        radius: 1.1,
        colors: const [
          Color(0xFF16221E),
          Color(0xFF070B0A),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: radius));

    canvas.drawCircle(c, radius - 1.2, bgPaint);

    // جسم الأفعى الدائري الثابت بالحراشف حول المحيط
    final ringR = radius - (isFab ? 5.2 : 4.2);
    const segs = 32;
    const startAng = -math.pi * 0.25;
    const spanAng = math.pi * 1.62;

    for (int i = 0; i <= segs; i++) {
      final t = i / segs;
      final a = startAng + t * spanAng;
      final r = (isFab ? 3.2 : 2.4) *
          (0.45 + 0.55 * math.sin(t * math.pi * 0.88));
      final x = c.dx + math.cos(a) * ringR;
      final y = c.dy + math.sin(a) * ringR;

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(a + math.pi / 2);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2.6, height: r * 1.85),
        Paint()..color = ((i ~/ 2) % 2 == 0) ? pal.light : pal.mid,
      );
      canvas.restore();
    }

    // رأس الأفعى الثابت في أعلى اليمين
    const headAng = startAng + spanAng;
    final hx = c.dx + math.cos(headAng) * ringR;
    final hy = c.dy + math.sin(headAng) * ringR;
    final hSize = isFab ? 5.4 : 4.1;

    canvas.save();
    canvas.translate(hx, hy);
    canvas.rotate(headAng + math.pi / 2);

    final headPath = Path()
      ..moveTo(hSize * 1.45, 0)
      ..quadraticBezierTo(hSize * 0.4, -hSize * 1.15, -hSize * 0.85, -hSize * 0.85)
      ..quadraticBezierTo(-hSize * 0.55, 0, -hSize * 0.85, hSize * 0.85)
      ..quadraticBezierTo(hSize * 0.4, hSize * 1.15, hSize * 1.45, 0)
      ..close();
    canvas.drawPath(headPath, Paint()..color = pal.light);

    final eyePaint = Paint()..color = pal.eye;
    canvas.drawCircle(Offset(hSize * 0.3, -hSize * 0.42), hSize * 0.18, eyePaint);
    canvas.drawCircle(Offset(hSize * 0.3, hSize * 0.42), hSize * 0.18, eyePaint);
    canvas.restore();

    // علامة التشغيل (▶) في مركز الدائرة
    final pR = isFab ? 10.5 : 7.6;
    final playPath = Path()
      ..moveTo(c.dx - pR * 0.58, c.dy - pR * 0.82)
      ..lineTo(c.dx + pR * 0.92, c.dy)
      ..lineTo(c.dx - pR * 0.58, c.dy + pR * 0.82)
      ..close();
    canvas.drawPath(playPath, Paint()..color = pal.light);
  }

  @override
  bool shouldRepaint(covariant _StaticCircularViperPainter oldDelegate) {
    return oldDelegate.accent != accent || oldDelegate.isFab != isFab;
  }
}

/// 8. مقبض التمرير السريع بالأفعى (للقوائم الجانبية)
class KawlaniViperScrollHandle extends StatelessWidget {
  final double width;
  final double height;
  final bool isDragging;

  const KawlaniViperScrollHandle({
    super.key,
    this.width = 26,
    this.height = 58,
    this.isDragging = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _ViperScrollHandlePainter(
          accent: accent,
          isDragging: isDragging,
        ),
      ),
    );
  }
}

class _ViperScrollHandlePainter extends CustomPainter {
  final Color accent;
  final bool isDragging;

  _ViperScrollHandlePainter({
    required this.accent,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = _SnakePalette.fromAccent(accent);
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3),
      const Radius.circular(12),
    );

    canvas.drawRRect(
      rect,
      Paint()..color = const Color(0xFF0A0F0D).withValues(alpha: 0.92),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = isDragging ? pal.light : pal.light.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDragging ? 1.8 : 1.3,
    );

    const count = 18;
    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final y = (size.height - 10) - t * (size.height - 26);
      final x = size.width / 2 + math.sin(t * math.pi * 2) * 3.0;
      final r = 2.4 * math.sin(t * math.pi * 0.88 + 0.15);
      canvas.drawCircle(
        Offset(x, y),
        math.max(1.1, r),
        Paint()..color = (i % 2 == 0) ? pal.light : pal.mid,
      );
    }

    final headPath = Path()
      ..moveTo(size.width / 2, 6.5)
      ..lineTo(size.width / 2 + 4.5, 14.5)
      ..lineTo(size.width / 2 - 4.5, 14.5)
      ..close();
    canvas.drawPath(headPath, Paint()..color = pal.light);

    final eyePaint = Paint()..color = pal.eye;
    canvas.drawCircle(Offset(size.width / 2 - 1.7, 12.2), 0.9, eyePaint);
    canvas.drawCircle(Offset(size.width / 2 + 1.7, 12.2), 0.9, eyePaint);
  }

  @override
  bool shouldRepaint(covariant _ViperScrollHandlePainter oldDelegate) {
    return oldDelegate.accent != accent || oldDelegate.isDragging != isDragging;
  }
}