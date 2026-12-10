import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'snake_palette.dart';

/// أنبوب الأفعى التفاعلي القابل للسحب لرفع وخفض الصوت والتعزيز (+30%) في شاشة الصوت
class KawlaniInteractiveVolumeTube extends StatefulWidget {
  final double volumePercent; // 0.0 to 130.0
  final bool isMuted;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final double height;
  final double width;

  const KawlaniInteractiveVolumeTube({
    super.key,
    required this.volumePercent,
    required this.isMuted,
    required this.onVolumeChanged,
    required this.onToggleMute,
    this.height = 190,
    this.width = 48,
  });

  @override
  State<KawlaniInteractiveVolumeTube> createState() =>
      _KawlaniInteractiveVolumeTubeState();
}

class _KawlaniInteractiveVolumeTubeState
    extends State<KawlaniInteractiveVolumeTube>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _updateFromLocalDy(double localDy, double tubeHeight) {
    const pad = 6.0;
    final usable = (tubeHeight - pad * 2).clamp(1.0, tubeHeight);
    final ratio = (1.0 - ((localDy - pad) / usable)).clamp(0.0, 1.0);
    final newPercent = (ratio * 130.0).clamp(0.0, 130.0);
    widget.onVolumeChanged(newPercent);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final isBoost = !widget.isMuted && widget.volumePercent > 100.5;
    final isAlert = widget.isMuted || isBoost;
    final ratio =
        widget.isMuted ? 0.0 : (widget.volumePercent / 130.0).clamp(0.0, 1.0);

    final extra = ((widget.volumePercent - 100.0).clamp(0.0, 30.0)).round();
    final label = widget.isMuted
        ? 'Mute'
        : (extra > 0 ? '+$extra%' : '${widget.volumePercent.round()}%');

    final tubeHeight = widget.height - 46;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: widget.onToggleMute,
      onVerticalDragStart: (d) {
        setState(() => _isDragging = true);
        _updateFromLocalDy(d.localPosition.dy - 24, tubeHeight);
      },
      onVerticalDragUpdate: (d) {
        _updateFromLocalDy(d.localPosition.dy - 24, tubeHeight);
      },
      onVerticalDragEnd: (_) {
        setState(() => _isDragging = false);
      },
      onVerticalDragCancel: () {
        setState(() => _isDragging = false);
      },
      onTapDown: (d) {
        final dy = d.localPosition.dy;
        if (dy <= 26) {
          widget.onToggleMute();
        } else {
          _updateFromLocalDy(dy - 24, tubeHeight);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: widget.width,
        height: widget.height,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: _isDragging ? 0.86 : 0.72),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isAlert
                ? Colors.redAccent.withValues(alpha: 0.85)
                : accent.withValues(alpha: _isDragging ? 0.85 : 0.42),
            width: _isDragging || isAlert ? 1.6 : 1.2,
          ),
          boxShadow: [
            if (_isDragging || isBoost)
              BoxShadow(
                color: (isBoost ? Colors.redAccent : accent)
                    .withValues(alpha: 0.28),
                blurRadius: 12,
              ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(
              widget.isMuted
                  ? Icons.volume_off_rounded
                  : (isBoost
                      ? Icons.campaign_rounded
                      : Icons.volume_up_rounded),
              color: isAlert ? Colors.redAccent : accent,
              size: 17,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: AnimatedBuilder(
                  animation: _ctrl,
                  builder: (context, _) {
                    return CustomPaint(
                      size: Size(widget.width - 8, tubeHeight),
                      painter: _SnakeVesselPainter(
                        ratio: ratio,
                        phase: _ctrl.value * 2 * math.pi,
                        accent: accent,
                        isBoost: isBoost,
                      ),
                    );
                  },
                ),
              ),
            ),
            Text(
              label,
              style: TextStyle(
                color: isAlert ? Colors.redAccent : Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 9.5,
              ),
            ),
          ],
        ),
      ),
    );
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
    final pal = SnakePalette.fromAccent(accent, boost: isBoost);
    final vesselRect = Rect.fromLTWH(3, 2, size.width - 6, size.height - 4);
    final rrect = RRect.fromRectAndRadius(vesselRect, const Radius.circular(20));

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
        ..strokeWidth = 1.6,
    );

    canvas.save();
    canvas.clipRRect(rrect);

    final bottomY = vesselRect.bottom - 9;
    final topLimitY = vesselRect.top + 16;
    final fillHeight = math.max(12.0, (bottomY - topLimitY) * ratio);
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

    const count = 44;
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

    paintSolidViperBody(canvas, pts, 4.6, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(
      canvas,
      head,
      angle,
      6.2,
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
    final pal = SnakePalette.fromAccent(accent);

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