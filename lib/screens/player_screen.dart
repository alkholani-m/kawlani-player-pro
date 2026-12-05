import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../main.dart';
import '../providers/media_provider.dart';
import '../widgets/gesture_overlay.dart';

class PlayerQueueItem {
  final String id;
  final String title;
  final String filePath;

  const PlayerQueueItem({
    required this.id,
    required this.title,
    required this.filePath,
  });
}

class PlayerScreen extends StatefulWidget {
  final String filePath;
  final String title;
  final String mediaId;
  final List<PlayerQueueItem> playlist;
  final int initialIndex;

  const PlayerScreen({
    super.key,
    required this.filePath,
    required this.title,
    required this.mediaId,
    this.playlist = const [],
    this.initialIndex = 0,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _pipChannel = MethodChannel('com.alkawlani.kawlani_player/pip');
  static const _bgAudioChannel =
      MethodChannel('com.alkawlani.kawlani_player/background_audio');

  late final Player _player;
  late final VideoController _controller;
  MediaProvider? _mediaProvider;

  late List<PlayerQueueItem> _queue;
  late int _currentIndex;

  bool _showControls = true;
  bool _isScreenLocked = false;
  bool _isLooping = false;
  bool _autoContinueNext = true;
  bool _backgroundAudioActive = false;
  double _playbackSpeed = 1.0;
  double _volumeBoostPercent = 100.0; // 100% عادي حتى 130% (+30% صوت زائد)
  String? _playerError;
  Timer? _hideTimer;
  Timer? _sleepTimer;

  String get _currentTitle =>
      _queue.isNotEmpty ? _queue[_currentIndex].title : widget.title;

  String get _currentPath =>
      _queue.isNotEmpty ? _queue[_currentIndex].filePath : widget.filePath;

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
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    if (widget.playlist.isNotEmpty) {
      _queue = List<PlayerQueueItem>.from(widget.playlist);
      _currentIndex = widget.initialIndex.clamp(0, _queue.length - 1);
    } else {
      _queue = [
        PlayerQueueItem(
          id: widget.mediaId,
          title: widget.title,
          filePath: widget.filePath,
        ),
      ];
      _currentIndex = 0;
    }

    try {
      _player = Player();
      _controller = VideoController(
        _player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );

      _player.stream.error.listen((err) {
        if (mounted && err.isNotEmpty) {
          setState(() => _playerError = 'PLAYER ENGINE ERROR:\n$err');
        }
      });

      _player.stream.completed.listen((completed) {
        if (!mounted || !completed) return;
        if (_isLooping) {
          _player.seek(Duration.zero);
          _player.play();
        } else if (_autoContinueNext && _hasNext) {
          _playAtIndex(_currentIndex + 1);
        }
      });

      _loadCurrentMedia();
    } catch (e, st) {
      _playerError = 'PLAYER INITIALIZATION ERROR:\n$e\n\n$st';
    }

    _startHideTimer();
  }

  Future<void> _loadCurrentMedia() async {
    try {
      _playerError = null;
      await _player.open(Media(_currentPath));
      await _player.setRate(_playbackSpeed);
      await _player.setVolume(_volumeBoostPercent);
      await _player.setPlaylistMode(
          _isLooping ? PlaylistMode.single : PlaylistMode.none);

      _mediaProvider?.markVideoAsSeen(_currentId);

      final savedMs = _mediaProvider?.getSavedPositionMs(_currentPath) ?? 0;
      if (savedMs > 2000 && mounted) {
        await _player.seek(Duration(milliseconds: savedMs));
      }

      if (_backgroundAudioActive) {
        await _syncBackgroundNotification();
      }
    } catch (e, st) {
      if (mounted) {
        setState(() => _playerError = 'OPEN MEDIA ERROR:\n$e\n\n$st');
      }
    }
  }

  Future<void> _playAtIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _saveProgress();
    setState(() {
      _currentIndex = index;
      _playerError = null;
    });
    await _loadCurrentMedia();
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showControls) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _startHideTimer();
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
          'path': _currentPath,
          'loop': _isLooping,
          'autoContinue': _autoContinueNext,
          'hasPrevious': _hasPrevious,
          'hasNext': _hasNext,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(nextState
                ? 'Background audio enabled (Notification active)'
                : 'Background audio mode stopped'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _playerError = 'BACKGROUND AUDIO ERROR:\n$e');
      }
    }
  }

  Future<void> _syncBackgroundNotification() async {
    try {
      await _bgAudioChannel.invokeMethod('updateNotification', {
        'title': _currentTitle,
        'loop': _isLooping,
        'autoContinue': _autoContinueNext,
        'hasPrevious': _hasPrevious,
        'hasNext': _hasNext,
        'isPlaying': _player.state.playing,
      });
    } catch (e) {
      if (mounted) {
        setState(() => _playerError = 'NOTIFICATION UPDATE ERROR:\n$e');
      }
    }
  }

  void _saveProgress() {
    try {
      final provider = _mediaProvider;
      if (provider == null) return;
      final pos = _player.state.position.inMilliseconds;
      final dur = _player.state.duration.inMilliseconds;
      if (dur > 0) {
        provider.saveWatchProgress(
          RecentVideoItem(
            id: _currentId,
            title: _currentTitle,
            path: _currentPath,
            positionMs: pos,
            durationMs: dur,
          ),
        );
      }
    } catch (e) {
      globalCrashNotifier.value = 'SAVE PROGRESS EXCEPTION:\n$e';
    }
  }

  @override
  void dispose() {
    _saveProgress();
    _hideTimer?.cancel();
    _sleepTimer?.cancel();
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _showBoostSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141917),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final boostAmount = ((_volumeBoostPercent - 100.0).clamp(0.0, 30.0))
                .round();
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
                          'Volume & +30% Extra Boost',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          boostAmount > 0
                              ? '+$boostAmount% Boost'
                              : 'Normal (100%)',
                          style: const TextStyle(
                            color: Color(0xFF10B981),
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
                      activeColor: const Color(0xFF10B981),
                      inactiveColor: Colors.white24,
                      onChanged: (val) async {
                        setModalState(() => _volumeBoostPercent = val);
                        setState(() => _volumeBoostPercent = val);
                        try {
                          await _player.setVolume(val);
                        } catch (e) {
                          if (mounted) {
                            setState(
                                () => _playerError = 'VOLUME BOOST ERROR:\n$e');
                          }
                        }
                      },
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () async {
                            setModalState(() => _volumeBoostPercent = 100.0);
                            setState(() => _volumeBoostPercent = 100.0);
                            await _player.setVolume(100.0);
                          },
                          child: const Text('Reset 100%',
                              style: TextStyle(color: Colors.white70)),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () async {
                            setModalState(() => _volumeBoostPercent = 130.0);
                            setState(() => _volumeBoostPercent = 130.0);
                            await _player.setVolume(130.0);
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
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141917),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Play Options',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 18),
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 4,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  children: [
                    _optionButton(Icons.volume_up_rounded, '+30% Boost', () {
                      Navigator.pop(ctx);
                      _showBoostSheet();
                    }),
                    _optionButton(Icons.headphones_rounded, 'Bg Audio', () {
                      Navigator.pop(ctx);
                      _toggleBackgroundAudioMode();
                    }),
                    _optionButton(
                        Icons.picture_in_picture_alt_rounded, 'Pop-up Play',
                        () {
                      Navigator.pop(ctx);
                      _enterPipMode();
                    }),
                    _optionButton(Icons.speed_rounded, 'Speed ${_playbackSpeed}x',
                        () {
                      Navigator.pop(ctx);
                      _cycleSpeed();
                    }),
                    _optionButton(
                        _isLooping
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        _isLooping ? 'Loop On' : 'Loop Off', () {
                      setState(() => _isLooping = !_isLooping);
                      _player.setPlaylistMode(
                          _isLooping ? PlaylistMode.single : PlaylistMode.none);
                      _syncBackgroundNotification();
                      Navigator.pop(ctx);
                    }),
                    _optionButton(
                        Icons.playlist_play_rounded,
                        _autoContinueNext ? 'Auto Next On' : 'Auto Next Off',
                        () {
                      setState(() => _autoContinueNext = !_autoContinueNext);
                      _syncBackgroundNotification();
                      Navigator.pop(ctx);
                    }),
                    _optionButton(Icons.screen_rotation_rounded, 'Rotate', () {
                      Navigator.pop(ctx);
                      final isLandscape = MediaQuery.of(context).orientation ==
                          Orientation.landscape;
                      SystemChrome.setPreferredOrientations(isLandscape
                          ? [DeviceOrientation.portraitUp]
                          : [
                              DeviceOrientation.landscapeLeft,
                              DeviceOrientation.landscapeRight
                            ]);
                    }),
                    _optionButton(Icons.lock_outline_rounded, 'Lock Screen',
                        () {
                      Navigator.pop(ctx);
                      setState(() => _isScreenLocked = true);
                    }),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _optionButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
              color: const Color(0xFF1B2220),
            ),
            child: Icon(icon, color: const Color(0xFF10B981), size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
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
    final boostExtra =
        ((_volumeBoostPercent - 100.0).clamp(0.0, 30.0)).round();

    return Scaffold(
      backgroundColor: Colors.black,
      body: KawlaniGestureOverlay(
        player: _player,
        isScreenLocked: _isScreenLocked,
        onToggleControls: _toggleControls,
        onHoldSpeedChanged: (isHolding2x) {
          final targetSpeed = isHolding2x ? 2.0 : _playbackSpeed;
          _player.setRate(targetSpeed);
        },
        child: Stack(
          children: [
            Center(
              child: _backgroundAudioActive
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.15),
                            border: Border.all(color: const Color(0xFF10B981)),
                          ),
                          child: const Icon(Icons.headphones_rounded,
                              color: Color(0xFF10B981), size: 56),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Background Audio Mode',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            _currentTitle,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13),
                          ),
                        ),
                      ],
                    )
                  : Video(
                      controller: _controller,
                      controls: NoVideoControls,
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
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            if (_isScreenLocked && _showControls)
              Positioned(
                top: 32,
                left: 24,
                child: IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: const Color(0xFF10B981)),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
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
                        onPressed: () => Navigator.pop(context),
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
                              ? const Color(0xFF10B981)
                              : Colors.white,
                        ),
                        onPressed: _toggleBackgroundAudioMode,
                      ),
                      IconButton(
                        tooltip: '+30% Volume Boost',
                        icon: Icon(
                          Icons.volume_up_rounded,
                          color: boostExtra > 0
                              ? const Color(0xFFEAB308)
                              : Colors.white,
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: StreamBuilder<Duration>(
                    stream: _player.stream.position,
                    builder: (context, snapshot) {
                      final pos = snapshot.data ?? Duration.zero;
                      final dur = _player.state.duration;
                      final maxMs = dur.inMilliseconds > 0
                          ? dur.inMilliseconds.toDouble()
                          : 1.0;
                      final valMs =
                          pos.inMilliseconds.toDouble().clamp(0.0, maxMs);

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(_formatDuration(pos),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                              Expanded(
                                child: Slider(
                                  value: valMs,
                                  max: maxMs,
                                  activeColor: const Color(0xFF10B981),
                                  inactiveColor: Colors.white24,
                                  onChanged: (v) {
                                    _player.seek(
                                        Duration(milliseconds: v.round()));
                                  },
                                ),
                              ),
                              Text(_formatDuration(dur),
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12)),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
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
                                builder: (context, playingSnap) {
                                  final isPlaying = playingSnap.data ?? false;
                                  return IconButton.filled(
                                    style: IconButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.black,
                                    ),
                                    iconSize: 34,
                                    icon: Icon(isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded),
                                    onPressed: _player.playOrPause,
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: 'Next Video',
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  color:
                                      _hasNext ? Colors.white : Colors.white24,
                                  size: 32,
                                ),
                                onPressed: _hasNext
                                    ? () => _playAtIndex(_currentIndex + 1)
                                    : null,
                              ),
                              IconButton(
                                tooltip: 'Play Options',
                                icon: const Icon(Icons.tune_rounded,
                                    color: Colors.white),
                                onPressed: _showOptionsSheet,
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}