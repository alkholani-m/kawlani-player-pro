import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';

class KawlaniDefaultMediaCover extends StatelessWidget {
  final bool isAudio;
  final double iconSize;
  final BorderRadius? borderRadius;

  const KawlaniDefaultMediaCover({
    super.key,
    this.isAudio = true,
    this.iconSize = 24,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final surface = AppThemeController.effectiveSurface;

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.34),
            surface,
            accent.withValues(alpha: 0.14),
          ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: 0.32),
          width: 0.9,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            isAudio ? Icons.album_rounded : Icons.movie_creation_rounded,
            size: iconSize * 1.65,
            color: accent.withValues(alpha: 0.14),
          ),
          Icon(
            isAudio ? Icons.music_note_rounded : Icons.play_arrow_rounded,
            size: iconSize,
            color: accent,
          ),
        ],
      ),
    );
  }
}