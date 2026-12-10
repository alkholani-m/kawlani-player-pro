import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/kawlani_snake_widgets.dart';
import '../player/player_screen.dart';

class DeviceFileExplorerView extends StatefulWidget {
  final Directory initialDir;
  const DeviceFileExplorerView({super.key, required this.initialDir});

  @override
  State<DeviceFileExplorerView> createState() => _DeviceFileExplorerViewState();
}

class _DeviceFileExplorerViewState extends State<DeviceFileExplorerView> {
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
