import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';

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
  bool isLoadingMoreVideos = false;
  bool permissionDenied = false;
  String? errorDetails;
  String diagnosticLog = 'جاري تهيئة المشغل...';

  List<AssetPathEntity> videoFolders = [];
  Map<String, int> folderCounts = {};
  Map<String, bool> folderHasNewVideos = {};
  Map<String, String> folderSubtitles = {};
  Map<String, FolderCategory> folderCategories = {};

  AssetPathEntity? _allVideosPath;
  int _totalVideoCount = 0;
  int _loadedVideoPage = 0;
  static const int _pageSize = 80;

  List<AssetEntity> allVideos = [];
  List<AssetEntity> allAudios = [];
  List<RecentVideoItem> recentlyWatched = [];
  Set<String> seenVideoIds = <String>{};

  final Map<String, Uint8List> thumbnailCache = {};
  final Map<String, String> resolvedPathCache = {};
  final Map<String, int> assetFileSizes = {};
  final Set<String> _loadingThumbnails = <String>{};
  int _activeThumbJobs = 0;
  static const int _maxConcurrentThumbJobs = 3;

  String searchQuery = '';
  bool isGridView = false;
  MediaSortOption sortOption = MediaSortOption.date;
  bool sortAscending = false;

  Timer? _realtimeDebounce;
  bool _observerAttached = false;

  bool get hasMoreVideos => allVideos.length < _totalVideoCount;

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
    await loadMedia(silent: false);
    _attachRealtimeMediaWatcher();
  }

  void _attachRealtimeMediaWatcher() {
    if (_observerAttached) return;
    _observerAttached = true;
    try {
      PhotoManager.addChangeCallback((_) {
        _realtimeDebounce?.cancel();
        _realtimeDebounce = Timer(const Duration(seconds: 2), () {
          loadMedia(silent: true);
        });
      });
      PhotoManager.startChangeNotify();
    } catch (_) {}
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    super.dispose();
  }

  Future<String?> resolveEntityPathFast(AssetEntity entity) async {
    final cached = resolvedPathCache[entity.id];
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final file = await entity.file;
      if (file != null && file.path.isNotEmpty) {
        resolvedPathCache[entity.id] = file.path;
        return file.path;
      }
    } catch (_) {}
    return null;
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

  Future<Uint8List?> getThumbnailForEntity(AssetEntity entity) async {
    final cached = thumbnailCache[entity.id];
    if (cached != null) return cached;
    if (_loadingThumbnails.contains(entity.id)) return null;
    if (_activeThumbJobs >= _maxConcurrentThumbJobs) return null;

    _loadingThumbnails.add(entity.id);
    _activeThumbJobs++;
    try {
      final bytes = await entity.thumbnailDataWithSize(
        const ThumbnailSize(220, 128),
        quality: 70,
      );
      if (bytes != null && bytes.isNotEmpty) {
        if (thumbnailCache.length > 250) {
          thumbnailCache.remove(thumbnailCache.keys.first);
        }
        thumbnailCache[entity.id] = bytes;
        notifyListeners();
        return bytes;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _loadingThumbnails.remove(entity.id);
      _activeThumbJobs = (_activeThumbJobs - 1).clamp(0, 10);
    }
  }

  ({String subtitle, FolderCategory category}) _classifyFolderFast(
    AssetPathEntity path,
    String? relativePath,
  ) {
    final nameLower = path.name.toLowerCase();
    final relLower = (relativePath ?? '').toLowerCase();

    final isExternalSd = relLower.contains('/storage/') &&
        !relLower.contains('/storage/emulated/0');

    String locationHint = isExternalSd ? 'الذاكرة الخارجية SD' : 'ذاكرة الهاتف';
    if (relLower.contains('android/media')) {
      locationHint = '$locationHint • Android/media';
    } else if (relLower.contains('dcim')) {
      locationHint = '$locationHint • DCIM';
    } else if (relLower.contains('movies')) {
      locationHint = '$locationHint • Movies';
    }

    if (isExternalSd) {
      return (subtitle: locationHint, category: FolderCategory.sdCard);
    }
    if (nameLower.contains('download') || relLower.contains('download')) {
      return (subtitle: locationHint, category: FolderCategory.downloads);
    }
    if (nameLower.contains('camera') || relLower.contains('dcim/camera')) {
      return (subtitle: locationHint, category: FolderCategory.camera);
    }
    if (nameLower.contains('whatsapp')) {
      return (subtitle: locationHint, category: FolderCategory.whatsapp);
    }
    if (nameLower.contains('telegram')) {
      return (subtitle: locationHint, category: FolderCategory.telegram);
    }
    if (nameLower.contains('screenshot')) {
      return (subtitle: locationHint, category: FolderCategory.screenshots);
    }
    if (nameLower.contains('movie') || nameLower.contains('snaptube')) {
      return (subtitle: locationHint, category: FolderCategory.movies);
    }
    return (subtitle: locationHint, category: FolderCategory.standard);
  }

  Future<void> loadMoreVideos() async {
    if (isLoadingMoreVideos || !hasMoreVideos || _allVideosPath == null) return;
    isLoadingMoreVideos = true;
    notifyListeners();
    try {
      _loadedVideoPage++;
      final nextBatch = await _allVideosPath!.getAssetListPaged(
        page: _loadedVideoPage,
        size: _pageSize,
      );
      if (nextBatch.isNotEmpty) {
        allVideos.addAll(nextBatch);
      }
    } catch (_) {
    } finally {
      isLoadingMoreVideos = false;
      notifyListeners();
    }
  }

  Future<void> loadMedia({bool silent = false}) async {
    if (!silent) {
      isLoading = true;
      errorDetails = null;
      diagnosticLog = 'جاري التحقق من أذونات التخزين...';
      notifyListeners();
    }

    try {
      await [
        Permission.videos,
        Permission.audio,
        Permission.storage,
        Permission.notification,
      ].request();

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
            'STORAGE PERMISSION DENIED\n\nPlease grant Media/Storage access in Android App Settings.';
        return;
      }

      permissionDenied = false;
      if (!silent) {
        diagnosticLog = 'جاري تحميل المجلدات...';
        notifyListeners();
      }

      final filterOption = _buildFilterOption();

      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.video,
        hasAll: true,
        filterOption: filterOption,
      );

      final List<AssetPathEntity> cleanFolders = [];
      final Map<String, int> counts = {};
      final Map<String, bool> newFlags = {};
      final Map<String, String> subtitles = {};
      final Map<String, FolderCategory> categories = {};
      List<AssetEntity> firstVideosBatch = [];

      final bool isFirstScanEver = seenVideoIds.isEmpty;

      for (final path in paths) {
        try {
          final count = await path.assetCountAsync;
          if (count > 0) {
            if (path.isAll) {
              _allVideosPath = path;
              _totalVideoCount = count;
              _loadedVideoPage = 0;
              firstVideosBatch = await path.getAssetListPaged(
                page: 0,
                size: _pageSize,
              );
            } else {
              cleanFolders.add(path);
              counts[path.id] = count;

              // قراءة سريعة لأحدث 6 فيديوهات فقط لمعرفة المسار وشارة NEW دون فتح الملفات
              final sampleAssets =
                  await path.getAssetListPaged(page: 0, size: 6);
              final relPath = sampleAssets.isNotEmpty
                  ? sampleAssets.first.relativePath
                  : null;

              final info = _classifyFolderFast(path, relPath);
              subtitles[path.id] = info.subtitle;
              categories[path.id] = info.category;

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
        } catch (_) {}
      }

      if (isFirstScanEver) {
        for (final v in firstVideosBatch) {
          seenVideoIds.add(v.id);
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(_seenVideoIdsKey, seenVideoIds.toList());
      }

      allVideos = firstVideosBatch;
      videoFolders = cleanFolders;
      folderCounts = counts;
      folderHasNewVideos = newFlags;
      folderSubtitles = subtitles;
      folderCategories = categories;

      // تحميل الصوتيات بدفعة خفيفة (أول 120 ملف صوتي)
      final audioPaths = await PhotoManager.getAssetPathList(
        type: RequestType.audio,
        hasAll: true,
        filterOption: filterOption,
      );
      if (audioPaths.isNotEmpty) {
        final audioCount = await audioPaths.first.assetCountAsync;
        if (audioCount > 0) {
          allAudios = await audioPaths.first.getAssetListPaged(
            page: 0,
            size: audioCount < 120 ? audioCount : 120,
          );
        }
      }

      diagnosticLog =
          'جاهز • ${videoFolders.length} مجلد و $_totalVideoCount فيديو';
    } catch (e, stack) {
      if (!silent) {
        errorDetails = 'MEDIA SCAN EXCEPTION:\n$e\n\nSTACK TRACE:\n$stack';
      }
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
    } catch (_) {}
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
    } catch (_) {}
  }

  int getSavedPositionMs(String path) {
    final match = recentlyWatched.where((e) => e.path == path);
    if (match.isNotEmpty) {
      return match.first.positionMs;
    }
    return 0;
  }
}