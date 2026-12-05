import 'dart:io';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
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

  Future<void> _openFileExplorerSheet(BuildContext context) async {
    try {
      final roots = <Directory>[];
      final externalDir = await getExternalStorageDirectory();
      if (externalDir != null) {
        // الصعود إلى جذر التخزين الخارجي إن أمكن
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
        backgroundColor: const Color(0xFF121715),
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
                      color: const Color(0xFF10B981),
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
            if (_currentTab == 0) ...[
              IconButton(
                icon: Icon(provider.isGridView
                    ? Icons.view_list_rounded
                    : Icons.grid_view_rounded),
                onPressed: provider.toggleGridView,
              ),
              IconButton(
                icon: const Icon(Icons.sort_rounded),
                onPressed: provider.toggleSort,
              ),
            ],
          ],
        ],
      ),
      body: _buildBody(provider),
      floatingActionButton:
          (_currentTab != 3 && provider.recentlyWatched.isNotEmpty)
              ? FloatingActionButton(
                  backgroundColor: const Color(0xFF10B981),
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
        backgroundColor: const Color(0xFF131917),
        indicatorColor: const Color(0xFF10B981).withValues(alpha: 0.2),
        selectedIndex: _currentTab,
        onDestinationSelected: (idx) => setState(() => _currentTab = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded, color: Color(0xFF10B981)),
            label: 'Folders',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon:
                Icon(Icons.video_library_rounded, color: Color(0xFF10B981)),
            label: 'Videos',
          ),
          NavigationDestination(
            icon: Icon(Icons.music_note_outlined),
            selectedIcon:
                Icon(Icons.music_note_rounded, color: Color(0xFF10B981)),
            label: 'Music',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon:
                Icon(Icons.settings_rounded, color: Color(0xFF10B981)),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  Widget _buildNewBadge() {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981),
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

  Widget _buildBody(MediaProvider provider) {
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
              const CircularProgressIndicator(color: Color(0xFF10B981)),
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
                      backgroundColor: const Color(0xFF10B981),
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

    if (_currentTab == 0) return _buildFoldersTab(provider);
    if (_currentTab == 1) return _buildVideosTab(provider);
    return _buildMusicTab(provider);
  }

  Widget _buildFoldersTab(MediaProvider provider) {
    final folders = provider.filteredFolders;

    return RefreshIndicator(
      color: const Color(0xFF10B981),
      onRefresh: provider.loadMedia,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: provider.recentlyWatched.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = provider.recentlyWatched[index];
                  final percent = (item.progress * 100).round();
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
                      width: 195,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151B19),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.play_circle_outline_rounded,
                                  color: Color(0xFF10B981), size: 20),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '$percent%',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: item.progress,
                                  minHeight: 4,
                                  backgroundColor: Colors.white12,
                                  valueColor: const AlwaysStoppedAnimation(
                                      Color(0xFF10B981)),
                                ),
                              ),
                            ],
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
                icon: const Icon(Icons.folder_open_rounded,
                    color: Color(0xFF10B981), size: 16),
                label: const Text(
                  'Browse Hidden/All Folders',
                  style: TextStyle(color: Color(0xFF10B981), fontSize: 12),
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
                      color: const Color(0xFF151B19),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isNew
                            ? const Color(0xFF10B981).withValues(alpha: 0.5)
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
                            const Icon(Icons.folder_rounded,
                                color: Color(0xFF10B981), size: 34),
                            if (isNew) _buildNewBadge(),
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
                      color: const Color(0xFF151B19),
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
                          child: const Icon(Icons.folder_rounded,
                              color: Color(0xFF10B981), size: 30),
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
                                  if (isNew) _buildNewBadge(),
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

  Widget _buildVideosTab(MediaProvider provider) {
    final videos = provider.filteredVideos;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: videos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final video = videos[index];
        final isNew = !provider.seenVideoIds.contains(video.id);
        return InkWell(
          onTap: () => _openVideosList(context, provider, videos, index),
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              Container(
                width: 120,
                height: 68,
                decoration: BoxDecoration(
                  color: const Color(0xFF151B19),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white10),
                ),
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    const Center(
                      child: Icon(Icons.play_circle_fill_rounded,
                          color: Color(0xFF10B981), size: 32),
                    ),
                    Container(
                      margin: const EdgeInsets.all(4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _formatDuration(video.duration),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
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
                        if (isNew) _buildNewBadge(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${video.width}x${video.height}',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMusicTab(MediaProvider provider) {
    final audios = provider.filteredAudios;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: audios.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final audio = audios[index];
        return ListTile(
          onTap: () => _openSingleAudio(context, provider, audio),
          tileColor: const Color(0xFF151B19),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.music_note_rounded,
                color: Color(0xFF10B981)),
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
          trailing: const Icon(Icons.play_arrow_rounded,
              color: Color(0xFF10B981)),
        );
      },
    );
  }
}

class _DeviceFileExplorerView extends StatefulWidget {
  final Directory initialDir;
  const _DeviceFileExplorerView({required this.initialDir});

  @override
  State<_DeviceFileExplorerView> createState() => _DeviceFileExplorerViewState();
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
                    icon: const Icon(Icons.arrow_upward_rounded,
                        color: Color(0xFF10B981)),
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
                  ? const Center(
                      child: CircularProgressIndicator(
                          color: Color(0xFF10B981)),
                    )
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
                            final name = entity.path.split(Platform.pathSeparator).last;
                            if (entity is Directory) {
                              return ListTile(
                                tileColor: const Color(0xFF18201D),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                leading: const Icon(Icons.folder_rounded,
                                    color: Color(0xFF10B981)),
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
                              tileColor: const Color(0xFF151B19),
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