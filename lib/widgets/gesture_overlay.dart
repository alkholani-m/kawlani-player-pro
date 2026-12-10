import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import 'kawlani_snake_widgets.dart';
import 'snake/snake_palette.dart';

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
  final bool isBlackoutVeil;
  final VoidCallback? onExitBlackoutVeil;
  final bool isCamouflageVeil;
  final VoidCallback? onToggleCamouflageVeil;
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
    this.isBlackoutVeil = false,
    this.onExitBlackoutVeil,
    this.isCamouflageVeil = false,
    this.onToggleCamouflageVeil,
    required this.currentVolumePercent,
    required this.onToggleControls,
    required this.onTogglePlayPause,
    this.onVolumeBoostChanged,
    this.onHoldSpeedChanged,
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

  late final AnimationController _hopSnakeCtrl;
  final ValueNotifier<_HudState?> _hudNotifier = ValueNotifier<_HudState?>(null);
  final ValueNotifier<int?> _holdSpeedIdxNotifier = ValueNotifier<int?>(null);
  final ValueNotifier<int> _accumulatedForwardSec = ValueNotifier<int>(0);
  Timer? _hudTimer;
  Timer? _forwardBurstTimer;

  double _brightness = 0.5;
  late double _volumeBoost;
  _DragAxis _dragAxis = _DragAxis.none;
  Offset _panStartGlobal = Offset.zero;
  Duration _seekPreview = Duration.zero;
  double _accumulatedDx = 0.0;
  double _holdStartX = 0.0;
  DateTime _lastNativeDispatch = DateTime.fromMillisecondsSinceEpoch(0);

  // تتبع رسم علامة الصح (✓) بإصبع واحد
  Offset? _checkStart;
  Offset? _checkValley;
  bool _checkWentDown = false;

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
    _hopSnakeCtrl.dispose();
    _hudNotifier.dispose();
    _holdSpeedIdxNotifier.dispose();
    _accumulatedForwardSec.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _triggerForwardJumpStep() {
    final nextSec = _accumulatedForwardSec.value + 10;
    _accumulatedForwardSec.value = nextSec;

    final currentPos = Duration(milliseconds: widget.currentPositionMs);
    final totalDur = Duration(milliseconds: widget.totalDurationMs);
    final target = currentPos + Duration(seconds: nextSec);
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

  void _handleDoubleTap(TapDownDetails details) {
    if (widget.isScreenLocked || widget.isCamouflageVeil) {
      if (!widget.isCamouflageVeil) widget.onToggleControls();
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

  /// كشف إيماءة علامة الصح (✓): نزول لأسفل ثم صعود للأعلى نحو اليمين
  bool _checkCheckmarkGesture(Offset currentPos) {
    _checkStart ??= currentPos;
    final dxFromStart = currentPos.dx - _checkStart!.dx;
    final dyFromStart = currentPos.dy - _checkStart!.dy;

    if (!_checkWentDown) {
      if (dyFromStart > 34 && dxFromStart > -15) {
        _checkWentDown = true;
        _checkValley = currentPos;
      }
      return false;
    }

    if (_checkValley != null && currentPos.dy > _checkValley!.dy) {
      _checkValley = currentPos;
    }

    if (_checkValley != null) {
      final riseUp = _checkValley!.dy - currentPos.dy;
      final rightAfterValley = currentPos.dx - _checkValley!.dx;
      if (riseUp > 32 && rightAfterValley > 28) {
        return true;
      }
    }
    return false;
  }

  void _onPanStart(DragStartDetails details) {
    _checkStart = details.globalPosition;
    _checkValley = null;
    _checkWentDown = false;

    if (widget.isScreenLocked ||
        widget.isCamouflageVeil ||
        _holdSpeedIdxNotifier.value != null) {
      return;
    }
    _dragAxis = _DragAxis.none;
    _panStartGlobal = details.globalPosition;
    _accumulatedDx = 0.0;
    _seekPreview = Duration(milliseconds: widget.currentPositionMs);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_checkCheckmarkGesture(details.globalPosition)) {
      _checkStart = null;
      _checkValley = null;
      _checkWentDown = false;
      _dragAxis = _DragAxis.none;
      widget.onToggleCamouflageVeil?.call();
      return;
    }

    if (widget.isScreenLocked ||
        widget.isCamouflageVeil ||
        _holdSpeedIdxNotifier.value != null) {
      return;
    }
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
    _checkStart = null;
    _checkValley = null;
    _checkWentDown = false;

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

  Widget _buildHoppingForwardSnake(int seconds, Color accent) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _triggerForwardJumpStep,
      child: AnimatedBuilder(
        animation: _hopSnakeCtrl,
        builder: (context, _) {
          final hop = math.sin(_hopSnakeCtrl.value * math.pi);
          return Transform.translate(
            offset: Offset(hop * 14, -hop * 12),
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
                children: [
                  SizedBox(
                    width: 68,
                    height: 28,
                    child: CustomPaint(
                      painter: _HoppingForwardSnakePainter(
                        phase: _hopSnakeCtrl.value * 2 * math.pi,
                        accent: accent,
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
        _checkStart = null;
        _checkValley = null;
        _checkWentDown = false;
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
          ValueListenableBuilder<int>(
            valueListenable: _accumulatedForwardSec,
            builder: (context, sec, _) {
              if (sec <= 0) return const SizedBox.shrink();
              return Positioned(
                right: 28,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _buildHoppingForwardSnake(sec, accent),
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
          if (widget.isBlackoutVeil) Positioned.fill(child: _buildBlackoutVeil(accent)),
          if (widget.isCamouflageVeil)
            Positioned.fill(child: _buildCamouflageSystemUpdateVeil()),
        ],
      ),
    );
  }
}

class _HoppingForwardSnakePainter extends CustomPainter {
  final double phase;
  final Color accent;

  _HoppingForwardSnakePainter({
    required this.phase,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pal = SnakePalette.fromAccent(accent);
    const count = 20;
    final pts = <Offset>[];
    final cy = size.height * 0.62;

    for (int i = 0; i <= count; i++) {
      final t = i / count;
      final x = 6.0 + (size.width - 18.0) * t;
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
  bool shouldRepaint(covariant _HoppingForwardSnakePainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.accent != accent;
  }
}