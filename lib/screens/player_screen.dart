import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  final Uint8List? initialThumbnail;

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
    this.initialThumbnail,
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
  static const _windowChannel =
      MethodChannel('com.alkawlani.kawlani_player/window_mode');
  static const _exoChannel =
      MethodChannel('com.alkawlani.kawlani_player/exo_player');

  MediaProvider? _mediaProvider;

  late List<PlayerQueueItem> _queue;
  late int _currentIndex;
  String _activeResolvedPath = '';

  int _positionMs = 0;
  int _durationMs = 0;
  bool _isPlaying = true;
  int _videoWidth = 0;
  int _videoHeight = 0;

  bool _showControls = true;
  bool _isScreenLocked = false;
  bool _isLooping = false;
  bool _autoContinueNext = true;
  bool _backgroundAudioActive = false;
  bool _isMuted = false;
  bool _isExiting = false;
  bool _isDisposed = false;
  bool _isSwitchingTrack = false;

  double _playbackSpeed = 1.0;
  double _volumeBoostPercent = 100.0;
  double _preMuteVolume = 100.0;
  PlayerRotationMode _rotationMode = PlayerRotationMode.autoRotate;
  VideoFitMode _fitMode = VideoFitMode.contain;
  String? _hudStatusMessage;
  Timer? _hudTimer;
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

    _windowChannel.invokeMethod('setImmersive', true);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);

    _backgroundAudioActive = widget.startInBackgroundAudio;
    _videoWidth = widget.initialWidth;
    _videoHeight = widget.initialHeight;

    _exoChannel.setMethodCallHandler(_handleExoEvents);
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

    _progressAutoSaveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_isDisposed && !_isExiting && _isPlaying) {
        _saveProgress();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initNativeExoPlaylist();
    });

    _startHideTimer();
  }

  Future<dynamic> _handleExoEvents(MethodCall call) async {
    if (!mounted || _isDisposed) return;
    switch (call.method) {
      case 'onExoState':
        final args = call.arguments as Map?;
        if (args != null) {
          final pos = (args['positionMs'] as num?)?.toInt() ?? _positionMs;
          final dur = (args['durationMs'] as num?)?.toInt() ?? _durationMs;
          final playing = (args['isPlaying'] as bool?) ?? _isPlaying;
          if (pos != _positionMs ||
              dur != _durationMs ||
              playing != _isPlaying) {
            setState(() {
              _positionMs = pos;
              _durationMs = dur;
              _isPlaying = playing;
            });
          }
          if (_backgroundAudioActive) {
            _syncBackgroundNotification(isPlaying: playing);
          }
        }
        break;
      case 'onExoVideoSize':
        final args = call.arguments as Map?;
        if (args != null) {
          _videoWidth = (args['width'] as num?)?.toInt() ?? _videoWidth;
          _videoHeight = (args['height'] as num?)?.toInt() ?? _videoHeight;
        }
        break;
      case 'onExoIndexChanged':
        final idx = (call.arguments as num?)?.toInt();
        if (idx != null && idx >= 0 && idx < _queue.length) {
          if (idx != _currentIndex) {
            setState(() {
              _currentIndex = idx;
              _activeResolvedPath = _queue[idx].filePath ?? _activeResolvedPath;
              _positionMs = 0;
            });
            _mediaProvider?.markVideoAsSeen(_queue[idx].id);
          }
        }
        break;
      case 'onExoCompleted':
        if (!_isLooping && _autoContinueNext && _hasNext) {
          await _playAtIndex(_currentIndex + 1);
        }
        break;
      case 'onExoError':
        final msg = call.arguments?.toString() ?? 'ExoPlayer Error';
        setState(() => _playerError = msg);
        break;
    }
  }

  Future<void> _initNativeExoPlaylist() async {
    if (_isDisposed) return;
    try {
      if (_mediaProvider?.bgAudioActive == true) {
        await _mediaProvider!.stopIndependentBackgroundAudio();
      }
      if (MediaProvider.activeGlobalPlayer != null) {
        await MediaProvider.activeGlobalPlayer!.pause();
        await MediaProvider.activeGlobalPlayer!.stop();
      }

      // تجميع مسارات القائمة لتمريرها دفعة واحدة لمحرك ExoPlayer للتنقل الفوري
      final paths = <String>[];
      for (int i = 0; i < _queue.length; i++) {
        final q = _queue[i];
        if (q.filePath != null && q.filePath!.isNotEmpty) {
          paths.add(q.filePath!);
        } else {
          final resolved = await q.resolvePath(_mediaProvider);
          paths.add(resolved ?? widget.filePath);
        }
      }

      final resumeMs = _mediaProvider?.getSavedPositionMs(
            _activeResolvedPath,
            mediaId: _currentId,
          ) ??
          0;

      await _exoChannel.invokeMethod('setPlaylistAndPlay', {
        'paths': paths,
        'startIndex': _currentIndex,
        'resumeMs': resumeMs,
      });

      await _exoChannel.invokeMethod('setSpeed', _playbackSpeed);
      await _exoChannel.invokeMethod(
          'setVolumeBoost', _isMuted ? 0.0 : _volumeBoostPercent);
      await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
      await _exoChannel.invokeMethod('setFitMode', _fitMode.name);

      _mediaProvider?.markVideoAsSeen(_currentId);
    } catch (e, st) {
      if (mounted && !_isDisposed) {
        setState(() => _playerError = 'EXO INIT ERROR:\n$e\n\n$st');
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
      final resolved =
          await nextItem.resolvePath(_mediaProvider) ?? widget.filePath;
      final resumeMs = _mediaProvider?.getSavedPositionMs(
            resolved,
            mediaId: nextItem.id,
          ) ??
          0;

      setState(() {
        _currentIndex = index;
        _activeResolvedPath = resolved;
        _positionMs = 0;
        _playerError = null;
      });

      await _exoChannel.invokeMethod('seekToIndex', {
        'index': index,
        'resumeMs': resumeMs,
      });
      _mediaProvider?.markVideoAsSeen(nextItem.id);
    } finally {
      _isSwitchingTrack = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isDisposed || _isExiting) return;
    if (state == AppLifecycleState.resumed) {
      _windowChannel.invokeMethod('setImmersive', true);
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _saveProgress();
      if (!_backgroundAudioActive && _isPlaying) {
        _exoChannel.invokeMethod('pause');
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
      await _exoChannel.invokeMethod('setVolumeBoost', 100.0);
    }
  }

  Future<void> _applyUnifiedVolume(double percent) async {
    final clamped = percent.clamp(0.0, 130.0);
    if (clamped <= 100.0) {
      await _volumeChannel.invokeMethod('setSystemVolume', {
        'percent': clamped,
      });
      await _exoChannel.invokeMethod('setVolumeBoost', 100.0);
    } else {
      await _volumeChannel.invokeMethod('setSystemVolume', {
        'percent': 100.0,
      });
      await _exoChannel.invokeMethod('setVolumeBoost', clamped);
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
        await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
        break;
      case 'onNotificationClose':
        await _exoChannel.invokeMethod('pause');
        if (mounted) setState(() => _backgroundAudioActive = false);
        break;
    }
  }

  Future<void> _exitPlayerSmoothly() async {
    if (_isExiting) return;
    _isExiting = true;
    _saveProgress();

    final keepPlayingInBg = _backgroundAudioActive && _isPlaying;

    try {
      await _exoChannel.invokeMethod('pause');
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
        initialPositionMs: _positionMs,
        isLooping: _isLooping,
        autoContinue: _autoContinueNext,
      );
    }

    await _windowChannel.invokeMethod('setImmersive', false);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

    if (mounted) {
      Navigator.of(context).pop();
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
      if (_isPlaying) {
        await _exoChannel.invokeMethod('pause');
        setState(() => _isPlaying = false);
        _saveProgress();
      } else {
        await _exoChannel.invokeMethod('play');
        setState(() => _isPlaying = true);
      }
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
    _exoChannel.invokeMethod('setFitMode', next.name);
    _showHudBanner('Fit: ${_fitModeLabel()}');
    _startHideTimer();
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
      await _windowChannel.invokeMethod('setImmersive', true);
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
          'isPlaying': _isPlaying,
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
        'isPlaying': isPlaying ?? _isPlaying,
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
      if (_durationMs > 0 && _positionMs > 0) {
        provider.saveWatchProgress(
          RecentVideoItem(
            id: _currentId,
            title: _currentTitle,
            path: _activeResolvedPath,
            positionMs: _positionMs,
            durationMs: _durationMs,
            width: _videoWidth,
            height: _videoHeight,
            durationSec: _durationMs ~/ 1000,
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
    _progressAutoSaveTimer?.cancel();
    _exoChannel.setMethodCallHandler(null);
    if (_mediaProvider?.bgAudioActive == true) {
      _mediaProvider!.attachBgNotificationHandler();
    } else {
      _bgAudioChannel.setMethodCallHandler(null);
    }
    _volumeChannel.setMethodCallHandler(null);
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
                            _exoChannel.invokeMethod(
                                'setRepeatOne', _isLooping);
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
    _exoChannel.invokeMethod('setSpeed', _playbackSpeed);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final boostExtra =
        ((_volumeBoostPercent - 100.0).clamp(0.0, 30.0)).round();
    final maxMs = _durationMs > 0 ? _durationMs : 1;
    final ratio = (_positionMs / maxMs).clamp(0.0, 1.0);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _exitPlayerSmoothly();
        }
      },
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          resizeToAvoidBottomInset: false,
          body: KawlaniGestureOverlay(
            currentPositionMs: _positionMs,
            totalDurationMs: _durationMs,
            onSeekToMs: (ms) {
              setState(() => _positionMs = ms);
              _exoChannel.invokeMethod('seekTo', ms);
            },
            isScreenLocked: _isScreenLocked,
            currentVolumePercent: _volumeBoostPercent,
            onToggleControls: _toggleControls,
            onTogglePlayPause: _togglePlayPauseInstant,
            onHoldSpeedChanged: (holdSpeed) {
              if (_isDisposed) return;
              final targetSpeed = holdSpeed ?? _playbackSpeed;
              _exoChannel.invokeMethod('setSpeed', targetSpeed);
            },
            onVolumeBoostChanged: (vol) {
              setState(() {
                _volumeBoostPercent = vol;
                _isMuted = vol <= 0.5;
              });
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                // سطح ExoPlayer / SurfaceView الأصلي (مطابق لسرعة ونعومة Mi Video)
                Positioned.fill(
                  child: _backgroundAudioActive
                      ? Center(
                          child: KawlaniSnakeAudioDisc(
                            isPlaying: _isPlaying,
                            title: _currentTitle,
                          ),
                        )
                      : const AndroidView(
                          viewType: 'kawlani_exo_surface',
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
                        border:
                            Border.all(color: accent.withValues(alpha: 0.6)),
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
                    top: 36,
                    left: 24,
                    child: IconButton.filled(
                      style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: accent),
                      onPressed: () => setState(() => _isScreenLocked = false),
                      icon: const Icon(Icons.lock_open_rounded),
                    ),
                  ),
                if (!_isScreenLocked && _showControls) ...[
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 32, 12, 10),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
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
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 22),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                  _formatDuration(
                                      Duration(milliseconds: _positionMs)),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: KawlaniSnakeSeekBar(
                                  progress: ratio,
                                  isPlaying: _isPlaying,
                                  onSeekRatio: (r) {
                                    if (!_isDisposed && _durationMs > 0) {
                                      final targetMs =
                                          (r * _durationMs).round();
                                      setState(() => _positionMs = targetMs);
                                      _exoChannel.invokeMethod(
                                          'seekTo', targetMs);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                  _formatDuration(
                                      Duration(milliseconds: _durationMs)),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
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
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: accent,
                                  foregroundColor: Colors.black,
                                ),
                                iconSize: 34,
                                icon: Icon(_isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded),
                                onPressed: _togglePlayPauseInstant,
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
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}