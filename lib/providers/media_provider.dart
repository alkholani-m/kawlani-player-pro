import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';

enum MediaSortOption { date, name, size }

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

class MediaProvider extends ChangeNotifier {
  static const String _seenVideoIdsKey = 'kawlani_seen_video_ids';
  static const String _recentVideosKey = 'kawlani_recent_videos';
  static const String _sortOptionKey = 'kawlani_sort_option';
  static const String _sortAscKey = 'kawlani_sort_asc';

  static Player? activeGlobalPlayer;

  static Future<void> registerAndStopPreviousPlayer(Player nextPlayer) async {
    try {
      final prev = activeGlobalPlayer;
      if (prev != null && !identical(prev, nextPlayer)) {
        await prev.pause();
        await prev.stop();
      }
      activeGlobalPlayer = nextPlayer;
    } catch (e, st) {
      globalCrashNotifier.value = 'STOP PREVIOUS PLAYER ERROR:\n$e\n\n$st';
    }
  }

  static Future<void> releasePlayer(Player player) async {
    try {
      if (identical(activeGlobalPlayer, player)) {
        activeGlobalPlayer = null;
      }
      await player.dispose();
    } catch (e, st) {
      globalCrashNotifier.value = 'RELEASE PLAYER ERROR:\n$e\n\n$st';
    }
  }

  bool isLoading = true;
  bool permissionDenied = false;
  String? errorDetails;
  String diagnosticLog = 'Initializing...';

  List<AssetPathEntity> videoFolders = [];
  Map<String, int> folderCounts = {};
  Map<String, bool> folderHasNewVideos = {};
  List<AssetEntity> allVideos = [];
  List<AssetEntity> allAudios = [];
  List<RecentVideoItem> recentlyWatched = [];
  Set<String> seenVideoIds = <String>{};

  final Map<String, Uint8List> thumbnailCache = {};
  final Map<String, int> assetFileSizes = {};
  final Set<String> _loadingThumbnails = <String>{};

  String searchQuery = '';
  bool isGridView = false;
  MediaSortOption sortOption = MediaSortOption.date;
  bool sortAscending = false;

  FilterOptionGroup _buildFilterOption() {
    return FilterOptionGroup(
      orders: [
        const OrderOption(
          type: OrderOptionType.createDate,
          asc: false,
        ),
      ],
    );
  }

  Future<void> init() async {
    await _loadSortPrefs();
    await _loadSeenVideos();
    await _loadRecentHistory();
    await loadMedia();
  }

  Future<void> _loadSortPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final optName = prefs.getString(_sortOptionKey);
      if (optName != null) {
        sortOption = MediaSortOption.values.firstWhere(
          (e) => e.name == optName,
          orElse: () => MediaSortOption.date,
        );
      }
      sortAscending = prefs.getBool(_sortAscKey) ?? false;
    } catch (e, st) {
      errorDetails = 'LOAD SORT PREFS ERROR:\n$e\n\n$st';
    }
  }

  Future<void> setSortOption(MediaSortOption option, {bool? ascending}) async {
    if (ascending != null) {
      sortAscending = ascending;
    } else if (sortOption == option) {
      sortAscending = !sortAscending;
    } else {
      sortOption = option;
      sortAscending = option == MediaSortOption.name;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortOptionKey, sortOption.name);
      await prefs.setBool(_sortAscKey, sortAscending);
    } catch (e, st) {
      errorDetails = 'SAVE SORT PREFS ERROR:\n$e\n\n$st';
      notifyListeners();
    }
  }

  Future<void> _loadSeenVideos() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_seenVideoIdsKey) ?? const <String>[];
      seenVideoIds = list.toSet();
    } catch (e, st) {
      errorDetails = 'LOAD SEEN VIDEOS ERROR:\n$e\n\n$st';
    }
  }

  Future<void> markVideoAsSeen(String videoId, {String? folderId}) async {
    if (videoId.isEmpty) return;
    final added = seenVideoIds.add(videoId);
    if (folderId != null && folderId.isNotEmpty) {
      folderHasNewVideos[folderId] = false;
    }
    if (added || folderId != null) {
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_seenVideoIdsKey, seenVideoIds.toList());
      } catch (e, st) {
        errorDetails = 'SAVE SEEN VIDEOS ERROR:\n$e\n\n$st';
        notifyListeners();
      }
    }
  }

  Future<void> markFolderVideosAsSeen(
    String folderId,
    List<String> videoIds,
  ) async {
    seenVideoIds.addAll(videoIds.where((id) => id.isNotEmpty));
    folderHasNewVideos[folderId] = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_seenVideoIdsKey, seenVideoIds.toList());
    } catch (e, st) {
      errorDetails = 'SAVE FOLDER SEEN ERROR:\n$e\n\n$st';
      notifyListeners();
    }
  }

  Future<Uint8List?> getThumbnailForEntity(AssetEntity entity) async {
    final cached = thumbnailCache[entity.id];
    if (cached != null) return cached;
    if (_loadingThumbnails.contains(entity.id)) return null;

    _loadingThumbnails.add(entity.id);
    try {
      final bytes = await entity.thumbnailDataWithSize(
        const ThumbnailSize(240, 140),
        quality: 75,
      );
      if (bytes != null && bytes.isNotEmpty) {
        thumbnailCache[entity.id] = bytes;
        notifyListeners();
        return bytes;
      }
      return null;
    } catch (e) {
      errorDetails = 'THUMBNAIL ERROR (${entity.title ?? entity.id}):\n$e';
      return null;
    } finally {
      _loadingThumbnails.remove(entity.id);
    }
  }

  Future<int> getAssetSizeBytes(AssetEntity entity) async {
    final cached = assetFileSizes[entity.id];
    if (cached != null) return cached;
    try {
      final file = await entity.file;
      if (file != null && await file.exists()) {
        final len = await file.length();
        assetFileSizes[entity.id] = len;
        return len;
      }
    } catch (e) {
      errorDetails = 'FILE SIZE ERROR (${entity.title ?? entity.id}):\n$e';
    }
    return 0;
  }

  Future<void> loadMedia() async {
    isLoading = true;
    errorDetails = null;
    diagnosticLog = 'Step 1: Requesting Android storage/media permissions...';
    notifyListeners();

    try {
      final statuses = await [
        Permission.videos,
        Permission.audio,
        Permission.storage,
      ].request();

      diagnosticLog =
          'Step 2: Permission results -> videos=${statuses[Permission.videos]}, audio=${statuses[Permission.audio]}, storage=${statuses[Permission.storage]}';
      notifyListeners();

      final PermissionState ps = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(
            type: RequestType.common,
            mediaLocation: false,
          ),
        ),
      );

      if (!ps.isAuth && !ps.hasAccess) {
        permissionDenied = true;
        errorDetails =
            'STORAGE PERMISSION DENIED\n\nPhotoManager state: $ps\nPermissionHandler: $statuses\n\nPlease grant Media/Storage access in Android App Settings.';
        return;
      }

      permissionDenied = false;
      diagnosticLog = 'Step 3: Scanning video folders via MediaStore...';
      notifyListeners();

      final filterOption = _buildFilterOption();

      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.video,
        hasAll: true,
        filterOption: filterOption,
      );

      final List<AssetPathEntity> cleanFolders = [];
      final Map<String, int> counts = {};
      final Map<String, bool> newFlags = {};
      List<AssetEntity> collectedVideos = [];

      final bool isFirstScanEver = seenVideoIds.isEmpty;

      for (final path in paths) {
        try {
          final count = await path.assetCountAsync;
          if (count > 0) {
            if (path.isAll) {
              collectedVideos = await path.getAssetListPaged(page: 0, size: 500);
            } else {
              cleanFolders.add(path);
              counts[path.id] = count;
              final sampleAssets =
                  await path.getAssetListPaged(page: 0, size: 30);
              if (isFirstScanEver) {
                for (final a in sampleAssets) {
                  seenVideoIds.add(a.id);
                }
                newFlags[path.id] = false;
              } else {
                newFlags[path.id] =
                    sampleAssets.any((a) => !seenVideoIds.contains(a.id));
              }
            }
          }
        } catch (folderErr) {
          errorDetails = 'FOLDER QUERY ERROR (${path.name}):\n$folderErr';
        }
      }

      if (isFirstScanEver) {
        for (final v in collectedVideos) {
          seenVideoIds.add(v.id);
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_seenVideoIdsKey, seenVideoIds.toList());
      }

      allVideos = collectedVideos;
      videoFolders = cleanFolders;
      folderCounts = counts;
      folderHasNewVideos = newFlags;

      for (final vid in allVideos.take(24)) {
        // ignore: unawaited_futures
        getThumbnailForEntity(vid);
      }

      diagnosticLog = 'Step 4: Scanning audio tracks...';
      notifyListeners();

      final audioPaths = await PhotoManager.getAssetPathList(
        type: RequestType.audio,
        hasAll: true,
        filterOption: filterOption,
      );
      if (audioPaths.isNotEmpty) {
        allAudios =
            await audioPaths.first.getAssetListPaged(page: 0, size: 500);
      }

      diagnosticLog =
          'Completed: ${videoFolders.length} folders, ${allVideos.length} videos, ${allAudios.length} audios.';
    } catch (e, stack) {
      errorDetails =
          'MEDIA SCAN EXCEPTION:\n$e\n\nLAST STEP:\n$diagnosticLog\n\nSTACK TRACE:\n$stack';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  List<AssetPathEntity> get filteredFolders {
    var list = videoFolders.where((f) {
      if (searchQuery.isEmpty) return true;
      return f.name.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();

    list.sort((a, b) {
      switch (sortOption) {
        case MediaSortOption.name:
          return sortAscending
              ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
              : b.name.toLowerCase().compareTo(a.name.toLowerCase());
        case MediaSortOption.size:
          final ca = folderCounts[a.id] ?? 0;
          final cb = folderCounts[b.id] ?? 0;
          return sortAscending ? ca.compareTo(cb) : cb.compareTo(ca);
        case MediaSortOption.date:
          return sortAscending
              ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
              : b.name.toLowerCase().compareTo(a.name.toLowerCase());
      }
    });
    return list;
  }

  List<AssetEntity> get filteredVideos {
    var list = allVideos.where((v) {
      if (searchQuery.isEmpty) return true;
      return (v.title ?? '').toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();

    list.sort((a, b) {
      switch (sortOption) {
        case MediaSortOption.name:
          final ta = (a.title ?? '').toLowerCase();
          final tb = (b.title ?? '').toLowerCase();
          return sortAscending ? ta.compareTo(tb) : tb.compareTo(ta);
        case MediaSortOption.size:
          final sa = assetFileSizes[a.id] ?? (a.width * a.height * a.duration);
          final sb = assetFileSizes[b.id] ?? (b.width * b.height * b.duration);
          return sortAscending ? sa.compareTo(sb) : sb.compareTo(sa);
        case MediaSortOption.date:
          final da = a.createDateSecond ?? 0;
          final db = b.createDateSecond ?? 0;
          return sortAscending ? da.compareTo(db) : db.compareTo(da);
      }
    });
    return list;
  }

  List<AssetEntity> get filteredAudios {
    var list = allAudios.where((a) {
      if (searchQuery.isEmpty) return true;
      return (a.title ?? '').toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();

    list.sort((a, b) {
      if (sortOption == MediaSortOption.name) {
        final ta = (a.title ?? '').toLowerCase();
        final tb = (b.title ?? '').toLowerCase();
        return sortAscending ? ta.compareTo(tb) : tb.compareTo(ta);
      }
      final da = a.createDateSecond ?? 0;
      final db = b.createDateSecond ?? 0;
      return sortAscending ? da.compareTo(db) : db.compareTo(da);
    });
    return list;
  }

  void setSearchQuery(String query) {
    searchQuery = query;
    notifyListeners();
  }

  void toggleGridView() {
    isGridView = !isGridView;
    notifyListeners();
  }

  void toggleSort() {
    sortAscending = !sortAscending;
    notifyListeners();
  }

  Future<void> saveWatchProgress(RecentVideoItem item) async {
    recentlyWatched.removeWhere((e) => e.path == item.path);
    recentlyWatched.insert(0, item);
    if (recentlyWatched.length > 15) {
      recentlyWatched = recentlyWatched.sublist(0, 15);
    }
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded =
          jsonEncode(recentlyWatched.map((e) => e.toJson()).toList());
      await prefs.setString(_recentVideosKey, encoded);
    } catch (e, st) {
      errorDetails = 'SAVE PROGRESS ERROR:\n$e\n\n$st';
      notifyListeners();
    }
  }

  Future<void> _loadRecentHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recentVideosKey);
      if (raw != null) {
        final List decoded = jsonDecode(raw);
        recentlyWatched =
            decoded.map((e) => RecentVideoItem.fromJson(e)).toList();
      }
    } catch (e, st) {
      errorDetails = 'LOAD HISTORY ERROR:\n$e\n\n$st';
    }
  }

  int getSavedPositionMs(String path) {
    final match = recentlyWatched.where((e) => e.path == path);
    if (match.isNotEmpty) {
      return match.first.positionMs;
    }
    return 0;
  }
}