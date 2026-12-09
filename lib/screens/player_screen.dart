import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import '../providers/media_provider.dart';
import '../widgets/gesture_overlay.dart';
import '../widgets/kawlani_snake_widgets.dart';
import 'settings_screen.dart';

enum PlayerRotationMode { autoRotate, landscape, portrait }

enum VideoFitMode { contain, cover, fill }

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

  Future<String?> resolvePath(MediaProvider? provider) async {
    if (filePath != null && filePath!.isNotEmpty) return filePath;
    if (asset != null) {
      if (provider != null) {
        filePath = await provider.resolveEntityPathFast(asset!);
      } else {
        final f = await asset!.file;
        filePath = f?.path;
      }
    }
    return filePath;
  }
}

class PlayerScreen extends StatefulWidget {
  final String filePath;
  final String title;
  final String mediaId;
  final List<PlayerQueueItem> playlist;
  final int initialIndex;
  final bool startInBackgroundAudio;
  final int initialWidth;
  final int initialHeight;

  const PlayerScreen({
    super.key,
    required this.filePath,
    required this.title,
    required this.mediaId,
    this.playlist = const [],
    this.initialIndex = 0,
    this.startInBackgroundAudio = false,
    this.initialWidth = 0,
    this.initialHeight = 0,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  static const _pipChannel = MethodChannel('com.alkawlani.kawlani_player/pip');
  static const _bgAudioChannel =
      MethodChannel('com.alkawlani.kawlani_player/background_audio');
  static const _volumeChannel =
      MethodChannel('com.alkawlani.kawlani_player/system_volume');

  late final Player _player;
  late final VideoController _controller;
  MediaProvider? _mediaProvider;

  late List<PlayerQueueItem> _queue;
  late int _currentIndex;
  String _activeResolvedPath = '';

  bool _showControls = true;
  bool _isScreenLocked = false;
  bool _isLooping = false;
  bool _autoContinueNext = true;
  bool _backgroundAudioActive = false;
  bool _isVideoSurfaceReady = false;
  bool _isMuted = false;
  bool _isExiting = false;
  bool _isDisposed = false;
  bool _isSwitchingTrack = false;

  int _pendingResumeMs = 0;
  bool _isApplyingResume = false;
  int _loadGeneration = 0;
  int _lastKnownW = 0;
  int _lastKnownH = 0;

  double _playbackSpeed = 1.0;
  double _volumeBoostPercent = 100.0;
  double _preMuteVolume = 100.0;
  PlayerRotationMode _rotationMode = PlayerRotationMode.autoRotate;
  VideoFitMode _fitMode = VideoFitMode.contain;
  String? _hudStatusMessage;
  Timer? _hudTimer;
  Timer? _revealSafetyTimer;
  Timer? _dimensionStabilizeTimer;
  Timer? _progressAutoSaveTimer;
  String? _playerError;
  Timer? _hideTimer;

  String get _currentTitle =>
      _queue.isNotEmpty ? _queue[_currentIndex].title : widget.title;

  String get _currentId =>
      _queue.isNotEmpty ? _queue[_currentIndex].id : widget.mediaId;

  bool get _hasPrevious => _queue.length > 1 && _currentIndex > 0;

  bool get _hasNext =>
      _queue.length > 1 && _currentIndex < _queue.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaProvider ??= Provider.of<MediaProvider>(context, listen: false);
    if (_mediaProvider != null && _currentId.isNotEmpty) {
      _mediaProvider!.markVideoAsSeen(_currentId);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);

    _backgroundAudioActive = widget.startInBackgroundAudio;

    _bgAudioChannel.setMethodCallHandler(_handleNativeNotificationAction);
    _volumeChannel.setMethodCallHandler(_handleNativeVolumeEvent);
    _syncInitialSystemVolume();

    _activeResolvedPath = widget.filePath;
    if (widget.playlist.isNotEmpty) {
      _queue = widget.playlist;
      _currentIndex = widget.initialIndex.clamp(0, _queue.length - 1);
      _queue[_currentIndex].filePath = widget.filePath;
    } else {
      _queue = [
        PlayerQueueItem(
          id: widget.mediaId,
          title: widget.title,
          filePath: widget.filePath,
          initialWidth: widget.initialWidth,
          initialHeight: widget.initialHeight,
        ),
      ];
      _currentIndex = 0;
    }

    // قراءة الأبعاد الأولية فوراً (0ms) إن توفرت من القائمة
    final firstItem = _queue[_currentIndex];
    _lastKnownW = firstItem.initialWidth > 0
        ? firstItem.initialWidth
        : (firstItem.asset?.width ?? widget.initialWidth);
    _lastKnownH = firstItem.initialHeight > 0
        ? firstItem.initialHeight
        : (firstItem.asset?.height ?? widget.initialHeight);

    try {
      _player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 64 * 1024 * 1024,
        ),
      );

      _configureLightningEngine();

      _controller = VideoController(
        _player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );

      _player.stream.duration.listen((dur) {
        if (!mounted || _isDisposed) return;
        if (dur > Duration.zero && _pendingResumeMs > 1500) {
          _tryExecutePendingResume(_loadGeneration);
        }
      });

      _player.stream.playing.listen((playing) {
        if (_isDisposed) return;
        if (playing && _pendingResumeMs > 1500) {
          _tryExecutePendingResume(_loadGeneration);
        }
        if (_backgroundAudioActive) {
          _syncBackgroundNotification(isPlaying: playing);
        }
      });

      _player.stream.width.listen((w) {
        if (!mounted || _isDisposed) return;
        if (w != null && w > 0) {
          _onVideoDimensionsReported(
              w, _player.state.height ?? 0, _loadGeneration);
        }
      });

      _player.stream.height.listen((h) {
        if (!mounted || _isDisposed) return;
        if (h != null && h > 0) {
          _onVideoDimensionsReported(
              _player.state.width ?? 0, h, _loadGeneration);
        }
      });

      _player.stream.position.listen((pos) {
        if (!mounted || _isDisposed) return;
        if (_pendingResumeMs > 1500 && pos > Duration.zero) {
          _tryExecutePendingResume(_loadGeneration);
        }
        if (!_isVideoSurfaceReady) {
          final w = _player.state.width ?? 0;
          final h = _player.state.height ?? 0;
          if (w > 0 && h > 0 && pos >= const Duration(milliseconds: 120)) {
            _onVideoDimensionsReported(w, h, _loadGeneration);
          }
        }
      });

      _player.stream.error.listen((err) {
        if (!mounted || _isDisposed) return;
        if (err.isNotEmpty) {
          setState(() => _playerError = 'PLAYER ENGINE ERROR:\n$err');
        }
      });

      _player.stream.completed.listen((completed) {
        if (!mounted || _isDisposed || !completed) return;
        if (_isLooping) {
          _player.seek(Duration.zero);
          _player.play();
        } else if (_autoContinueNext && _hasNext) {
          _playAtIndex(_currentIndex + 1);
        }
      });

      _progressAutoSaveTimer =
          Timer.periodic(const Duration(seconds: 4), (_) {
        if (!_isDisposed && !_isExiting && _player.state.playing) {
          _saveProgress();
        }
      });

      _loadCurrentMedia();
    } catch (e, st) {
      _playerError = 'PLAYER INITIALIZATION ERROR:\n$e\n\n$st';
    }

    _startHideTimer();
  }

  Future<void> _tryExecutePendingResume(int generation) async {
    if (_isDisposed ||
        _isApplyingResume ||
        generation != _loadGeneration ||
        _pendingResumeMs <= 1500) {
      return;
    }

    final dur = _player.state.duration;
    if (dur <= Duration.zero) return;

    final targetMs = _pendingResumeMs;
    if (targetMs >= dur.inMilliseconds - 2000) {
      _pendingResumeMs = 0;
      return;
    }

    _isApplyingResume = true;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_isDisposed || generation != _loadGeneration) return;

      await _player.seek(Duration(milliseconds: targetMs));
      _pendingResumeMs = 0;
    } catch (_) {
    } finally {
      _isApplyingResume = false;
    }
  }

  void _onVideoDimensionsReported(int w, int h, int generation) {
    if (_isDisposed || generation != _loadGeneration || _isVideoSurfaceReady) {
      return;
    }
    if (w <= 0 || h <= 0) return;

    final matchedPreloaded = (w == _lastKnownW && h == _lastKnownH);
    _lastKnownW = w;
    _lastKnownH = h;
    _dimensionStabilizeTimer?.cancel();

    // إذا تطابقت الأبعاد مع الممررة مسبقاً نكشف الفيديو فوراً بعد إطار واحد (80ms)
    final delayMs = matchedPreloaded ? 80 : 200;
    _dimensionStabilizeTimer = Timer(Duration(milliseconds: delayMs), () {
      if (mounted &&
          !_isDisposed &&
          generation == _loadGeneration &&
          !_isVideoSurfaceReady) {
        setState(() => _isVideoSurfaceReady = true);
      }
    });
  }

  Future<void> _configureLightningEngine() async {
    try {
      final native = _player.platform as dynamic;
      await native.setProperty('hr-seek', 'yes');
      await native.setProperty('demuxer-max-bytes', '150MiB');
      await native.setProperty('demuxer-readahead-secs', '30');
      await native.setProperty('cache', 'yes');
      await native.setProperty('video-sync', 'display-resample');
      await native.setProperty('scale', 'bilinear');
      await native.setProperty('keep-open', 'yes');
      await native.setProperty('vd-lavc-fast', 'yes');
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isDisposed || _isExiting) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _saveProgress();
      if (!_backgroundAudioActive && _player.state.playing) {
        _player.pause();
      } else if (_backgroundAudioActive) {
        _syncBackgroundNotification();
      }
    }
  }

  Future<void> _syncInitialSystemVolume() async {
    try {
      final sysVol =
          await _volumeChannel.invokeMethod<double>('getSystemVolume');
      if (sysVol != null && mounted && !_isDisposed) {
        setState(() {
          _volumeBoostPercent = sysVol;
          _isMuted = sysVol <= 0.5;
        });
      }
    } catch (_) {}
  }

  Future<dynamic> _handleNativeVolumeEvent(MethodCall call) async {
    if (!mounted || _isDisposed) return;
    if (call.method == 'onSystemVolumeChanged') {
      final sysPercent = (call.arguments as num?)?.toDouble() ?? 100.0;
      if (_volumeBoostPercent > 100.0 && sysPercent >= 99.0) {
        return;
      }
      setState(() {
        _volumeBoostPercent = sysPercent;
        _isMuted = sysPercent <= 0.5;
      });
      await _player.setVolume(100.0);
    }
  }

  Future<void> _applyUnifiedVolume(double percent) async {
    final clamped = percent.clamp(0.0, 130.0);
    if (clamped <= 100.0) {
      await _volumeChannel.invokeMethod('setSystemVolume', {
        'percent': clamped,
      });
      if (!_isDisposed) await _player.setVolume(100.0);
    } else {
      await _volumeChannel.invokeMethod('setSystemVolume', {
        'percent': 100.0,
      });
      if (!_isDisposed) await _player.setVolume(clamped);
    }
  }

  void _showHudBanner(String text) {
    _hudTimer?.cancel();
    setState(() => _hudStatusMessage = text);
    _hudTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && !_isDisposed) {
        setState(() => _hudStatusMessage = null);
      }
    });
  }

  Future<dynamic> _handleNativeNotificationAction(MethodCall call) async {
    if (!mounted || _isDisposed) return;
    switch (call.method) {
      case 'onNotificationPrevious':
        if (_hasPrevious) await _playAtIndex(_currentIndex - 1);
        break;
      case 'onNotificationTogglePlay':
        await _togglePlayPauseInstant();
        break;
      case 'onNotificationNext':
        if (_hasNext) await _playAtIndex(_currentIndex + 1);
        break;
      case 'onNotificationModeChanged':
        final args = call.arguments as Map?;
        setState(() {
          _isLooping = (args?['loop'] as bool?) ?? _isLooping;
          _autoContinueNext =
              (args?['autoContinue'] as bool?) ?? _autoContinueNext;
        });
        await _player.setPlaylistMode(
            _isLooping ? PlaylistMode.single : PlaylistMode.none);
        break;
      case 'onNotificationClose':
        await _player.pause();
        if (mounted) setState(() => _backgroundAudioActive = false);
        break;
    }
  }

  Future<void> _exitPlayerSmoothly() async {
    if (_isExiting) return;
    _isExiting = true;
    _saveProgress();

    final currentPosMs = _player.state.position.inMilliseconds;
    final wasPlaying = _player.state.playing;
    final keepPlayingInBg = _backgroundAudioActive && wasPlaying;

    try {
      await _player.pause();
    } catch (_) {}

    if (keepPlayingInBg && _mediaProvider != null) {
      final bgQueue = _queue
          .map(
            (q) => BgAudioQueueItem(
              id: q.id,
              title: q.title,
              filePath: q.filePath,
              asset: q.asset,
            ),
          )
          .toList();
      // ignore: unawaited_futures
      _mediaProvider!.startIndependentBackgroundAudio(
        filePath: _activeResolvedPath,
        title: _currentTitle,
        mediaId: _currentId,
        queue: bgQueue,
        startIndex: _currentIndex,
        initialPositionMs: currentPosMs,
        isLooping: _isLooping,
        autoContinue: _autoContinueNext,
      );
    }

    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _loadCurrentMedia() async {
    if (_isDisposed) return;
    final currentGen = ++_loadGeneration;
    try {
      _playerError = null;
      _revealSafetyTimer?.cancel();
      _dimensionStabilizeTimer?.cancel();
      _isApplyingResume = false;

      final item = _queue[_currentIndex];
      // تعيين الأبعاد المسبقة للعنصر الحالي فوراً (0ms)
      _lastKnownW = item.initialWidth > 0
          ? item.initialWidth
          : (item.asset?.width ?? 0);
      _lastKnownH = item.initialHeight > 0
          ? item.initialHeight
          : (item.asset?.height ?? 0);

      if (mounted) {
        setState(() => _isVideoSurfaceReady = false);
      }

      final resolved = await item.resolvePath(_mediaProvider);
      if (resolved == null ||
          resolved.isEmpty ||
          _isDisposed ||
          currentGen != _loadGeneration) {
        if (mounted && !_isDisposed && currentGen == _loadGeneration) {
          setState(() => _playerError = 'Unable to locate media file');
        }
        return;
      }
      _activeResolvedPath = resolved;

      // التحميل المسبق لمسارات الفيديوهات المجاورة لتنقل فوري بدون تأخير
      for (final offset in [-1, 1, 2]) {
        final adjIdx = _currentIndex + offset;
        if (adjIdx >= 0 && adjIdx < _queue.length) {
          // ignore: unawaited_futures
          _queue[adjIdx].resolvePath(_mediaProvider);
        }
      }

      if (_mediaProvider?.bgAudioActive == true) {
        await _mediaProvider!.stopIndependentBackgroundAudio();
      }

      await MediaProvider.registerAndStopPreviousPlayer(_player);
      if (_isDisposed || currentGen != _loadGeneration) return;

      _pendingResumeMs = _mediaProvider?.getSavedPositionMs(
            _activeResolvedPath,
            mediaId: _currentId,
          ) ??
          0;

      // فتح الملف الجديد مباشرة مع الإبقاء على سطح الهاردوير نشطاً لمنع الاهتزاز
      await _player.open(Media(_activeResolvedPath), play: true);
      if (_isDisposed || currentGen != _loadGeneration) return;

      await _player.setRate(_playbackSpeed);
      await _applyUnifiedVolume(_isMuted ? 0.0 : _volumeBoostPercent);
      await _player.setPlaylistMode(
          _isLooping ? PlaylistMode.single : PlaylistMode.none);

      _mediaProvider?.markVideoAsSeen(_currentId);

      if (_pendingResumeMs > 1500) {
        await _tryExecutePendingResume(currentGen);
      }

      _revealSafetyTimer = Timer(const Duration(milliseconds: 850), () {
        if (mounted &&
            !_isDisposed &&
            currentGen == _loadGeneration &&
            !_isVideoSurfaceReady) {
          setState(() => _isVideoSurfaceReady = true);
        }
      });

      if (_backgroundAudioActive && !_isDisposed) {
        await _syncBackgroundNotification(isPlaying: true);
      }
    } catch (e, st) {
      if (mounted && !_isDisposed && currentGen == _loadGeneration) {
        setState(() => _playerError = 'OPEN MEDIA ERROR:\n$e\n\n$st');
      }
    }
  }

  Future<void> _playAtIndex(int index) async {
    if (_isDisposed ||
        _isSwitchingTrack ||
        index < 0 ||
        index >= _queue.length) {
      return;
    }
    _isSwitchingTrack = true;
    try {
      _saveProgress();
      final nextItem = _queue[index];
      setState(() {
        _currentIndex = index;
        _playerError = null;
        _isVideoSurfaceReady = false;
        _lastKnownW = nextItem.initialWidth > 0
            ? nextItem.initialWidth
            : (nextItem.asset?.width ?? 0);
        _lastKnownH = nextItem.initialHeight > 0
            ? nextItem.initialHeight
            : (nextItem.asset?.height ?? 0);
      });
      await _loadCurrentMedia();
    } finally {
      _isSwitchingTrack = false;
    }
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_isDisposed && _showControls) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _startHideTimer();
  }

  Future<void> _togglePlayPauseInstant() async {
    if (_isDisposed) return;
    try {
      final currentlyPlaying = _player.state.playing;
      if (currentlyPlaying) {
        await _player.pause();
        _saveProgress();
      } else {
        await _player.play();
      }
      if (mounted && !_isDisposed) setState(() {});
    } catch (_) {}
  }

  Future<void> _toggleMuteInstant() async {
    if (_isDisposed) return;
    try {
      if (!_isMuted) {
        _preMuteVolume =
            _volumeBoostPercent > 5.0 ? _volumeBoostPercent : 70.0;
        await _applyUnifiedVolume(0.0);
        if (mounted) {
          setState(() {
            _isMuted = true;
            _volumeBoostPercent = 0.0;
          });
          _showHudBanner('Muted');
        }
      } else {
        final restore = _preMuteVolume > 5.0 ? _preMuteVolume : 70.0;
        await _applyUnifiedVolume(restore);
        if (mounted) {
          setState(() {
            _isMuted = false;
            _volumeBoostPercent = restore;
          });
          _showHudBanner('Volume: ${restore.round()}%');
        }
      }
    } catch (_) {}
  }

  void _cycleVideoFitMode() {
    final next = switch (_fitMode) {
      VideoFitMode.contain => VideoFitMode.cover,
      VideoFitMode.cover => VideoFitMode.fill,
      VideoFitMode.fill => VideoFitMode.contain,
    };
    setState(() => _fitMode = next);
    _showHudBanner('Fit: ${_fitModeLabel()}');
    _startHideTimer();
  }

  BoxFit _currentBoxFit() {
    return switch (_fitMode) {
      VideoFitMode.contain => BoxFit.contain,
      VideoFitMode.cover => BoxFit.cover,
      VideoFitMode.fill => BoxFit.fill,
    };
  }

  String _fitModeLabel() {
    return switch (_fitMode) {
      VideoFitMode.contain => 'Original',
      VideoFitMode.cover => 'Fill Screen',
      VideoFitMode.fill => 'Stretch',
    };
  }

  IconData _fitModeIcon() {
    return switch (_fitMode) {
      VideoFitMode.contain => Icons.fit_screen_rounded,
      VideoFitMode.cover => Icons.crop_free_rounded,
      VideoFitMode.fill => Icons.aspect_ratio_rounded,
    };
  }

  Future<void> _cycleRotationMode() async {
    try {
      final next = switch (_rotationMode) {
        PlayerRotationMode.autoRotate => PlayerRotationMode.landscape,
        PlayerRotationMode.landscape => PlayerRotationMode.portrait,
        PlayerRotationMode.portrait => PlayerRotationMode.autoRotate,
      };

      switch (next) {
        case PlayerRotationMode.autoRotate:
          await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
          break;
        case PlayerRotationMode.landscape:
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
          break;
        case PlayerRotationMode.portrait:
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
          ]);
          break;
      }

      if (mounted) {
        setState(() => _rotationMode = next);
        _showHudBanner('Orientation: ${_rotationLabel()}');
      }
    } catch (_) {}
  }

  String _rotationLabel() {
    return switch (_rotationMode) {
      PlayerRotationMode.autoRotate => 'Auto',
      PlayerRotationMode.landscape => 'Land',
      PlayerRotationMode.portrait => 'Port',
    };
  }

  IconData _rotationIcon() {
    return switch (_rotationMode) {
      PlayerRotationMode.autoRotate => Icons.screen_rotation_rounded,
      PlayerRotationMode.landscape => Icons.stay_current_landscape_rounded,
      PlayerRotationMode.portrait => Icons.stay_current_portrait_rounded,
    };
  }

  Future<void> _enterPipMode() async {
    try {
      await _pipChannel.invokeMethod('enterPip');
    } catch (e) {
      if (mounted) {
        setState(() => _playerError = 'PICTURE-IN-PICTURE ERROR:\n$e');
      }
    }
  }

  Future<void> _toggleBackgroundAudioMode() async {
    try {
      final nextState = !_backgroundAudioActive;
      setState(() => _backgroundAudioActive = nextState);

      await _bgAudioChannel.invokeMethod(
        nextState ? 'startBackgroundAudio' : 'stopBackgroundAudio',
        {
          'title': _currentTitle,
          'path': _activeResolvedPath,
          'loop': _isLooping,
          'autoContinue': _autoContinueNext,
          'hasPrevious': _hasPrevious,
          'hasNext': _hasNext,
          'isPlaying': _player.state.playing,
          'accentColor':
              AppThemeController.activeTheme.value.primaryColor.toARGB32(),
        },
      );
      if (nextState) {
        _showHudBanner('Background Audio Active');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _playerError = 'BACKGROUND AUDIO ERROR:\n$e');
      }
    }
  }

  Future<void> _syncBackgroundNotification({bool? isPlaying}) async {
    try {
      await _bgAudioChannel.invokeMethod('updateNotification', {
        'title': _currentTitle,
        'path': _activeResolvedPath,
        'loop': _isLooping,
        'autoContinue': _autoContinueNext,
        'hasPrevious': _hasPrevious,
        'hasNext': _hasNext,
        'isPlaying': isPlaying ?? _player.state.playing,
        'accentColor':
            AppThemeController.activeTheme.value.primaryColor.toARGB32(),
      });
    } catch (_) {}
  }

  void _saveProgress() {
    if (_isDisposed) return;
    try {
      final provider = _mediaProvider;
      if (provider == null || _activeResolvedPath.isEmpty) return;
      final pos = _player.state.position.inMilliseconds;
      final dur = _player.state.duration.inMilliseconds;
      if (dur > 0 && pos > 0) {
        provider.saveWatchProgress(
          RecentVideoItem(
            id: _currentId,
            title: _currentTitle,
            path: _activeResolvedPath,
            positionMs: pos,
            durationMs: dur,
            width: _lastKnownW,
            height: _lastKnownH,
            durationSec: dur ~/ 1000,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    _revealSafetyTimer?.cancel();
    _dimensionStabilizeTimer?.cancel();
    _progressAutoSaveTimer?.cancel();
    if (_mediaProvider?.bgAudioActive == true) {
      _mediaProvider!.attachBgNotificationHandler();
    } else {
      _bgAudioChannel.setMethodCallHandler(null);
    }
    _volumeChannel.setMethodCallHandler(null);
    MediaProvider.releasePlayer(_player);
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _showBoostSheet() {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final boostAmount =
                ((_volumeBoostPercent - 100.0).clamp(0.0, 30.0)).round();
            final isOverNormal = _volumeBoostPercent > 100.0;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'System Volume & +30% Boost',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          boostAmount > 0
                              ? '100% +$boostAmount% Boost'
                              : '${_volumeBoostPercent.round()}%',
                          style: TextStyle(
                            color: isOverNormal ? Colors.redAccent : accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Slider(
                      value: _volumeBoostPercent,
                      min: 0.0,
                      max: 130.0,
                      activeColor: isOverNormal ? Colors.redAccent : accent,
                      inactiveColor: Colors.white24,
                      onChanged: (val) async {
                        setModalState(() => _volumeBoostPercent = val);
                        setState(() {
                          _volumeBoostPercent = val;
                          _isMuted = val <= 0.5;
                        });
                        await _applyUnifiedVolume(val);
                      },
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () async {
                            setModalState(() => _volumeBoostPercent = 100.0);
                            setState(() {
                              _volumeBoostPercent = 100.0;
                              _isMuted = false;
                            });
                            await _applyUnifiedVolume(100.0);
                          },
                          child: const Text('Phone Max 100%',
                              style: TextStyle(color: Colors.white70)),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            setModalState(() => _volumeBoostPercent = 130.0);
                            setState(() {
                              _volumeBoostPercent = 130.0;
                              _isMuted = false;
                            });
                            await _applyUnifiedVolume(130.0);
                          },
                          child: const Text('Max +30% Boost'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showOptionsSheet() {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Play Options',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white70),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      shrinkWrap: true,
                      crossAxisCount: 4,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 12,
                      children: [
                        _optionButton(
                          Icons.volume_up_rounded,
                          '+30% Boost',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            _showBoostSheet();
                          },
                        ),
                        _optionButton(
                          Icons.headphones_rounded,
                          _backgroundAudioActive ? 'Bg On' : 'Bg Audio',
                          accent,
                          () {
                            _toggleBackgroundAudioMode();
                            setSheetState(() {});
                          },
                          isActive: _backgroundAudioActive,
                        ),
                        _optionButton(
                          Icons.picture_in_picture_alt_rounded,
                          'Pop-up Play',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            _enterPipMode();
                          },
                        ),
                        _optionButton(
                          Icons.speed_rounded,
                          'Speed ${_playbackSpeed}x',
                          accent,
                          () {
                            _cycleSpeed();
                            setSheetState(() {});
                          },
                          isActive: _playbackSpeed != 1.0,
                        ),
                        _optionButton(
                          _isLooping
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          _isLooping ? 'Loop (1) On' : 'Loop Off',
                          accent,
                          () {
                            setState(() => _isLooping = !_isLooping);
                            setSheetState(() {});
                            _player.setPlaylistMode(_isLooping
                                ? PlaylistMode.single
                                : PlaylistMode.none);
                            _syncBackgroundNotification();
                          },
                          isActive: _isLooping,
                        ),
                        _optionButton(
                          Icons.playlist_play_rounded,
                          _autoContinueNext ? 'Auto Next On' : 'Auto Next Off',
                          accent,
                          () {
                            setState(
                                () => _autoContinueNext = !_autoContinueNext);
                            setSheetState(() {});
                            _syncBackgroundNotification();
                          },
                          isActive: _autoContinueNext,
                        ),
                        _optionButton(
                          _fitModeIcon(),
                          _fitModeLabel(),
                          accent,
                          () {
                            _cycleVideoFitMode();
                            setSheetState(() {});
                          },
                          isActive: _fitMode != VideoFitMode.contain,
                        ),
                        _optionButton(
                          Icons.lock_outline_rounded,
                          'Lock Screen',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            setState(() => _isScreenLocked = true);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _optionButton(
    IconData icon,
    String label,
    Color accent,
    VoidCallback onTap, {
    bool isActive = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isActive ? accent : Colors.white24,
                width: isActive ? 1.8 : 1.0,
              ),
              color:
                  isActive ? accent.withValues(alpha: 0.22) : Colors.black26,
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isActive ? accent : Colors.white70,
              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  void _cycleSpeed() {
    final speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final nextIdx = (speeds.indexOf(_playbackSpeed) + 1) % speeds.length;
    setState(() => _playbackSpeed = speeds[nextIdx]);
    _player.setRate(_playbackSpeed);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final boostExtra =
        ((_volumeBoostPercent - 100.0).clamp(0.0, 30.0)).round();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _exitPlayerSmoothly();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: KawlaniGestureOverlay(
          player: _player,
          isScreenLocked: _isScreenLocked,
          currentVolumePercent: _volumeBoostPercent,
          onToggleControls: _toggleControls,
          onTogglePlayPause: _togglePlayPauseInstant,
          onHoldSpeedChanged: (holdSpeed) {
            if (_isDisposed) return;
            final targetSpeed = holdSpeed ?? _playbackSpeed;
            _player.setRate(targetSpeed);
          },
          onVolumeBoostChanged: (vol) {
            setState(() {
              _volumeBoostPercent = vol;
              _isMuted = vol <= 0.5;
            });
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: _backgroundAudioActive
                    ? Center(
                        child: StreamBuilder<bool>(
                          stream: _player.stream.playing,
                          initialData: _player.state.playing,
                          builder: (_, snap) => KawlaniSnakeAudioDisc(
                            isPlaying: snap.data ?? _player.state.playing,
                            title: _currentTitle,
                          ),
                        ),
                      )
                    : AnimatedOpacity(
                        opacity: _isVideoSurfaceReady ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOut,
                        child: Video(
                          controller: _controller,
                          fit: _currentBoxFit(),
                          fill: Colors.black,
                          filterQuality: FilterQuality.medium,
                          controls: NoVideoControls,
                        ),
                      ),
              ),
              if (!_backgroundAudioActive &&
                  !_isVideoSurfaceReady &&
                  _playerError == null)
                Positioned.fill(
                  child: Container(
                    color: Colors.black,
                    child: const Center(
                      child: KawlaniSnakeLoader(size: 64),
                    ),
                  ),
                ),
              if (_hudStatusMessage != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: 0.6)),
                    ),
                    child: Text(
                      _hudStatusMessage!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              if (!_isScreenLocked && _showControls)
                Positioned(
                  left: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _toggleMuteInstant,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: _isMuted ? Colors.redAccent : accent,
                                size: 22,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _isMuted ? 'Mute' : 'Sound',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!_isScreenLocked && _showControls)
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _cycleRotationMode,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(_rotationIcon(), color: accent, size: 22),
                              const SizedBox(height: 2),
                              Text(
                                _rotationLabel(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_playerError != null)
                Center(
                  child: Container(
                    margin: const EdgeInsets.all(20),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF221111),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.redAccent),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Playback Error',
                          style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          _playerError!,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _exitPlayerSmoothly,
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_isScreenLocked && _showControls)
                Positioned(
                  top: 24,
                  left: 24,
                  child: SafeArea(
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: accent),
                      onPressed: () => setState(() => _isScreenLocked = false),
                      icon: const Icon(Icons.lock_open_rounded),
                    ),
                  ),
                ),
              if (!_isScreenLocked && _showControls) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded,
                                color: Colors.white),
                            onPressed: _exitPlayerSmoothly,
                          ),
                          Expanded(
                            child: Text(
                              _currentTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Background Audio',
                            icon: Icon(
                              Icons.headphones_rounded,
                              color: _backgroundAudioActive
                                  ? accent
                                  : Colors.white,
                            ),
                            onPressed: _toggleBackgroundAudioMode,
                          ),
                          IconButton(
                            tooltip: '+30% Volume Boost',
                            icon: Icon(
                              Icons.graphic_eq_rounded,
                              color: boostExtra > 0 ? Colors.redAccent : accent,
                            ),
                            onPressed: _showBoostSheet,
                          ),
                          IconButton(
                            icon: const Icon(Icons.more_vert_rounded,
                                color: Colors.white),
                            onPressed: _showOptionsSheet,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: StreamBuilder<Duration>(
                        stream: _player.stream.position,
                        builder: (context, snapshot) {
                          final pos = snapshot.data ?? _player.state.position;
                          final dur = _player.state.duration;
                          final maxMs = dur.inMilliseconds > 0
                              ? dur.inMilliseconds
                              : 1;
                          final ratio =
                              (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(_formatDuration(pos),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: KawlaniSnakeSeekBar(
                                      progress: ratio,
                                      isPlaying: _player.state.playing,
                                      onSeekRatio: (r) {
                                        if (!_isDisposed &&
                                            dur.inMilliseconds > 0) {
                                          _player.seek(Duration(
                                              milliseconds:
                                                  (r * dur.inMilliseconds)
                                                      .round()));
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(_formatDuration(dur),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 12)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  IconButton(
                                    tooltip: 'Lock Screen',
                                    icon: const Icon(Icons.lock_outline_rounded,
                                        color: Colors.white),
                                    onPressed: () =>
                                        setState(() => _isScreenLocked = true),
                                  ),
                                  IconButton(
                                    tooltip: 'Previous Video',
                                    icon: Icon(
                                      Icons.skip_previous_rounded,
                                      color: _hasPrevious
                                          ? Colors.white
                                          : Colors.white24,
                                      size: 32,
                                    ),
                                    onPressed: _hasPrevious
                                        ? () => _playAtIndex(_currentIndex - 1)
                                        : null,
                                  ),
                                  StreamBuilder<bool>(
                                    stream: _player.stream.playing,
                                    initialData: _player.state.playing,
                                    builder: (context, playingSnap) {
                                      final isPlaying = playingSnap.data ??
                                          _player.state.playing;
                                      return IconButton.filled(
                                        style: IconButton.styleFrom(
                                          backgroundColor: accent,
                                          foregroundColor: Colors.black,
                                        ),
                                        iconSize: 34,
                                        icon: Icon(isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded),
                                        onPressed: _togglePlayPauseInstant,
                                      );
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Next Video',
                                    icon: Icon(
                                      Icons.skip_next_rounded,
                                      color: _hasNext
                                          ? Colors.white
                                          : Colors.white24,
                                      size: 32,
                                    ),
                                    onPressed: _hasNext
                                        ? () => _playAtIndex(_currentIndex + 1)
                                        : null,
                                  ),
                                  IconButton(
                                    tooltip: 'Fit (${_fitModeLabel()})',
                                    icon: Icon(_fitModeIcon(),
                                        color: _fitMode != VideoFitMode.contain
                                            ? accent
                                            : Colors.white),
                                    onPressed: _cycleVideoFitMode,
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}