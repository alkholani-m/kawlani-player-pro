import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/media_models.dart';
import '../../providers/media_provider.dart';
import '../../widgets/default_media_cover.dart';
import '../audio/audio_player_screen.dart';

class BottomMiniAudioBar extends StatelessWidget {
  final MediaProvider provider;

  const BottomMiniAudioBar({
    super.key,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    final thumbBytes = provider.thumbnailCache[provider.bgCurrentMediaId];
    final modeIcon = provider.bgLooping
        ? Icons.repeat_one_rounded
        : (provider.bgAutoContinue
            ? Icons.repeat_rounded
            : Icons.stop_circle_outlined);
    final modeTooltip = provider.bgLooping
        ? 'Repeat Current'
        : (provider.bgAutoContinue ? 'Auto Next' : 'Stop After Current');

    return InkWell(
      onTap: () {
        final queueItems = provider.bgQueue
            .map(
              (q) => PlayerQueueItem(
                id: q.id,
                title: q.title,
                filePath: q.filePath,
                asset: q.asset,
              ),
            )
            .toList();
        Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => AudioPlayerScreen(
              filePath: provider.bgCurrentPath,
              title: provider.bgCurrentTitle,
              mediaId: provider.bgCurrentMediaId,
              playlist: queueItems,
              initialIndex: provider.bgCurrentIndex,
              initialThumbnail: thumbBytes,
            ),
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
          ),
        );
      },
      child: Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: cardColor,
          border: Border(
            top: BorderSide(color: accent.withValues(alpha: 0.45), width: 1.1),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 44,
                height: 44,
                child: thumbBytes != null
                    ? Image.memory(thumbBytes, fit: BoxFit.cover)
                    : const KawlaniDefaultMediaCover(
                        isAudio: true,
                        iconSize: 20,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    provider.bgCurrentTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    modeTooltip,
                    style: TextStyle(
                      color: accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Previous',
              icon: Icon(Icons.skip_previous_rounded, color: textColor, size: 22),
              onPressed: provider.playBgPrevious,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: provider.isBgAudioPlaying ? 'Pause' : 'Play',
              icon: Icon(
                provider.isBgAudioPlaying
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_fill_rounded,
                color: accent,
                size: 30,
              ),
              onPressed: provider.toggleBgPlayPause,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Next',
              icon: Icon(Icons.skip_next_rounded, color: textColor, size: 22),
              onPressed: provider.playBgNext,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: modeTooltip,
              icon: Icon(modeIcon, color: accent, size: 20),
              onPressed: provider.cycleBgPlaybackMode,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Close',
              icon: Icon(Icons.close_rounded, color: subTextColor, size: 19),
              onPressed: provider.stopIndependentBackgroundAudio,
            ),
          ],
        ),
      ),
    );
  }
}