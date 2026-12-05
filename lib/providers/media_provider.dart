import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  bool isLoading = true;
  bool permissionDenied = false;
  String? errorDetails;
  String diagnosticLog = 'Initializing...';

  List<AssetPathEntity> videoFolders = [];
  Map<String, int> folderCounts = {};
  List<AssetEntity> allVideos = [];
  List<AssetEntity> allAudios = [];
  List<RecentVideoItem> recentlyWatched = [];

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
    await _loadRecentHistory();
    await loadMedia();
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
      List<AssetEntity> collectedVideos = [];

      for (final path in paths) {
        try {
          final count = await path.assetCountAsync;
          if (count > 0) {
            if (path.isAll) {
              collectedVideos = await path.getAssetListPaged(page: 0, size: 500);
            } else {
              cleanFolders.add(path);
              counts[path.id] = count;
            }
          }
        } catch (folderErr) {
          debugPrint('Folder "${path.name}" skipped due to query error: $folderErr');
        }
      }

      allVideos = collectedVideos;
      videoFolders = cleanFolders;
      folderCounts = counts;

      diagnosticLog = 'Step 4: Scanning audio tracks...';
      notifyListeners();

      try {
        final audioPaths = await PhotoManager.getAssetPathList(
          type: RequestType.audio,
          hasAll: true,
          filterOption: filterOption,
        );
        if (audioPaths.isNotEmpty) {
          allAudios =
              await audioPaths.first.getAssetListPaged(page: 0, size: 500);
        }
      } catch (audioErr) {
        debugPrint('Audio scan error: $audioErr');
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

    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(recentlyWatched.map((e) => e.toJson()).toList());
    await prefs.setString('kawlani_recent_videos', encoded);
  }

  Future<void> _loadRecentHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('kawlani_recent_videos');
    if (raw != null) {
      try {
        final List decoded = jsonDecode(raw);
        recentlyWatched =
            decoded.map((e) => RecentVideoItem.fromJson(e)).toList();
      } catch (_) {}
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
