import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../main.dart';
import '../../models/media_models.dart';
import '../../providers/media_provider.dart';
import '../../widgets/kawlani_fast_scrollbar.dart';
import '../../widgets/kawlani_snake_widgets.dart';
import '../audio/audio_player_screen.dart';
import '../player/player_screen.dart';

class FolderVideosScreen extends StatefulWidget {
  final AssetPathEntity folder;
  final String folderPath;

  const FolderVideosScreen({
    super.key,
    required this.folder,
    this.folderPath = '',
  });

  @override
  State<FolderVideosScreen> createState() => _FolderVideosScreenState();
}

class _FolderVideosScreenState extends State<FolderVideosScreen> {
  static const _shareChannel =
      MethodChannel('com.alkawlani.kawlani_player/share');

  final ScrollController _folderScrollController = ScrollController();
  List<AssetEntity> _videos = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isOpeningVideo = false;
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = <String>{};

  int _totalCount = 0;
  int _currentPage = 0;
  static const int _pageSize = 80;

  String? _errorText;
  MediaSortOption _localSortOption = MediaSortOption.date;
  bool _localSortAsc = false;

  bool get _hasMore => _videos.length < _totalCount;

  @override
  void initState() {
    super.initState();
    _loadFolderVideos();
  }

  @override
  void dispose() {
    _folderScrollController.dispose();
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

  void _exitSelection() {
    setState(() {
      _isSelectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _loadFolderVideos() async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      _totalCount = await widget.folder.assetCountAsync;
      _currentPage = 0;
      final list = await widget.folder.getAssetListPaged(
        page: 0,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        _videos = list;
        _isLoading = false;
      });
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _errorText = 'FOLDER VIDEOS ERROR (${widget.folder.name}):\n$e\n\n$st';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreFolderVideos() async {
    if (_isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);
    try {
      _currentPage++;
      final nextBatch = await widget.folder.getAssetListPaged(
        page: _currentPage,
        size: _pageSize,
      );
      if (mounted && nextBatch.isNotEmpty) {
        setState(() {
          _videos.addAll(nextBatch);
        });
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  List<AssetEntity> get _sortedVideos {
    final list = List<AssetEntity>.from(_videos);
    list.sort((a, b) {
      switch (_localSortOption) {
        case MediaSortOption.name:
          final ta = (a.title ?? '').toLowerCase();
          final tb = (b.title ?? '').toLowerCase();
          return _localSortAsc ? ta.compareTo(tb) : tb.compareTo(ta);
        case MediaSortOption.size:
          final sa = a.width * a.height * a.duration;
          final sb = b.width * b.height * b.duration;
          return _localSortAsc ? sa.compareTo(sb) : sb.compareTo(sa);
        case MediaSortOption.date:
          final da = a.createDateSecond ?? 0;
          final db = b.createDateSecond ?? 0;
          return _localSortAsc ? da.compareTo(db) : db.compareTo(da);
      }
    });
    return list;
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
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

  void _showFolderSortMenu(Color accent, Color cardColor) {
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
                  'Sort Videos By',
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                _buildSortTile(ctx, MediaSortOption.date,
                    Icons.access_time_rounded, 'Date Added', accent),
                _buildSortTile(ctx, MediaSortOption.name,
                    Icons.sort_by_alpha_rounded, 'Name (A - Z)', accent),
                _buildSortTile(ctx, MediaSortOption.size,
                    Icons.sd_storage_rounded, 'File Size', accent),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSortTile(
    BuildContext ctx,
    MediaSortOption option,
    IconData icon,
    String label,
    Color accent,
  ) {
    final selected = _localSortOption == option;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    return ListTile(
      leading: Icon(icon, color: selected ? accent : subTextColor),
      title: Text(
        label,
        style: TextStyle(
          color: selected ? textColor : subTextColor,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      trailing: selected
          ? Icon(
              _localSortAsc
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              color: accent,
            )
          : null,
      onTap: () {
        setState(() {
          if (_localSortOption == option) {
            _localSortAsc = !_localSortAsc;
          } else {
            _localSortOption = option;
            _localSortAsc = option == MediaSortOption.name;
          }
        });
        Navigator.pop(ctx);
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

  Future<void> _openVideoAt(
    List<AssetEntity> list,
    int index, {
    bool asBackgroundAudio = false,
  }) async {
    if (_isOpeningVideo) return;
    _isOpeningVideo = true;
    try {
      final provider = context.read<MediaProvider>();
      final target = list[index];
      // ignore: unawaited_futures
      provider.markVideoAsSeen(target.id, folderId: widget.folder.id);

      final targetPath = await provider.resolveEntityPathFast(target);
      if (targetPath == null || targetPath.isEmpty) return;

      if (asBackgroundAudio) {
        final lazyQueue = list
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

        if (!mounted) return;
        await Navigator.push(
          context,
          _smoothFadeRoute(
            AudioPlayerScreen(
              filePath: targetPath,
              title: target.title ?? 'Video Audio',
              mediaId: target.id,
              playlist: lazyQueue,
              initialIndex: index,
              initialThumbnail: provider.thumbnailCache[target.id],
            ),
          ),
        );
        return;
      }

      final lazyQueue = list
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

      if (!mounted) return;
      await Navigator.push(
        context,
        _smoothFadeRoute(
          PlayerScreen(
            filePath: targetPath,
            title: target.title ?? 'Video',
            mediaId: target.id,
            playlist: lazyQueue,
            initialIndex: index,
            initialWidth: target.width,
            initialHeight: target.height,
            initialThumbnail: provider.thumbnailCache[target.id],
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN FOLDER VIDEO ERROR:\n$e\n\n$st';
    } finally {
      _isOpeningVideo = false;
    }
  }

  Future<void> _confirmAndDelete(List<AssetEntity> targets) async {
    if (targets.isEmpty) return;
    final provider = context.read<MediaProvider>();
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
          'Selected files will be permanently deleted from your phone.',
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
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await provider.deleteMediaAssets(targets);
      if (ok && mounted) {
        setState(() {
          for (final t in targets) {
            _videos.removeWhere((v) => v.id == t.id);
          }
        });
        _exitSelection();
      }
    }
  }

  Future<void> _showBatchMenu(List<AssetEntity> sortedList) async {
    final selected =
        sortedList.where((v) => _selectedIds.contains(v.id)).toList();
    if (selected.isEmpty) return;

    final provider = context.read<MediaProvider>();
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Selected: ${selected.length} videos',
                style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 15),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: Icon(Icons.share_rounded, color: accent),
                title: Text('Share Selected (${selected.length})',
                    style: TextStyle(color: textColor)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await provider.shareMultipleAssets(selected);
                },
              ),
              ListTile(
                leading: Icon(Icons.info_outline_rounded, color: accent),
                title: Text('Properties & Total Size',
                    style: TextStyle(color: textColor)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final totalBytes =
                      await provider.calculateTotalSizeBytes(selected);
                  final totalSec =
                      selected.fold<int>(0, (s, e) => s + e.duration);
                  if (!mounted) return;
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
                          Text('Count: ${selected.length} videos',
                              style: TextStyle(color: textColor)),
                          const SizedBox(height: 6),
                          Text('Total Size: ${_formatBytes(totalBytes)}',
                              style: TextStyle(color: textColor)),
                          const SizedBox(height: 6),
                          Text('Total Duration: ${_formatDuration(totalSec)}',
                              style: TextStyle(color: textColor)),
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
                  _confirmAndDelete(selected);
                },
              ),
            ],
          ),
        ),
      ),
    );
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

  Future<void> _showFolderVideoOptions(
    BuildContext context,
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
                    _openVideoAt(list, index);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.headphones_rounded, color: accent),
                  title: Text('Play as Background Audio',
                      style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openVideoAt(list, index, asBackgroundAudio: true);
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
                      _renameFile(context, resolvedFile, mediaId: video.id);
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.info_outline_rounded, color: accent),
                  title: Text('Properties & Path',
                      style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    showDialog(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        backgroundColor: cardColor,
                        title: Text('Video Properties',
                            style: TextStyle(color: textColor)),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Name: ${video.title ?? "Video"}',
                                style:
                                    TextStyle(color: textColor, fontSize: 12)),
                            const SizedBox(height: 6),
                            Text('Resolution: ${video.width}x${video.height}',
                                style:
                                    TextStyle(color: textColor, fontSize: 12)),
                            const SizedBox(height: 6),
                            Text(
                                'Size: ${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB',
                                style:
                                    TextStyle(color: textColor, fontSize: 12)),
                            const SizedBox(height: 6),
                            Text('Path: ${resolvedFile?.path ?? "Unknown"}',
                                style:
                                    TextStyle(color: textColor, fontSize: 12)),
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
                  title: const Text('Delete Video',
                      style: TextStyle(color: Colors.redAccent)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmAndDelete([video]);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _renameFile(BuildContext context, File file, {String? mediaId}) {
    final oldName = file.path.split(Platform.pathSeparator).last;
    final controller = TextEditingController(text: oldName);
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;
    final provider = context.read<MediaProvider>();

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
                await _loadFolderVideos();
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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MediaProvider>();
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    final sortedList = _sortedVideos;
    final displayPath = widget.folderPath.isNotEmpty
        ? widget.folderPath
        : (provider.folderSubtitles[widget.folder.id] ?? '');

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          leading: _isSelectionMode
              ? IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _exitSelection,
                )
              : null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isSelectionMode
                    ? 'Selected ${_selectedIds.length}'
                    : widget.folder.name,
                style:
                    TextStyle(color: textColor, fontWeight: FontWeight.bold),
              ),
              if (displayPath.isNotEmpty && !_isSelectionMode)
                Text(
                  displayPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: subTextColor,
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.normal,
                  ),
                ),
            ],
          ),
          actions: [
            if (_isSelectionMode) ...[
              IconButton(
                tooltip: 'Select All',
                icon: const Icon(Icons.select_all_rounded),
                onPressed: () {
                  setState(() {
                    if (_selectedIds.length == sortedList.length) {
                      _selectedIds.clear();
                      _isSelectionMode = false;
                    } else {
                      _selectedIds.addAll(sortedList.map((v) => v.id));
                    }
                  });
                },
              ),
              IconButton(
                tooltip: 'Selection Options',
                icon: Icon(Icons.more_vert_rounded, color: accent),
                onPressed: () => _showBatchMenu(sortedList),
              ),
            ] else ...[
              IconButton(
                tooltip: 'Multi-Select',
                icon: const Icon(Icons.check_circle_outline_rounded),
                onPressed: () {
                  setState(() {
                    _isSelectionMode = true;
                    _selectedIds.clear();
                  });
                },
              ),
              IconButton(
                tooltip: 'Sort By (Date / Name / Size)',
                icon: const Icon(Icons.sort_rounded),
                onPressed: () => _showFolderSortMenu(
                    accent, AppThemeController.effectiveSurface),
              ),
            ],
          ],
        ),
        body: _isLoading
            ? const Center(child: KawlaniSnakeLoader(size: 58))
            : _errorText != null
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      _errorText!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 12),
                    ),
                  )
                : sortedList.isEmpty
                    ? Center(
                        child: Text('No videos in this folder',
                            style: TextStyle(color: subTextColor)),
                      )
                    : KawlaniFastScrollbar(
                        controller: _folderScrollController,
                        totalItems: sortedList.length,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (scrollInfo) {
                            if (scrollInfo.metrics.pixels >=
                                scrollInfo.metrics.maxScrollExtent - 350) {
                              _loadMoreFolderVideos();
                            }
                            return false;
                          },
                          child: ListView.builder(
                            controller: _folderScrollController,
                            padding: const EdgeInsets.only(
                                top: 4, bottom: 24, right: 16),
                            itemCount: sortedList.length + (_hasMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index >= sortedList.length) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: KawlaniSnakeLoader(size: 36),
                                  ),
                                );
                              }

                              final video = sortedList[index];
                              final isNew =
                                  !provider.seenVideoIds.contains(video.id);
                              final isSelected =
                                  _selectedIds.contains(video.id);
                              final savedMatch = provider.recentlyWatched
                                  .where((r) => r.id == video.id);
                              final progress = savedMatch.isNotEmpty
                                  ? savedMatch.first.progress
                                  : 0.0;
                              final midBytes =
                                  provider.thumbnailCache[video.id];
                              if (midBytes == null) {
                                // ignore: unawaited_futures
                                provider.getThumbnailByIdOrEntity(
                                    videoId: video.id, entity: video);
                              }

                              return RepaintBoundary(
                                child: InkWell(
                                  onTap: () {
                                    if (_isSelectionMode) {
                                      _toggleSelect(video.id);
                                    } else {
                                      _openVideoAt(sortedList, index);
                                    }
                                  },
                                  onLongPress: () {
                                    if (_isSelectionMode) {
                                      _toggleSelect(video.id);
                                    } else {
                                      _showFolderVideoOptions(
                                          context, sortedList, index);
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? accent.withValues(alpha: 0.14)
                                          : Colors.transparent,
                                      border: Border(
                                        bottom: BorderSide(
                                          color: textColor.withValues(
                                              alpha: 0.06),
                                          width: 0.9,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        if (_isSelectionMode)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                right: 10),
                                            child: Icon(
                                              isSelected
                                                  ? Icons.check_circle_rounded
                                                  : Icons
                                                      .radio_button_unchecked_rounded,
                                              color: isSelected
                                                  ? accent
                                                  : subTextColor,
                                            ),
                                          ),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          child: Container(
                                            width: 124,
                                            height: 70,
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
                                                else
                                                  Image(
                                                    image:
                                                        AssetEntityImageProvider(
                                                      video,
                                                      isOriginal: false,
                                                      thumbnailSize:
                                                          const ThumbnailSize(
                                                              320, 190),
                                                    ),
                                                    fit: BoxFit.cover,
                                                    gaplessPlayback: true,
                                                    errorBuilder:
                                                        (_, __, ___) => Center(
                                                      child: Icon(
                                                        Icons
                                                            .play_circle_fill_rounded,
                                                        color: accent,
                                                        size: 30,
                                                      ),
                                                    ),
                                                  ),
                                                if (isNew)
                                                  Positioned(
                                                    top: 5,
                                                    left: 5,
                                                    child: Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 5,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                            0xFFEF4444),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                        boxShadow: const [
                                                          BoxShadow(
                                                              color:
                                                                  Colors.black54,
                                                              blurRadius: 4),
                                                        ],
                                                      ),
                                                      child: const Text(
                                                        'NEW',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 8.5,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                Positioned(
                                                  right: 5,
                                                  bottom: progress > 0 ? 7 : 5,
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 5,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black87,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: Text(
                                                      _formatDuration(
                                                          video.duration),
                                                      style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.bold),
                                                    ),
                                                  ),
                                                ),
                                                if (progress > 0)
                                                  Positioned(
                                                    left: 0,
                                                    right: 0,
                                                    bottom: 0,
                                                    child:
                                                        LinearProgressIndicator(
                                                      value: progress.clamp(
                                                          0.0, 1.0),
                                                      minHeight: 3.5,
                                                      backgroundColor:
                                                          Colors.white24,
                                                      valueColor:
                                                          AlwaysStoppedAnimation<
                                                              Color>(accent),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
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
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: accent.withValues(
                                                          alpha: 0.14),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: Text(
                                                      _qualityBadge(video.width,
                                                          video.height),
                                                      style: TextStyle(
                                                        color: accent,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    '${video.width}x${video.height}',
                                                    style: TextStyle(
                                                        color: subTextColor,
                                                        fontSize: 11.5),
                                                  ),
                                                  if (progress > 0) ...[
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      '• ${(progress * 100).round()}%',
                                                      style: TextStyle(
                                                        color: accent,
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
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
                                            onPressed: () =>
                                                _showFolderVideoOptions(
                                                    context, sortedList, index),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
      ),
    );
  }
}