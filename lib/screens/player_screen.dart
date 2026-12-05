import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../providers/media_provider.dart';
import '../widgets/gesture_overlay.dart';

class PlayerScreen extends StatefulWidget {
  final String filePath;
  final String title;
  final String mediaId;

  const PlayerScreen({
    super.key,
    required this.filePath,
    required this.title,
    required this.mediaId,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _pipChannel = MethodChannel('com.alkawlani.kawlani_player/pip');

  late final Player _player;
  late final VideoController _controller;

  bool _showControls = true;
  bool _isScreenLocked = false;
  bool _isLooping = false;
  String? _playerError;
  double _playbackSpeed = 1.0;
  Timer? _hideTimer;
  Timer? _sleepTimer;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _player = Player();
    _controller = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );

    _initPlayback();
    _player.stream.error.listen((err) {
      if (mounted && err.isNotEmpty) {
        setState(() => _playerError = err);
      }
    });
    _startHideTimer();
  }

  Future<void> _initPlayback() async {
    await _player.open(Media(widget.filePath));
    if (!mounted) return;
    final savedMs =
        context.read<MediaProvider>().getSavedPositionMs(widget.filePath);
    if (savedMs > 2000) {
      await _player.seek(Duration(milliseconds: savedMs));
    }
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
    } catch (_) {}
  }

  void _saveProgress() {
    if (!mounted) return;
    final pos = _player.state.position.inMilliseconds;
    final dur = _player.state.duration.inMilliseconds;
    if (dur > 0) {
      context.read<MediaProvider>().saveWatchProgress(
            RecentVideoItem(
              id: widget.mediaId,
              title: widget.title,
              path: widget.filePath,
              positionMs: pos,
              durationMs: dur,
            ),
          );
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
                    _optionButton(Icons.audiotrack_rounded, 'Audio Track', () {
                      Navigator.pop(ctx);
                      _selectAudioTrack();
                    }),
                    _optionButton(Icons.subtitles_rounded, 'Subtitle', () {
                      Navigator.pop(ctx);
                      _selectSubtitleTrack();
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
                      Navigator.pop(ctx);
                    }),
                    _optionButton(Icons.timer_outlined, 'Sleep Timer', () {
                      Navigator.pop(ctx);
                      _setSleepTimer();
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

  void _selectAudioTrack() {
    final tracks = _player.state.tracks.audio;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141917),
      builder: (_) => ListView(
        shrinkWrap: true,
        children: tracks
            .map((t) => ListTile(
                  title: Text(t.title ?? t.language ?? t.id),
                  onTap: () {
                    _player.setAudioTrack(t);
                    Navigator.pop(context);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _selectSubtitleTrack() {
    final tracks = _player.state.tracks.subtitle;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141917),
      builder: (_) => ListView(
        shrinkWrap: true,
        children: tracks
            .map((t) => ListTile(
                  title: Text(t.title ?? t.language ?? t.id),
                  onTap: () {
                    _player.setSubtitleTrack(t);
                    Navigator.pop(context);
                  },
                ))
            .toList(),
      ),
    );
  }

  void _setSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = Timer(const Duration(minutes: 30), () {
      if (mounted) _player.pause();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Sleep timer set for 30 minutes')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: KawlaniGestureOverlay(
        player: _player,
        isScreenLocked: _isScreenLocked,
        onToggleControls: _toggleControls,
        child: Stack(
          children: [
                        Center(
              child: Video(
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
                        style: const TextStyle(color: Colors.white, fontSize: 12),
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
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.picture_in_picture_alt_rounded,
                            color: Colors.white),
                        onPressed: _enterPipMode,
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
                      final valMs = pos.inMilliseconds
                          .toDouble()
                          .clamp(0.0, maxMs);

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
                                icon: const Icon(Icons.replay_10_rounded,
                                    color: Colors.white, size: 30),
                                onPressed: () => _player.seek(
                                    pos - const Duration(seconds: 10)),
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
                                icon: const Icon(Icons.forward_10_rounded,
                                    color: Colors.white, size: 30),
                                onPressed: () => _player.seek(
                                    pos + const Duration(seconds: 10)),
                              ),
                              IconButton(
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

