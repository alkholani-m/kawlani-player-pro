import 'package:photo_manager/photo_manager.dart';

enum MediaSortOption { date, name, size }

enum FolderCategory {
  sdCard,
  downloads,
  camera,
  whatsapp,
  telegram,
  screenshots,
  movies,
  standard,
}

enum PlayerRotationMode { autoRotate, landscape, portrait }

enum VideoFitMode { contain, cover, fill }

class BgAudioQueueItem {
  final String id;
  final String title;
  String? filePath;
  final AssetEntity? asset;

  BgAudioQueueItem({
    required this.id,
    required this.title,
    this.filePath,
    this.asset,
  });
}

class RecentVideoItem {
  final String id;
  final String title;
  final String path;
  final int positionMs;
  final int durationMs;
  final int width;
  final int height;
  final int durationSec;

  RecentVideoItem({
    required this.id,
    required this.title,
    required this.path,
    required this.positionMs,
    required this.durationMs,
    this.width = 0,
    this.height = 0,
    this.durationSec = 0,
  });

  double get progress =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'path': path,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'width': width,
        'height': height,
        'durationSec': durationSec,
      };

  factory RecentVideoItem.fromJson(Map<String, dynamic> json) =>
      RecentVideoItem(
        id: json['id'] ?? '',
        title: json['title'] ?? 'Video',
        path: json['path'] ?? '',
        positionMs: json['positionMs'] ?? 0,
        durationMs: json['durationMs'] ?? 1,
        width: json['width'] ?? 0,
        height: json['height'] ?? 0,
        durationSec: json['durationSec'] ?? 0,
      );
}

class PlayerQueueItem {
  final String id;
  final String title;
  String? filePath;
  final AssetEntity? asset;
  final int initialWidth;
  final int initialHeight;

  PlayerQueueItem({
    required this.id,
    required this.title,
    this.filePath,
    this.asset,
    this.initialWidth = 0,
    this.initialHeight = 0,
  });

  Future<String?> resolvePath([
    Future<String?> Function(AssetEntity entity)? fastResolver,
  ]) async {
    if (filePath != null && filePath!.isNotEmpty) return filePath;
    if (asset != null) {
      if (fastResolver != null) {
        filePath = await fastResolver(asset!);
      }
      if (filePath == null || filePath!.isEmpty) {
        final f = await asset!.file;
        filePath = f?.path;
      }
    }
    if ((filePath == null || filePath!.isEmpty) && id.isNotEmpty) {
      try {
        final entity = await AssetEntity.fromId(id);
        if (entity != null) {
          final f = await entity.file;
          filePath = f?.path;
        }
      } catch (_) {}
    }
    return filePath;
  }
}
