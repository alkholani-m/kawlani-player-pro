import 'dart:math' as math;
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

void _paintRealisticSnakeBody(
  Canvas canvas,
  List<Offset> points,
  double maxRadius,
  _SnakePalette pal,
) {
  if (points.length < 2) return;

  final shadowPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.65)
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  for (int i = 1; i < points.length; i++) {
    final t = i / (points.length - 1);
    final r = math.max(
        1.1, math.pow(math.sin(t * math.pi * 0.86), 0.72).toDouble() * maxRadius);
    shadowPaint.strokeWidth = r * 2.1;
    canvas.drawLine(
      points[i - 1] + const Offset(1.2, 2.2),
      points[i] + const Offset(1.2, 2.2),
      shadowPaint,
    );
  }

  final scaleStroke = Paint()
    ..color = Colors.black.withValues(alpha: 0.48)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.75;

  final spinePaint = Paint()..color = Colors.black.withValues(alpha: 0.35);

  for (int i = 0; i < points.length; i++) {
    final p = points[i];
    final t = i / (points.length - 1);
    final r = math.max(
        1.2, math.pow(math.sin(t * math.pi * 0.86), 0.72).toDouble() * maxRadius);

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
        radius: 1.15,
        colors: [
          isStripe ? pal.light : pal.mid,
          isStripe ? pal.mid : pal.dark,
          const Color(0xFF020303),
        ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.2));

    final segRect = Rect.fromCenter(
      center: Offset.zero,
      width: r * 2.3,
      height: r * 2.0,
    );
    canvas.drawOval(segRect, bodyPaint);

    final chevron = Path()
      ..moveTo(-r * 0.28, -r * 0.8)
      ..lineTo(r * 0.5, 0)
      ..lineTo(-r * 0.28, r * 0.8);
    canvas.drawPath(chevron, scaleStroke);

    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r * 1.05, height: r * 0.44),
      spinePaint,
    );

    canvas.restore();
  }
}

void _paintPredatorHead(
  Canvas canvas,
  Offset pos,
  double angle,
  double size,
  double tonguePhase,
  _SnakePalette pal, {
  bool aggressive = true,
}) {
  canvas.save();
  canvas.translate(pos.dx, pos.dy);
  canvas.rotate(angle);

  // 1. اللسان المتشعب المتحرك
  final flick = math.sin(tonguePhase);
  if (flick > -0.25) {
    final tLen = size * (0.95 + 0.55 * flick);
    final baseTongue = Paint()
      ..color = const Color(0xFF991B1B)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(size * 1.05, 0), Offset(size * 1.05 + tLen, 0), baseTongue);

    final forkTongue = Paint()
      ..color = const Color(0xFFEF4444)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final forkPath = Path()
      ..moveTo(size * 1.05 + tLen * 0.75, 0)
      ..lineTo(size * 1.05 + tLen + 3.5, -2.8)
      ..moveTo(size * 1.05 + tLen * 0.75, 0)
      ..lineTo(size * 1.05 + tLen + 3.5, 2.8);
    canvas.drawPath(forkPath, forkTongue);
  }

  // 2. الأنياب البيضاء الحادة
  if (aggressive) {
    final fangPaint = Paint()..color = const Color(0xFFF8FAFC);
    final leftFang = Path()
      ..moveTo(size * 0.9, -size * 0.28)
      ..lineTo(size * 1.4, -size * 0.16)
      ..lineTo(size * 0.98, -size * 0.12)
      ..close();
    final rightFang = Path()
      ..moveTo(size * 0.9, size * 0.28)
      ..lineTo(size * 1.4, size * 0.16)
      ..lineTo(size * 0.98, size * 0.12)
      ..close();
    canvas.drawPath(leftFang, fangPaint);
    canvas.drawPath(rightFang, fangPaint);
  }

  // 3. جمجمة الرأس المثلثية
  final headPath = Path()
    ..moveTo(size * 1.5, 0)
    ..quadraticBezierTo(size * 0.45, -size * 1.2, -size * 0.9, -size * 0.88)
    ..quadraticBezierTo(-size * 0.58, 0, -size * 0.9, size * 0.88)
    ..quadraticBezierTo(size * 0.45, size * 1.2, size * 1.5, 0)
    ..close();

  canvas.drawPath(
    headPath.shift(const Offset(1.5, 2.2)),
    Paint()..color = Colors.black.withValues(alpha: 0.72),
  );

  final headPaint = Paint()
    ..shader = RadialGradient(
      center: const Alignment(0.2, -0.2),
      radius: 1.4,
      colors: [pal.light, pal.mid, pal.dark],
      stops: const [0.0, 0.6, 1.0],
    ).createShader(Rect.fromCircle(center: Offset.zero, radius: size * 1.5));

  canvas.drawPath(headPath, headPaint);
  canvas.drawPath(
    headPath,
    Paint()
      ..color = const Color(0xFF020403)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0,
  );

  // 4. خطوط التمويه على الرأس
  final markPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.48)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.9;
  final marks = Path()
    ..moveTo(-size * 0.5, -size * 0.48)
    ..lineTo(size * 0.3, -size * 0.14)
    ..lineTo(-size * 0.5, size * 0.48);
  canvas.drawPath(marks, markPaint);

  // 5. العيون الزاحفة مع البؤبؤ العمودي المشقوق
  for (final side in [-1.0, 1.0]) {
    final ex = size * 0.3;
    final ey = side * size * 0.5;
    canvas.save();
    canvas.translate(ex, ey);
    canvas.rotate(side * 0.24);

    canvas.drawOval(
      Rect.fromCenter(
          center: Offset.zero, width: size * 0.58, height: size * 0.4),
      Paint()..color = const Color(0xFF030504),
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: const Offset(0.4, 0), width: size * 0.46, height: size * 0.3),
      Paint()..color = pal.eye,
    );
    canvas.drawOval(
      Rect.fromCenter(
          center: const Offset(0.6, 0), width: size * 0.1, height: size * 0.28),
      Paint()..color = Colors.black,
    );
    canvas.restore();
  }

  canvas.restore();
}

/// 1. شريط تقدم الفيديو بالأفعى (مدمج ونحيف لا يحجب الشاشة)
class KawlaniSnakeSeekBar extends StatefulWidget {
  final double progress; // 0.0 .. 1.0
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

  @override
  void initState() {
    super.initState();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _handleTouch(Offset localPos, double width) {
    const pad = 12.0;
    final usable = (width - pad * 2).clamp(1.0, width);
    final ratio = ((localPos.dx - pad) / usable).clamp(0.0, 1.0);
    setState(() => _dragRatio = ratio);
    widget.onSeekRatio(ratio);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final effectiveProgress =
        (_dragRatio ?? widget.progress).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            _handleTouch(d.localPosition, w);
            setState(() => _dragRatio = null);
          },
          onHorizontalDragStart: (d) => _handleTouch(d.localPosition, w),
          onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, w),
          onHorizontalDragEnd: (_) => setState(() => _dragRatio = null),
          child: SizedBox(
            height: 28,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: _ticker,
              builder: (context, _) {
                return CustomPaint(
                  painter: _SnakeSeekPainter(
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

class _SnakeSeekPainter extends CustomPainter {
  final double progress;
  final double phase;
  final Color accent;
  final bool isDragging;

  _SnakeSeekPainter({
    required this.progress,
    required this.phase,
    required this.accent,
    required this.isDragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final trackW = (size.width - pad * 2).clamp(1.0, size.width);
    final midY = size.height / 2;
    final pal = _SnakePalette.fromAccent(accent);

    // المسار الخلفي الرفيع
    canvas.drawLine(
      Offset(pad, midY),
      Offset(size.width - pad, midY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round,
    );

    final length = math.max(14.0, trackW * progress);
    final count = math.max(22, (length / 4.2).floor());
    final pts = <Offset>[];

    // تموج منخفض الارتفاع (3.4px فقط) حتى لا يغطي مساحة كبيرة من الفيديو
    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final x = pad + length * t;
      final env = math.sin(t * math.pi * 0.88);
      final wave = math.sin(x * 0.16 - phase) * 3.4 * env;
      pts.add(Offset(x, midY + wave));
    }

    _paintRealisticSnakeBody(canvas, pts, isDragging ? 4.4 : 3.6, pal);

    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    _paintPredatorHead(
      canvas,
      head,
      angle,
      isDragging ? 6.4 : 5.4,
      phase * 1.4,
      pal,
      aggressive: isDragging,
    );
  }

  @override
  bool shouldRepaint(covariant _SnakeSeekPainter oldDelegate) => true;
}

/// 2. أفعى الدوران في وضع التشغيل الصوتي المستمر
class KawlaniSnakeAudioDisc extends StatefulWidget {
  final bool isPlaying;
  final String title;

  const KawlaniSnakeAudioDisc({
    super.key,
    required this.isPlaying,
    required this.title,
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
      duration: const Duration(seconds: 7),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 230,
          height: 230,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              return CustomPaint(
                painter: _SnakeDiscPainter(
                  phase: _ctrl.value * 2 * math.pi,
                  accent: accent,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.headphones_rounded, color: accent, size: 28),
                      const SizedBox(height: 6),
                      const Text(
                        'KAWLANI AUDIO',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 11,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.isPlaying ? 'يعمل في الخلفية' : 'متوقف مؤقتاً',
                        style: TextStyle(
                          color: accent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ),
      ],
    );
  }
}

class _SnakeDiscPainter extends CustomPainter {
  final double phase;
  final Color accent;

  _SnakeDiscPainter({required this.phase, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.36;
    final pal = _SnakePalette.fromAccent(accent);

    canvas.drawCircle(
      center,
      baseR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10,
    );

    const arcSpan = math.pi * 1.7;
    const count = 84;
    final pts = <Offset>[];

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final a = phase + t * arcSpan;
      final slither =
          math.sin(t * 16 - phase * 3) * 4.5 * math.sin(t * math.pi);
      final r = baseR + slither;
      pts.add(Offset(
        center.dx + math.cos(a) * r,
        center.dy + math.sin(a) * r,
      ));
    }

    _paintRealisticSnakeBody(canvas, pts, 7.2, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    _paintPredatorHead(canvas, head, angle, 9.8, phase * 4, pal);
  }

  @override
  bool shouldRepaint(covariant _SnakeDiscPainter oldDelegate) => true;
}

/// 3. أفعى داخل إناء زجاجي للصوت والإضاءة (HUD)
class KawlaniSnakeVessel extends StatefulWidget {
  final IconData icon;
  final String label;
  final double ratio; // 0.0 .. 1.0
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

    _paintRealisticSnakeBody(canvas, pts, 5.4, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    _paintPredatorHead(
      canvas,
      head,
      angle,
      7.2,
      phase * 3,
      pal,
      aggressive: isBoost || ratio > 0.65,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SnakeVesselPainter oldDelegate) => true;
}

/// 4. مؤشر تحميل دائري بالأفعى الزاحفة بدل الدائرة التقليدية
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

    _paintRealisticSnakeBody(canvas, pts, 3.6, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    _paintPredatorHead(canvas, head, angle, 5.2, phase * 2, pal);
  }

  @override
  bool shouldRepaint(covariant _SnakeLoaderPainter oldDelegate) => true;
}