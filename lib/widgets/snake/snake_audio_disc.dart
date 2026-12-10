import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';
import 'snake_palette.dart';

class KawlaniSnakeAudioDisc extends StatefulWidget {
  final bool isPlaying;
  final String title;
  final Uint8List? thumbnailBytes;
  final double volumePercent;
  final bool isMuted;

  const KawlaniSnakeAudioDisc({
    super.key,
    required this.isPlaying,
    required this.title,
    this.thumbnailBytes,
    this.volumePercent = 100.0,
    this.isMuted = false,
  });

  @override
  State<KawlaniSnakeAudioDisc> createState() => _KawlaniSnakeAudioDiscState();
}

class _KawlaniSnakeAudioDiscState extends State<KawlaniSnakeAudioDisc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  double get _effectiveSpeedFactor {
    if (!widget.isPlaying || widget.isMuted) return 0.25;
    final boostExtra = ((widget.volumePercent - 100.0).clamp(0.0, 30.0)) / 30.0;
    return 1.0 + (boostExtra * 0.85);
  }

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
    final isBoost = !widget.isMuted && widget.volumePercent > 100.5;
    final reactorColor = isBoost ? Colors.redAccent : accent;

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
              final pulse = widget.isPlaying && !widget.isMuted
                  ? (0.85 + 0.15 * math.sin(_ctrl.value * 2 * math.pi * 8))
                  : 0.45;
              final phase = _ctrl.value * 2 * math.pi * _effectiveSpeedFactor;
              return CustomPaint(
                size: const Size(245, 245),
                painter: _SnakeMouseChasePainter(
                  phase: phase,
                  accent: reactorColor,
                  energyLevel: pulse,
                  isBoost: isBoost,
                ),
              );
            },
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.graphic_eq_rounded,
                color: reactorColor,
                size: isBoost ? 32 : 28,
              ),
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
                widget.isPlaying ? 'Audio Reactor Live' : 'Paused',
                style: TextStyle(
                  color: reactorColor,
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
  final double energyLevel;
  final bool isBoost;

  _SnakeMouseChasePainter({
    required this.phase,
    required this.accent,
    this.energyLevel = 0.85,
    this.isBoost = false,
  });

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
    final pal = SnakePalette.fromAccent(accent, boost: isBoost);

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
        ..color = accent.withValues(alpha: (0.28 + 0.25 * energyLevel).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(
      center,
      baseR + 12,
      Paint()
        ..color = accent.withValues(alpha: (0.28 + 0.25 * energyLevel).clamp(0.0, 1.0))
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
      final waveAmp = (2.4 + 2.4 * energyLevel) * (isBoost ? 1.25 : 1.0);
      final slither =
          math.sin(frac * 15 - phase * 6) * waveAmp * math.sin(frac * math.pi);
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
      paintSolidViperBody(canvas, pts, isBoost ? 6.0 : 5.4, pal);
      if (chain.last.isHead) {
        final head = pts.last;
        final neck = pts[pts.length - 2];
        final ang = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
        paintRealViperHead(
          canvas,
          head,
          ang,
          isBoost ? 8.4 : 7.6,
          phase * (10 + 4 * energyLevel),
          pal,
        );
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
    return oldDelegate.phase != phase ||
        oldDelegate.accent != accent ||
        oldDelegate.energyLevel != energyLevel ||
        oldDelegate.isBoost != isBoost;
  }
}