import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import '../main.dart';
import '../providers/media_provider.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class FolderVideosScreen extends StatefulWidget {
  final AssetPathEntity folder;

  const FolderVideosScreen({super.key, required this.folder});

  @override
  State<FolderVideosScreen> createState() => _FolderVideosScreenState();
}

class _FolderVideosScreenState extends State<FolderVideosScreen> {
  static const _shareChannel =
      MethodChannel('com.alkawlani.kawlani_player/share');

  List<AssetEntity> _videos = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isOpeningVideo = false;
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

  Future<void> _openVideoAt(List<AssetEntity> list, int index) async {
    if (_isOpeningVideo) return;
    _isOpeningVideo = true;
    try {
      final provider = context.read<MediaProvider>();
      final target = list[index];
      // ignore: unawaited_futures
      provider.markVideoAsSeen(target.id, folderId: widget.folder.id);

      final targetPath = await provider.resolveEntityPathFast(target);
      if (targetPath == null || targetPath.isEmpty) return;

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
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            filePath: targetPath,
            title: target.title ?? 'Video',
            mediaId: target.id,
            playlist: lazyQueue,
            initialIndex: index,
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN FOLDER VIDEO ERROR:\n$e\n\n$st';
    } finally {
      _isOpeningVideo = false;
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
          SnackBar(content: Text('تعذرت المشاركة: $e')),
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
                  leading: Icon(Icons.share_rounded, color: accent),
                  title: Text('Share Video (مشاركة)',
                      style: TextStyle(color: textColor)),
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
                      Text('Rename File', style: TextStyle(color: textColor)),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (resolvedFile != null) {
                      _renameFile(context, resolvedFile);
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
                  leading: Icon(Icons.copy_rounded, color: accent),
                  title: Text('Copy File Path',
                      style: TextStyle(color: textColor)),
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

  void _renameFile(BuildContext context, File file) {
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
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    final sortedList = _sortedVideos;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.folder.name),
        actions: [
          IconButton(
            tooltip: 'Sort By (Date / Name / Size)',
            icon: const Icon(Icons.sort_rounded),
            onPressed: () => _showFolderSortMenu(accent, cardColor),
          ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: accent))
          : _errorText != null
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    _errorText!,
                    style:
                        const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
                )
              : sortedList.isEmpty
                  ? Center(
                      child: Text('No videos in this folder',
                          style: TextStyle(color: subTextColor)),
                    )
                  : NotificationListener<ScrollNotification>(
                      onNotification: (scrollInfo) {
                        if (scrollInfo.metrics.pixels >=
                            scrollInfo.metrics.maxScrollExtent - 350) {
                          _loadMoreFolderVideos();
                        }
                        return false;
                      },
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: sortedList.length + (_hasMore ? 1 : 0),
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          if (index >= sortedList.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: accent,
                                  ),
                                ),
                              ),
                            );
                          }

                          final video = sortedList[index];
                          final isNew =
                              !provider.seenVideoIds.contains(video.id);
                          final Uint8List? thumbBytes =
                              provider.thumbnailCache[video.id];
                          if (thumbBytes == null) {
                            // ignore: unawaited_futures
                            provider.getThumbnailForEntity(video);
                          }
                          final savedMatch = provider.recentlyWatched
                              .where((r) => r.id == video.id);
                          final progress = savedMatch.isNotEmpty
                              ? savedMatch.first.progress
                              : 0.0;

                          return InkWell(
                            onTap: () => _openVideoAt(sortedList, index),
                            onLongPress: () => _showFolderVideoOptions(
                                context, sortedList, index),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isNew
                                      ? Colors.redAccent.withValues(alpha: 0.55)
                                      : accent.withValues(alpha: 0.14),
                                ),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 118,
                                      height: 68,
                                      color: Colors.black54,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (thumbBytes != null)
                                            Image.memory(
                                              thumbBytes,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                            )
                                          else
                                            Center(
                                              child: Icon(
                                                Icons.play_circle_fill_rounded,
                                                color: accent,
                                                size: 30,
                                              ),
                                            ),
                                          if (isNew)
                                            Positioned(
                                              top: 4,
                                              left: 4,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.redAccent,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'NEW',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 8,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          Positioned(
                                            right: 4,
                                            bottom: progress > 0 ? 7 : 4,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.black87,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                _formatDuration(video.duration),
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
                                              child: LinearProgressIndicator(
                                                value: progress.clamp(0.0, 1.0),
                                                minHeight: 3.5,
                                                backgroundColor: Colors.white24,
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
                                            fontSize: 14,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${video.width}x${video.height}',
                                          style: TextStyle(
                                              color: subTextColor,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.more_vert_rounded,
                                        color: subTextColor),
                                    onPressed: () => _showFolderVideoOptions(
                                        context, sortedList, index),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}