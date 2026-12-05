import 'package:flutter/material.dart';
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
  List<AssetEntity> _videos = [];
  bool _isLoading = true;
  String? _errorText;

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
      final count = await widget.folder.assetCountAsync;
      final list = await widget.folder.getAssetListPaged(
        page: 0,
        size: count > 0 ? count : 200,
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

  String _formatDuration(int seconds) {
    final d = Duration(seconds: seconds);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Future<void> _openVideoAt(int index) async {
    try {
      final provider = context.read<MediaProvider>();
      final target = _videos[index];
      await provider.markVideoAsSeen(target.id, folderId: widget.folder.id);

      final targetFile = await target.file;
      if (targetFile == null) {
        globalCrashNotifier.value =
            'FILE NULL ERROR: Could not resolve file for ${target.title} (${target.id})';
        return;
      }

      final queue = <PlayerQueueItem>[];
      for (final item in _videos) {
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

      final resolvedIdx = queue.indexWhere((q) => q.id == target.id);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlayerScreen(
            filePath: targetFile.path,
            title: target.title ?? 'Video',
            mediaId: target.id,
            playlist: queue,
            initialIndex: resolvedIdx >= 0 ? resolvedIdx : 0,
          ),
        ),
      );
    } catch (e, st) {
      globalCrashNotifier.value = 'OPEN FOLDER VIDEO ERROR:\n$e\n\n$st';
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MediaProvider>();
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.activeTheme.value.surfaceColor;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.folder.name),
        actions: [
          IconButton(
            tooltip: 'Mark all in folder as seen',
            icon: Icon(Icons.done_all_rounded, color: accent),
            onPressed: () async {
              await provider.markFolderVideosAsSeen(
                widget.folder.id,
                _videos.map((v) => v.id).toList(),
              );
              if (mounted) setState(() {});
            },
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
              : _videos.isEmpty
                  ? const Center(
                      child: Text('No videos in this folder',
                          style: TextStyle(color: Colors.white60)),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _videos.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final video = _videos[index];
                        final isNew = !provider.seenVideoIds.contains(video.id);
                        return InkWell(
                          onTap: () => _openVideoAt(index),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isNew
                                    ? accent.withValues(alpha: 0.45)
                                    : Colors.white10,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 112,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: Colors.black38,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Stack(
                                    alignment: Alignment.bottomRight,
                                    children: [
                                      Center(
                                        child: Icon(
                                            Icons.play_circle_fill_rounded,
                                            color: accent,
                                            size: 30),
                                      ),
                                      Container(
                                        margin: const EdgeInsets.all(4),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 5, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.black87,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          _formatDuration(video.duration),
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                          if (isNew)
                                            Container(
                                              margin: const EdgeInsets.only(
                                                  left: 8),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: accent,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: const Text(
                                                'NEW',
                                                style: TextStyle(
                                                  color: Colors.black,
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${video.width}x${video.height}',
                                        style: const TextStyle(
                                            color: Colors.white54,
                                            fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}