import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:provider/provider.dart';
import '../core/services/app_update_service.dart';
import '../main.dart';
import '../providers/media_provider.dart';
import '../widgets/kawlani_fast_scrollbar.dart';
import '../widgets/kawlani_snake_widgets.dart';
import 'audio_player_screen.dart';
import 'folder_videos_screen.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _shareChannel =
      MethodChannel('com.alkawlani.kawlani_player/share');
  static const _externalMediaChannel =
      MethodChannel('com.alkawlani.kawlani_player/external_media');

  int _currentTab = 0;
  bool _isSearching = false;
  bool _isOpeningMedia = false;

  bool _isSelectionMode = false;
  final Set<String> _selectedVideoIds = <String>{};

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _foldersScrollController = ScrollController();
  final ScrollController _videosScrollController = ScrollController();
  final ScrollController _musicScrollController = ScrollController();
  Timer? _autoGreetingTimer;
  final ValueNotifier<int> _motivationTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _autoGreetingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) {
        _motivationTick.value++;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppUpdateService.checkForUpdates(context);
        _initExternalMediaListener();
      }
    });
  }

  Future<void> _initExternalMediaListener() async {
    _externalMediaChannel.setMethodCallHandler((call) async {
      if (call.method == 'onExternalMediaOpened' && call.arguments is Map) {
        await _launchExternalPayload(call.arguments as Map);
      }
    });
    try {
      final initial = await _externalMediaChannel
          .invokeMethod('getInitialExternalMedia');
      if (initial != null && initial is Map && mounted) {
        await _launchExternalPayload(initial);
      }
    } catch (_) {}
  }

  Future<void> _dismissKeyboardIfOpen() async {
    if (FocusManager.instance.primaryFocus != null) {
      FocusManager.instance.primaryFocus!.unfocus();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> _launchExternalPayload(Map data) async {
    try {
      final path = (data['path'] as String?) ?? '';
      final title = (data['title'] as String?) ?? 'External Media';
      final isAudio = (data['isAudio'] as bool?) ?? false;
      if (path.isEmpty || !mounted) return;

      await _dismissKeyboardIfOpen();
      if (!mounted) return;

      if (isAudio) {
        await Navigator.push(
          context,
          _smoothFadeRoute(
            AudioPlayerScreen(
              filePath: path,
              title: title,
              mediaId: path,
            ),
          ),
        );
      } else {
        await Navigator.push(
          context,
          _smoothFadeRoute(
            PlayerScreen(
              filePath: path,
              title: title,
              mediaId: path,
            ),
          ),
        );
      }
    } catch (e, st) {
      globalCrashNotifier.value = 'EXTERNAL MEDIA OPEN ERROR:\n$e\n\n$st';
    }
  }

  @override
  void dispose() {
    _autoGreetingTimer?.cancel();
    _motivationTick.dispose();
    _searchController.dispose();
    _foldersScrollController.dispose();
    _videosScrollController.dispose();
    _musicScrollController.dispose();
    super.dispose();
  }

  Route<T> _smoothFadeRoute<T>(Widget page) {
    if (page is PlayerScreen) {
      const MethodChannel('com.alkawlani.kawlani_player/window_mode')
          .invokeMethod('setImmersive', true);
    }
    return PageRouteBuilder<T>(
      pageBuilder: (_, __, ___) => page,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedVideoIds.clear();
    });
  }

  void _toggleVideoSelection(String id) {
    setState(() {
      if (_selectedVideoIds.contains(id)) {
        _selectedVideoIds.remove(id);
        if (_selectedVideoIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedVideoIds.add(id);
      }
    });
  }

  IconData _iconForFolder(FolderCategory category) {
    return switch (category) {
      FolderCategory.sdCard => Icons.sd_storage_rounded,
      FolderCategory.downloads => Icons.download_for_offline_rounded,
      FolderCategory.camera => Icons.camera_alt_rounded,
      FolderCategory.whatsapp => Icons.chat_bubble_rounded,
      FolderCategory.telegram => Icons.send_rounded,
      FolderCategory.screenshots => Icons.screenshot_rounded,
      FolderCategory.movies => Icons.movie_filter_rounded,
      FolderCategory.standard => Icons.folder_rounded,
    };
  }

  bool _isNearPrayerTime(DateTime now) {
    final totalMinutes = now.hour * 60 + now.minute;
    const prayerWindows = <(int, int)>[
      (4 * 60 + 40, 5 * 60 + 25),
      (11 * 60 + 50, 12 * 60 + 35),
      (15 * 60 + 10, 15 * 60 + 50),
      (17 * 60 + 40, 18 * 60 + 20),
      (19 * 60 + 0, 19 * 60 + 45),
    ];
    for (final window in prayerWindows) {
      if (totalMinutes >= window.$1 && totalMinutes <= window.$2) {
        return true;
      }
    }
    return false;
  }

  Widget _buildSmartGreetingBanner(Color accent, Color cardColor) {
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return ValueListenableBuilder<String>(
      valueListenable: AppThemeController.userName,
      builder: (context, savedName, _) {
        return ValueListenableBuilder<int>(
          valueListenable: _motivationTick,
          builder: (context, tick, _) {
            final now = DateTime.now();
            final hasName = savedName.isNotEmpty;
            final callName = hasName ? ' يا $savedName' : '';
            final directName = hasName ? ' $savedName' : '';

            final quotes = <String>[
              'الإتقان في العمل هو البصمة التي تبقى بعدك',
              'الخطوة التي تبدأها اليوم تصنع الفارق غداً',
              'استثمر وقتك بذكاء، فالنجاح يصنعه الاستمرار',
              'اجعل كل يوم خطوة أقرب نحو طموحك الكبير',
            ];
            final activeQuote = quotes[tick % quotes.length];

            late final String headline;
            late final String subline;
            late final IconData icon;

            final totalMinutes = now.hour * 60 + now.minute;
            final isAfterMidnight =
                totalMinutes >= 0 && totalMinutes < (4 * 60 + 40);
            final isMorning = now.hour >= 5 && now.hour < 12;
            final isFridayDaytime =
                now.weekday == DateTime.friday && now.hour >= 6 && now.hour < 18;

            if (_isNearPrayerTime(now)) {
              headline = 'لا يلهيك المشغل عن الصلاة$callName';
              subline = 'حان الآن موعد الصلاة، بادر إليها في وقتها';
              icon = Icons.mosque_rounded;
            } else if (isAfterMidnight) {
              headline = 'قم نم لتصبح ناجحاً$callName';
              subline = 'الراحة المبكرة سر النشاط والإنجاز غداً';
              icon = Icons.bedtime_rounded;
            } else if (isFridayDaytime) {
              headline = 'جمعة مباركة$callName';
              subline = activeQuote;
              icon = Icons.auto_awesome_rounded;
            } else if (isMorning) {
              headline = 'صباح الهمّة والإنجاز$directName';
              subline = activeQuote;
              icon = Icons.wb_sunny_rounded;
            } else {
              headline = 'مساء الهمّة والإنجاز$directName';
              subline = activeQuote;
              icon = Icons.nights_stay_rounded;
            }

            return Container(
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [
                    accent.withValues(alpha: 0.14),
                    cardColor,
                  ],
                ),
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, color: accent, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 350),
                            child: Text(
                              subline,
                              key: ValueKey<String>(subline),
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _qualityBadge(int width, int height) {
    final maxDim = width > height ? width : height;
    if (maxDim >= 3800) return '4K';
    if (maxDim >= 2500) return '2K';
    if (maxDim >= 1900) return '1080p';
    if (maxDim >= 1200) return '720p';
    if (maxDim >= 800) return '480p';
    return maxDim > 0 ? '${height}p' : 'HD';
  }

  Future<void> _openVideosList(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> entities,
    int startIndex, {
    bool asBackgroundAudio = false,
  }) async {
    if (_isOpeningMedia) return;
    _isOpeningMedia = true;
    try {
      await _dismissKeyboardIfOpen();
      final target = entities[startIndex];
      // ignore: unawaited_futures
      provider.markVideoAsSeen(target.id);

      final targetPath = await provider.resolveEntityPathFast(target);
      if (targetPath == null || targetPath.isEmpty) {
        globalCrashNotifier.value =
            'FILE NULL ERROR: Could not resolve file for ${target.title} (${target.id})';
        return;
      }

      if (asBackgroundAudio) {
        final lazyQueue = entities
            .map(
              (e) => PlayerQueueItem(
                id: e.id,
                title: e.title ?? 'Video',
                filePath: e.id == target.id
                    ? targetPath
                    : provider.resolvedPathCache[e.id],
                asset: e,
              ),
            )
            .toList();

        if (!context.mounted) return;
        await Navigator.push(
          context,
          _smoothFadeRoute(
            AudioPlayerScreen(
              filePath: targetPath,
              title: target.title ?? 'Video Audio',
              mediaId: target.id,
              playlist: lazyQueue,
              initialIndex: startIndex,
              initialThumbnail: provider.thumbnailCache[target.id],
            ),
          ),
        );
        return;
      }

      final lazyQueue = entities
          .map(
            (e) => PlayerQueueItem(
              id: e.id,
              title: e.title ?? 'Video',
              filePath: e.id == target.id
                  ? targetPath
                  : provider.resolvedPathCache[e.id],
              asset: e,
              initialWidth: e.width,
              initialHeight: e.height,
            ),
          )
          .toList();

      if (!context.mounted) return;
      await Navigator.push(
        context,
        _smoothFadeRoute(
          PlayerScreen(
            filePath: targetPath,
            title: target.title ?? 'Media',
            mediaId: target.id,
            playlist: lazyQueue,
            initialIndex: startIndex,
            initialWidth: target.width,
            initialHeight: target.height,
            initialThumbnail: provider.thumbnailCache[target.id],
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN VIDEO QUEUE ERROR:\n$e\n\n$st';
    } finally {
      _isOpeningMedia = false;
    }
  }

  Future<void> _openAudiosList(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> audios,
    int startIndex,
  ) async {
    if (_isOpeningMedia) return;
    _isOpeningMedia = true;
    try {
      await _dismissKeyboardIfOpen();
      final target = audios[startIndex];
      // ignore: unawaited_futures
      provider.markVideoAsSeen(target.id);

      final targetPath = await provider.resolveEntityPathFast(target);
      if (targetPath == null || targetPath.isEmpty) return;

      final lazyQueue = audios
          .map(
            (a) => PlayerQueueItem(
              id: a.id,
              title: a.title ?? 'Audio Track',
              filePath: a.id == target.id
                  ? targetPath
                  : provider.resolvedPathCache[a.id],
              asset: a,
            ),
          )
          .toList();

      if (!context.mounted) return;
      await Navigator.push(
        context,
        _smoothFadeRoute(
          AudioPlayerScreen(
            filePath: targetPath,
            title: target.title ?? 'Audio Track',
            mediaId: target.id,
            playlist: lazyQueue,
            initialIndex: startIndex,
            initialThumbnail: provider.thumbnailCache[target.id],
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN AUDIO ERROR:\n$e\n\n$st';
    } finally {
      _isOpeningMedia = false;
    }
  }

  Future<void> _shareVideoFile(String path, String title) async {
    try {
      await _shareChannel.invokeMethod('shareFile', {
        'path': path,
        'title': title,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share failed: $e')),
        );
      }
    }
  }

  void _showSortMenu(BuildContext context, MediaProvider provider) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sort By',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                _sortTile(
                  ctx,
                  provider,
                  option: MediaSortOption.date,
                  icon: Icons.access_time_rounded,
                  label: 'Date Added',
                  accent: accent,
                ),
                _sortTile(
                  ctx,
                  provider,
                  option: MediaSortOption.name,
                  icon: Icons.sort_by_alpha_rounded,
                  label: 'Name (A - Z)',
                  accent: accent,
                ),
                _sortTile(
                  ctx,
                  provider,
                  option: MediaSortOption.size,
                  icon: Icons.sd_storage_rounded,
                  label: 'File Size',
                  accent: accent,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sortTile(
    BuildContext ctx,
    MediaProvider provider, {
    required MediaSortOption option,
    required IconData icon,
    required String label,
    required Color accent,
  }) {
    final isSelected = provider.sortOption == option;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return ListTile(
      leading: Icon(icon, color: isSelected ? accent : subTextColor),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected ? textColor : subTextColor,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      trailing: isSelected
          ? Icon(
              provider.sortAscending
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: accent,
            )
          : null,
      onTap: () async {
        await provider.setSortOption(option);
        if (ctx.mounted) Navigator.pop(ctx);
      },
    );
  }

  Future<void> _confirmAndDeleteVideos(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> targets,
  ) async {
    if (targets.isEmpty) return;
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.effectiveSurface,
        title: Text(
          targets.length == 1
              ? 'Delete Video?'
              : 'Delete ${targets.length} Videos?',
          style: TextStyle(color: textColor),
        ),
        content: Text(
          'Selected files will be permanently deleted from device storage.',
          style: TextStyle(color: AppThemeController.effectiveSubText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await provider.deleteMediaAssets(targets);
      if (mounted) {
        _exitSelectionMode();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: ok ? accent : Colors.redAccent,
            content: Text(
              ok ? 'Deleted successfully' : 'Failed to delete some files',
              style: const TextStyle(color: Colors.black),
            ),
          ),
        );
      }
    }
  }

  Future<void> _showBatchSelectionOptions(
    BuildContext context,
    MediaProvider provider,
  ) async {
    final selectedEntities = provider.filteredVideos
        .where((v) => _selectedVideoIds.contains(v.id))
        .toList();
    if (selectedEntities.isEmpty) return;

    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Selected: ${selectedEntities.length} videos',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.share_rounded, color: accent),
                  title: Text('Share Selected (${selectedEntities.length})',
                      style: TextStyle(color: textColor)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await provider.shareMultipleAssets(selectedEntities);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.info_outline_rounded, color: accent),
                  title: Text('Properties & Total Size',
                      style: TextStyle(color: textColor)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final totalBytes =
                        await provider.calculateTotalSizeBytes(selectedEntities);
                    final totalSeconds = selectedEntities.fold<int>(
                        0, (sum, e) => sum + e.duration);
                    if (!context.mounted) return;
                    showDialog(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        backgroundColor: cardColor,
                        title: Text('Selection Properties',
                            style: TextStyle(color: textColor)),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _propRow('Count:',
                                '${selectedEntities.length} videos'),
                            _propRow(
                                'Total Size:', _formatBytes(totalBytes)),
                            _propRow('Total Duration:',
                                _formatDuration(totalSeconds)),
                          ],
                        ),
                        actions: [
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.black),
                            onPressed: () => Navigator.pop(dCtx),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded,
                      color: Colors.redAccent),
                  title: const Text('Delete Selected',
                      style: TextStyle(color: Colors.redAccent)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmAndDeleteVideos(
                        context, provider, selectedEntities);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showVideoActionsSheet(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> list,
    int index,
  ) async {
    final video = list[index];
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    File? resolvedFile;
    int sizeBytes = 0;
    try {
      resolvedFile = await video.file;
      if (resolvedFile != null && await resolvedFile.exists()) {
        sizeBytes = await resolvedFile.length();
      }
    } catch (_) {}

    if (!context.mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  video.title ?? 'Video Options',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.play_circle_fill_rounded, color: accent),
                  title:
                      Text('Play Video', style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openVideosList(context, provider, list, index);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.headphones_rounded, color: accent),
                  title: Text('Play as Background Audio',
                      style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openVideosList(
                      context,
                      provider,
                      list,
                      index,
                      asBackgroundAudio: true,
                    );
                  },
                ),
                ListTile(
                  leading: Icon(Icons.share_rounded, color: accent),
                  title:
                      Text('Share Video', style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (resolvedFile != null) {
                      _shareVideoFile(
                          resolvedFile.path, video.title ?? 'Video');
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.drive_file_rename_outline_rounded,
                      color: accent),
                  title:
                      Text('Rename', style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (resolvedFile != null) {
                      _showRenameDialog(
                        context,
                        provider,
                        resolvedFile,
                        mediaId: video.id,
                      );
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.info_outline_rounded, color: accent),
                  title: Text('Properties & Path',
                      style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showPropertiesDialog(
                      context,
                      title: video.title ?? 'Video',
                      path: resolvedFile?.path ?? 'Unknown',
                      resolution: '${video.width}x${video.height}',
                      duration: _formatDuration(video.duration),
                      size: _formatBytes(sizeBytes),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded,
                      color: Colors.redAccent),
                  title: const Text('Delete Video',
                      style: TextStyle(color: Colors.redAccent)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmAndDeleteVideos(context, provider, [video]);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showRenameDialog(
    BuildContext context,
    MediaProvider provider,
    File file, {
    String? mediaId,
  }) {
    final oldName = file.path.split(Platform.pathSeparator).last;
    final controller = TextEditingController(text: oldName);
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.effectiveSurface,
        title: Text('Rename File', style: TextStyle(color: textColor)),
        content: TextField(
          controller: controller,
          style: TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: accent, foregroundColor: Colors.black),
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isEmpty || newName == oldName) return;
              try {
                final newPath =
                    '${file.parent.path}${Platform.pathSeparator}$newName';
                await file.rename(newPath);
                await provider.updateRenamedMedia(
                  oldPath: file.path,
                  newPath: newPath,
                  newTitle: newName,
                  mediaId: mediaId,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                await provider.loadMedia(silent: true);
              } catch (e, st) {
                if (ctx.mounted) Navigator.pop(ctx);
                globalCrashNotifier.value = 'RENAME FILE ERROR:\n$e\n\n$st';
              }
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  void _showPropertiesDialog(
    BuildContext context, {
    required String title,
    required String path,
    required String resolution,
    required String duration,
    required String size,
  }) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.effectiveSurface,
        title: Text('Media Properties', style: TextStyle(color: textColor)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _propRow('Name:', title),
            _propRow('Resolution:', resolution),
            _propRow('Duration:', duration),
            if (size.isNotEmpty) _propRow('Size:', size),
            _propRow('Location:', path),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: accent, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _propRow(String label, String value) {
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: TextStyle(
                color: subTextColor,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            TextSpan(
              text: value,
              style: TextStyle(color: textColor, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFileExplorerSheet(BuildContext context) async {
    try {
      await _dismissKeyboardIfOpen();
      final roots = <Directory>[];
      final externalDir = await getExternalStorageDirectory();
      if (externalDir != null) {
        var cur = externalDir;
        for (int i = 0; i < 4; i++) {
          final parent = cur.parent;
          if (parent.path == cur.path) break;
          cur = parent;
        }
        if (await cur.exists()) roots.add(cur);
      }
      final docsDir = await getApplicationDocumentsDirectory();
      if (await docsDir.exists() && !roots.any((d) => d.path == docsDir.path)) {
        roots.add(docsDir);
      }

      if (roots.isEmpty) return;
      if (!context.mounted) return;
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppThemeController.effectiveSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => _DeviceFileExplorerView(initialDir: roots.first),
      );
    } catch (_) {}
  }

  Widget _buildBottomMiniAudioBar(
    MediaProvider provider,
    Color accent,
    Color cardColor,
    Color textColor,
    Color subTextColor,
  ) {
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
          _smoothFadeRoute(
            AudioPlayerScreen(
              filePath: provider.bgCurrentPath,
              title: provider.bgCurrentTitle,
              mediaId: provider.bgCurrentMediaId,
              playlist: queueItems,
              initialIndex: provider.bgCurrentIndex,
              initialThumbnail: thumbBytes,
            ),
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
              child: Container(
                width: 44,
                height: 44,
                color: accent.withValues(alpha: 0.16),
                child: thumbBytes != null
                    ? Image.memory(thumbBytes, fit: BoxFit.cover)
                    : Icon(Icons.headphones_rounded, color: accent, size: 22),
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

  Widget _buildAppBarTitle(
      Color accent, Color textColor, Color subTextColor) {
    if (_currentTab == 1) {
      return Text(
        'Videos',
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w900,
          fontSize: 21,
          letterSpacing: 0.4,
        ),
      );
    }
    if (_currentTab == 2) {
      return Text(
        'Music',
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w900,
          fontSize: 21,
          letterSpacing: 0.4,
        ),
      );
    }
    if (_currentTab == 3) {
      return Text(
        'Settings',
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w900,
          fontSize: 21,
          letterSpacing: 0.4,
        ),
      );
    }

    return Row(
      children: [
        const KawlaniCircularViperEmblem(
          size: 40,
          isFab: false,
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    colors: [textColor, accent],
                  ).createShader(bounds),
                  child: const Text(
                    'KAWLANI',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      fontSize: 18,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFFFACC15),
                        Color(0xFFEAB308),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    'PRO',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              'VIPER ENGINE',
              style: TextStyle(
                color: subTextColor,
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MediaProvider>();
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    final isDark = AppThemeController.isDarkMode.value;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: _isSelectionMode
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _exitSelectionMode,
                )
              : null,
          title: _isSelectionMode
              ? Text(
                  'Selected ${_selectedVideoIds.length}',
                  style:
                      TextStyle(color: textColor, fontWeight: FontWeight.bold),
                )
              : _isSearching
                  ? TextField(
                      controller: _searchController,
                      autofocus: true,
                      style: TextStyle(color: textColor),
                      decoration: InputDecoration(
                        hintText: 'Search folders, paths, videos & music...',
                        hintStyle:
                            TextStyle(color: textColor.withValues(alpha: 0.5)),
                        border: InputBorder.none,
                      ),
                      onChanged: provider.setSearchQuery,
                    )
                  : _buildAppBarTitle(accent, textColor, subTextColor),
          actions: [
            if (_isSelectionMode) ...[
              IconButton(
                tooltip: 'Select All',
                icon: const Icon(Icons.select_all_rounded),
                onPressed: () {
                  setState(() {
                    if (_selectedVideoIds.length ==
                        provider.filteredVideos.length) {
                      _selectedVideoIds.clear();
                      _isSelectionMode = false;
                    } else {
                      _selectedVideoIds
                          .addAll(provider.filteredVideos.map((v) => v.id));
                    }
                  });
                },
              ),
              IconButton(
                tooltip: 'Selection Options',
                icon: Icon(Icons.more_vert_rounded, color: accent),
                onPressed: () => _showBatchSelectionOptions(context, provider),
              ),
            ] else if (_currentTab != 3) ...[
              IconButton(
                tooltip: isDark ? 'Light Mode' : 'Dark Mode',
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: isDark ? const Color(0xFFEAB308) : accent,
                ),
                onPressed: () async {
                  await AppThemeController.toggleDarkMode();
                  if (mounted) setState(() {});
                },
              ),
              IconButton(
                tooltip: 'File Explorer',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: () => _openFileExplorerSheet(context),
              ),
              IconButton(
                icon: Icon(_isSearching ? Icons.close : Icons.search_rounded),
                onPressed: () {
                  setState(() {
                    _isSearching = !_isSearching;
                    if (!_isSearching) {
                      _searchController.clear();
                      provider.setSearchQuery('');
                    }
                  });
                },
              ),
              if (_currentTab == 0)
                IconButton(
                  tooltip: provider.isGridView ? 'List View' : 'Grid View',
                  icon: Icon(provider.isGridView
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded),
                  onPressed: provider.toggleGridView,
                )
              else ...[
                if (_currentTab == 1)
                  IconButton(
                    tooltip: 'Multi-Select',
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    onPressed: () {
                      setState(() {
                        _isSelectionMode = true;
                        _selectedVideoIds.clear();
                      });
                    },
                  ),
                IconButton(
                  tooltip: 'Sort By',
                  icon: const Icon(Icons.sort_rounded),
                  onPressed: () => _showSortMenu(context, provider),
                ),
              ],
            ],
          ],
        ),
        body: Column(
          children: [
            Expanded(child: _buildBody(provider, accent, cardColor)),
            if (provider.bgAudioActive)
              _buildBottomMiniAudioBar(
                provider,
                accent,
                cardColor,
                textColor,
                subTextColor,
              ),
          ],
        ),
        floatingActionButton:
            (_currentTab != 3 && provider.recentlyWatched.isNotEmpty)
                ? Padding(
                    padding: EdgeInsets.only(
                      right: 12,
                      bottom: provider.bgAudioActive ? 62 : 0,
                    ),
                    child: GestureDetector(
                      onTap: () async {
                        await _dismissKeyboardIfOpen();
                        if (!context.mounted) return;
                        final last = provider.recentlyWatched.first;
                        Navigator.push(
                          context,
                          _smoothFadeRoute(
                            PlayerScreen(
                              filePath: last.path,
                              title: last.title,
                              mediaId: last.id,
                              initialWidth: last.width,
                              initialHeight: last.height,
                              initialThumbnail:
                                  provider.thumbnailCache[last.id],
                            ),
                          ),
                        );
                      },
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.65),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: accent.withValues(alpha: 0.28),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: const KawlaniCircularViperEmblem(
                          size: 56,
                          isFab: true,
                        ),
                      ),
                    ),
                  )
                : null,
        bottomNavigationBar: NavigationBar(
          backgroundColor: cardColor,
          indicatorColor: accent.withValues(alpha: 0.18),
          selectedIndex: _currentTab,
          onDestinationSelected: (idx) {
            _exitSelectionMode();
            setState(() => _currentTab = idx);
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_rounded, color: accent),
              label: 'Folders',
            ),
            NavigationDestination(
              icon: const Icon(Icons.video_library_outlined),
              selectedIcon: Icon(Icons.video_library_rounded, color: accent),
              label: 'Videos',
            ),
            NavigationDestination(
              icon: const Icon(Icons.music_note_outlined),
              selectedIcon: Icon(Icons.music_note_rounded, color: accent),
              label: 'Music',
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded, color: accent),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRedNewBadge({bool overlay = false}) {
    return Container(
      margin: overlay ? EdgeInsets.zero : const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 4),
        ],
      ),
      child: const Text(
        'NEW',
        style: TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildVideoThumbnailBox({
    required MediaProvider provider,
    required String videoId,
    required String durationText,
    required double progress,
    required Color accent,
    bool isNew = false,
    AssetEntity? entity,
    double width = 124,
    double height = 70,
  }) {
    final Uint8List? midBytes = provider.thumbnailCache[videoId];
    if (midBytes == null && videoId.isNotEmpty) {
      // ignore: unawaited_futures
      provider.getThumbnailByIdOrEntity(videoId: videoId, entity: entity);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: Container(
        width: width,
        height: height,
        color: const Color(0xFF141A18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (midBytes != null)
              Image.memory(
                midBytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              )
            else if (entity != null)
              Image(
                image: AssetEntityImageProvider(
                  entity,
                  isOriginal: false,
                  thumbnailSize: const ThumbnailSize(320, 190),
                ),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => Center(
                  child: Icon(Icons.play_circle_fill_rounded,
                      color: accent, size: 32),
                ),
              )
            else
              Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  color: accent,
                  size: 32,
                ),
              ),
            if (isNew)
              Positioned(
                top: 5,
                left: 5,
                child: _buildRedNewBadge(overlay: true),
              ),
            if (durationText.isNotEmpty)
              Positioned(
                right: 5,
                bottom: progress > 0 ? 7 : 5,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    durationText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            if (progress > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  minHeight: 3.5,
                  backgroundColor: Colors.white24,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(MediaProvider provider, Color accent, Color cardColor) {
    if (_currentTab == 3) {
      return const SettingsScreen();
    }

    if (provider.isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KawlaniSnakeLoader(size: 62),
              const SizedBox(height: 16),
              Text(
                provider.diagnosticLog,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: AppThemeController.effectiveSubText, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    if (provider.errorDetails != null || provider.permissionDenied) {
      final errText = provider.errorDetails ?? 'Unknown storage error';
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF221111),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.redAccent),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: Colors.redAccent),
                  SizedBox(width: 8),
                  Text(
                    'Error Details',
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(
                errText,
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'monospace',
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: provider.loadMedia,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => PhotoManager.openSetting(),
                    icon: const Icon(Icons.settings_rounded, size: 18),
                    label: const Text('App Permissions'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_currentTab == 0) return _buildFoldersTab(provider, accent, cardColor);
    if (_currentTab == 1) return _buildVideosTab(provider, accent, cardColor);
    return _buildMusicTab(provider, accent, cardColor);
  }

  Widget _buildFoldersTab(
      MediaProvider provider, Color accent, Color cardColor) {
    final folders = provider.filteredFolders;
    final matchingVideos = provider.searchQuery.trim().isNotEmpty
        ? provider.filteredVideos
        : const <AssetEntity>[];
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return KawlaniFastScrollbar(
      controller: _foldersScrollController,
      totalItems: folders.length + matchingVideos.length,
      child: RefreshIndicator(
        color: accent,
        onRefresh: provider.loadMedia,
        child: ListView(
          controller: _foldersScrollController,
          cacheExtent: 600,
          padding: const EdgeInsets.only(bottom: 84, right: 16),
          children: [
            if (provider.searchQuery.trim().isEmpty)
              _buildSmartGreetingBanner(accent, cardColor),
            if (matchingVideos.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Text(
                  'MATCHING VIDEOS (${matchingVideos.length})',
                  style: TextStyle(
                    color: subTextColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              ...List.generate(matchingVideos.length, (index) {
                final video = matchingVideos[index];
                final isNew = !provider.seenVideoIds.contains(video.id);
                return RepaintBoundary(
                  child: InkWell(
                    onTap: () => _openVideosList(
                        context, provider, matchingVideos, index),
                    onLongPress: () => _showVideoActionsSheet(
                        context, provider, matchingVideos, index),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: textColor.withValues(alpha: 0.06),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildVideoThumbnailBox(
                            provider: provider,
                            videoId: video.id,
                            durationText: _formatDuration(video.duration),
                            progress: 0.0,
                            accent: accent,
                            isNew: isNew,
                            entity: video,
                            width: 116,
                            height: 66,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  video.title ?? 'Untitled Video',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    _qualityBadge(video.width, video.height),
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.more_vert_rounded,
                                color: subTextColor, size: 20),
                            onPressed: () => _showVideoActionsSheet(
                                context, provider, matchingVideos, index),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
            ],
            if (provider.searchQuery.trim().isEmpty &&
                provider.recentlyWatched.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'RECENTLY WATCHED',
                      style: TextStyle(
                        color: subTextColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        letterSpacing: 0.6,
                      ),
                    ),
                    Text(
                      '${provider.recentlyWatched.length} ITEMS',
                      style: TextStyle(
                        color: subTextColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 116,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: provider.recentlyWatched.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final item = provider.recentlyWatched[index];
                    final matchingEntity = provider.allVideos
                        .where((v) => v.id == item.id)
                        .firstOrNull;
                    return InkWell(
                      onTap: () async {
                        await _dismissKeyboardIfOpen();
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          _smoothFadeRoute(
                            PlayerScreen(
                              filePath: item.path,
                              title: item.title,
                              mediaId: item.id,
                              initialWidth: item.width > 0
                                  ? item.width
                                  : (matchingEntity?.width ?? 0),
                              initialHeight: item.height > 0
                                  ? item.height
                                  : (matchingEntity?.height ?? 0),
                              initialThumbnail:
                                  provider.thumbnailCache[item.id],
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 152,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildVideoThumbnailBox(
                              provider: provider,
                              videoId: item.id,
                              durationText: item.durationMs > 0
                                  ? _formatDuration(item.durationMs ~/ 1000)
                                  : '',
                              progress: item.progress,
                              accent: accent,
                              entity: matchingEntity,
                              width: 152,
                              height: 84,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'FOLDERS (${folders.length})',
                    style: TextStyle(
                      color: subTextColor,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _openFileExplorerSheet(context),
                    icon: Icon(Icons.folder_open_rounded,
                        color: accent, size: 15),
                    label: Text(
                      'Explorer',
                      style: TextStyle(
                          color: accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            if (provider.isGridView)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: folders.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.15,
                  ),
                  itemBuilder: (context, index) {
                    final folder = folders[index];
                    final count = provider.folderCounts[folder.id] ?? 0;
                    final isNew =
                        provider.folderHasNewVideos[folder.id] ?? false;
                    final fullPath = provider.folderSubtitles[folder.id] ?? '';
                    final cat = provider.folderCategories[folder.id] ??
                        FolderCategory.standard;

                    return InkWell(
                      onTap: () async {
                        await _dismissKeyboardIfOpen();
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          _smoothFadeRoute(FolderVideosScreen(
                            folder: folder,
                            folderPath: fullPath,
                          )),
                        );
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isNew
                                ? Colors.redAccent.withValues(alpha: 0.5)
                                : accent.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Icon(_iconForFolder(cat),
                                    color: accent, size: 28),
                                if (isNew) _buildRedNewBadge(),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${folder.name} ($count)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              fullPath,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 10.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: folders.length,
                itemBuilder: (context, index) {
                  final folder = folders[index];
                  final count = provider.folderCounts[folder.id] ?? 0;
                  final isNew = provider.folderHasNewVideos[folder.id] ?? false;
                  final fullPath = provider.folderSubtitles[folder.id] ?? '';
                  final cat = provider.folderCategories[folder.id] ??
                      FolderCategory.standard;

                  return InkWell(
                    onTap: () async {
                      await _dismissKeyboardIfOpen();
                      if (!context.mounted) return;
                      Navigator.push(
                        context,
                        _smoothFadeRoute(FolderVideosScreen(
                          folder: folder,
                          folderPath: fullPath,
                        )),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: textColor.withValues(alpha: 0.06),
                            width: 0.9,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(_iconForFolder(cat),
                                color: accent, size: 24),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        folder.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: textColor,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        '$count',
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (isNew) _buildRedNewBadge(),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  fullPath,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: subTextColor,
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right_rounded,
                              color: subTextColor, size: 20),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideosTab(
      MediaProvider provider, Color accent, Color cardColor) {
    final videos = provider.filteredVideos;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return KawlaniFastScrollbar(
      controller: _videosScrollController,
      totalItems: videos.length,
      child: NotificationListener<ScrollNotification>(
        onNotification: (scrollInfo) {
          if (scrollInfo.metrics.pixels >=
              scrollInfo.metrics.maxScrollExtent - 350) {
            provider.loadMoreVideos();
          }
          return false;
        },
        child: ListView.builder(
          controller: _videosScrollController,
          cacheExtent: 650,
          padding: const EdgeInsets.only(top: 4, bottom: 84, right: 16),
          itemCount: videos.length + (provider.hasMoreVideos ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= videos.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: KawlaniSnakeLoader(size: 36),
                ),
              );
            }

            final video = videos[index];
            final isNew = !provider.seenVideoIds.contains(video.id);
            final isSelected = _selectedVideoIds.contains(video.id);
            final savedMatch =
                provider.recentlyWatched.where((r) => r.id == video.id);
            final progress =
                savedMatch.isNotEmpty ? savedMatch.first.progress : 0.0;
            final cachedBytes = provider.assetFileSizes[video.id] ?? 0;

            return RepaintBoundary(
              child: InkWell(
                onTap: () {
                  if (_isSelectionMode) {
                    _toggleVideoSelection(video.id);
                  } else {
                    _openVideosList(context, provider, videos, index);
                  }
                },
                onLongPress: () {
                  if (!_isSelectionMode) {
                    _showVideoActionsSheet(context, provider, videos, index);
                  } else {
                    _toggleVideoSelection(video.id);
                  }
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? accent.withValues(alpha: 0.14)
                        : Colors.transparent,
                    border: Border(
                      bottom: BorderSide(
                        color: textColor.withValues(alpha: 0.06),
                        width: 0.9,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      if (_isSelectionMode)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Icon(
                            isSelected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: isSelected ? accent : subTextColor,
                          ),
                        ),
                      _buildVideoThumbnailBox(
                        provider: provider,
                        videoId: video.id,
                        durationText: _formatDuration(video.duration),
                        progress: progress,
                        accent: accent,
                        isNew: isNew,
                        entity: video,
                        width: 124,
                        height: 70,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              video.title ?? 'Untitled Video',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                                height: 1.32,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    _qualityBadge(video.width, video.height),
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  cachedBytes > 0
                                      ? _formatBytes(cachedBytes)
                                      : '${video.width}x${video.height}',
                                  style: TextStyle(
                                      color: subTextColor, fontSize: 11.5),
                                ),
                                if (progress > 0) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    '• ${(progress * 100).round()}%',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (!_isSelectionMode)
                        IconButton(
                          icon: Icon(Icons.more_vert_rounded,
                              color: subTextColor, size: 20),
                          onPressed: () => _showVideoActionsSheet(
                              context, provider, videos, index),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMusicTab(
      MediaProvider provider, Color accent, Color cardColor) {
    final audios = provider.filteredAudios;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return KawlaniFastScrollbar(
      controller: _musicScrollController,
      totalItems: audios.length,
      child: ListView.builder(
        controller: _musicScrollController,
        cacheExtent: 600,
        padding: const EdgeInsets.only(top: 4, bottom: 84, right: 16),
        itemCount: audios.length,
        itemBuilder: (context, index) {
          final audio = audios[index];
          final artBytes = provider.thumbnailCache[audio.id];
          if (artBytes == null) {
            // ignore: unawaited_futures
            provider.getThumbnailByIdOrEntity(
                videoId: audio.id, entity: audio);
          }

          return RepaintBoundary(
            child: InkWell(
              onTap: () => _openAudiosList(context, provider, audios, index),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: textColor.withValues(alpha: 0.06),
                      width: 0.9,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 48,
                        height: 48,
                        color: accent.withValues(alpha: 0.14),
                        child: artBytes != null
                            ? Image.memory(
                                artBytes,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              )
                            : Image(
                                image: AssetEntityImageProvider(
                                  audio,
                                  isOriginal: false,
                                  thumbnailSize: const ThumbnailSize(160, 160),
                                ),
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) => Icon(
                                    Icons.music_note_rounded,
                                    color: accent),
                              ),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            audio.title ?? 'Audio Track',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _formatDuration(audio.duration),
                            style:
                                TextStyle(color: subTextColor, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.play_arrow_rounded, color: accent),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DeviceFileExplorerView extends StatefulWidget {
  final Directory initialDir;
  const _DeviceFileExplorerView({required this.initialDir});

  @override
  State<_DeviceFileExplorerView> createState() =>
      _DeviceFileExplorerViewState();
}

class _DeviceFileExplorerViewState extends State<_DeviceFileExplorerView> {
  late Directory _currentDir;
  List<FileSystemEntity> _entries = [];
  String? _explorerError;
  bool _loading = true;

  static const _mediaExtensions = {
    '.mp4',
    '.mkv',
    '.avi',
    '.mov',
    '.webm',
    '.3gp',
    '.m4v',
    '.mp3',
    '.m4a',
    '.wav',
    '.aac',
    '.ogg',
    '.flac',
  };

  @override
  void initState() {
    super.initState();
    _currentDir = widget.initialDir;
    _loadDirectory(_currentDir);
  }

  bool _isMediaFile(String path) {
    final lower = path.toLowerCase();
    return _mediaExtensions.any((ext) => lower.endsWith(ext));
  }

  Future<void> _loadDirectory(Directory dir) async {
    setState(() {
      _loading = true;
      _explorerError = null;
      _currentDir = dir;
    });

    try {
      final list = await dir.list(followLinks: false).toList();
      final filtered = list.where((e) {
        if (e is Directory) return true;
        if (e is File) return _isMediaFile(e.path);
        return false;
      }).toList();

      filtered.sort((a, b) {
        if (a is Directory && b is File) return -1;
        if (a is File && b is Directory) return 1;
        return a.path.toLowerCase().compareTo(b.path.toLowerCase());
      });

      if (mounted) {
        setState(() {
          _entries = filtered;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _explorerError = 'DIRECTORY READ ERROR (${dir.path}):\n$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;
    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_upward_rounded, color: accent),
                    onPressed: () {
                      final parent = _currentDir.parent;
                      if (parent.path != _currentDir.path) {
                        _loadDirectory(parent);
                      }
                    },
                  ),
                  Expanded(
                    child: Text(
                      _currentDir.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: textColor),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: KawlaniSnakeLoader(size: 46))
                  : _explorerError != null
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(
                            _explorerError!,
                            style: const TextStyle(
                                color: Colors.redAccent, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.all(12),
                          itemCount: _entries.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final entity = _entries[idx];
                            final name =
                                entity.path.split(Platform.pathSeparator).last;
                            if (entity is Directory) {
                              return ListTile(
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                leading:
                                    Icon(Icons.folder_rounded, color: accent),
                                title: Text(name,
                                    style: TextStyle(color: textColor)),
                                trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.grey),
                                onTap: () => _loadDirectory(entity),
                              );
                            }
                            return ListTile(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              leading: const Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: Color(0xFFEAB308)),
                              title: Text(name,
                                  style: TextStyle(color: textColor)),
                              onTap: () {
                                Navigator.pop(ctx);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlayerScreen(
                                      filePath: entity.path,
                                      title: name,
                                      mediaId: entity.path,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}