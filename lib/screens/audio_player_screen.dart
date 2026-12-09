import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import '../providers/media_provider.dart';
import '../widgets/kawlani_snake_widgets.dart';
import 'player_screen.dart';
import 'settings_screen.dart';

class AudioPlayerScreen extends StatefulWidget {
  final String filePath;
  final String title;
  final String mediaId;
  final List<PlayerQueueItem> playlist;
  final int initialIndex;

  const AudioPlayerScreen({
    super.key,
    required this.filePath,
    required this.title,
    required this.mediaId,
    this.playlist = const [],
    this.initialIndex = 0,
  });

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  static const _bgAudioChannel =
      MethodChannel('com.alkawlani.kawlani_player/background_audio');

  late final Player _player;
  MediaProvider? _mediaProvider;
  late List<PlayerQueueItem> _queue;
  late int _currentIndex;
  String _activePath = '';

  bool _isLooping = false;
  bool _autoContinueNext = true;
  bool _backgroundAudioActive = true;
  double _playbackSpeed = 1.0;
  bool _isDisposed = false;
  bool _isExiting = false;
  int _pendingResumeMs = 0;
  Timer? _saveTimer;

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
  }

  @override
  void initState() {
    super.initState();
    _activePath = widget.filePath;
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
        ),
      ];
      _currentIndex = 0;
    }

    _player = Player();
    _bgAudioChannel.setMethodCallHandler(_handleNotificationCommand);

    _player.stream.playing.listen((playing) async {
      if (_isDisposed) return;
      if (playing && _pendingResumeMs > 1500) {
        final target = _pendingResumeMs;
        _pendingResumeMs = 0;
        final dur = _player.state.duration;
        if (dur > Duration.zero && target < dur.inMilliseconds - 2000) {
          await _player.seek(Duration(milliseconds: target));
        }
      }
      _syncNotification(isPlaying: playing);
      if (mounted) setState(() {});
    });

    _player.stream.completed.listen((completed) {
      if (!completed || _isDisposed) return;
      if (_isLooping) {
        _player.seek(Duration.zero);
        _player.play();
      } else if (_autoContinueNext && _hasNext) {
        _playIndex(_currentIndex + 1);
      }
    });

    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_isDisposed && !_isExiting && _player.state.playing) {
        _saveAudioProgress();
      }
    });

    _openCurrentAudio();
  }

  void _saveAudioProgress() {
    if (_isDisposed || _mediaProvider == null || _activePath.isEmpty) return;
    final pos = _player.state.position.inMilliseconds;
    final dur = _player.state.duration.inMilliseconds;
    if (dur > 0 && pos > 0) {
      _mediaProvider!.saveWatchProgress(
        RecentVideoItem(
          id: _currentId,
          title: _currentTitle,
          path: _activePath,
          positionMs: pos,
          durationMs: dur,
        ),
      );
    }
  }

  Future<dynamic> _handleNotificationCommand(MethodCall call) async {
    if (_isDisposed || !mounted) return;
    switch (call.method) {
      case 'onNotificationPrevious':
        if (_hasPrevious) await _playIndex(_currentIndex - 1);
        break;
      case 'onNotificationTogglePlay':
        if (_player.state.playing) {
          await _player.pause();
        } else {
          await _player.play();
        }
        break;
      case 'onNotificationNext':
        if (_hasNext) await _playIndex(_currentIndex + 1);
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
        await _syncNotification();
        break;
      case 'onNotificationClose':
        await _player.pause();
        setState(() => _backgroundAudioActive = false);
        break;
    }
  }

  Future<void> _openCurrentAudio() async {
    if (_isDisposed) return;
    final item = _queue[_currentIndex];
    final path = await item.resolvePath(_mediaProvider);
    if (path == null || path.isEmpty || _isDisposed) return;
    _activePath = path;

    if (_mediaProvider?.bgAudioActive == true) {
      await _mediaProvider!.stopIndependentBackgroundAudio();
    }

    _pendingResumeMs = _mediaProvider?.getSavedPositionMs(
          _activePath,
          mediaId: _currentId,
        ) ??
        0;

try {
      await const MethodChannel('com.alkawlani.kawlani_player/exo_player')
          .invokeMethod('pause');
    } catch (_) {}
    await MediaProvider.registerAndStopPreviousPlayer(_player);
    await _player.open(Media(_activePath));
    await _player.setRate(_playbackSpeed);
    await _player.setPlaylistMode(
        _isLooping ? PlaylistMode.single : PlaylistMode.none);
    await _syncNotification(isPlaying: true);
    if (mounted) setState(() {});
  }

  Future<void> _playIndex(int idx) async {
    if (_isDisposed || idx < 0 || idx >= _queue.length) return;
    _saveAudioProgress();
    setState(() => _currentIndex = idx);
    await _openCurrentAudio();
  }

  Future<void> _syncNotification({bool? isPlaying}) async {
    if (!_backgroundAudioActive) return;
    try {
      await _bgAudioChannel.invokeMethod('startBackgroundAudio', {
        'title': _currentTitle,
        'path': _activePath,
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

  Future<void> _exitAudioScreen() async {
    if (_isExiting) return;
    _isExiting = true;
    _saveAudioProgress();

    final posMs = _player.state.position.inMilliseconds;
    final wasPlaying = _player.state.playing;
    try {
      await _player.pause();
    } catch (_) {}

    if (_backgroundAudioActive && wasPlaying && _mediaProvider != null) {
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
        filePath: _activePath,
        title: _currentTitle,
        mediaId: _currentId,
        queue: bgQueue,
        startIndex: _currentIndex,
        initialPositionMs: posMs,
        isLooping: _isLooping,
        autoContinue: _autoContinueNext,
      );
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _saveTimer?.cancel();
    if (_mediaProvider?.bgAudioActive == true) {
      _mediaProvider!.attachBgNotificationHandler();
    } else {
      _bgAudioChannel.setMethodCallHandler(null);
    }
    MediaProvider.releasePlayer(_player);
    super.dispose();
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _cycleSpeed() {
    final speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    final next = speeds[(speeds.indexOf(_playbackSpeed) + 1) % speeds.length];
    setState(() => _playbackSpeed = next);
    _player.setRate(next);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final bg = AppThemeController.effectiveBackground;
    final surface = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitAudioScreen();
      },
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            onPressed: _exitAudioScreen,
          ),
          title: const Text('Now Playing'),
          actions: [
            TextButton(
              onPressed: _cycleSpeed,
              child: Text(
                '${_playbackSpeed}x',
                style: TextStyle(color: accent, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: surface,
                    border: Border.all(
                      color: accent.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.14),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  child: StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (_, snap) {
                      return KawlaniSnakeAudioDisc(
                        isPlaying: snap.data ?? _player.state.playing,
                        title: _currentTitle,
                      );
                    },
                  ),
                ),
                Column(
                  children: [
                    Text(
                      _currentTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Track ${_currentIndex + 1} of ${_queue.length}',
                      style: TextStyle(color: subTextColor, fontSize: 12),
                    ),
                  ],
                ),
                StreamBuilder<Duration>(
                  stream: _player.stream.position,
                  builder: (context, snapshot) {
                    final pos = snapshot.data ?? _player.state.position;
                    final dur = _player.state.duration;
                    final maxMs =
                        dur.inMilliseconds > 0 ? dur.inMilliseconds : 1;
                    final ratio =
                        (pos.inMilliseconds / maxMs).clamp(0.0, 1.0);

                    return Column(
                      children: [
                        StreamBuilder<bool>(
                          stream: _player.stream.playing,
                          initialData: _player.state.playing,
                          builder: (_, playSnap) {
                            return KawlaniSnakeSeekBar(
                              progress: ratio,
                              isPlaying:
                                  playSnap.data ?? _player.state.playing,
                              onSeekRatio: (r) {
                                if (!_isDisposed && dur.inMilliseconds > 0) {
                                  _player.seek(Duration(
                                      milliseconds:
                                          (r * dur.inMilliseconds).round()));
                                }
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_fmt(pos),
                                style: TextStyle(
                                    color: subTextColor, fontSize: 12)),
                            Text(_fmt(dur),
                                style: TextStyle(
                                    color: subTextColor, fontSize: 12)),
                          ],
                        ),
                      ],
                    );
                  },
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: 'Repeat',
                      icon: Icon(
                        _isLooping
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        color: _isLooping ? accent : subTextColor,
                        size: 26,
                      ),
                      onPressed: () async {
                        setState(() => _isLooping = !_isLooping);
                        await _player.setPlaylistMode(_isLooping
                            ? PlaylistMode.single
                            : PlaylistMode.none);
                        await _syncNotification();
                      },
                    ),
                    IconButton(
                      tooltip: 'Previous',
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        color: _hasPrevious
                            ? textColor
                            : subTextColor.withValues(alpha: 0.35),
                        size: 36,
                      ),
                      onPressed: _hasPrevious
                          ? () => _playIndex(_currentIndex - 1)
                          : null,
                    ),
                    StreamBuilder<bool>(
                      stream: _player.stream.playing,
                      initialData: _player.state.playing,
                      builder: (_, snap) {
                        final playing = snap.data ?? _player.state.playing;
                        return IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.all(16),
                          ),
                          iconSize: 38,
                          icon: Icon(playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded),
                          onPressed: () async {
                            if (playing) {
                              await _player.pause();
                            } else {
                              await _player.play();
                            }
                          },
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Next',
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: _hasNext
                            ? textColor
                            : subTextColor.withValues(alpha: 0.35),
                        size: 36,
                      ),
                      onPressed: _hasNext
                          ? () => _playIndex(_currentIndex + 1)
                          : null,
                    ),
                    IconButton(
                      tooltip: 'Background Audio',
                      icon: Icon(
                        Icons.headphones_rounded,
                        color: _backgroundAudioActive ? accent : subTextColor,
                        size: 26,
                      ),
                      onPressed: () async {
                        setState(() =>
                            _backgroundAudioActive = !_backgroundAudioActive);
                        if (_backgroundAudioActive) {
                          await _syncNotification();
                        } else {
                          await _bgAudioChannel
                              .invokeMethod('stopBackgroundAudio');
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}