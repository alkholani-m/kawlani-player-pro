import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/kawlani_snake_widgets.dart';

class PlayerSheets {
  static Future<void> showDecoderOptionsSheet({
    required BuildContext context,
    required String currentMode,
    required ValueChanged<String> onModeSelected,
    required VoidCallback onDismissed,
  }) async {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final options = <({String code, String title, String subtitle})>[
      (
        code: 'HW+',
        title: 'HW+ (Hybrid Auto)',
        subtitle: 'Hardware decoder with automatic fallback (Recommended)',
      ),
      (
        code: 'HW',
        title: 'HW (Hardware)',
        subtitle: 'Pure hardware acceleration for low battery usage',
      ),
      (
        code: 'SW',
        title: 'SW (Software)',
        subtitle: 'Software decoding for compatibility with rare codecs',
      ),
    ];

    await showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Decoder Mode',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                ...options.map((opt) {
                  final selected = currentMode == opt.code;
                  return ListTile(
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected ? accent : Colors.white54,
                    ),
                    title: Text(
                      opt.title,
                      style: TextStyle(
                        color: selected ? accent : Colors.white,
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      opt.subtitle,
                      style:
                          const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      onModeSelected(opt.code);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    ).whenComplete(onDismissed);
  }

  static Future<void> showBoostSheet({
    required BuildContext context,
    required double initialVolumeBoostPercent,
    required Future<void> Function(double val) onVolumeChanged,
    required VoidCallback onDismissed,
  }) async {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    double localVol = initialVolumeBoostPercent;

    await showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final boostAmount =
                ((localVol - 100.0).clamp(0.0, 30.0)).round();
            final isOverNormal = localVol > 100.0;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'System Volume & +30% Boost',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          boostAmount > 0
                              ? '100% +$boostAmount% Boost'
                              : '${localVol.round()}%',
                          style: TextStyle(
                            color: isOverNormal ? Colors.redAccent : accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Slider(
                      value: localVol,
                      min: 0.0,
                      max: 130.0,
                      activeColor: isOverNormal ? Colors.redAccent : accent,
                      inactiveColor: Colors.white24,
                      onChanged: (val) async {
                        setModalState(() => localVol = val);
                        await onVolumeChanged(val);
                      },
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () async {
                            setModalState(() => localVol = 100.0);
                            await onVolumeChanged(100.0);
                          },
                          child: const Text('Phone Max 100%',
                              style: TextStyle(color: Colors.white70)),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            setModalState(() => localVol = 130.0);
                            await onVolumeChanged(130.0);
                          },
                          child: const Text('Max +30% Boost'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(onDismissed);
  }

  static Future<void> showOptionsSheet({
    required BuildContext context,
    required double playbackSpeed,
    required bool isLooping,
    required bool autoContinueNext,
    required int? abLoopStartMs,
    required int? abLoopEndMs,
    required int? sleepMinutesRemaining,
    required bool isBlackoutVeil,
    required VoidCallback onOpenBoost,
    required VoidCallback onSwitchToAudio,
    required VoidCallback onEnterPip,
    required VoidCallback onCycleSpeed,
    required VoidCallback onToggleLoop,
    required VoidCallback onToggleAutoNext,
    required VoidCallback onCycleAbLoop,
    required VoidCallback onCycleSleepTimer,
    required VoidCallback onToggleBlackoutVeil,
    required VoidCallback onDismissed,
  }) async {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    double curSpeed = playbackSpeed;
    bool curLoop = isLooping;
    bool curAuto = autoContinueNext;
    int? curAbStart = abLoopStartMs;
    int? curAbEnd = abLoopEndMs;
    int? curSleep = sleepMinutesRemaining;
    bool curBlackout = isBlackoutVeil;

    await showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final abLabel = curAbStart == null
                ? 'A-B Loop'
                : (curAbEnd == null ? 'Set B' : 'A-B Active');
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Play Options',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white70),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      shrinkWrap: true,
                      crossAxisCount: 4,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 12,
                      children: [
                        _optionButton(
                          Icons.volume_up_rounded,
                          '+30% Boost',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            onOpenBoost();
                          },
                        ),
                        _optionButton(
                          Icons.headphones_rounded,
                          'Audio Mode',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            onSwitchToAudio();
                          },
                        ),
                        _optionButton(
                          Icons.picture_in_picture_alt_rounded,
                          'Pop-up Play',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            onEnterPip();
                          },
                        ),
                        _optionButton(
                          Icons.speed_rounded,
                          'Speed ${curSpeed}x',
                          accent,
                          () {
                            onCycleSpeed();
                            const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                            curSpeed = speeds[
                                (speeds.indexOf(curSpeed) + 1) % speeds.length];
                            setSheetState(() {});
                          },
                          isActive: curSpeed != 1.0,
                        ),
                        _optionButton(
                          curLoop
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          curLoop ? 'Loop (1) On' : 'Loop Off',
                          accent,
                          () {
                            onToggleLoop();
                            curLoop = !curLoop;
                            setSheetState(() {});
                          },
                          isActive: curLoop,
                        ),
                        _optionButton(
                          Icons.playlist_play_rounded,
                          curAuto ? 'Auto Next On' : 'Auto Next Off',
                          accent,
                          () {
                            onToggleAutoNext();
                            curAuto = !curAuto;
                            setSheetState(() {});
                          },
                          isActive: curAuto,
                        ),
                        _optionButton(
                          Icons.repeat_on_rounded,
                          abLabel,
                          accent,
                          () {
                            onCycleAbLoop();
                            if (curAbStart == null) {
                              curAbStart = 1;
                            } else if (curAbEnd == null) {
                              curAbEnd = 2;
                            } else {
                              curAbStart = null;
                              curAbEnd = null;
                            }
                            setSheetState(() {});
                          },
                          isActive: curAbStart != null,
                        ),
                        _optionButton(
                          Icons.bedtime_rounded,
                          curSleep != null ? '${curSleep}m' : 'Sleep Timer',
                          accent,
                          () {
                            onCycleSleepTimer();
                            curSleep = switch (curSleep) {
                              null => 15,
                              15 => 30,
                              30 => 60,
                              _ => null,
                            };
                            setSheetState(() {});
                          },
                          isActive: curSleep != null,
                        ),
                        _optionButton(
                          Icons.visibility_off_rounded,
                          curBlackout ? 'Blackout On' : 'Blackout',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            curBlackout = !curBlackout;
                            onToggleBlackoutVeil();
                          },
                          isActive: curBlackout,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(onDismissed);
  }

  static Widget _optionButton(
    IconData icon,
    String label,
    Color accent,
    VoidCallback onTap, {
    bool isActive = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          KawlaniSnakeButtonVessel(
            width: 48,
            height: 48,
            borderRadius: 24,
            isAnimating: isActive,
            borderWidth: isActive ? 2.0 : 1.2,
            backgroundColor:
                isActive ? accent.withValues(alpha: 0.22) : Colors.black38,
            child: Center(
              child: Icon(icon, color: accent, size: 22),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isActive ? accent : Colors.white70,
              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}