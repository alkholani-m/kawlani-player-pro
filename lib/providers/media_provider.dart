import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/services/web_media_simulator.dart';

class RecentVideoItem {
  final String id;
  final String title;
  final String path;
  final int positionMs;
  final int durationMs;

  RecentVideoItem({
    required this.id,
    required this.title,
    required this.path,
    required this.positionMs,
    required this.durationMs,
  });

  double get progress =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'path': path,
        'positionMs': positionMs,
        'durationMs': durationMs,
      };

  factory RecentVideoItem.fromJson(Map<String, dynamic> json) =>
      RecentVideoItem(
        id: json['id'] ?? '',
        title: json['title'] ?? 'Video',
        path: json['path'] ?? '',
        positionMs: json['positionMs'] ?? 0,
        durationMs: json['durationMs'] ?? 1,
      );
}

class MediaProvider extends ChangeNotifier {
  static const String _seenVideoIdsKey = 'kawlani_seen_video_ids';
  static const String _recentVideosKey = 'kawlani_recent_videos';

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

  // بيانات المحاكاة عند التشغيل في المتصفح (kIsWeb)
  Map<String, List<DemoMediaItem>> simFolders = {};
  List<DemoMediaItem> simVideos = [];
  List<DemoMediaItem> simAudios = [];

  String searchQuery = '';
  bool isGridView = false;
  bool sortAscending = true;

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
    await _loadSeenVideos();
    await _loadRecentHistory();
    await loadMedia();
  }

  Future<void> _loadSeenVideos() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_seenVideoIdsKey) ?? const <String>[];
      seenVideoIds = list.toSet();
    } catch (e) {
      errorDetails = 'LOAD SEEN VIDEOS ERROR:\n$e';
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
      } catch (e) {
        errorDetails = 'SAVE SEEN VIDEOS ERROR:\n$e';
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
    } catch (e) {
      errorDetails = 'SAVE FOLDER SEEN ERROR:\n$e';
      notifyListeners();
    }
  }

  bool isSimFolderNew(String folderName) {
    final items = simFolders[folderName] ?? const <DemoMediaItem>[];
    return items.any((item) => !seenVideoIds.contains(item.id));
  }

  Future<void> loadMedia() async {
    isLoading = true;
    errorDetails = null;
    diagnosticLog = kIsWeb
        ? 'Web Simulator Mode: Loading local & sample media...'
        : 'Step 1: Requesting Android storage/media permissions...';
    notifyListeners();

    try {
      if (kIsWeb) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        simFolders = WebMediaSimulator.foldersMap;
        simVideos = List<DemoMediaItem>.from(WebMediaSimulator.allVideos);
        simAudios = List<DemoMediaItem>.from(WebMediaSimulator.allAudios);
        diagnosticLog =
            'Web Simulator Ready: ${simFolders.length} folders, ${simVideos.length} videos, ${simAudios.length} audios.';
        return;
      }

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

      // إذا كان هذا أول مسح على الجهاز، نعتبر الفيديوهات الحالية معروفة مسبقاً
      // حتى تظهر شارة "NEW" فقط على الفيديوهات الجديدة التي تضاف لاحقاً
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

  Future<DemoMediaItem?> pickLocalMedia({bool audioOnly = false}) async {
    if (!kIsWeb) return null;
    try {
      errorDetails = null;
      final picked =
          await WebMediaSimulator.pickLocalMediaFile(audioOnly: audioOnly);
      if (picked == null) return null;

      simFolders = WebMediaSimulator.foldersMap;
      simVideos = List<DemoMediaItem>.from(WebMediaSimulator.allVideos);
      simAudios = List<DemoMediaItem>.from(WebMediaSimulator.allAudios);
      diagnosticLog =
          'Loaded local file "${picked.title}" (${simVideos.length} videos, ${simAudios.length} audios).';
      notifyListeners();
      return picked;
    } catch (e, st) {
      errorDetails = 'LOCAL FILE PICK ERROR:\n$e\n\n$st';
      notifyListeners();
      return null;
    }
  }

  List<String> get filteredSimFolderNames {
    var keys = simFolders.keys.where((name) {
      if (searchQuery.isEmpty) return true;
      return name.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
    keys.sort((a, b) => sortAscending
        ? a.toLowerCase().compareTo(b.toLowerCase())
        : b.toLowerCase().compareTo(a.toLowerCase()));
    return keys;
  }

  List<DemoMediaItem> get filteredSimVideos {
    return simVideos.where((v) {
      if (searchQuery.isEmpty) return true;
      return v.title.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
  }

  List<DemoMediaItem> get filteredSimAudios {
    return simAudios.where((a) {
      if (searchQuery.isEmpty) return true;
      return a.title.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
  }

  List<AssetPathEntity> get filteredFolders {
    var list = videoFolders.where((f) {
      if (searchQuery.isEmpty) return true;
      return f.name.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();

    list.sort((a, b) => sortAscending
        ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
        : b.name.toLowerCase().compareTo(a.name.toLowerCase()));
    return list;
  }

  List<AssetEntity> get filteredVideos {
    return allVideos.where((v) {
      if (searchQuery.isEmpty) return true;
      return (v.title ?? '').toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
  }

  List<AssetEntity> get filteredAudios {
    return allAudios.where((a) {
      if (searchQuery.isEmpty) return true;
      return (a.title ?? '').toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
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
    } catch (e) {
      errorDetails = 'SAVE PROGRESS ERROR:\n$e';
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
    } catch (e) {
      errorDetails = 'LOAD HISTORY ERROR:\n$e';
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