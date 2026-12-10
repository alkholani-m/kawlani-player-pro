import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'snake_palette.dart';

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
    final pal = SnakePalette.fromAccent(accent);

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
