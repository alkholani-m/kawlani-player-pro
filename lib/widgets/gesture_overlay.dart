import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../screens/settings_screen.dart';
import 'kawlani_snake_widgets.dart';

class KawlaniGestureOverlay extends StatefulWidget {
  final Widget child;
  final Player player;
  final bool isScreenLocked;
  final double currentVolumePercent;
  final VoidCallback onToggleControls;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<double> onVolumeBoostChanged;
  final ValueChanged<double?> onHoldSpeedChanged;

  const KawlaniGestureOverlay({
    super.key,
    required this.child,
    required this.player,
    required this.isScreenLocked,
    required this.currentVolumePercent,
    required this.onToggleControls,
    required this.onTogglePlayPause,
    required this.onVolumeBoostChanged,
    required this.onHoldSpeedChanged,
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

  // حالة الضغط المستمر والسرعة المدرجة
  bool _isHoldingSpeed = false;
  int _holdSpeedIndex = 0;
  double _holdStartX = 0.0;

  // حالة التقديم/الترجيع التراكمي السريع (+10s -> +20s -> +30s...)
  int _cumulativeSeekSeconds = 0;
  Timer? _cumulativeResetTimer;

  double _brightness = 0.5;
  double _volumePercent = 100.0;
  Duration _seekStartPos = Duration.zero;
  Duration _targetSeekPos = Duration.zero;
  bool _isHorizontalDragging = false;
  DateTime _lastSeekPush = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastVolumePush = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _hudHideTimer;

  @override
  void initState() {
    super.initState();
    _volumePercent = widget.currentVolumePercent;
    _initSensors();
  }

  @override
  void didUpdateWidget(covariant KawlaniGestureOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentVolumePercent != widget.currentVolumePercent) {
      _volumePercent = widget.currentVolumePercent;
    }
  }

  @override
  void dispose() {
    _hudHideTimer?.cancel();
    _cumulativeResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _initSensors() async {
    try {
      _brightness = await ScreenBrightness().application;
      final sysVol =
          await _volumeChannel.invokeMethod<double>('getSystemVolume');
      if (sysVol != null) _volumePercent = sysVol;
    } catch (_) {}
  }

  void _showHud(
    String text,
    IconData icon, {
    double? progress,
    bool isBoost = false,
  }) {
    _hudHideTimer?.cancel();
    setState(() {
      _hudText = text;
      _hudIcon = icon;
      _hudProgress = progress;
      _hudIsBoost = isBoost;
    });
  }

  void _hideHudDelayed({int ms = 550}) {
    _hudHideTimer?.cancel();
    _hudHideTimer = Timer(Duration(milliseconds: ms), () {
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

  Future<void> _applyStepSeek(int stepSeconds) async {
    _cumulativeResetTimer?.cancel();

    // إذا كان نفس الاتجاه يضيف +10s تراكمياً، وإذا عكس الاتجاه يبدأ من جديد
    if ((stepSeconds > 0 && _cumulativeSeekSeconds >= 0) ||
        (stepSeconds < 0 && _cumulativeSeekSeconds <= 0)) {
      _cumulativeSeekSeconds += stepSeconds;
    } else {
      _cumulativeSeekSeconds = stepSeconds;
    }

    final current = widget.player.state.position;
    final duration = widget.player.state.duration;
    final target = current + Duration(seconds: stepSeconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (duration > Duration.zero && target > duration
            ? duration
            : target);

    // تمرير سريع فوري
    await widget.player.seek(clamped);

    final isForward = _cumulativeSeekSeconds > 0;
    final label = isForward
        ? '+${_cumulativeSeekSeconds}s  >>'
        : '<<  ${_cumulativeSeekSeconds}s';
    _showHud(
      label,
      isForward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
    );

    _cumulativeResetTimer = Timer(const Duration(milliseconds: 900), () {
      _cumulativeSeekSeconds = 0;
      _hideHudDelayed(ms: 250);
    });
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final accent = AppThemeController.activeTheme.value.primaryColor;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) async {
        // إذا كان المستخدم في سلسلة تقديم/ترجيع سريع (+10 -> +20 -> +30)، أي نقرة إضافية تزيد 10 ثوانٍ فوراً
        if (!widget.isScreenLocked && _cumulativeSeekSeconds != 0) {
          final dx = details.localPosition.dx;
          if (_cumulativeSeekSeconds > 0 && dx > width * 0.5) {
            await _applyStepSeek(10);
            return;
          } else if (_cumulativeSeekSeconds < 0 && dx < width * 0.5) {
            await _applyStepSeek(-10);
            return;
          }
        }
        widget.onToggleControls();
      },
      onLongPressStart: (details) {
        if (widget.isScreenLocked) return;
        setState(() {
          _isHoldingSpeed = true;
          _holdSpeedIndex = 0;
          _holdStartX = details.localPosition.dx;
        });
        widget.onHoldSpeedChanged(_holdSpeedLevels[0]);
      },
      onLongPressMoveUpdate: (details) {
        if (!_isHoldingSpeed || widget.isScreenLocked) return;
        final deltaX = details.localPosition.dx - _holdStartX;
        // كل 42 بكسل سحب لليمين يرفع درجة السرعة (2.0 -> 2.2 -> 2.5 -> 3.0)
        final stepOffset = (deltaX / 42).round();
        final nextIndex =
            stepOffset.clamp(0, _holdSpeedLevels.length - 1);
        if (nextIndex != _holdSpeedIndex) {
          setState(() => _holdSpeedIndex = nextIndex);
          widget.onHoldSpeedChanged(_holdSpeedLevels[nextIndex]);
        }
      },
      onLongPressEnd: (_) {
        if (!_isHoldingSpeed) return;
        setState(() {
          _isHoldingSpeed = false;
          _holdSpeedIndex = 0;
        });
        widget.onHoldSpeedChanged(null);
      },
      onDoubleTapDown: (details) async {
        if (widget.isScreenLocked) return;
        final dx = details.localPosition.dx;

        // تقسيم الشاشة إلى 3 مناطق: يسار (-10s) | منتصف (إيقاف/تشغيل) | يمين (+10s)
        if (dx < width * 0.34) {
          await _applyStepSeek(-10);
        } else if (dx > width * 0.66) {
          await _applyStepSeek(10);
        } else {
          _cumulativeSeekSeconds = 0;
          widget.onTogglePlayPause();
          final willPlay = !widget.player.state.playing;
          _showHud(
            willPlay ? 'تشغيل' : 'إيقاف مؤقت',
            willPlay ? Icons.play_arrow_rounded : Icons.pause_rounded,
          );
          _hideHudDelayed(ms: 500);
        }
      },
      onVerticalDragUpdate: (details) async {
        if (widget.isScreenLocked ||
            _isHorizontalDragging ||
            _isHoldingSpeed) {
          return;
        }
        final isLeftSide = details.localPosition.dx < width / 2;
        final delta = -details.delta.dy / 260;

        if (isLeftSide) {
          _brightness = (_brightness + delta).clamp(0.01, 1.0);
          try {
            await ScreenBrightness().setApplicationScreenBrightness(_brightness);
          } catch (_) {}
          _showHud(
            '${(_brightness * 100).round()}%',
            Icons.brightness_high_rounded,
            progress: _brightness,
          );
        } else {
          _volumePercent = (_volumePercent + (delta * 130)).clamp(0.0, 130.0);
          final boostExtra =
              ((_volumePercent - 100.0).clamp(0.0, 30.0)).round();
          final now = DateTime.now();
          if (now.difference(_lastVolumePush).inMilliseconds >= 55) {
            _lastVolumePush = now;
            try {
              if (_volumePercent <= 100.0) {
                await _volumeChannel.invokeMethod('setSystemVolume', {
                  'percent': _volumePercent,
                });
                await widget.player.setVolume(100.0);
              } else {
                await _volumeChannel.invokeMethod('setSystemVolume', {
                  'percent': 100.0,
                });
                await widget.player.setVolume(_volumePercent);
              }
            } catch (_) {}
          }
          widget.onVolumeBoostChanged(_volumePercent);
          _showHud(
            boostExtra > 0
                ? '100% +$boostExtra%'
                : '${_volumePercent.round()}%',
            _volumePercent <= 0.5
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            progress: _volumePercent / 130.0,
            isBoost: boostExtra > 0,
          );
        }
      },
      onVerticalDragEnd: (_) => _hideHudDelayed(),
      onHorizontalDragStart: (details) {
        if (widget.isScreenLocked || _isHoldingSpeed) return;
        _isHorizontalDragging = true;
        _seekStartPos = widget.player.state.position;
        _targetSeekPos = _seekStartPos;
      },
      onHorizontalDragUpdate: (details) {
        if (widget.isScreenLocked || !_isHorizontalDragging) return;
        final duration = widget.player.state.duration;
        if (duration <= Duration.zero) return;

        final totalSeconds = duration.inSeconds.clamp(15, 7200);
        final sensitivity = (totalSeconds * 0.45).clamp(25.0, 180.0);
        final deltaSeconds = (details.delta.dx / width) * sensitivity;
        final nextMs = (_targetSeekPos.inMilliseconds + (deltaSeconds * 1000))
            .round()
            .clamp(0, duration.inMilliseconds);
        _targetSeekPos = Duration(milliseconds: nextMs);

        final now = DateTime.now();
        if (now.difference(_lastSeekPush).inMilliseconds >= 120) {
          _lastSeekPush = now;
          widget.player.seek(_targetSeekPos);
        }

        final diffSec =
            (_targetSeekPos.inSeconds - _seekStartPos.inSeconds);
        final diffSign = diffSec >= 0 ? '+${diffSec}s' : '${diffSec}s';
        _showHud(
          '${_formatDuration(_targetSeekPos)} ($diffSign)',
          diffSec >= 0
              ? Icons.fast_forward_rounded
              : Icons.fast_rewind_rounded,
        );
      },
      onHorizontalDragEnd: (_) async {
        if (_isHorizontalDragging) {
          _isHorizontalDragging = false;
          if (widget.player.state.duration > Duration.zero) {
            await widget.player.seek(_targetSeekPos);
          }
        }
        _hideHudDelayed();
      },
      onHorizontalDragCancel: () {
        _isHorizontalDragging = false;
        _hideHudDelayed();
      },
      child: Stack(
        children: [
          widget.child,
          // شريط السرعة المدرّج عند الضغط المستمر والتمرير (2.0x | 2.2x | 2.5x | 3.0x)
          if (_isHoldingSpeed)
            Positioned(
              top: 32,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: accent, width: 1.4),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.3),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward_rounded, color: accent, size: 18),
                      const SizedBox(width: 6),
                      ...List.generate(_holdSpeedLevels.length, (i) {
                        final lvl = _holdSpeedLevels[i];
                        final active = i == _holdSpeedIndex;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: active ? accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '${lvl}x',
                            style: TextStyle(
                              color: active ? Colors.black : Colors.white70,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                            ),
                          ),
                        );
                      }),
                      const SizedBox(width: 6),
                      const Icon(Icons.swipe_right_rounded,
                          color: Colors.white54, size: 15),
                    ],
                  ),
                ),
              ),
            ),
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
                          horizontal: 20, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_hudIcon, color: accent, size: 24),
                          const SizedBox(width: 10),
                          Text(
                            _hudText!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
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