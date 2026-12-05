import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

class KawlaniGestureOverlay extends StatefulWidget {
  final Player player;
  final bool isScreenLocked;
  final VoidCallback onToggleControls;
  final Widget child;

  const KawlaniGestureOverlay({
    super.key,
    required this.player,
    required this.isScreenLocked,
    required this.onToggleControls,
    required this.child,
  });

  @override
  State<KawlaniGestureOverlay> createState() => _KawlaniGestureOverlayState();
}

class _KawlaniGestureOverlayState extends State<KawlaniGestureOverlay> {
  double _brightness = 0.5;
  double _volume = 0.5;
  String? _hudLabel;
  double _hudValue = 0.0;
  IconData _hudIcon = Icons.brightness_6;
  String? _seekIndicator;

  @override
  void initState() {
    super.initState();
    _initControls();
  }

  Future<void> _initControls() async {
    try {
      _brightness = await ScreenBrightness.instance.application;
      VolumeController.instance.showSystemUI = false;
      _volume = await VolumeController.instance.getVolume();
    } catch (_) {}
  }

  void _seekBy(int seconds) {
    if (widget.isScreenLocked) return;
    final current = widget.player.state.position;
    final duration = widget.player.state.duration;
    var target = current + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    widget.player.seek(target);

    setState(
        () => _seekIndicator = seconds > 0 ? '+${seconds}s' : '${seconds}s');
    Future.delayed(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _seekIndicator = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      onDoubleTapDown: (details) {
        if (widget.isScreenLocked) return;
        if (details.localPosition.dx < width / 2) {
          _seekBy(-10);
        } else {
          _seekBy(10);
        }
      },
      onVerticalDragUpdate: (details) async {
        if (widget.isScreenLocked) return;
        final delta = -(details.primaryDelta ?? 0) / 250;
        final isRightSide = details.localPosition.dx > width / 2;

        if (isRightSide) {
          _brightness = (_brightness + delta).clamp(0.0, 1.0);
          try {
            await ScreenBrightness.instance
                .setApplicationScreenBrightness(_brightness);
          } catch (_) {}
          setState(() {
            _hudIcon = Icons.wb_sunny_rounded;
            _hudValue = _brightness;
            _hudLabel = 'Brightness • ${(_brightness * 100).round()}%';
          });
        } else {
          _volume = (_volume + delta).clamp(0.0, 1.0);
          try {
            await VolumeController.instance.setVolume(_volume);
          } catch (_) {}
          setState(() {
            _hudIcon =
                _volume == 0 ? Icons.volume_off : Icons.volume_up_rounded;
            _hudValue = _volume;
            _hudLabel = 'Volume • ${(_volume * 100).round()}%';
          });
        }
      },
      onVerticalDragEnd: (_) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) setState(() => _hudLabel = null);
        });
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          if (_seekIndicator != null)
            Positioned(
              left: _seekIndicator!.startsWith('-') ? 48 : null,
              right: _seekIndicator!.startsWith('+') ? 48 : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _seekIndicator!.startsWith('-')
                          ? Icons.fast_rewind_rounded
                          : Icons.fast_forward_rounded,
                      color: const Color(0xFF10B981),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _seekIndicator!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_hudLabel != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF141A18).withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _hudLabel!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Positioned(
              right: 24,
              child: Container(
                width: 34,
                height: 150,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: -1,
                        child: LinearProgressIndicator(
                          value: _hudValue,
                          backgroundColor: Colors.white24,
                          valueColor:
                              const AlwaysStoppedAnimation(Color(0xFF10B981)),
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Icon(_hudIcon, color: Colors.white, size: 18),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
