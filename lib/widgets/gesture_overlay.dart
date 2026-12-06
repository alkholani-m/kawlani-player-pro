import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';
import '../screens/settings_screen.dart';

enum _GestureMode { none, brightness, volume, seek }

class KawlaniGestureOverlay extends StatefulWidget {
  final Player player;
  final Widget child;
  final bool isScreenLocked;
  final double currentVolumePercent;
  final VoidCallback onToggleControls;
  final ValueChanged<bool> onHoldSpeedChanged;
  final ValueChanged<double>? onVolumeBoostChanged;

  const KawlaniGestureOverlay({
    super.key,
    required this.player,
    required this.child,
    required this.isScreenLocked,
    required this.onToggleControls,
    required this.onHoldSpeedChanged,
    this.currentVolumePercent = 100.0,
    this.onVolumeBoostChanged,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay> {
  static const _volumeChannel =
      MethodChannel('com.alkawlani.kawlani_player/system_volume');

  _GestureMode _mode = _GestureMode.none;
  double _brightness = 0.5;
  double _volumePercent = 100.0;
  Duration _seekTarget = Duration.zero;
  bool _isFastForwardHolding = false;
  String? _hudLabel;
  IconData? _hudIcon;
  Color? _hudColor;
  Timer? _hudTimer;

  @override
  void initState() {
    super.initState();
    _volumePercent = widget.currentVolumePercent;
    _initHardwareLevels();
  }

  @override
  void didUpdateWidget(covariant KawlaniGestureOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentVolumePercent != widget.currentVolumePercent &&
        _mode != _GestureMode.volume) {
      _volumePercent = widget.currentVolumePercent;
    }
  }

  Future<void> _initHardwareLevels() async {
    try {
      _brightness = await ScreenBrightness().application;
    } catch (_) {}
    try {
      final sysVol =
          await _volumeChannel.invokeMethod<double>('getSystemVolume');
      if (sysVol != null && mounted) {
        setState(() => _volumePercent = sysVol);
        widget.onVolumeBoostChanged?.call(sysVol);
      }
    } catch (_) {}
  }

  void _showHud(IconData icon, String text, {Color? highlightColor}) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudLabel = text;
      _hudColor = highlightColor;
    });
    _hudTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          _hudLabel = null;
          _hudColor = null;
        });
      }
    });
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  void _handleDoubleTap(TapDownDetails details, double width) {
    if (widget.isScreenLocked) return;
    final dx = details.localPosition.dx;
    final pos = widget.player.state.position;
    final dur = widget.player.state.duration;

    if (dx < width * 0.35) {
      final target = pos - const Duration(seconds: 10);
      widget.player.seek(target < Duration.zero ? Duration.zero : target);
      _showHud(Icons.replay_10_rounded, '-10s');
    } else if (dx > width * 0.65) {
      final target = pos + const Duration(seconds: 10);
      widget.player.seek(target > dur ? dur : target);
      _showHud(Icons.forward_10_rounded, '+10s');
    } else {
      widget.player.playOrPause();
      _showHud(
        widget.player.state.playing
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
        widget.player.state.playing ? 'Paused' : 'Playing',
      );
    }
  }

  void _onPanStart(DragStartDetails details, Size size) {
    if (widget.isScreenLocked) return;
    final x = details.localPosition.dx;
    if (x < size.width * 0.28) {
      _mode = _GestureMode.brightness;
    } else if (x > size.width * 0.72) {
      _mode = _GestureMode.volume;
    } else {
      _mode = _GestureMode.seek;
      _seekTarget = widget.player.state.position;
    }
  }

  Future<void> _onPanUpdate(DragUpdateDetails details, Size size) async {
    if (widget.isScreenLocked) return;

    if (_mode == _GestureMode.brightness) {
      final delta = -details.delta.dy / (size.height * 0.7);
      _brightness = (_brightness + delta).clamp(0.05, 1.0);
      try {
        await ScreenBrightness().setApplicationScreenBrightness(_brightness);
      } catch (_) {}
      _showHud(Icons.brightness_6_rounded, '${(_brightness * 100).round()}%');
    } else if (_mode == _GestureMode.volume) {
      final deltaPercent = (-details.delta.dy / (size.height * 0.65)) * 130.0;
      _volumePercent = (_volumePercent + deltaPercent).clamp(0.0, 130.0);

      if (_volumePercent <= 100.0) {
        // التحكم بصوت الهاتف الحقيقي من 0% إلى 100%
        await _volumeChannel.invokeMethod('setSystemVolume', {
          'percent': _volumePercent,
        });
        await widget.player.setVolume(100.0);
        widget.onVolumeBoostChanged?.call(_volumePercent);
        _showHud(
          _volumePercent <= 0.5
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          'صوت الهاتف ${_volumePercent.round()}%',
        );
      } else {
        // تثبيت صوت الهاتف على 100% وتفعيل التضخيم الإضافي +30% باللون الأحمر
        await _volumeChannel.invokeMethod('setSystemVolume', {
          'percent': 100.0,
        });
        await widget.player.setVolume(_volumePercent);
        widget.onVolumeBoostChanged?.call(_volumePercent);
        final extraBoost = (_volumePercent - 100.0).round();
        _showHud(
          Icons.graphic_eq_rounded,
          '100% +$extraBoost% Boost',
          highlightColor: Colors.redAccent,
        );
      }
    } else if (_mode == _GestureMode.seek) {
      final dur = widget.player.state.duration;
      if (dur.inSeconds <= 0) return;
      final shiftSec = (details.delta.dx / size.width) * 90;
      final nextMs = (_seekTarget.inMilliseconds + (shiftSec * 1000).round())
          .clamp(0, dur.inMilliseconds);
      _seekTarget = Duration(milliseconds: nextMs);
      _showHud(
        shiftSec >= 0 ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
        '${_formatDuration(_seekTarget)} / ${_formatDuration(dur)}',
      );
    }
  }

  void _onPanEnd(DragEndDetails details) {
    if (_mode == _GestureMode.seek) {
      widget.player.seek(_seekTarget);
    }
    _mode = _GestureMode.none;
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final indicatorColor = _hudColor ?? accent;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        TapDownDetails? doubleTapDetails;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleControls,
          onDoubleTapDown: (details) => doubleTapDetails = details,
          onDoubleTap: () {
            if (doubleTapDetails != null) {
              _handleDoubleTap(doubleTapDetails!, size.width);
            }
          },
          onLongPressStart: (_) {
            if (widget.isScreenLocked) return;
            setState(() => _isFastForwardHolding = true);
            widget.onHoldSpeedChanged(true);
          },
          onLongPressEnd: (_) {
            if (!_isFastForwardHolding) return;
            setState(() => _isFastForwardHolding = false);
            widget.onHoldSpeedChanged(false);
          },
          onPanStart: (d) => _onPanStart(d, size),
          onPanUpdate: (d) => _onPanUpdate(d, size),
          onPanEnd: _onPanEnd,
          child: Stack(
            children: [
              widget.child,
              if (_isFastForwardHolding)
                Positioned(
                  top: 34,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: accent),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.fast_forward_rounded,
                              color: accent, size: 18),
                          const SizedBox(width: 6),
                          const Text(
                            '2x Speed',
                            style: TextStyle(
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
              if (_hudLabel != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: indicatorColor.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_hudIcon, color: indicatorColor, size: 32),
                        const SizedBox(height: 8),
                        Text(
                          _hudLabel!,
                          style: TextStyle(
                            color: _hudColor ?? Colors.white,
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
      },
    );
  }
}