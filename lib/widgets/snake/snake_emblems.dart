import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'snake_palette.dart';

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
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.activeTheme,
      builder: (context, preset, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _StaticCircularViperPainter(
              accent: preset.primaryColor,
              isFab: isFab,
            ),
          ),
        );
      },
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
    final pal = SnakePalette.fromAccent(accent);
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
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.activeTheme,
      builder: (context, preset, _) {
        return SizedBox(
          width: width,
          height: height,
          child: CustomPaint(
            painter: _ViperScrollHandlePainter(
              accent: preset.primaryColor,
              isDragging: isDragging,
            ),
          ),
        );
      },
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
    final pal = SnakePalette.fromAccent(accent);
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