import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import 'kawlani_snake_widgets.dart';
import 'snake/snake_palette.dart';

enum _DragAxis {
  none,
  verticalBrightness,
  verticalVolume,
  verticalSwitchTrack,
  horizontalSeek,
}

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
  final bool isBlackoutVeil;
  final VoidCallback? onExitBlackoutVeil;
  final bool isCamouflageVeil;
  final VoidCallback? onToggleCamouflageVeil;
  final double currentVolumePercent;
  final VoidCallback onToggleControls;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<double>? onVolumeBoostChanged;
  final ValueChanged<double?>? onHoldSpeedChanged;
  final VoidCallback? onPlayNext;
  final VoidCallback? onPlayPrevious;
  final String? nextTitle;
  final String? previousTitle;

  const KawlaniGestureOverlay({
    super.key,
    required this.child,
    this.currentPositionMs = 0,
    this.totalDurationMs = 0,
    this.onSeekToMs,
    required this.isScreenLocked,
    this.isBlackoutVeil = false,
    this.onExitBlackoutVeil,
    this.isCamouflageVeil = false,
    this.onToggleCamouflageVeil,
    required this.currentVolumePercent,
    required this.onToggleControls,
    required this.onTogglePlayPause,
    this.onVolumeBoostChanged,
    this.onHoldSpeedChanged,
    this.onPlayNext,
    this.onPlayPrevious,
    this.nextTitle,
    this.previousTitle,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay>
    with SingleTickerProviderStateMixin {
  static const _volumeChannel =
      MethodChannel('com.alkawlani.kawlani_player/system_volume');
  static const _brightnessChannel =
      MethodChannel('com.alkawlani.kawlani_player/brightness');
  static const _exoChannel =
      MethodChannel('com.alkawlani.kawlani_player/exo_player');

  static const List<double> _holdSpeedLevels = [2.0, 2.2, 2.5, 3.0];
  static const double _trackSwitchThreshold = 75.0;

  late final AnimationController _hopSnakeCtrl;
  final ValueNotifier<_HudState?> _hudNotifier = ValueNotifier<_HudState?>(null);
  final ValueNotifier<int?> _holdSpeedIdxNotifier = ValueNotifier<int?>(null);
  final ValueNotifier<int> _accumulatedForwardSec = ValueNotifier<int>(0);
  final ValueNotifier<int> _accumulatedBackwardSec = ValueNotifier<int>(0);
  Timer? _hudTimer;
  Timer? _forwardBurstTimer;
  Timer? _backwardBurstTimer;

  double _brightness = 0.5;
  late double _volumeBoost;
  _DragAxis _dragAxis = _DragAxis.none;
  Offset _panStartGlobal = Offset.zero;
  Duration _seekPreview = Duration.zero;
  double _accumulatedDx = 0.0;
  double _accumulatedDy = 0.0;
  double _holdStartX = 0.0;
  DateTime _lastNativeDispatch = DateTime.fromMillisecondsSinceEpoch(0);

  // تتبع النقر الثلاثي السريع (Triple-Tap)
  int _tapCount = 0;
  DateTime _lastTapTime = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;

  @override
  void initState() {
    super.initState();
    _volumeBoost = widget.currentVolumePercent;
    _hopSnakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..repeat();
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
    _forwardBurstTimer?.cancel();
    _backwardBurstTimer?.cancel();
    _hopSnakeCtrl.dispose();
    _hudNotifier.dispose();
    _holdSpeedIdxNotifier.dispose();
    _accumulatedForwardSec.dispose();
    _accumulatedBackwardSec.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _triggerForwardJumpStep() {
    _backwardBurstTimer?.cancel();
    _accumulatedBackwardSec.value = 0;

    final nextSec = _accumulatedForwardSec.value + 10;
    _accumulatedForwardSec.value = nextSec;

    final currentPos = Duration(milliseconds: widget.currentPositionMs);
    final totalDur = Duration(milliseconds: widget.totalDurationMs);
    final target = currentPos + const Duration(seconds: 10);
    final clamped =
        (totalDur > Duration.zero && target > totalDur) ? totalDur : target;

    widget.onSeekToMs?.call(clamped.inMilliseconds);

    _forwardBurstTimer?.cancel();
    _forwardBurstTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        _accumulatedForwardSec.value = 0;
      }
    });
  }

  void _triggerBackwardJumpStep() {
    _forwardBurstTimer?.cancel();
    _accumulatedForwardSec.value = 0;

    final nextSec = _accumulatedBackwardSec.value + 10;
    _accumulatedBackwardSec.value = nextSec;

    final currentPos = Duration(milliseconds: widget.currentPositionMs);
    final target = currentPos - const Duration(seconds: 10);
    final clamped = target < Duration.zero ? Duration.zero : target;

    widget.onSeekToMs?.call(clamped.inMilliseconds);

    _backwardBurstTimer?.cancel();
    _backwardBurstTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        _accumulatedBackwardSec.value = 0;
      }
    });
  }

  void _onTapDown(TapDownDetails details) {
    final now = DateTime.now();
    final elapsedMs = now.difference(_lastTapTime).inMilliseconds;
    final distance = (details.globalPosition - _lastTapPos).distance;

    if (elapsedMs <= 420 && distance <= 75.0) {
      _tapCount++;
    } else {
      _tapCount = 1;
    }

    _lastTapTime = now;
    _lastTapPos = details.globalPosition;

    if (_tapCount >= 3) {
      _tapCount = 0;
      _forwardBurstTimer?.cancel();
      _backwardBurstTimer?.cancel();
      _accumulatedForwardSec.value = 0;
      _accumulatedBackwardSec.value = 0;
      _hudNotifier.value = null;
      widget.onToggleCamouflageVeil?.call();
    }
  }

  void _handleDoubleTap(TapDownDetails details) {
    if (widget.isCamouflageVeil) return;
    if (widget.isScreenLocked) {
      widget.onToggleControls();
      return;
    }
    final width = MediaQuery.of(context).size.width;
    final x = details.globalPosition.dx;

    if (x < width * 0.30) {
      _triggerBackwardJumpStep();
    } else if (x > width * 0.70) {
      _triggerForwardJumpStep();
    } else {
      widget.onTogglePlayPause();
    }
  }

  void _startHoldSpeed(LongPressStartDetails details) {
    if (widget.isScreenLocked ||
        widget.isCamouflageVeil ||
        _dragAxis != _DragAxis.none) {
      return;
    }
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
    if (widget.isScreenLocked ||
        widget.isCamouflageVeil ||
        _holdSpeedIdxNotifier.value != null) {
      return;
    }
    _dragAxis = _DragAxis.none;
    _panStartGlobal = details.globalPosition;
    _accumulatedDx = 0.0;
    _accumulatedDy = 0.0;
    _seekPreview = Duration(milliseconds: widget.currentPositionMs);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (widget.isScreenLocked ||
        widget.isCamouflageVeil ||
        _holdSpeedIdxNotifier.value != null) {
      return;
    }
    final screenSize = MediaQuery.of(context).size;

    if (_dragAxis == _DragAxis.none) {
      final diff = details.globalPosition - _panStartGlobal;
      if (diff.distance < 6.0) return;
      if (diff.dy.abs() >= diff.dx.abs()) {
        final startRatioX = _panStartGlobal.dx / screenSize.width;
        if (startRatioX < 0.30) {
          _dragAxis = _DragAxis.verticalBrightness;
        } else if (startRatioX > 0.70) {
          _dragAxis = _DragAxis.verticalVolume;
        } else {
          _dragAxis = _DragAxis.verticalSwitchTrack;
        }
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
    } else if (_dragAxis == _DragAxis.verticalSwitchTrack) {
      _accumulatedDy += details.delta.dy;
      final isSwipingUp = _accumulatedDy < 0;
      final reached = _accumulatedDy.abs() >= _trackSwitchThreshold;

      if (isSwipingUp) {
        final hasNext = widget.onPlayNext != null;
        final nextName = (widget.nextTitle != null && widget.nextTitle!.isNotEmpty)
            ? widget.nextTitle!
            : 'Next Video';
        _showHud(
          !hasNext
              ? 'No Next Video'
              : (reached ? 'Release: $nextName' : 'Swipe Up: Next'),
          Icons.skip_next_rounded,
        );
      } else {
        final hasPrev = widget.onPlayPrevious != null;
        final prevName =
            (widget.previousTitle != null && widget.previousTitle!.isNotEmpty)
                ? widget.previousTitle!
                : 'Previous Video';
        _showHud(
          !hasPrev
              ? 'No Previous Video'
              : (reached ? 'Release: $prevName' : 'Swipe Down: Previous'),
          Icons.skip_previous_rounded,
        );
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
    } else if (_dragAxis == _DragAxis.verticalSwitchTrack &&
        !widget.isScreenLocked &&
        _accumulatedDy.abs() >= _trackSwitchThreshold) {
      _hudNotifier.value = null;
      if (_accumulatedDy < 0) {
        widget.onPlayNext?.call();
      } else {
        widget.onPlayPrevious?.call();
      }
    } else if (_dragAxis == _DragAxis.horizontalSeek &&
        !widget.isScreenLocked &&
        _accumulatedDx.abs() > 8) {
      widget.onSeekToMs?.call(_seekPreview.inMilliseconds);
    }
    _dragAxis = _DragAxis.none;
    _accumulatedDx = 0.0;
    _accumulatedDy = 0.0;
  }

  Widget _buildHoppingJumpSnake({
    required int seconds,
    required Color accent,
    required bool isBackward,
  }) {
    final directionSign = isBackward ? -1.0 : 1.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: isBackward ? _triggerBackwardJumpStep : _triggerForwardJumpStep,
      child: AnimatedBuilder(
        animation: _hopSnakeCtrl,
        builder: (context, _) {
          final hop = math.sin(_hopSnakeCtrl.value * math.pi);
          return Transform.translate(
            offset: Offset(directionSign * hop * 14, -hop * 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.35),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: isBackward
                    ? [
                        Text(
                          '-${seconds}s',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 68,
                          height: 28,
                          child: CustomPaint(
                            painter: _HoppingJumpSnakePainter(
                              phase: _hopSnakeCtrl.value * 2 * math.pi,
                              accent: accent,
                              isBackward: true,
                            ),
                          ),
                        ),
                      ]
                    : [
                        SizedBox(
                          width: 68,
                          height: 28,
                          child: CustomPaint(
                            painter: _HoppingJumpSnakePainter(
                              phase: _hopSnakeCtrl.value * 2 * math.pi,
                              accent: accent,
                              isBackward: false,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '+${seconds}s',
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                      ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCamouflageSystemUpdateVeil() {
    return Container(
      color: const Color(0xFF0A192F),
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 54,
            height: 54,
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 3.5,
            ),
          ),
          const SizedBox(height: 26),
          const Text(
            'Working on updates',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '100% complete\nDon\'t turn off your device',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 36),
          TextButton(
            onPressed: widget.onToggleCamouflageVeil,
            child: const Text(
              '✓ Resume Player',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlackoutVeil(Color accent) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onExitBlackoutVeil,
      child: Container(
        color: Colors.black,
        child: Center(
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.25),
              border: Border.all(
                color: accent.withValues(alpha: 0.55),
                width: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _onTapDown,
      onTap: widget.isCamouflageVeil ? null : widget.onToggleControls,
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
        _accumulatedDy = 0.0;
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
          ValueListenableBuilder<int>(
            valueListenable: _accumulatedBackwardSec,
            builder: (context, sec, _) {
              if (sec <= 0) return const SizedBox.shrink();
              return Positioned(
                left: 28,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _buildHoppingJumpSnake(
                    seconds: sec,
                    accent: accent,
                    isBackward: true,
                  ),
                ),
              );
            },
          ),
          ValueListenableBuilder<int>(
            valueListenable: _accumulatedForwardSec,
            builder: (context, sec, _) {
              if (sec <= 0) return const SizedBox.shrink();
              return Positioned(
                right: 28,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _buildHoppingJumpSnake(
                    seconds: sec,
                    accent: accent,
                    isBackward: false,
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
                        constraints: const BoxConstraints(maxWidth: 280),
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
                            Flexible(
                              child: Text(
                                hud.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              );
            },
          ),
          if (widget.isBlackoutVeil)
            Positioned.fill(child: _buildBlackoutVeil(accent)),
          if (widget.isCamouflageVeil)
            Positioned.fill(child: _buildCamouflageSystemUpdateVeil()),
        ],
      ),
    );
  }
}

class _HoppingJumpSnakePainter extends CustomPainter {
  final double phase;
  final Color accent;
  final bool isBackward;

  _HoppingJumpSnakePainter({
    required this.phase,
    required this.accent,
    this.isBackward = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = SnakePalette.fromAccent(accent);
    const count = 20;
    final pts = <Offset>[];
    final cy = size.height * 0.62;

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final x = isBackward
          ? (size.width - 6.0) - (size.width - 18.0) * t
          : 6.0 + (size.width - 18.0) * t;
      final arch = -math.sin(t * math.pi) * (4.0 + 4.5 * math.sin(phase));
      final wave = math.sin(t * 9.0 - phase * 2.0) * 2.2;
      pts.add(Offset(x, cy + arch + wave));
    }

    paintSolidViperBody(canvas, pts, 3.3, pal);
    final head = pts.last;
    final neck = pts[pts.length - 2];
    final angle = math.atan2(head.dy - neck.dy, head.dx - neck.dx);
    paintRealViperHead(canvas, head, angle, 4.8, phase * 2.5, pal);
  }

  @override
  bool shouldRepaint(covariant _HoppingJumpSnakePainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.accent != accent ||
        oldDelegate.isBackward != isBackward;
  }
}