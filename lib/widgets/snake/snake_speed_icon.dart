import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'snake_palette.dart';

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
    final pal = SnakePalette.fromAccent(accent);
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
