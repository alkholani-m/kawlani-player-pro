import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../screens/settings_screen.dart';
import 'kawlani_snake_widgets.dart';

class KawlaniGestureOverlay extends StatefulWidget {
  final Widget child;
  final Player? player;
  final int currentPositionMs;
  final int totalDurationMs;
  final void Function(int positionMs)? onSeekToMs;
  final bool isScreenLocked;
  final double currentVolumePercent;
  final VoidCallback onToggleControls;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<double>? onVolumeBoostChanged;
  final ValueChanged<double?>? onHoldSpeedChanged;

  const KawlaniGestureOverlay({
    super.key,
    required this.child,
    this.player,
    this.currentPositionMs = 0,
    this.totalDurationMs = 0,
    this.onSeekToMs,
    required this.isScreenLocked,
    required this.currentVolumePercent,
    required this.onToggleControls,
    required this.onTogglePlayPause,
    this.onVolumeBoostChanged,
    this.onHoldSpeedChanged,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay> {
  static const _volumeChannel =
      MethodChannel('com.alkawlani.kawlani_player/system_volume');

  static const List<double> _holdSpeedLevels = [2.0, 2.2, 2.5, 3.0];

  String? _hudText;
  IconData? _hudIcon;
  double? _hudProgress;
  bool _hudIsBoost = false;
  Timer? _hudTimer;

  bool _isHoldingSpeed = false;
  int _holdSpeedIndex = 0;
  double _holdStartX = 0.0;

  double _brightness = 0.5;
  late double _volumeBoost;
  bool _isLeftDrag = false;
  bool _isVerticalDrag = false;
  Duration _seekPreview = Duration.zero;
  double _accumulatedDx = 0.0;

  @override
  void initState() {
    super.initState();
    _volumeBoost = widget.currentVolumePercent;
    _initBrightness();
  }

  @override
  void didUpdateWidget(covariant KawlaniGestureOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.currentVolumePercent - _volumeBoost).abs() > 0.5) {
      _volumeBoost = widget.currentVolumePercent;
    }
  }

  Future<void> _initBrightness() async {
    try {
      _brightness = await ScreenBrightness().application;
    } catch (_) {}
  }

  void _showHud(
    String text,
    IconData icon, {
    double? progress,
    bool isBoost = false,
  }) {
    _hudTimer?.cancel();
    setState(() {
      _hudText = text;
      _hudIcon = icon;
      _hudProgress = progress;
      _hudIsBoost = isBoost;
    });
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _hudText = null;
          _hudIcon = null;
          _hudProgress = null;
          _hudIsBoost = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _handleDoubleTap(TapDownDetails details) {
    if (widget.isScreenLocked) {
      widget.onToggleControls();
      return;
    }
    final width = MediaQuery.of(context).size.width;
    final x = details.globalPosition.dx;

    final currentPos = widget.player != null
        ? widget.player!.state.position
        : Duration(milliseconds: widget.currentPositionMs);
    final totalDur = widget.player != null
        ? widget.player!.state.duration
        : Duration(milliseconds: widget.totalDurationMs);

    if (x < width * 0.32) {
      final target = currentPos - const Duration(seconds: 10);
      final clamped = target < Duration.zero ? Duration.zero : target;
      if (widget.player != null) {
        widget.player!.seek(clamped);
      } else {
        widget.onSeekToMs?.call(clamped.inMilliseconds);
      }
      _showHud('-10s', Icons.replay_10_rounded);
    } else if (x > width * 0.68) {
      final target = currentPos + const Duration(seconds: 10);
      final clamped =
          (totalDur > Duration.zero && target > totalDur) ? totalDur : target;
      if (widget.player != null) {
        widget.player!.seek(clamped);
      } else {
        widget.onSeekToMs?.call(clamped.inMilliseconds);
      }
      _showHud('+10s', Icons.forward_10_rounded);
    } else {
      widget.onTogglePlayPause();
    }
  }

  void _startHoldSpeed(LongPressStartDetails details) {
    if (widget.isScreenLocked) return;
    setState(() {
      _isHoldingSpeed = true;
      _holdSpeedIndex = 0;
      _holdStartX = details.localPosition.dx;
    });
    widget.onHoldSpeedChanged?.call(_holdSpeedLevels[0]);
  }

  void _updateHoldSpeed(LongPressMoveUpdateDetails details) {
    if (!_isHoldingSpeed || widget.isScreenLocked) return;
    final deltaX = details.localPosition.dx - _holdStartX;
    final stepOffset = (deltaX / 42).round();
    final nextIndex = stepOffset.clamp(0, _holdSpeedLevels.length - 1);
    if (nextIndex != _holdSpeedIndex) {
      setState(() => _holdSpeedIndex = nextIndex);
      widget.onHoldSpeedChanged?.call(_holdSpeedLevels[nextIndex]);
    }
  }

  void _stopHoldSpeed() {
    if (_isHoldingSpeed) {
      setState(() {
        _isHoldingSpeed = false;
        _holdSpeedIndex = 0;
      });
      widget.onHoldSpeedChanged?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final screenSize = MediaQuery.of(context).size;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      onDoubleTapDown: _handleDoubleTap,
      onDoubleTap: () {},
      onLongPressStart: _startHoldSpeed,
      onLongPressMoveUpdate: _updateHoldSpeed,
      onLongPressEnd: (_) => _stopHoldSpeed(),
      onLongPressCancel: _stopHoldSpeed,
      onVerticalDragStart: (details) {
        if (widget.isScreenLocked || _isHoldingSpeed) return;
        _isVerticalDrag = true;
        _isLeftDrag = details.globalPosition.dx < screenSize.width * 0.5;
      },
      onVerticalDragUpdate: (details) async {
        if (widget.isScreenLocked || !_isVerticalDrag || _isHoldingSpeed) {
          return;
        }
        final delta = -details.delta.dy / (screenSize.height * 0.65);

        if (_isLeftDrag) {
          _brightness = (_brightness + delta).clamp(0.02, 1.0);
          try {
            await ScreenBrightness().setApplicationScreenBrightness(_brightness);
          } catch (_) {}
          _showHud(
            '${(_brightness * 100).round()}%',
            Icons.brightness_6_rounded,
            progress: _brightness,
          );
        } else {
          _volumeBoost = (_volumeBoost + delta * 130.0).clamp(0.0, 130.0);
          try {
            if (_volumeBoost <= 100.0) {
              await _volumeChannel.invokeMethod('setSystemVolume', {
                'percent': _volumeBoost,
              });
              await widget.player?.setVolume(100.0);
            } else {
              await _volumeChannel.invokeMethod('setSystemVolume', {
                'percent': 100.0,
              });
              await widget.player?.setVolume(_volumeBoost);
            }
          } catch (_) {}
          widget.onVolumeBoostChanged?.call(_volumeBoost);

          final extra = ((_volumeBoost - 100.0).clamp(0.0, 30.0)).round();
          final label = extra > 0
              ? '100% +$extra%'
              : '${_volumeBoost.round()}%';
          _showHud(
            label,
            _volumeBoost <= 0.5
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            progress: _volumeBoost / 130.0,
            isBoost: extra > 0,
          );
        }
      },
      onVerticalDragEnd: (_) => _isVerticalDrag = false,
      onHorizontalDragStart: (_) {
        if (widget.isScreenLocked || _isHoldingSpeed) return;
        _accumulatedDx = 0.0;
        _seekPreview = widget.player != null
            ? widget.player!.state.position
            : Duration(milliseconds: widget.currentPositionMs);
      },
      onHorizontalDragUpdate: (details) {
        if (widget.isScreenLocked || _isHoldingSpeed) return;
        final dur = widget.player != null
            ? widget.player!.state.duration
            : Duration(milliseconds: widget.totalDurationMs);
        if (dur <= Duration.zero) return;
        _accumulatedDx += details.delta.dx;
        final offsetSec = (_accumulatedDx / screenSize.width * 90).round();
        final currentPos = widget.player != null
            ? widget.player!.state.position
            : Duration(milliseconds: widget.currentPositionMs);
        final rawTarget = currentPos + Duration(seconds: offsetSec);
        if (rawTarget < Duration.zero) {
          _seekPreview = Duration.zero;
        } else if (rawTarget > dur) {
          _seekPreview = dur;
        } else {
          _seekPreview = rawTarget;
        }
        _showHud(
          '${_formatDuration(_seekPreview)} / ${_formatDuration(dur)}',
          offsetSec >= 0
              ? Icons.fast_forward_rounded
              : Icons.fast_rewind_rounded,
        );
      },
      onHorizontalDragEnd: (_) {
        if (widget.isScreenLocked) return;
        if (_accumulatedDx.abs() > 8) {
          if (widget.player != null) {
            widget.player!.seek(_seekPreview);
          } else {
            widget.onSeekToMs?.call(_seekPreview.inMilliseconds);
          }
        }
        _accumulatedDx = 0.0;
      },
      child: Stack(
        children: [
          widget.child,
          // أفاعي السرعة الصغيرة الشفافة المتحركة في مكانها (2.0x | 2.2x | 2.5x | 3.0x)
          if (_isHoldingSpeed)
            Positioned(
              top: 34,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(_holdSpeedLevels.length, (i) {
                      final lvl = _holdSpeedLevels[i];
                      final active = i == _holdSpeedIndex;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            KawlaniMiniSpeedSnake(
                              speedMultiplier: lvl,
                              isActive: active,
                            ),
                            Text(
                              '${lvl}x',
                              style: TextStyle(
                                color: active
                                    ? accent
                                    : Colors.white.withValues(alpha: 0.55),
                                fontWeight: active
                                    ? FontWeight.w900
                                    : FontWeight.w600,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          // إناء الأفعى للصوت والإضاءة (KawlaniSnakeVessel)
          if (_hudText != null && _hudIcon != null)
            Center(
              child: _hudProgress != null
                  ? KawlaniSnakeVessel(
                      icon: _hudIcon!,
                      label: _hudText!,
                      ratio: _hudProgress!,
                      isBoost: _hudIsBoost,
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(16),
                        border:
                            Border.all(color: accent.withValues(alpha: 0.55)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_hudIcon, color: accent, size: 24),
                          const SizedBox(width: 8),
                          Text(
                            _hudText!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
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