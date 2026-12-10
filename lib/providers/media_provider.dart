import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';
import '../screens/settings_screen.dart';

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

class MediaProvider extends ChangeNotifier {
  static const String _seenVideoIdsKey = 'kawlani_seen_video_ids';
  static const String _recentVideosKey = 'kawlani_recent_videos';
  static const String _sortOptionKey = 'kawlani_sort_option';
  static const String _sortAscKey = 'kawlani_sort_asc';
  static const String _pathMapCacheKey = 'kawlani_resolved_paths_v1';

  static const MethodChannel _bgAudioChannel =
      MethodChannel('com.alkawlani.kawlani_player/background_audio');
  static const MethodChannel _shareChannel =
      MethodChannel('com.alkawlani.kawlani_player/share');
  static const MethodChannel _exoChannel =
      MethodChannel('com.alkawlani.kawlani_player/exo_player');

  List<BgAudioQueueItem> _bgQueue = [];
  int _bgIndex = 0;
  bool isBgAudioPlaying = false;
  bool bgAudioActive = false;
  bool bgLooping = false;
  bool bgAutoContinue = true;
  String bgCurrentTitle = '';
  String bgCurrentPath = '';
  String bgCurrentMediaId = '';

  List<BgAudioQueueItem> get bgQueue => _bgQueue;
  int get bgCurrentIndex => _bgIndex;

  bool isLoading = true;
  bool isLoadingMoreVideos = false;
  bool permissionDenied = false;
  String? errorDetails;
  String diagnosticLog = 'Starting Viper Engine...';

  List<AssetPathEntity> videoFolders = [];
  Map<String, int> folderCounts = {};
  Map<String, bool> folderHasNewVideos = {};
  Map<String, String> folderSubtitles = {};
  Map<String, FolderCategory> folderCategories = {};

  AssetPathEntity? _allVideosPath;
  int _totalVideoCount = 0;
  int _loadedVideoPage = 0;
  static const int _pageSize = 60;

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
  Directory? _diskThumbDir;

  String searchQuery = '';
  bool isGridView = false;
  MediaSortOption sortOption = MediaSortOption.date;
  bool sortAscending = false;

  Timer? _realtimeDebounce;
  Timer? _pathPersistDebounce;
  Timer? _thumbNotifyDebounce;
  void Function(MethodCall)? _mediaChangeCallback;

  bool get hasMoreVideos => allVideos.length < _totalVideoCount;

  void _scheduleThumbNotify() {
    if (_thumbNotifyDebounce?.isActive ?? false) return;
    _thumbNotifyDebounce = Timer(const Duration(milliseconds: 80), () {
      notifyListeners();
    });
  }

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
    await _initDiskCache();
    await _loadSortPrefs();
    await _loadSeenVideos();
    await _loadRecentHistory();
    await loadMedia(silent: false);
    _attachRealtimeMediaWatcher();
  }

  Future<void> _initDiskCache() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final thumbDir = Directory('${supportDir.path}/kawlani_mid_thumbs_v2');
      if (!await thumbDir.exists()) {
        await thumbDir.create(recursive: true);
      }
      _diskThumbDir = thumbDir;

      final prefs = await SharedPreferences.getInstance();
      final rawPaths = prefs.getString(_pathMapCacheKey);
      if (rawPaths != null) {
        final Map decoded = jsonDecode(rawPaths);
        decoded.forEach((k, v) {
          if (k is String && v is String && v.isNotEmpty) {
            resolvedPathCache[k] = v;
          }
        });
      }
    } catch (_) {}
  }

  void _schedulePersistPaths() {
    _pathPersistDebounce?.cancel();
    _pathPersistDebounce = Timer(const Duration(seconds: 3), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final trimmed = <String, String>{};
        int count = 0;
        for (final entry in resolvedPathCache.entries) {
          trimmed[entry.key] = entry.value;
          count++;
          if (count >= 400) break;
        }
        await prefs.setString(_pathMapCacheKey, jsonEncode(trimmed));
      } catch (_) {}
    });
  }

  void attachBgNotificationHandler() {
    _bgAudioChannel.setMethodCallHandler(_handleBgNotificationCall);
    _exoChannel.setMethodCallHandler(_handleBgExoEvent);
  }

  Future<dynamic> _handleBgExoEvent(MethodCall call) async {
    if (!bgAudioActive) return;
    if (call.method == 'onExoCompleted') {
      if (bgLooping) {
        await _exoChannel.invokeMethod('seekTo', 0);
        await _exoChannel.invokeMethod('play');
      } else if (bgAutoContinue && _bgIndex < _bgQueue.length - 1) {
        await _playBgIndex(_bgIndex + 1);
      } else {
        isBgAudioPlaying = false;
        await _syncBgServiceNotification();
        notifyListeners();
      }
    } else if (call.method == 'onExoState') {
      final args = call.arguments as Map?;
      final playing = (args?['isPlaying'] as bool?) ?? isBgAudioPlaying;
      if (playing != isBgAudioPlaying) {
        isBgAudioPlaying = playing;
        await _syncBgServiceNotification();
        notifyListeners();
      }
    }
  }

  Future<dynamic> _handleBgNotificationCall(MethodCall call) async {
    switch (call.method) {
      case 'onNotificationPrevious':
        await playBgPrevious();
        break;
      case 'onNotificationTogglePlay':
        final targetPlay = call.arguments is bool
            ? (call.arguments as bool)
            : !isBgAudioPlaying;
        if (targetPlay) {
          await _exoChannel.invokeMethod('play');
          isBgAudioPlaying = true;
        } else {
          await _exoChannel.invokeMethod('pause');
          isBgAudioPlaying = false;
        }
        await _syncBgServiceNotification();
        notifyListeners();
        break;
      case 'onNotificationNext':
        await playBgNext();
        break;
      case 'onNotificationModeChanged':
        final args = call.arguments as Map?;
        bgLooping = (args?['loop'] as bool?) ?? bgLooping;
        bgAutoContinue = (args?['autoContinue'] as bool?) ?? bgAutoContinue;
        await _exoChannel.invokeMethod('setRepeatOne', bgLooping);
        await _syncBgServiceNotification();
        notifyListeners();
        break;
      case 'onNotificationClose':
        await stopIndependentBackgroundAudio();
        break;
    }
  }

  Future<void> toggleBgPlayPause() async {
    if (!bgAudioActive) return;
    if (isBgAudioPlaying) {
      await _exoChannel.invokeMethod('pause');
      isBgAudioPlaying = false;
    } else {
      await _exoChannel.invokeMethod('play');
      isBgAudioPlaying = true;
    }
    await _syncBgServiceNotification();
    notifyListeners();
  }

  Future<void> playBgPrevious() async {
    if (_bgQueue.length <= 1) return;
    final prevIdx = (_bgIndex - 1 + _bgQueue.length) % _bgQueue.length;
    await _playBgIndex(prevIdx);
  }

  Future<void> playBgNext() async {
    if (_bgQueue.length <= 1) return;
    final nextIdx = (_bgIndex + 1) % _bgQueue.length;
    await _playBgIndex(nextIdx);
  }

  Future<void> cycleBgPlaybackMode() async {
    if (!bgLooping && bgAutoContinue) {
      bgLooping = true;
      bgAutoContinue = false;
    } else if (bgLooping) {
      bgLooping = false;
      bgAutoContinue = false;
    } else {
      bgLooping = false;
      bgAutoContinue = true;
    }
    await _exoChannel.invokeMethod('setRepeatOne', bgLooping);
    await _syncBgServiceNotification();
    notifyListeners();
  }

  Future<void> startIndependentBackgroundAudio({
    required String filePath,
    required String title,
    required String mediaId,
    List<BgAudioQueueItem> queue = const [],
    int startIndex = 0,
    int initialPositionMs = 0,
    bool isLooping = false,
    bool autoContinue = true,
  }) async {
    attachBgNotificationHandler();

    _bgQueue = queue.isNotEmpty
        ? queue
        : [BgAudioQueueItem(id: mediaId, title: title, filePath: filePath)];
    _bgIndex = startIndex.clamp(0, _bgQueue.length - 1);
    _bgQueue[_bgIndex].filePath = filePath;

    bgLooping = isLooping;
    bgAutoContinue = autoContinue;
    bgCurrentTitle = title;
    bgCurrentPath = filePath;
    bgCurrentMediaId = mediaId;
    bgAudioActive = true;
    isBgAudioPlaying = true;

    if (mediaId.isNotEmpty && !thumbnailCache.containsKey(mediaId)) {
      // ignore: unawaited_futures
      getThumbnailByIdOrEntity(videoId: mediaId);
    }

    await _exoChannel.invokeMethod('setPlaylistAndPlay', {
      'paths': [filePath],
      'startIndex': 0,
      'resumeMs': initialPositionMs,
    });
    await _exoChannel.invokeMethod('setRepeatOne', bgLooping);

    await _syncBgServiceNotification();
    notifyListeners();
  }

  Future<void> _playBgIndex(int index) async {
    if (index < 0 || index >= _bgQueue.length) return;
    _bgIndex = index;
    final item = _bgQueue[index];
    String? path = item.filePath;
    if ((path == null || path.isEmpty) && item.asset != null) {
      path = await resolveEntityPathFast(item.asset!);
      item.filePath = path;
    }
    if (path == null || path.isEmpty) return;

    bgCurrentTitle = item.title;
    bgCurrentPath = path;
    bgCurrentMediaId = item.id;
    isBgAudioPlaying = true;
    if (item.id.isNotEmpty && !thumbnailCache.containsKey(item.id)) {
      // ignore: unawaited_futures
      getThumbnailByIdOrEntity(videoId: item.id, entity: item.asset);
    }
    await _exoChannel.invokeMethod('setPlaylistAndPlay', {
      'paths': [path],
      'startIndex': 0,
      'resumeMs': 0,
    });
    await _syncBgServiceNotification();
    notifyListeners();
  }

  Future<void> _syncBgServiceNotification() async {
    try {
      await _bgAudioChannel.invokeMethod('startBackgroundAudio', {
        'title': bgCurrentTitle,
        'path': bgCurrentPath,
        'loop': bgLooping,
        'autoContinue': bgAutoContinue,
        'hasPrevious': _bgQueue.length > 1,
        'hasNext': _bgQueue.length > 1,
        'isPlaying': isBgAudioPlaying,
        'accentColor':
            AppThemeController.activeTheme.value.primaryColor.toARGB32(),
      });
    } catch (_) {}
  }

  Future<void> stopIndependentBackgroundAudio() async {
    bgAudioActive = false;
    isBgAudioPlaying = false;
    try {
      await _exoChannel.invokeMethod('pause');
    } catch (_) {}
    try {
      await _bgAudioChannel.invokeMethod('stopBackgroundAudio');
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> deleteMediaAssets(List<AssetEntity> entities) async {
    if (entities.isEmpty) return false;
    try {
      final ids = entities.map((e) => e.id).toList();
      final deletedIds = await PhotoManager.editor.deleteWithIds(ids);

      for (final e in entities) {
        if (!deletedIds.contains(e.id)) {
          try {
            final f = await e.file;
            if (f != null && await f.exists()) {
              await f.delete();
            }
          } catch (_) {}
        }
        allVideos.removeWhere((v) => v.id == e.id);
        allAudios.removeWhere((a) => a.id == e.id);
        recentlyWatched.removeWhere((r) => r.id == e.id);
        thumbnailCache.remove(e.id);
        resolvedPathCache.remove(e.id);
      }

      notifyListeners();
      return true;
    } catch (e, st) {
      globalCrashNotifier.value = 'DELETE MEDIA ERROR:\n$e\n\n$st';
      return false;
    }
  }

  Future<void> updateRenamedMedia({
    required String oldPath,
    required String newPath,
    required String newTitle,
    String? mediaId,
  }) async {
    if (mediaId != null && mediaId.isNotEmpty) {
      resolvedPathCache[mediaId] = newPath;
      _schedulePersistPaths();
    }
    final idx = recentlyWatched.indexWhere(
      (r) =>
          (mediaId != null && mediaId.isNotEmpty && r.id == mediaId) ||
          r.path == oldPath,
    );
    if (idx != -1) {
      final old = recentlyWatched[idx];
      recentlyWatched[idx] = RecentVideoItem(
        id: old.id,
        title: newTitle,
        path: newPath,
        positionMs: old.positionMs,
        durationMs: old.durationMs,
        width: old.width,
        height: old.height,
        durationSec: old.durationSec,
      );
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _recentVideosKey,
          jsonEncode(recentlyWatched.map((e) => e.toJson()).toList()),
        );
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> shareMultipleAssets(List<AssetEntity> entities) async {
    if (entities.isEmpty) return;
    try {
      final paths = <String>[];
      for (final e in entities) {
        final p = await resolveEntityPathFast(e);
        if (p != null && p.isNotEmpty) {
          paths.add(p);
        }
      }
      if (paths.isEmpty) return;
      if (paths.length == 1) {
        await _shareChannel.invokeMethod('shareFile', {
          'path': paths.first,
          'title': entities.first.title ?? 'Share Media',
        });
      } else {
        await _shareChannel.invokeMethod('shareMultipleFiles', {
          'paths': paths,
          'title': 'Share ${paths.length} files',
        });
      }
    } catch (e) {
      globalCrashNotifier.value = 'SHARE MULTIPLE ERROR:\n$e';
    }
  }

  Future<int> calculateTotalSizeBytes(List<AssetEntity> entities) async {
    int total = 0;
    for (final e in entities) {
      final cached = assetFileSizes[e.id];
      if (cached != null && cached > 0) {
        total += cached;
        continue;
      }
      try {
        final f = await e.file;
        if (f != null && await f.exists()) {
          final len = await f.length();
          assetFileSizes[e.id] = len;
          total += len;
        }
      } catch (_) {}
    }
    return total;
  }

  void _attachRealtimeMediaWatcher() {
    if (_mediaChangeCallback != null) return;
    _mediaChangeCallback = (_) {
      _realtimeDebounce?.cancel();
      _realtimeDebounce = Timer(const Duration(seconds: 3), () {
        loadMedia(silent: true);
      });
    };
    try {
      PhotoManager.addChangeCallback(_mediaChangeCallback!);
      PhotoManager.startChangeNotify();
    } catch (_) {}
  }

  @override
  void dispose() {
    _realtimeDebounce?.cancel();
    _pathPersistDebounce?.cancel();
    _thumbNotifyDebounce?.cancel();
    if (_mediaChangeCallback != null) {
      try {
        PhotoManager.removeChangeCallback(_mediaChangeCallback!);
      } catch (_) {}
      _mediaChangeCallback = null;
    }
    super.dispose();
  }

  Future<String?> resolveEntityPathFast(AssetEntity entity) async {
    final cached = resolvedPathCache[entity.id];
    if (cached != null && cached.isNotEmpty && await File(cached).exists()) {
      return cached;
    }
    try {
      final file = await entity.file;
      if (file != null && file.path.isNotEmpty) {
        resolvedPathCache[entity.id] = file.path;
        _schedulePersistPaths();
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

  /// استخراج الصورة المصغرة (30% من منتصف الفيديو، أو غلاف الألبوم لملفات الصوت)
  Future<Uint8List?> getThumbnailByIdOrEntity({
    required String videoId,
    AssetEntity? entity,
  }) async {
    final cached = thumbnailCache[videoId];
    if (cached != null) return cached;
    if (videoId.isEmpty || _loadingThumbnails.contains(videoId)) return null;

    if (_diskThumbDir != null) {
      try {
        final safeName = videoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final diskFile = File('${_diskThumbDir!.path}/$safeName.jpg');
        if (await diskFile.exists()) {
          final diskBytes = await diskFile.readAsBytes();
          if (diskBytes.isNotEmpty) {
            thumbnailCache[videoId] = diskBytes;
            _scheduleThumbNotify();
            return diskBytes;
          }
        }
      } catch (_) {}
    }

    if (_activeThumbJobs >= _maxConcurrentThumbJobs) return null;

    _loadingThumbnails.add(videoId);
    _activeThumbJobs++;
    try {
      AssetEntity? targetEntity = entity;
      targetEntity ??= await AssetEntity.fromId(videoId);
      if (targetEntity == null) return null;

      Uint8List? bytes;
      final filePath = await resolveEntityPathFast(targetEntity);
      if (filePath != null && filePath.isNotEmpty) {
        try {
          bytes = await _exoChannel.invokeMethod<Uint8List>(
            'extractMidThumbnail',
            filePath,
          );
        } catch (_) {}
      }

      bytes ??= await targetEntity.thumbnailDataWithSize(
        const ThumbnailSize(360, 210),
        quality: 82,
      );

      if (bytes != null && bytes.isNotEmpty) {
        if (thumbnailCache.length > 420) {
          thumbnailCache.remove(thumbnailCache.keys.first);
        }
        thumbnailCache[videoId] = bytes;
        _scheduleThumbNotify();

        if (_diskThumbDir != null) {
          try {
            final safeName =
                videoId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
            final diskFile = File('${_diskThumbDir!.path}/$safeName.jpg');
            // ignore: unawaited_futures
            diskFile.writeAsBytes(bytes, flush: false);
          } catch (_) {}
        }
        return bytes;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _loadingThumbnails.remove(videoId);
      _activeThumbJobs = (_activeThumbJobs - 1).clamp(0, 10);
    }
  }

  /// تنسيق مسار المجلد الحقيقي الكامل ليعرض كاملاً بوضوح (Internal/... أو SD Card/...)
  ({String subtitle, FolderCategory category}) _classifyFolderWithFullPath(
    AssetPathEntity path,
    String? relativePath,
  ) {
    final nameLower = path.name.toLowerCase();
    final cleanRel = (relativePath ?? '').trim();
    final relLower = cleanRel.toLowerCase();

    final isExternalSd = relLower.contains('/storage/') &&
        !relLower.contains('/storage/emulated/0');

    String trimmed = cleanRel.endsWith('/')
        ? cleanRel.substring(0, cleanRel.length - 1)
        : cleanRel;
    if (trimmed.startsWith('/storage/emulated/0/')) {
      trimmed = trimmed.replaceFirst('/storage/emulated/0/', '');
    } else if (trimmed.startsWith('/')) {
      trimmed = trimmed.substring(1);
    }

    final String fullPathDisplay = trimmed.isEmpty
        ? (isExternalSd ? 'SD Card/${path.name}' : 'Internal/${path.name}')
        : (isExternalSd ? 'SD Card/$trimmed' : 'Internal/$trimmed');

    if (isExternalSd) {
      return (subtitle: fullPathDisplay, category: FolderCategory.sdCard);
    }
    if (nameLower.contains('download') || relLower.contains('download')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.downloads);
    }
    if (nameLower.contains('camera') || relLower.contains('dcim/camera')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.camera);
    }
    if (nameLower.contains('whatsapp')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.whatsapp);
    }
    if (nameLower.contains('telegram')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.telegram);
    }
    if (nameLower.contains('screenshot')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.screenshots);
    }
    if (nameLower.contains('movie') || nameLower.contains('snaptube')) {
      return (subtitle: fullPathDisplay, category: FolderCategory.movies);
    }
    return (subtitle: fullPathDisplay, category: FolderCategory.standard);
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
      diagnosticLog = 'Scanning media folders...';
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

              final sampleAssets =
                  await path.getAssetListPaged(page: 0, size: 10);
              final relPath = sampleAssets.isNotEmpty
                  ? sampleAssets.first.relativePath
                  : null;

              final info = _classifyFolderWithFullPath(path, relPath);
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

      isLoading = false;
      notifyListeners();

      // ignore: unawaited_futures
      _lazyLoadSecondaryAssets(filterOption);
    } catch (e, stack) {
      if (!silent) {
        errorDetails = 'MEDIA SCAN EXCEPTION:\n$e\n\nSTACK TRACE:\n$stack';
      }
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _lazyLoadSecondaryAssets(FilterOptionGroup filterOption) async {
    try {
      for (final recent in recentlyWatched.take(8)) {
        if (recent.id.isNotEmpty && !thumbnailCache.containsKey(recent.id)) {
          await getThumbnailByIdOrEntity(videoId: recent.id);
        }
      }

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
            size: audioCount < 150 ? audioCount : 150,
          );
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  List<AssetPathEntity> get filteredFolders {
    var list = videoFolders.where((f) {
      if (searchQuery.isEmpty) return true;
      final q = searchQuery.toLowerCase();
      final sub = (folderSubtitles[f.id] ?? '').toLowerCase();
      return f.name.toLowerCase().contains(q) || sub.contains(q);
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
    if (query.trim().isNotEmpty && hasMoreVideos && allVideos.length < 300) {
      // ignore: unawaited_futures
      loadMoreVideos();
    }
    notifyListeners();
  }

  void toggleGridView() {
    isGridView = !isGridView;
    notifyListeners();
  }

  Future<void> saveWatchProgress(RecentVideoItem item) async {
    if (item.durationMs <= 0) return;
    recentlyWatched.removeWhere(
      (e) =>
          (item.id.isNotEmpty && e.id == item.id) ||
          (item.path.isNotEmpty && e.path == item.path),
    );
    recentlyWatched.insert(0, item);
    if (recentlyWatched.length > 20) {
      recentlyWatched = recentlyWatched.sublist(0, 20);
    }
    if (item.id.isNotEmpty && !thumbnailCache.containsKey(item.id)) {
      // ignore: unawaited_futures
      getThumbnailByIdOrEntity(videoId: item.id);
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

  int getSavedPositionMs(String path, {String? mediaId}) {
    for (final item in recentlyWatched) {
      if (mediaId != null && mediaId.isNotEmpty && item.id == mediaId) {
        return item.positionMs;
      }
      if (path.isNotEmpty && item.path == path) {
        return item.positionMs;
      }
    }
    return 0;
  }
}