import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../screens/settings_screen.dart';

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

  String? _hudText;
  IconData? _hudIcon;
  double? _hudProgress;
  double? _holdSpeedActive;
  Timer? _hudTimer;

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

  void _showHud(String text, IconData icon, {double? progress}) {
    _hudTimer?.cancel();
    setState(() {
      _hudText = text;
      _hudIcon = icon;
      _hudProgress = progress;
    });
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _hudText = null;
          _hudIcon = null;
          _hudProgress = null;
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
    final width = MediaQuery.of(context).size.width;
    final speed = details.globalPosition.dx >= width * 0.5 ? 2.0 : 3.0;
    setState(() => _holdSpeedActive = speed);
    widget.onHoldSpeedChanged?.call(speed);
  }

  void _stopHoldSpeed() {
    if (_holdSpeedActive != null) {
      setState(() => _holdSpeedActive = null);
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
      onLongPressEnd: (_) => _stopHoldSpeed(),
      onLongPressCancel: _stopHoldSpeed,
      onVerticalDragStart: (details) {
        if (widget.isScreenLocked) return;
        _isVerticalDrag = true;
        _isLeftDrag = details.globalPosition.dx < screenSize.width * 0.5;
      },
      onVerticalDragUpdate: (details) async {
        if (widget.isScreenLocked || !_isVerticalDrag) return;
        final delta = -details.delta.dy / (screenSize.height * 0.65);

        if (_isLeftDrag) {
          _brightness = (_brightness + delta).clamp(0.02, 1.0);
          try {
            await ScreenBrightness().setApplicationScreenBrightness(_brightness);
          } catch (_) {}
          _showHud(
            'Brightness ${(_brightness * 100).round()}%',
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
              ? 'Volume 100% +$extra%'
              : 'Volume ${_volumeBoost.round()}%';
          _showHud(
            label,
            _volumeBoost == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            progress: _volumeBoost / 130.0,
          );
        }
      },
      onVerticalDragEnd: (_) => _isVerticalDrag = false,
      onHorizontalDragStart: (_) {
        if (widget.isScreenLocked) return;
        _accumulatedDx = 0.0;
        _seekPreview = widget.player != null
            ? widget.player!.state.position
            : Duration(milliseconds: widget.currentPositionMs);
      },
      onHorizontalDragUpdate: (details) {
        if (widget.isScreenLocked) return;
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
          '${_formatDuration(_seekPreview)} /${_formatDuration(dur)}',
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
          if (_holdSpeedActive != null)
            Positioned(
              top: 56,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accent, width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward_rounded, color: accent, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        '${_holdSpeedActive}x Speed',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_hudText != null && _hudIcon != null)
            Center(
              child: Container(
                width: 175,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: accent.withValues(alpha: 0.55)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_hudIcon, color: accent, size: 32),
                    const SizedBox(height: 8),
                    Text(
                      _hudText!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    if (_hudProgress != null) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _hudProgress!.clamp(0.0, 1.0),
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                        minHeight: 4,
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}