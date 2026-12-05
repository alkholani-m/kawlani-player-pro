import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../main.dart';

class KawlaniGestureOverlay extends StatefulWidget {
  final Player player;
  final bool isScreenLocked;
  final VoidCallback onToggleControls;
  final ValueChanged<bool>? onHoldSpeedChanged;
  final Widget child;

  const KawlaniGestureOverlay({
    super.key,
    required this.player,
    required this.isScreenLocked,
    required this.onToggleControls,
    this.onHoldSpeedChanged,
    required this.child,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay> {
  bool _isHolding2x = false;
  String? _seekBadgeText;
  Timer? _badgeTimer;

  double _dragDeltaAccumulated = 0.0;
  Duration? _dragPreviewTarget;

  void _showBadge(String text, {bool autoHide = true}) {
    _badgeTimer?.cancel();
    if (!mounted) return;
    setState(() => _seekBadgeText = text);
    if (autoHide) {
      _badgeTimer = Timer(const Duration(milliseconds: 700), () {
        if (mounted && !_isHolding2x && _dragPreviewTarget == null) {
          setState(() => _seekBadgeText = null);
        }
      });
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final width = MediaQuery.of(context).size.width;
      final isRightSide = details.globalPosition.dx >= width * 0.5;
      final delta = const Duration(seconds: 10);
      final currentPos = widget.player.state.position;
      final duration = widget.player.state.duration;

      final target = isRightSide ? currentPos + delta : currentPos - delta;
      final clamped = Duration(
        milliseconds: target.inMilliseconds
            .clamp(0, duration.inMilliseconds > 0 ? duration.inMilliseconds : 1 << 30),
      );

      widget.player.seek(clamped);
      _showBadge(isRightSide ? '+10s Forward' : '-10s Rewind');
    } catch (e, st) {
      globalCrashNotifier.value = 'DOUBLE TAP SEEK ERROR:\n$e\n\n$st';
    }
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    if (widget.isScreenLocked) return;
    try {
      setState(() => _isHolding2x = true);
      widget.onHoldSpeedChanged?.call(true);
      _showBadge('2.0x Fast Speed', autoHide: false);
    } catch (e, st) {
      globalCrashNotifier.value = 'LONG PRESS 2X ERROR:\n$e\n\n$st';
    }
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    if (!_isHolding2x) return;
    try {
      widget.onHoldSpeedChanged?.call(false);
      setState(() {
        _isHolding2x = false;
        _seekBadgeText = null;
      });
    } catch (e, st) {
      globalCrashNotifier.value = 'LONG PRESS END ERROR:\n$e\n\n$st';
    }
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (widget.isScreenLocked) return;
    _dragDeltaAccumulated = 0.0;
    _dragPreviewTarget = widget.player.state.position;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final width = MediaQuery.of(context).size.width;
      if (width <= 0) return;

      _dragDeltaAccumulated += details.primaryDelta ?? 0.0;
      // كل تمرير بعرض الشاشة يمثل 60 ثانية
      final deltaSeconds = ((_dragDeltaAccumulated / width) * 60.0).round();
      final baseMs = widget.player.state.position.inMilliseconds;
      final durMs = widget.player.state.duration.inMilliseconds;
      final maxMs = durMs > 0 ? durMs : (baseMs + (deltaSeconds.abs() * 1000) + 10000);
      final targetMs = (baseMs + (deltaSeconds * 1000)).clamp(0, maxMs);

      final targetDuration = Duration(milliseconds: targetMs);
      _dragPreviewTarget = targetDuration;

      final sign = deltaSeconds >= 0 ? '+' : '';
      final mm = (targetDuration.inMinutes).toString().padLeft(2, '0');
      final ss = (targetDuration.inSeconds.remainder(60)).toString().padLeft(2, '0');
      _showBadge('$sign${deltaSeconds}s  ($mm:$ss)', autoHide: false);
    } catch (e, st) {
      globalCrashNotifier.value = 'HORIZONTAL SWIPE ERROR:\n$e\n\n$st';
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final target = _dragPreviewTarget;
      _dragDeltaAccumulated = 0.0;
      _dragPreviewTarget = null;
      if (target != null) {
        widget.player.seek(target);
      }
      _badgeTimer?.cancel();
      if (mounted) {
        setState(() => _seekBadgeText = null);
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'HORIZONTAL SWIPE END ERROR:\n$e\n\n$st';
    }
  }

  @override
  void dispose() {
    _badgeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onToggleControls,
      onDoubleTapDown: _handleDoubleTapDown,
      onDoubleTap: () {},
      onLongPressStart: _handleLongPressStart,
      onLongPressEnd: _handleLongPressEnd,
      onHorizontalDragStart: _handleHorizontalDragStart,
      onHorizontalDragUpdate: _handleHorizontalDragUpdate,
      onHorizontalDragEnd: _handleHorizontalDragEnd,
      child: Stack(
        children: [
          widget.child,
          if (_seekBadgeText != null)
            Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: _isHolding2x
                        ? const Color(0xFFEAB308)
                        : const Color(0xFF10B981),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isHolding2x
                          ? Icons.fast_forward_rounded
                          : Icons.swap_horiz_rounded,
                      color: _isHolding2x
                          ? const Color(0xFFEAB308)
                          : const Color(0xFF10B981),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _seekBadgeText!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}