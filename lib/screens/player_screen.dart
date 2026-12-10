import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';
import '../providers/media_provider.dart';
import '../widgets/gesture_overlay.dart';
import '../widgets/kawlani_snake_widgets.dart';
import 'audio_player_screen.dart';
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
  bool _queueHydratedFromProvider = false;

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
  bool _isInPipMode = false;
  bool _isMuted = false;
  bool _isExiting = false;
  bool _isDisposed = false;
  bool _surfaceTransitioning = false;
  int _switchToken = 0;

  String _decoderMode = 'HW+';
  int? _abLoopStartMs;
  int? _abLoopEndMs;
  Timer? _sleepTimer;
  int? _sleepMinutesRemaining;

  double _playbackSpeed = 1.0;
  double _volumeBoostPercent = 100.0;
  double _preMuteVolume = 100.0;
  PlayerRotationMode _rotationMode = PlayerRotationMode.autoRotate;
  VideoFitMode _fitMode = VideoFitMode.contain;
  String? _hudStatusMessage;
  Timer? _hudTimer;
  Timer? _progressAutoSaveTimer;
  Timer? _fastSeekResetTimer;
  String? _playerError;
  Timer? _hideTimer;

  String get _currentTitle =>
      _queue.isNotEmpty ? _queue[_currentIndex].title : widget.title;

  String get _currentId =>
      _queue.isNotEmpty ? _queue[_currentIndex].id : widget.mediaId;

  bool get _hasPrevious => _queue.length > 1;
  bool get _hasNext => _queue.length > 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaProvider ??= Provider.of<MediaProvider>(context, listen: false);
    if (_mediaProvider != null) {
      if (_currentId.isNotEmpty) {
        _mediaProvider!.markVideoAsSeen(_currentId);
      }
      if (!_queueHydratedFromProvider && _queue.length <= 1) {
        _queueHydratedFromProvider = true;
        final orderedList = _mediaProvider!.filteredVideos.isNotEmpty
            ? _mediaProvider!.filteredVideos
            : _mediaProvider!.allVideos;

        if (orderedList.length > 1) {
          final built = orderedList
              .map(
                (v) => PlayerQueueItem(
                  id: v.id,
                  title: v.title ?? 'Video',
                  filePath: v.id == widget.mediaId
                      ? widget.filePath
                      : _mediaProvider!.resolvedPathCache[v.id],
                  asset: v,
                  initialWidth: v.width,
                  initialHeight: v.height,
                ),
              )
              .toList();
          final foundIdx = built.indexWhere(
            (item) =>
                item.id == widget.mediaId || item.filePath == widget.filePath,
          );
          if (foundIdx >= 0) {
            _queue = built;
            _currentIndex = foundIdx;
          } else {
            _queue = [
              PlayerQueueItem(
                id: widget.mediaId,
                title: widget.title,
                filePath: widget.filePath,
                initialWidth: widget.initialWidth,
                initialHeight: widget.initialHeight,
              ),
              ...built,
            ];
            _currentIndex = 0;
          }
        }
      }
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
    _pipChannel.setMethodCallHandler(_handlePipEvents);
    _bgAudioChannel.setMethodCallHandler(_handleNativeNotificationAction);
    _volumeChannel.setMethodCallHandler(_handleNativeVolumeEvent);
    _syncInitialSystemVolume();

    _activeResolvedPath = widget.filePath;
    if (widget.playlist.isNotEmpty) {
      _queue = List<PlayerQueueItem>.from(widget.playlist);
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

  Future<dynamic> _handlePipEvents(MethodCall call) async {
    if (!mounted || _isDisposed) return;
    switch (call.method) {
      case 'onPipModeChanged':
        final active = (call.arguments as bool?) ?? false;
        setState(() {
          _isInPipMode = active;
          if (!active) {
            _showControls = true;
          }
        });
        if (!active) {
          _windowChannel.invokeMethod('setImmersive', true);
          _startHideTimer();
        }
        break;
      case 'onPipPrevious':
        await _playPreviousTrack();
        break;
      case 'onPipNext':
        await _playNextTrack();
        break;
    }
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

          if (_abLoopStartMs != null &&
              _abLoopEndMs != null &&
              _abLoopEndMs! > _abLoopStartMs! &&
              pos >= _abLoopEndMs!) {
            _exoChannel.invokeMethod('seekTo', _abLoopStartMs!);
          }

          if (pos != _positionMs ||
              dur != _durationMs ||
              playing != _isPlaying) {
            setState(() {
              _positionMs = pos;
              _durationMs = dur > 0 ? dur : _durationMs;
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
        if (_surfaceTransitioning) {
          Future<void>.delayed(const Duration(milliseconds: 60), () {
            if (mounted && !_isDisposed) {
              setState(() => _surfaceTransitioning = false);
            }
          });
        }
        break;
      case 'onExoIndexChanged':
        break;
      case 'onExoCompleted':
        _saveProgress(resetToStart: true);
        if (!_isLooping && _autoContinueNext && _hasNext) {
          await _playNextTrack();
        } else if (mounted) {
          setState(() {
            _positionMs = 0;
            _isPlaying = false;
          });
        }
        break;
      case 'onExoError':
        final msg = call.arguments?.toString() ?? 'ExoPlayer Error';
        setState(() {
          _surfaceTransitioning = false;
          _playerError = msg;
        });
        break;
    }
  }

  int _getCleanResumeMs(String path, String mediaId) {
    final saved =
        _mediaProvider?.getSavedPositionMs(path, mediaId: mediaId) ?? 0;
    if (saved <= 1500) return 0;
    if (_durationMs > 0 && saved >= (_durationMs - 1500)) return 0;
    return saved;
  }

  Future<void> _initNativeExoPlaylist() async {
    if (_isDisposed) return;
    try {
      if (_mediaProvider?.bgAudioActive == true) {
        await _mediaProvider!.stopIndependentBackgroundAudio();
      }

      final resumeMs = _getCleanResumeMs(_activeResolvedPath, _currentId);

      await _exoChannel.invokeMethod('setPlaylistAndPlay', {
        'paths': [_activeResolvedPath],
        'startIndex': 0,
        'resumeMs': resumeMs,
      });

      await _exoChannel.invokeMethod('setSpeed', _playbackSpeed);
      await _exoChannel.invokeMethod(
          'setVolumeBoost', _isMuted ? 0.0 : _volumeBoostPercent);
      await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
      await _exoChannel.invokeMethod('setFitMode', _fitMode.name);

      _mediaProvider?.markVideoAsSeen(_currentId);

      if (_queue.length > 1) {
        // ignore: unawaited_futures
        _preResolveSurroundingPaths();
      }
    } catch (e, st) {
      if (mounted && !_isDisposed) {
        setState(() => _playerError = 'EXO INIT ERROR:\n$e\n\n$st');
      }
    }
  }

  Future<void> _preResolveSurroundingPaths() async {
    if (_queue.length <= 1) return;
    for (final offset in [-1, 1, 2, -2]) {
      if (_isDisposed) return;
      final idx = (_currentIndex + offset + _queue.length) % _queue.length;
      await _queue[idx].resolvePath(_mediaProvider);
    }
  }

  Future<void> _playPreviousTrack() async {
    if (_queue.length <= 1) return;
    final prevIdx = (_currentIndex - 1 + _queue.length) % _queue.length;
    await _playAtIndex(prevIdx);
  }

  Future<void> _playNextTrack() async {
    if (_queue.length <= 1) return;
    final nextIdx = (_currentIndex + 1) % _queue.length;
    await _playAtIndex(nextIdx);
  }

  Future<void> _playAtIndex(int index) async {
    if (_isDisposed || index < 0 || index >= _queue.length) return;
    final myToken = ++_switchToken;

    _saveProgress();
    final nextItem = _queue[index];

    String? resolved = await nextItem.resolvePath(_mediaProvider);
    if ((resolved == null || resolved.isEmpty) && nextItem.asset != null) {
      final f = await nextItem.asset!.file;
      resolved = f?.path;
      if (resolved != null && resolved.isNotEmpty) {
        nextItem.filePath = resolved;
      }
    }

    if (_isDisposed || myToken != _switchToken) return;
    if (resolved == null || resolved.isEmpty) return;

    final prevPortrait = _videoHeight > _videoWidth && _videoWidth > 0;
    final nextPortrait = nextItem.initialHeight > nextItem.initialWidth &&
        nextItem.initialWidth > 0;
    final orientationChanges = prevPortrait != nextPortrait;

    setState(() {
      _currentIndex = index;
      _positionMs = 0;
      _durationMs = 0;
      _isPlaying = true;
      _playerError = null;
      _abLoopStartMs = null;
      _abLoopEndMs = null;
      if (orientationChanges) {
        _surfaceTransitioning = true;
      }
    });

    _activeResolvedPath = resolved;
    final resumeMs = _getCleanResumeMs(resolved, nextItem.id);

    await _exoChannel.invokeMethod('pause');
    await _exoChannel.invokeMethod('setPlaylistAndPlay', {
      'paths': [resolved],
      'startIndex': 0,
      'resumeMs': resumeMs,
    });
    if (_isDisposed || myToken != _switchToken) return;

    await _exoChannel.invokeMethod('setSpeed', _playbackSpeed);
    await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
    await _exoChannel.invokeMethod('play');

    if (_surfaceTransitioning) {
      Future<void>.delayed(const Duration(milliseconds: 240), () {
        if (mounted && !_isDisposed && _surfaceTransitioning) {
          setState(() => _surfaceTransitioning = false);
        }
      });
    }

    _mediaProvider?.markVideoAsSeen(nextItem.id);
    if (_backgroundAudioActive) {
      await _syncBackgroundNotification(isPlaying: true);
    }
    _startHideTimer();
    // ignore: unawaited_futures
    _preResolveSurroundingPaths();
  }

  void _seekWithFastMode(int targetMs) {
    if (_isDisposed || _durationMs <= 0) return;
    setState(() => _positionMs = targetMs);
    _exoChannel.invokeMethod('setFastSeekMode', true);
    _exoChannel.invokeMethod('seekTo', targetMs);

    _fastSeekResetTimer?.cancel();
    _fastSeekResetTimer = Timer(const Duration(milliseconds: 220), () {
      if (!_isDisposed) {
        _exoChannel.invokeMethod('setFastSeekMode', false);
      }
    });
  }

  /// إظهار قائمة اختيار الترميز (HW / HW+ / SW) دون تغيير مباشر قبل الاختيار
  void _showDecoderOptionsSheet() {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final options = <({String code, String title, String subtitle})>[
      (
        code: 'HW+',
        title: 'HW+ (Hybrid Auto)',
        subtitle: 'Hardware decoder with automatic fallback (Recommended)',
      ),
      (
        code: 'HW',
        title: 'HW (Hardware)',
        subtitle: 'Pure hardware acceleration for low battery usage',
      ),
      (
        code: 'SW',
        title: 'SW (Software)',
        subtitle: 'Software decoding for compatibility with rare codecs',
      ),
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: AppThemeController.activeTheme.value.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Decoder Mode',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                ...options.map((opt) {
                  final selected = _decoderMode == opt.code;
                  return ListTile(
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: selected ? accent : Colors.white54,
                    ),
                    title: Text(
                      opt.title,
                      style: TextStyle(
                        color: selected ? accent : Colors.white,
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      opt.subtitle,
                      style:
                          const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    onTap: () async {
                      Navigator.pop(ctx);
                      if (_decoderMode == opt.code) return;
                      setState(() {
                        _decoderMode = opt.code;
                        _surfaceTransitioning = true;
                      });
                      _showHudBanner('Decoder: ${opt.code}');
                      await _exoChannel.invokeMethod('setDecoderMode', opt.code);
                      Future<void>.delayed(
                        const Duration(milliseconds: 220),
                        () {
                          if (mounted && !_isDisposed) {
                            setState(() => _surfaceTransitioning = false);
                          }
                        },
                      );
                      _startHideTimer();
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      if (!_isDisposed && !_isInPipMode) {
        _windowChannel.invokeMethod('setImmersive', true);
      }
    });
  }

  /// التحويل الفوري لواجهة الموسيقى عند الضغط على زر الصوت (سماعة الرأس)
  Future<void> _switchToAudioPlayerInterface() async {
    if (_isExiting) return;
    _isExiting = true;
    _saveProgress();

    await _windowChannel.invokeMethod('setImmersive', false);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

    final thumb =
        _mediaProvider?.thumbnailCache[_currentId] ?? widget.initialThumbnail;

    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => AudioPlayerScreen(
          filePath: _activeResolvedPath,
          title: _currentTitle,
          mediaId: _currentId,
          playlist: _queue,
          initialIndex: _currentIndex,
          initialThumbnail: thumb,
          initialPositionMs: _positionMs,
        ),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
      ),
    );
  }

  void _startSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      setState(() => _sleepMinutesRemaining = null);
      _showHudBanner('Sleep Timer Off');
      return;
    }
    setState(() => _sleepMinutesRemaining = minutes);
    _showHudBanner('Sleep in $minutes min');
    _sleepTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (_isDisposed) {
        timer.cancel();
        return;
      }
      final rem = (_sleepMinutesRemaining ?? 1) - 1;
      if (rem <= 0) {
        timer.cancel();
        setState(() {
          _sleepMinutesRemaining = null;
          _isPlaying = false;
        });
        _exoChannel.invokeMethod('pause');
        _showHudBanner('Sleep Timer Paused Video');
      } else {
        setState(() => _sleepMinutesRemaining = rem);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isDisposed || _isExiting) return;
    if (state == AppLifecycleState.resumed) {
      _windowChannel.invokeMethod('setImmersive', true);
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _saveProgress();
      if (!_isInPipMode && !_backgroundAudioActive && _isPlaying) {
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
        await _playPreviousTrack();
        break;
      case 'onNotificationTogglePlay':
        await _togglePlayPauseInstant();
        break;
      case 'onNotificationNext':
        await _playNextTrack();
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
    if (_isInPipMode) return;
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
      _startHideTimer();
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
      _startHideTimer();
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
      _startHideTimer();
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
      setState(() {
        _isInPipMode = true;
        _showControls = false;
      });
      await _pipChannel.invokeMethod('enterPip', {
        'width': _videoWidth > 0 ? _videoWidth : 16,
        'height': _videoHeight > 0 ? _videoHeight : 9,
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isInPipMode = false;
          _playerError = 'PICTURE-IN-PICTURE ERROR:\n$e';
        });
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

  void _saveProgress({bool resetToStart = false}) {
    if (_isDisposed) return;
    try {
      final provider = _mediaProvider;
      if (provider == null || _activeResolvedPath.isEmpty) return;

      final isNearEnd =
          _durationMs > 0 && _positionMs >= (_durationMs - 1500);
      final targetPositionMs =
          (resetToStart || isNearEnd) ? 0 : _positionMs;

      if (_durationMs > 0) {
        provider.saveWatchProgress(
          RecentVideoItem(
            id: _currentId,
            title: _currentTitle,
            path: _activeResolvedPath,
            positionMs: targetPositionMs,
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
    _fastSeekResetTimer?.cancel();
    _sleepTimer?.cancel();
    if (!_isExiting) {
      _exoChannel.invokeMethod('pause');
    }
    _exoChannel.setMethodCallHandler(null);
    _pipChannel.setMethodCallHandler(null);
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

  Widget _snakeButton({
    IconData? icon,
    String? centerText,
    required VoidCallback? onTap,
    required Color accent,
    double size = 44,
    double iconSize = 22,
    bool highlighted = false,
    String? badgeText,
  }) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(size / 2 + 6),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Opacity(
            opacity: enabled ? 1.0 : 0.4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                KawlaniSnakeButtonVessel(
                  width: size,
                  height: size,
                  borderRadius: size / 2,
                  isAnimating: highlighted && enabled,
                  borderWidth: highlighted ? 2.0 : 1.3,
                  backgroundColor: highlighted
                      ? accent.withValues(alpha: 0.25)
                      : Colors.black.withValues(alpha: 0.72),
                  child: Center(
                    child: centerText != null
                        ? Text(
                            centerText,
                            style: TextStyle(
                              color: highlighted ? accent : Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              letterSpacing: 0.3,
                            ),
                          )
                        : Icon(
                            icon,
                            color: highlighted ? accent : Colors.white,
                            size: iconSize,
                          ),
                  ),
                ),
                if (badgeText != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    badgeText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(color: Colors.black, blurRadius: 4)],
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
    ).whenComplete(() {
      if (!_isDisposed && !_isInPipMode) {
        _windowChannel.invokeMethod('setImmersive', true);
      }
    });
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
            final abLabel = _abLoopStartMs == null
                ? 'A-B Loop'
                : (_abLoopEndMs == null ? 'Set B' : 'A-B Active');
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
                          'Audio Mode',
                          accent,
                          () {
                            Navigator.pop(ctx);
                            _switchToAudioPlayerInterface();
                          },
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
                          Icons.repeat_on_rounded,
                          abLabel,
                          accent,
                          () {
                            setState(() {
                              if (_abLoopStartMs == null) {
                                _abLoopStartMs = _positionMs;
                                _showHudBanner('Point A Set');
                              } else if (_abLoopEndMs == null) {
                                _abLoopEndMs = _positionMs;
                                _showHudBanner('A-B Loop Active');
                              } else {
                                _abLoopStartMs = null;
                                _abLoopEndMs = null;
                                _showHudBanner('A-B Loop Cleared');
                              }
                            });
                            setSheetState(() {});
                          },
                          isActive: _abLoopStartMs != null,
                        ),
                        _optionButton(
                          Icons.bedtime_rounded,
                          _sleepMinutesRemaining != null
                              ? '${_sleepMinutesRemaining}m'
                              : 'Sleep Timer',
                          accent,
                          () {
                            final nextMin = switch (_sleepMinutesRemaining) {
                              null => 15,
                              15 => 30,
                              30 => 60,
                              _ => 0,
                            };
                            _startSleepTimer(nextMin);
                            setSheetState(() {});
                          },
                          isActive: _sleepMinutesRemaining != null,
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
    ).whenComplete(() {
      if (!_isDisposed && !_isInPipMode) {
        _windowChannel.invokeMethod('setImmersive', true);
      }
    });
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
          KawlaniSnakeButtonVessel(
            width: 48,
            height: 48,
            borderRadius: 24,
            isAnimating: isActive,
            borderWidth: isActive ? 2.0 : 1.2,
            backgroundColor:
                isActive ? accent.withValues(alpha: 0.22) : Colors.black38,
            child: Center(
              child: Icon(icon, color: accent, size: 22),
            ),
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

  Widget _buildHybridExoSurface() {
    const viewType = 'kawlani_exo_surface';
    return IgnorePointer(
      ignoring: true,
      child: RepaintBoundary(
        child: AnimatedOpacity(
          opacity: _surfaceTransitioning ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 110),
          child: PlatformViewLink(
            viewType: viewType,
            surfaceFactory: (context, controller) {
              return AndroidViewSurface(
                controller: controller as AndroidViewController,
                gestureRecognizers:
                    const <Factory<OneSequenceGestureRecognizer>>{},
                hitTestBehavior: PlatformViewHitTestBehavior.transparent,
              );
            },
            onCreatePlatformView: (params) {
              return PlatformViewsService.initExpensiveAndroidView(
                id: params.id,
                viewType: viewType,
                layoutDirection: TextDirection.ltr,
                creationParamsCodec: const StandardMessageCodec(),
                onFocus: () => params.onFocusChanged(true),
              )
                ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
                ..create();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final maxMs = _durationMs > 0 ? _durationMs : 1;
    final ratio = (_positionMs / maxMs).clamp(0.0, 1.0);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final showOverlayUi = !_isInPipMode && _showControls;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _exitPlayerSmoothly();
          }
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: _buildHybridExoSurface(),
              ),
              if (!_isInPipMode)
                Positioned.fill(
                  child: KawlaniGestureOverlay(
                    currentPositionMs: _positionMs,
                    totalDurationMs: _durationMs,
                    onSeekToMs: _seekWithFastMode,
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
                    child: const SizedBox.expand(),
                  ),
                ),
              if (!_isInPipMode && _hudStatusMessage != null)
                IgnorePointer(
                  child: Center(
                    child: KawlaniSnakeButtonVessel(
                      width: 190,
                      height: 44,
                      borderRadius: 14,
                      isAnimating: true,
                      backgroundColor: Colors.black.withValues(alpha: 0.82),
                      child: Center(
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
                  ),
                ),
              if (!_isScreenLocked && showOverlayUi)
                Positioned(
                  left: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _snakeButton(
                      icon: _isMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      onTap: _toggleMuteInstant,
                      accent: _isMuted ? Colors.redAccent : accent,
                      highlighted: _isMuted,
                      badgeText: _isMuted ? 'Mute' : 'Sound',
                    ),
                  ),
                ),
              if (!_isScreenLocked && showOverlayUi)
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _snakeButton(
                      icon: _rotationIcon(),
                      onTap: _cycleRotationMode,
                      accent: accent,
                      highlighted:
                          _rotationMode != PlayerRotationMode.autoRotate,
                      badgeText: _rotationLabel(),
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
              if (_isScreenLocked && showOverlayUi)
                Positioned(
                  top: viewPadding.top + 16,
                  left: 20,
                  child: _snakeButton(
                    icon: Icons.lock_open_rounded,
                    onTap: () => setState(() => _isScreenLocked = false),
                    accent: accent,
                    highlighted: true,
                    size: 48,
                  ),
                ),
              if (!_isScreenLocked && showOverlayUi) ...[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                        12, viewPadding.top + 8, 12, 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        _snakeButton(
                          icon: Icons.arrow_back_rounded,
                          onTap: _exitPlayerSmoothly,
                          accent: accent,
                          size: 40,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _currentTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5),
                          ),
                        ),
                        const SizedBox(width: 4),
                        // التحويل الفوري لواجهة الموسيقى عند الضغط على الصوت
                        _snakeButton(
                          icon: Icons.headphones_rounded,
                          onTap: _switchToAudioPlayerInterface,
                          accent: accent,
                          size: 40,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 4),
                        // فتح قائمة خيارات الترميز (HW / HW+ / SW)
                        _snakeButton(
                          centerText: _decoderMode,
                          onTap: _showDecoderOptionsSheet,
                          accent: accent,
                          highlighted: _decoderMode != 'HW+',
                          size: 40,
                        ),
                        const SizedBox(width: 4),
                        _snakeButton(
                          icon: Icons.more_vert_rounded,
                          onTap: _showOptionsSheet,
                          accent: accent,
                          size: 40,
                          iconSize: 20,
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
                    padding: EdgeInsets.fromLTRB(
                        16, 10, 16, viewPadding.bottom + 14),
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
                                    _seekWithFastMode(targetMs);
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
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _snakeButton(
                              icon: Icons.lock_outline_rounded,
                              onTap: () =>
                                  setState(() => _isScreenLocked = true),
                              accent: accent,
                              size: 44,
                            ),
                            _snakeButton(
                              icon: Icons.skip_previous_rounded,
                              onTap:
                                  _hasPrevious ? _playPreviousTrack : null,
                              accent: accent,
                              size: 48,
                              iconSize: 28,
                            ),
                            _snakeButton(
                              icon: _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              onTap: _togglePlayPauseInstant,
                              accent: accent,
                              highlighted: true,
                              size: 58,
                              iconSize: 34,
                            ),
                            _snakeButton(
                              icon: Icons.skip_next_rounded,
                              onTap: _hasNext ? _playNextTrack : null,
                              accent: accent,
                              size: 48,
                              iconSize: 28,
                            ),
                            _snakeButton(
                              icon: _fitModeIcon(),
                              onTap: _cycleVideoFitMode,
                              accent: accent,
                              highlighted: _fitMode != VideoFitMode.contain,
                              size: 44,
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
    );
  }
}