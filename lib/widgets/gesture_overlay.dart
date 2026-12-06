import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../main.dart';
import '../screens/settings_screen.dart';

class KawlaniGestureOverlay extends StatefulWidget {
  final Player player;
  final bool isScreenLocked;
  final VoidCallback onToggleControls;
  final ValueChanged<bool>? onHoldSpeedChanged;
  final ValueChanged<double>? onVolumeBoostChanged;
  final Widget child;

  const KawlaniGestureOverlay({
    super.key,
    required this.player,
    required this.isScreenLocked,
    required this.onToggleControls,
    this.onHoldSpeedChanged,
    this.onVolumeBoostChanged,
    required this.child,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay> {
  bool _isHolding2x = false;
  String? _centerHudText;
  IconData _centerHudIcon = Icons.play_arrow_rounded;
  Color _centerHudAccent = const Color(0xFF10B981);
  Timer? _hudTimer;

  // السحب الأفقي لتقديم/تأخير الفيديو
  double _horizontalDelta = 0.0;
  Duration? _seekPreviewTarget;

  // السحب العمودي للصوت (يمين) أو الإضاءة (يسار)
  bool _isVerticalDragging = false;
  bool _isRightSideVertical = false;
  double _verticalStartRatio = 0.5;
  double _volumeLevel = 100.0; // 0..130 (100 طبيعي، 101..130 بوست أحمر)
  double _brightnessLevel = 0.75; // 0.1..1.0

  void _showCenterHud(
    String text, {
    IconData icon = Icons.play_arrow_rounded,
    Color accent = const Color(0xFF10B981),
    bool autoHide = true,
  }) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _centerHudText = text;
      _centerHudIcon = icon;
      _centerHudAccent = accent;
    });
    if (autoHide) {
      _hudTimer = Timer(const Duration(milliseconds: 750), () {
        if (mounted && !_isHolding2x && !_isVerticalDragging && _seekPreviewTarget == null) {
          setState(() => _centerHudText = null);
        }
      });
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final width = MediaQuery.of(context).size.width;
      final dx = details.globalPosition.dx;
      final leftZone = width * 0.33;
      final rightZone = width * 0.67;

      if (dx >= leftZone && dx <= rightZone) {
        // النقر مرتين في منتصف الشاشة = إيقاف/استئناف مؤقت
        final willPlay = !widget.player.state.playing;
        widget.player.playOrPause();
        _showCenterHud(
          willPlay ? 'Resumed' : 'Paused',
          icon: willPlay ? Icons.play_arrow_rounded : Icons.pause_rounded,
          accent: AppThemeController.activeTheme.value.primaryColor,
        );
        return;
      }

      final isRight = dx > rightZone;
      final delta = const Duration(seconds: 10);
      final currentPos = widget.player.state.position;
      final duration = widget.player.state.duration;
      final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1 << 30;
      final targetMs = ((isRight ? currentPos + delta : currentPos - delta).inMilliseconds)
          .clamp(0, maxMs);

      widget.player.seek(Duration(milliseconds: targetMs));
      _showCenterHud(
        isRight ? '+10s' : '-10s',
        icon: isRight ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
        accent: AppThemeController.activeTheme.value.primaryColor,
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'DOUBLE TAP GESTURE ERROR:\n$e\n\n$st';
    }
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    if (widget.isScreenLocked) return;
    try {
      setState(() => _isHolding2x = true);
      widget.onHoldSpeedChanged?.call(true);
      _showCenterHud(
        '2.0x Speed',
        icon: Icons.speed_rounded,
        accent: const Color(0xFFEAB308),
        autoHide: false,
      );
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
        _centerHudText = null;
      });
    } catch (e, st) {
      globalCrashNotifier.value = 'LONG PRESS END ERROR:\n$e\n\n$st';
    }
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (widget.isScreenLocked) return;
    _horizontalDelta = 0.0;
    _seekPreviewTarget = widget.player.state.position;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final width = MediaQuery.of(context).size.width;
      if (width <= 0) return;

      _horizontalDelta += details.primaryDelta ?? 0.0;
      final deltaSeconds = ((_horizontalDelta / width) * 60.0).round();
      final baseMs = widget.player.state.position.inMilliseconds;
      final durMs = widget.player.state.duration.inMilliseconds;
      final maxMs = durMs > 0 ? durMs : (baseMs + deltaSeconds.abs() * 1000 + 10000);
      final targetMs = (baseMs + deltaSeconds * 1000).clamp(0, maxMs);

      final target = Duration(milliseconds: targetMs);
      _seekPreviewTarget = target;

      final sign = deltaSeconds >= 0 ? '+' : '';
      final mm = target.inMinutes.toString().padLeft(2, '0');
      final ss = target.inSeconds.remainder(60).toString().padLeft(2, '0');
      _showCenterHud(
        '$sign${deltaSeconds}s  ($mm:$ss)',
        icon: Icons.swap_horiz_rounded,
        accent: AppThemeController.activeTheme.value.primaryColor,
        autoHide: false,
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'HORIZONTAL DRAG ERROR:\n$e\n\n$st';
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (widget.isScreenLocked) return;
    try {
      final target = _seekPreviewTarget;
      _horizontalDelta = 0.0;
      _seekPreviewTarget = null;
      if (target != null) {
        widget.player.seek(target);
      }
      _hudTimer?.cancel();
      if (mounted) {
        setState(() => _centerHudText = null);
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'HORIZONTAL DRAG END ERROR:\n$e\n\n$st';
    }
  }

  void _handleVerticalDragStart(DragStartDetails details) {
    if (widget.isScreenLocked) return;
    final width = MediaQuery.of(context).size.width;
    final height = MediaQuery.of(context).size.height;
    if (width <= 0 || height <= 0) return;

    _isVerticalDragging = true;
    _isRightSideVertical = details.globalPosition.dx >= width * 0.5;
    _verticalStartRatio =
        _isRightSideVertical ? (_volumeLevel / 130.0) : _brightnessLevel;

    setState(() {});
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (widget.isScreenLocked || !_isVerticalDragging) return;
    try {
      final height = MediaQuery.of(context).size.height;
      if (height <= 0) return;

      // السحب للأعلى delta سالب فيزيد النسبة، وللأسفل delta موجب فينقصها
      final deltaRatio = -(details.primaryDelta ?? 0.0) / (height * 0.55);
      _verticalStartRatio = (_verticalStartRatio + deltaRatio).clamp(0.0, 1.0);

      if (_isRightSideVertical) {
        final nextVolume = (_verticalStartRatio * 130.0).clamp(0.0, 130.0);
        setState(() => _volumeLevel = nextVolume);
        widget.player.setVolume(nextVolume);
        widget.onVolumeBoostChanged?.call(nextVolume);
      } else {
        final nextBright = _verticalStartRatio.clamp(0.1, 1.0);
        setState(() => _brightnessLevel = nextBright);
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'VERTICAL DRAG ERROR:\n$e\n\n$st';
    }
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (!_isVerticalDragging) return;
    setState(() => _isVerticalDragging = false);
  }

  Widget _buildVerticalSliderHud({
    required bool isVolume,
    required double ratio,
  }) {
    final bool isBoostZone = isVolume && (_volumeLevel > 100.0);
    final Color barColor = isBoostZone
        ? Colors.redAccent
        : const Color(0xFF10B981);

    final String labelText = isVolume
        ? (_volumeLevel > 100.0
            ? '+${(_volumeLevel - 100.0).round()}%'
            : '${_volumeLevel.round()}%')
        : '${(ratio * 100).round()}%';

    return Positioned(
      right: isVolume ? 20 : null,
      left: isVolume ? null : 20,
      top: 0,
      bottom: 0,
      child: Center(
        child: Container(
          width: 48,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isBoostZone ? Colors.redAccent : Colors.white24,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                labelText,
                style: TextStyle(
                  color: barColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 150,
                width: 8,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    FractionallySizedBox(
                      heightFactor: ratio.clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: barColor,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Icon(
                isVolume
                    ? (isBoostZone
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded)
                    : Icons.brightness_6_rounded,
                color: barColor,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dimOpacity = (1.0 - _brightnessLevel).clamp(0.0, 0.85);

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
      onVerticalDragStart: _handleVerticalDragStart,
      onVerticalDragUpdate: _handleVerticalDragUpdate,
      onVerticalDragEnd: _handleVerticalDragEnd,
      child: Stack(
        children: [
          widget.child,
          if (dimOpacity > 0)
            IgnorePointer(
              child: Container(
                color: Colors.black.withValues(alpha: dimOpacity),
              ),
            ),
          if (_isVerticalDragging)
            _buildVerticalSliderHud(
              isVolume: _isRightSideVertical,
              ratio: _isRightSideVertical
                  ? (_volumeLevel / 130.0)
                  : _brightnessLevel,
            ),
          if (_centerHudText != null)
            Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _centerHudAccent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_centerHudIcon, color: _centerHudAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      _centerHudText!,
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