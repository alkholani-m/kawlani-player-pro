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
  final ValueChanged<double> onVolumeBoostChanged;
  final ValueChanged<bool> onHoldSpeedChanged;

  const KawlaniGestureOverlay({
    super.key,
    required this.child,
    required this.player,
    required this.isScreenLocked,
    required this.currentVolumePercent,
    required this.onToggleControls,
    required this.onVolumeBoostChanged,
    required this.onHoldSpeedChanged,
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
  bool _hudIsBoost = false;
  bool _isHolding2x = false;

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

  void _hideHudDelayed() {
    _hudHideTimer?.cancel();
    _hudHideTimer = Timer(const Duration(milliseconds: 550), () {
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
      onTap: widget.onToggleControls,
      onLongPressStart: (_) {
        if (widget.isScreenLocked) return;
        setState(() => _isHolding2x = true);
        widget.onHoldSpeedChanged(true);
      },
      onLongPressEnd: (_) {
        if (!_isHolding2x) return;
        setState(() => _isHolding2x = false);
        widget.onHoldSpeedChanged(false);
      },
      onDoubleTapDown: (details) async {
        if (widget.isScreenLocked) return;
        final isRight = details.localPosition.dx > width / 2;
        final current = widget.player.state.position;
        final duration = widget.player.state.duration;
        final target = isRight
            ? current + const Duration(seconds: 10)
            : current - const Duration(seconds: 10);
        final clamped = target < Duration.zero
            ? Duration.zero
            : (duration > Duration.zero && target > duration
                ? duration
                : target);
        await widget.player.seek(clamped);
        _showHud(
          isRight ? '+10s  >>' : '<<  -10s',
          isRight ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
        );
        _hideHudDelayed();
      },
      onVerticalDragUpdate: (details) async {
        if (widget.isScreenLocked || _isHorizontalDragging) return;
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
      // إصلاح التمرير الأفقي في الوضعين العمودي والأفقي دون ارتعاش للصوت
      onHorizontalDragStart: (details) {
        if (widget.isScreenLocked) return;
        _isHorizontalDragging = true;
        _seekStartPos = widget.player.state.position;
        _targetSeekPos = _seekStartPos;
      },
      onHorizontalDragUpdate: (details) {
        if (widget.isScreenLocked || !_isHorizontalDragging) return;
        final duration = widget.player.state.duration;
        if (duration <= Duration.zero) return;

        // حساس للمسافة الأفقية الحقيقية سواء كان الهاتف عمودياً أو بالعرض
        final totalSeconds = duration.inSeconds.clamp(15, 7200);
        final sensitivity = (totalSeconds * 0.45).clamp(25.0, 180.0);
        final deltaSeconds = (details.delta.dx / width) * sensitivity;
        final nextMs = (_targetSeekPos.inMilliseconds + (deltaSeconds * 1000))
            .round()
            .clamp(0, duration.inMilliseconds);
        _targetSeekPos = Duration(milliseconds: nextMs);

        // تمرير محكوم بفاصل زمني يمنع تقطع الصوت أثناء السحب
        final now = DateTime.now();
        if (now.difference(_lastSeekPush).inMilliseconds >= 160) {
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
          if (_isHolding2x)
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
                    border: Border.all(color: accent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward_rounded, color: accent, size: 18),
                      const SizedBox(width: 6),
                      const Text(
                        '2.0x Speed',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      ),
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