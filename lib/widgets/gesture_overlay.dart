import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../screens/settings_screen.dart';
import 'kawlani_snake_widgets.dart';

enum _DragAxis { none, verticalBrightness, verticalVolume, horizontalSeek }

class _HudState {
  final String text;
  final IconData icon;
  final double? progress;
  final bool isBoost;

  const _HudState({
    required this.text,
    required this.icon,
    this.progress,
    this.isBoost = false,
  });
}

class KawlaniGestureOverlay extends StatefulWidget {
  final Widget child;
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
  static const _brightnessChannel =
      MethodChannel('com.alkawlani.kawlani_player/brightness');
  static const _exoChannel =
      MethodChannel('com.alkawlani.kawlani_player/exo_player');

  static const List<double> _holdSpeedLevels = [2.0, 2.2, 2.5, 3.0];

  final ValueNotifier<_HudState?> _hudNotifier = ValueNotifier<_HudState?>(null);
  final ValueNotifier<int?> _holdSpeedIdxNotifier = ValueNotifier<int?>(null);
  Timer? _hudTimer;

  double _brightness = 0.5;
  late double _volumeBoost;
  _DragAxis _dragAxis = _DragAxis.none;
  Offset _panStartGlobal = Offset.zero;
  Duration _seekPreview = Duration.zero;
  double _accumulatedDx = 0.0;
  double _holdStartX = 0.0;
  DateTime _lastNativeDispatch = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _volumeBoost = widget.currentVolumePercent;
    _initBrightness();
  }

  @override
  void didUpdateWidget(covariant KawlaniGestureOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragAxis == _DragAxis.none &&
        (widget.currentVolumePercent - _volumeBoost).abs() > 0.5) {
      _volumeBoost = widget.currentVolumePercent;
    }
  }

  Future<void> _initBrightness() async {
    try {
      final val = await _brightnessChannel.invokeMethod<double>('getBrightness');
      if (val != null) _brightness = val;
    } catch (_) {}
  }

  void _showHud(
    String text,
    IconData icon, {
    double? progress,
    bool isBoost = false,
  }) {
    _hudTimer?.cancel();
    _hudNotifier.value = _HudState(
      text: text,
      icon: icon,
      progress: progress,
      isBoost: isBoost,
    );
    _hudTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) {
        _hudNotifier.value = null;
      }
    });
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _hudNotifier.dispose();
    _holdSpeedIdxNotifier.dispose();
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

    final currentPos = Duration(milliseconds: widget.currentPositionMs);
    final totalDur = Duration(milliseconds: widget.totalDurationMs);

    if (x < width * 0.32) {
      final target = currentPos - const Duration(seconds: 10);
      final clamped = target < Duration.zero ? Duration.zero : target;
      widget.onSeekToMs?.call(clamped.inMilliseconds);
      _showHud('-10s', Icons.replay_10_rounded);
    } else if (x > width * 0.68) {
      final target = currentPos + const Duration(seconds: 10);
      final clamped =
          (totalDur > Duration.zero && target > totalDur) ? totalDur : target;
      widget.onSeekToMs?.call(clamped.inMilliseconds);
      _showHud('+10s', Icons.forward_10_rounded);
    } else {
      widget.onTogglePlayPause();
    }
  }

  void _startHoldSpeed(LongPressStartDetails details) {
    if (widget.isScreenLocked || _dragAxis != _DragAxis.none) return;
    _holdStartX = details.localPosition.dx;
    _holdSpeedIdxNotifier.value = 0;
    widget.onHoldSpeedChanged?.call(_holdSpeedLevels[0]);
  }

  void _updateHoldSpeed(LongPressMoveUpdateDetails details) {
    final currentIdx = _holdSpeedIdxNotifier.value;
    if (currentIdx == null || widget.isScreenLocked) return;
    final deltaX = details.localPosition.dx - _holdStartX;
    final stepOffset = (deltaX / 42).round();
    final nextIndex = stepOffset.clamp(0, _holdSpeedLevels.length - 1);
    if (nextIndex != currentIdx) {
      _holdSpeedIdxNotifier.value = nextIndex;
      widget.onHoldSpeedChanged?.call(_holdSpeedLevels[nextIndex]);
    }
  }

  void _stopHoldSpeed() {
    if (_holdSpeedIdxNotifier.value != null) {
      _holdSpeedIdxNotifier.value = null;
      widget.onHoldSpeedChanged?.call(null);
    }
  }

  void _onPanStart(DragStartDetails details) {
    if (widget.isScreenLocked || _holdSpeedIdxNotifier.value != null) return;
    _dragAxis = _DragAxis.none;
    _panStartGlobal = details.globalPosition;
    _accumulatedDx = 0.0;
    _seekPreview = Duration(milliseconds: widget.currentPositionMs);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (widget.isScreenLocked || _holdSpeedIdxNotifier.value != null) return;
    final screenSize = MediaQuery.of(context).size;

    if (_dragAxis == _DragAxis.none) {
      final diff = details.globalPosition - _panStartGlobal;
      if (diff.distance < 5.0) return;
      if (diff.dy.abs() >= diff.dx.abs()) {
        _dragAxis = _panStartGlobal.dx < screenSize.width * 0.5
            ? _DragAxis.verticalBrightness
            : _DragAxis.verticalVolume;
      } else {
        _dragAxis = _DragAxis.horizontalSeek;
      }
    }

    final now = DateTime.now();
    final canDispatchNative =
        now.difference(_lastNativeDispatch).inMilliseconds >= 32;

    if (_dragAxis == _DragAxis.verticalBrightness) {
      final delta = -details.delta.dy / (screenSize.height * 0.55);
      _brightness = (_brightness + delta).clamp(0.02, 1.0);
      _showHud(
        '${(_brightness * 100).round()}%',
        Icons.brightness_6_rounded,
        progress: _brightness,
      );
      if (canDispatchNative) {
        _lastNativeDispatch = now;
        _brightnessChannel
            .invokeMethod('setBrightness', _brightness)
            .catchError((_) {});
      }
    } else if (_dragAxis == _DragAxis.verticalVolume) {
      final delta = -details.delta.dy / (screenSize.height * 0.55);
      _volumeBoost = (_volumeBoost + delta * 130.0).clamp(0.0, 130.0);

      final extra = ((_volumeBoost - 100.0).clamp(0.0, 30.0)).round();
      final label = extra > 0 ? '100% +$extra%' : '${_volumeBoost.round()}%';
      _showHud(
        label,
        _volumeBoost <= 0.5
            ? Icons.volume_off_rounded
            : Icons.volume_up_rounded,
        progress: _volumeBoost / 130.0,
        isBoost: extra > 0,
      );

      if (canDispatchNative) {
        _lastNativeDispatch = now;
        if (_volumeBoost <= 100.0) {
          _volumeChannel
              .invokeMethod('setSystemVolume', {'percent': _volumeBoost})
              .catchError((_) {});
          _exoChannel.invokeMethod('setVolumeBoost', 100.0).catchError((_) {});
        } else {
          _volumeChannel
              .invokeMethod('setSystemVolume', {'percent': 100.0})
              .catchError((_) {});
          _exoChannel
              .invokeMethod('setVolumeBoost', _volumeBoost)
              .catchError((_) {});
        }
        widget.onVolumeBoostChanged?.call(_volumeBoost);
      }
    } else if (_dragAxis == _DragAxis.horizontalSeek) {
      final dur = Duration(milliseconds: widget.totalDurationMs);
      if (dur <= Duration.zero) return;
      _accumulatedDx += details.delta.dx;
      final offsetSec = (_accumulatedDx / screenSize.width * 90).round();
      final currentPos = Duration(milliseconds: widget.currentPositionMs);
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
    }
  }

  void _onPanEnd(DragEndDetails _) {
    if (_dragAxis == _DragAxis.verticalBrightness) {
      _brightnessChannel
          .invokeMethod('setBrightness', _brightness)
          .catchError((_) {});
    } else if (_dragAxis == _DragAxis.verticalVolume) {
      if (_volumeBoost <= 100.0) {
        _volumeChannel
            .invokeMethod('setSystemVolume', {'percent': _volumeBoost})
            .catchError((_) {});
        _exoChannel.invokeMethod('setVolumeBoost', 100.0).catchError((_) {});
      } else {
        _volumeChannel
            .invokeMethod('setSystemVolume', {'percent': 100.0})
            .catchError((_) {});
        _exoChannel
            .invokeMethod('setVolumeBoost', _volumeBoost)
            .catchError((_) {});
      }
      widget.onVolumeBoostChanged?.call(_volumeBoost);
    } else if (_dragAxis == _DragAxis.horizontalSeek &&
        !widget.isScreenLocked &&
        _accumulatedDx.abs() > 8) {
      widget.onSeekToMs?.call(_seekPreview.inMilliseconds);
    }
    _dragAxis = _DragAxis.none;
    _accumulatedDx = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      onDoubleTapDown: _handleDoubleTap,
      onDoubleTap: () {},
      onLongPressStart: _startHoldSpeed,
      onLongPressMoveUpdate: _updateHoldSpeed,
      onLongPressEnd: (_) => _stopHoldSpeed(),
      onLongPressCancel: _stopHoldSpeed,
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      onPanCancel: () {
        _dragAxis = _DragAxis.none;
        _accumulatedDx = 0.0;
      },
      child: Stack(
        children: [
          widget.child,
          ValueListenableBuilder<int?>(
            valueListenable: _holdSpeedIdxNotifier,
            builder: (context, activeIdx, _) {
              if (activeIdx == null) return const SizedBox.shrink();
              return Positioned(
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
                        final active = i == activeIdx;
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
              );
            },
          ),
          ValueListenableBuilder<_HudState?>(
            valueListenable: _hudNotifier,
            builder: (context, hud, _) {
              if (hud == null) return const SizedBox.shrink();
              return Center(
                child: hud.progress != null
                    ? KawlaniSnakeVessel(
                        icon: hud.icon,
                        label: hud.text,
                        ratio: hud.progress!,
                        isBoost: hud.isBoost,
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
                            Icon(hud.icon, color: accent, size: 24),
                            const SizedBox(width: 8),
                            Text(
                              hud.text,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}