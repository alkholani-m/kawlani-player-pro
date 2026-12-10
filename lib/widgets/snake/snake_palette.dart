import 'dart:math' as math;
import 'package:flutter/material.dart';

class SnakePalette {
  final Color light;
  final Color mid;
  final Color dark;
  final Color eye;

  const SnakePalette({
    required this.light,
    required this.mid,
    required this.dark,
    required this.eye,
  });

  factory SnakePalette.fromAccent(Color accent, {bool boost = false}) {
    if (boost) {
      return const SnakePalette(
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
    return SnakePalette(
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
  SnakePalette pal, {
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
  SnakePalette pal, {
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
