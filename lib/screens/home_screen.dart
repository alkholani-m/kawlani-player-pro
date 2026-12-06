import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import '../main.dart';
import '../providers/media_provider.dart';
import 'folder_videos_screen.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentTab = 0;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  Timer? _autoGreetingTimer;
  int _motivationTick = 0;

  @override
  void initState() {
    super.initState();
    _autoGreetingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) {
        setState(() => _motivationTick++);
      }
    });
  }

  @override
  void dispose() {
    _autoGreetingTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  bool _isNearPrayerTime(DateTime now) {
    final totalMinutes = now.hour * 60 + now.minute;
    // نوافذ أوقات الصلوات الخمس التقريبية (قبل الأذان بـ 10 دقائق وحتى 25 دقيقة بعده)
    const prayerWindows = <(int, int)>[
      (4 * 60 + 40, 5 * 60 + 25),   // الفجر
      (11 * 60 + 50, 12 * 60 + 35), // الظهر
      (15 * 60 + 10, 15 * 60 + 50), // العصر
      (17 * 60 + 40, 18 * 60 + 20), // المغرب
      (19 * 60 + 0, 19 * 60 + 45),  // العشاء
    ];
    for (final window in prayerWindows) {
      if (totalMinutes >= window.$1 && totalMinutes <= window.$2) {
        return true;
      }
    }
    return false;
  }

  Widget _buildSmartGreetingBanner(Color accent, Color cardColor) {
    return ValueListenableBuilder<String>(
      valueListenable: AppThemeController.userName,
      builder: (context, savedName, _) {
        final now = DateTime.now();
        final hasName = savedName.isNotEmpty;
        final callName = hasName ? ' يا $savedName' : '';
        final directName = hasName ? ' $savedName' : '';

        final quotes = <String>[
          'كيف الحال$callName؟',
          'إذا لم تنهض اليوم لن تنهض غداً',
          'هل تريد تحقيق أحلامك؟ قم الآن',
          'اسعَ الآن، فالنجاح ينتظر خطوتك الأولى',
        ];
        final activeQuote = quotes[_motivationTick % quotes.length];

        late final String headline;
        late final String subline;
        late final IconData icon;

        final totalMinutes = now.hour * 60 + now.minute;
        final isAfterMidnight = totalMinutes >= 0 && totalMinutes < (4 * 60 + 40);
        final isMorning = now.hour >= 5 && now.hour < 12;
        final isFridayDaytime =
            now.weekday == DateTime.friday && now.hour >= 6 && now.hour < 18;

        if (_isNearPrayerTime(now)) {
          headline = 'لا يلهيك المسلسلات عن الصلاة$callName';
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
          headline = 'صباح الخير$directName';
          subline = activeQuote;
          icon = Icons.wb_sunny_rounded;
        } else {
          headline = 'مساء الخير$directName';
          subline = activeQuote;
          icon = Icons.nights_stay_rounded;
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [
                accent.withValues(alpha: 0.16),
                cardColor,
              ],
            ),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headline,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: Text(
                          subline,
                          key: ValueKey<String>(subline),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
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
  }

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _openVideosList(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> entities,
    int startIndex,
  ) async {
    try {
      final target = entities[startIndex];
      await provider.markVideoAsSeen(target.id);
      final targetFile = await target.file;
      if (targetFile == null) {
        globalCrashNotifier.value =
            'FILE NULL ERROR: Could not resolve file for ${target.title} (${target.id})';
        return;
      }

      final queue = <PlayerQueueItem>[];
      for (final item in entities) {
        final f = await item.file;
        if (f != null) {
          queue.add(
            PlayerQueueItem(
              id: item.id,
              title: item.title ?? 'Video',
              filePath: f.path,
            ),
          );
        }
      }

      final resolvedIndex = queue.indexWhere((q) => q.id == target.id);
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            filePath: targetFile.path,
            title: target.title ?? 'Media',
            mediaId: target.id,
            playlist: queue,
            initialIndex: resolvedIndex >= 0 ? resolvedIndex : 0,
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN VIDEO QUEUE ERROR:\n$e\n\n$st';
    }
  }

  Future<void> _openSingleAudio(
    BuildContext context,
    MediaProvider provider,
    AssetEntity audio,
  ) async {
    try {
      await provider.markVideoAsSeen(audio.id);
      final file = await audio.file;
      if (file == null) {
        globalCrashNotifier.value =
            'AUDIO FILE NULL ERROR: Could not resolve file for ${audio.title} (${audio.id})';
        return;
      }
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            filePath: file.path,
            title: audio.title ?? 'Audio Track',
            mediaId: audio.id,
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN AUDIO ERROR:\n$e\n\n$st';
    }
  }

  void _showSortMenu(BuildContext context, MediaProvider provider) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.activeTheme.value.surfaceColor;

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
                const Text(
                  'Sort By',
                  style: TextStyle(
                    color: Colors.white,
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
    return ListTile(
      leading: Icon(icon, color: isSelected ? accent : Colors.white60),
      title: Text(
        label,
        style: TextStyle(
          color: isSelected ? Colors.white : Colors.white70,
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

  Future<void> _showVideoActionsSheet(
    BuildContext context,
    MediaProvider provider,
    List<AssetEntity> list,
    int index,
  ) async {
    final video = list[index];
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.activeTheme.value.surfaceColor;

    File? resolvedFile;
    int sizeBytes = 0;
    try {
      resolvedFile = await video.file;
      if (resolvedFile != null && await resolvedFile.exists()) {
        sizeBytes = await resolvedFile.length();
      }
    } catch (e) {
      globalCrashNotifier.value = 'READ VIDEO PROPERTIES ERROR:\n$e';
    }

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
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.play_circle_fill_rounded, color: accent),
                  title: const Text('Play Video',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openVideosList(context, provider, list, index);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.drive_file_rename_outline_rounded,
                      color: accent),
                  title: const Text('Rename File',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (resolvedFile != null) {
                      _showRenameDialog(context, provider, resolvedFile);
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.info_outline_rounded, color: accent),
                  title: const Text('Properties & Path',
                      style: TextStyle(color: Colors.white)),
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
                  leading: Icon(Icons.copy_rounded, color: accent),
                  title: const Text('Copy File Path',
                      style: TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (resolvedFile != null) {
                      Clipboard.setData(ClipboardData(text: resolvedFile.path));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('File path copied')),
                      );
                    }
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
    File file,
  ) {
    final oldName = file.path.split(Platform.pathSeparator).last;
    final controller = TextEditingController(text: oldName);
    final accent = AppThemeController.activeTheme.value.primaryColor;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
        title: const Text('Rename File', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Enter new file name',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white60)),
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
                if (ctx.mounted) Navigator.pop(ctx);
                await provider.loadMedia();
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
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
        title: const Text('Media Properties',
            style: TextStyle(color: Colors.white)),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: const TextStyle(
                color: Colors.white60,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFileExplorerSheet(BuildContext context) async {
    try {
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

      if (roots.isEmpty) {
        globalCrashNotifier.value =
            'FILE EXPLORER ERROR: No accessible storage root directories found.';
        return;
      }

      if (!context.mounted) return;
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => _DeviceFileExplorerView(initialDir: roots.first),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'FILE EXPLORER INIT ERROR:\n$e\n\n$st';
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MediaProvider>();
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.activeTheme.value.surfaceColor;

    return Scaffold(
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Search videos, folders, music...',
                  hintStyle: TextStyle(color: Colors.white54),
                  border: InputBorder.none,
                ),
                onChanged: provider.setSearchQuery,
              )
            : Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.play_arrow_rounded,
                        color: Colors.black, size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'KAWLANI',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFEAB308)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'PRO',
                      style: TextStyle(
                        color: Color(0xFFEAB308),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
        actions: [
          if (_currentTab != 3) ...[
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
            IconButton(
              tooltip: 'Sort By (Date / Name / Size)',
              icon: const Icon(Icons.sort_rounded),
              onPressed: () => _showSortMenu(context, provider),
            ),
            if (_currentTab == 0)
              IconButton(
                icon: Icon(provider.isGridView
                    ? Icons.view_list_rounded
                    : Icons.grid_view_rounded),
                onPressed: provider.toggleGridView,
              ),
          ],
        ],
      ),
      body: _buildBody(provider, accent, cardColor),
      floatingActionButton:
          (_currentTab != 3 && provider.recentlyWatched.isNotEmpty)
              ? FloatingActionButton(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  onPressed: () {
                    final last = provider.recentlyWatched.first;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PlayerScreen(
                          filePath: last.path,
                          title: last.title,
                          mediaId: last.id,
                        ),
                      ),
                    );
                  },
                  child: const Icon(Icons.play_arrow_rounded, size: 32),
                )
              : null,
      bottomNavigationBar: NavigationBar(
        backgroundColor: cardColor,
        indicatorColor: accent.withValues(alpha: 0.2),
        selectedIndex: _currentTab,
        onDestinationSelected: (idx) => setState(() => _currentTab = idx),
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
    );
  }

  Widget _buildNewBadge(Color accent) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(5),
      ),
      child: const Text(
        'NEW',
        style: TextStyle(
          color: Colors.black,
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
    AssetEntity? entity,
    double width = 122,
    double height = 70,
  }) {
    final Uint8List? cachedBytes = provider.thumbnailCache[videoId];
    if (cachedBytes == null && entity != null) {
      // ignore: unawaited_futures
      provider.getThumbnailForEntity(entity);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: width,
        height: height,
        color: Colors.black54,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cachedBytes != null)
              Image.memory(
                cachedBytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              )
            else
              Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  color: accent,
                  size: 32,
                ),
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
              CircularProgressIndicator(color: accent),
              const SizedBox(height: 16),
              Text(
                provider.diagnosticLog,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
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
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: errText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('Error copied to clipboard')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy Error'),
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

    return RefreshIndicator(
      color: accent,
      onRefresh: provider.loadMedia,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSmartGreetingBanner(accent, cardColor),
          if (provider.recentlyWatched.isNotEmpty) ...[
            const Row(
              children: [
                Icon(Icons.history_rounded, color: Color(0xFFEAB308), size: 18),
                SizedBox(width: 8),
                Text(
                  'Recently Watched',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 118,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: provider.recentlyWatched.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = provider.recentlyWatched[index];
                  final matchingEntity = provider.allVideos
                      .where((v) => v.id == item.id)
                      .firstOrNull;
                  return InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlayerScreen(
                            filePath: item.path,
                            title: item.title,
                            mediaId: item.id,
                          ),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 162,
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border:
                            Border.all(color: accent.withValues(alpha: 0.3)),
                      ),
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
                            width: 162,
                            height: 82,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${folders.length} Folders',
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton.icon(
                onPressed: () => _openFileExplorerSheet(context),
                icon: Icon(Icons.folder_open_rounded, color: accent, size: 16),
                label: Text(
                  'File Explorer',
                  style: TextStyle(color: accent, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (provider.isGridView)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: folders.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.3,
              ),
              itemBuilder: (context, index) {
                final folder = folders[index];
                final count = provider.folderCounts[folder.id] ?? 0;
                final isNew = provider.folderHasNewVideos[folder.id] ?? false;
                return InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FolderVideosScreen(folder: folder),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isNew
                            ? accent.withValues(alpha: 0.5)
                            : Colors.white10,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Icon(Icons.folder_rounded, color: accent, size: 34),
                            if (isNew) _buildNewBadge(accent),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          folder.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$count videos',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: folders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final folder = folders[index];
                final count = provider.folderCounts[folder.id] ?? 0;
                final isNew = provider.folderHasNewVideos[folder.id] ?? false;
                return InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FolderVideosScreen(folder: folder),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.folder_rounded,
                              color: accent, size: 30),
                        ),
                        const SizedBox(width: 14),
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
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  if (isNew) _buildNewBadge(accent),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$count videos',
                                style: const TextStyle(
                                    color: Colors.white54, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded,
                            color: Colors.white38),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildVideosTab(
      MediaProvider provider, Color accent, Color cardColor) {
    final videos = provider.filteredVideos;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: videos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final video = videos[index];
        final isNew = !provider.seenVideoIds.contains(video.id);
        final savedMatch =
            provider.recentlyWatched.where((r) => r.id == video.id);
        final progress =
            savedMatch.isNotEmpty ? savedMatch.first.progress : 0.0;

        return InkWell(
          onTap: () => _openVideosList(context, provider, videos, index),
          onLongPress: () =>
              _showVideoActionsSheet(context, provider, videos, index),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isNew ? accent.withValues(alpha: 0.4) : Colors.white10,
              ),
            ),
            child: Row(
              children: [
                _buildVideoThumbnailBox(
                  provider: provider,
                  videoId: video.id,
                  durationText: _formatDuration(video.duration),
                  progress: progress,
                  accent: accent,
                  entity: video,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              video.title ?? 'Untitled Video',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isNew) _buildNewBadge(accent),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${video.width}x${video.height}',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded,
                      color: Colors.white60),
                  onPressed: () =>
                      _showVideoActionsSheet(context, provider, videos, index),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMusicTab(
      MediaProvider provider, Color accent, Color cardColor) {
    final audios = provider.filteredAudios;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: audios.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final audio = audios[index];
        return ListTile(
          onTap: () => _openSingleAudio(context, provider, audio),
          tileColor: cardColor,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.music_note_rounded, color: accent),
          ),
          title: Text(
            audio.title ?? 'Audio Track',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          subtitle: Text(
            _formatDuration(audio.duration),
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          trailing: Icon(Icons.play_arrow_rounded, color: accent),
        );
      },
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: accent))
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
                                tileColor: Colors.black26,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                leading: Icon(Icons.folder_rounded,
                                    color: accent),
                                title: Text(name,
                                    style:
                                        const TextStyle(color: Colors.white)),
                                trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.white38),
                                onTap: () => _loadDirectory(entity),
                              );
                            }
                            return ListTile(
                              tileColor: Colors.black38,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              leading: const Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: Color(0xFFEAB308)),
                              title: Text(name,
                                  style: const TextStyle(color: Colors.white)),
                              subtitle: Text(entity.path,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white38, fontSize: 11)),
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