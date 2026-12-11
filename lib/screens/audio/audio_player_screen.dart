import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../models/media_models.dart';
import '../../providers/media_provider.dart';
import '../../widgets/kawlani_snake_widgets.dart';

class _LrcLine {
  final int timeMs;
  final String text;
  const _LrcLine(this.timeMs, this.text);
}

class AudioPlayerScreen extends StatefulWidget {
  final String filePath;
  final String title;
  final String mediaId;
  final List<PlayerQueueItem> playlist;
  final int initialIndex;
  final Uint8List? initialThumbnail;
  final int initialPositionMs;

  const AudioPlayerScreen({
    super.key,
    required this.filePath,
    required this.title,
    required this.mediaId,
    this.playlist = const [],
    this.initialIndex = 0,
    this.initialThumbnail,
    this.initialPositionMs = 0,
  });

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  static const _bgAudioChannel =
      MethodChannel('com.alkawlani.kawlani_player/background_audio');
  static const _exoChannel =
      MethodChannel('com.alkawlani.kawlani_player/exo_player');
  static const _volumeChannel =
      MethodChannel('com.alkawlani.kawlani_player/system_volume');

  MediaProvider? _mediaProvider;
  late List<PlayerQueueItem> _queue;
  late int _currentIndex;
  String _activePath = '';
  Uint8List? _activeThumbnail;

  int _positionMs = 0;
  int _durationMs = 0;
  bool _isPlaying = true;
  bool _isLooping = false;
  bool _autoContinueNext = true;
  bool _backgroundAudioActive = true;
  double _playbackSpeed = 1.0;
  String _eqPreset = 'normal';

  List<_LrcLine> _lyrics = [];
  bool _showLyricsOverlay = true;
  final ScrollController _lyricsScrollCtrl = ScrollController();
  int _lastActiveLyricIdx = -1;

  double _volumeBoostPercent = 100.0;
  double _preMuteVolume = 100.0;
  bool _isMuted = false;
  DateTime _lastNativeVolumeDispatch = DateTime.fromMillisecondsSinceEpoch(0);

  bool _isDisposed = false;
  bool _isExiting = false;
  Timer? _saveTimer;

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
    if (_activeThumbnail == null && _mediaProvider != null) {
      _activeThumbnail = _mediaProvider!.thumbnailCache[_currentId];
      if (_activeThumbnail == null && _currentId.isNotEmpty) {
        _mediaProvider!
            .getThumbnailByIdOrEntity(
          videoId: _currentId,
          entity: _queue.isNotEmpty ? _queue[_currentIndex].asset : null,
        )
            .then((bytes) {
          if (mounted && !_isDisposed && bytes != null) {
            setState(() => _activeThumbnail = bytes);
          }
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _activePath = widget.filePath;
    _activeThumbnail = widget.initialThumbnail;
    _positionMs = widget.initialPositionMs;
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

    _exoChannel.setMethodCallHandler(_handleExoEvents);
    _bgAudioChannel.setMethodCallHandler(_handleNotificationCommand);
    _volumeChannel.setMethodCallHandler(_handleNativeVolumeEvent);
    _syncInitialSystemVolume();

    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_isDisposed && !_isExiting && _isPlaying) {
        _saveAudioProgress();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openCurrentAudio(overrideResumeMs: widget.initialPositionMs);
    });
  }

  Future<void> _loadMatchingLrcFile(String audioPath) async {
    _lyrics = [];
    _lastActiveLyricIdx = -1;
    if (audioPath.isEmpty || audioPath.startsWith('content://')) return;

    try {
      final dotIdx = audioPath.lastIndexOf('.');
      if (dotIdx <= 0) return;
      final lrcPath = '${audioPath.substring(0, dotIdx)}.lrc';
      final lrcFile = File(lrcPath);
      if (!await lrcFile.exists()) {
        if (mounted && !_isDisposed) setState(() {});
        return;
      }

      String rawText;
      try {
        rawText = await lrcFile.readAsString(encoding: utf8);
      } catch (_) {
        rawText = await lrcFile.readAsString(encoding: latin1);
      }

      final parsed = <_LrcLine>[];
      final tagRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');

      for (final rawLine in const LineSplitter().convert(rawText)) {
        final matches = tagRegex.allMatches(rawLine).toList();
        if (matches.isEmpty) continue;
        final lyricText = rawLine.replaceAll(tagRegex, '').trim();
        if (lyricText.isEmpty) continue;

        for (final m in matches) {
          final min = int.tryParse(m.group(1) ?? '0') ?? 0;
          final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
          final fracStr = m.group(3) ?? '0';
          final ms = fracStr.length == 3
              ? (int.tryParse(fracStr) ?? 0)
              : ((int.tryParse(fracStr) ?? 0) * 10);
          final totalMs = (min * 60 + sec) * 1000 + ms;
          parsed.add(_LrcLine(totalMs, lyricText));
        }
      }

      parsed.sort((a, b) => a.timeMs.compareTo(b.timeMs));
      if (mounted && !_isDisposed) {
        setState(() {
          _lyrics = parsed;
          _showLyricsOverlay = parsed.isNotEmpty;
        });
      }
    } catch (_) {}
  }

  int _activeLyricIndex() {
    if (_lyrics.isEmpty) return -1;
    int idx = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (_positionMs >= _lyrics[i].timeMs) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }

  void _scrollLyricsToIndex(int idx) {
    if (idx < 0 || idx == _lastActiveLyricIdx || !_lyricsScrollCtrl.hasClients) {
      return;
    }
    _lastActiveLyricIdx = idx;
    final targetOffset = (idx * 34.0 - 44.0)
        .clamp(0.0, _lyricsScrollCtrl.position.maxScrollExtent);
    _lyricsScrollCtrl.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  void _showEqualizerSheet(Color accent) {
    final surface = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;

    final presets = <({String id, String title, String desc, IconData icon})>[
      (
        id: 'normal',
        title: 'Normal (عادي)',
        desc: 'توازن طبيعي للصوت الأصلي',
        icon: Icons.graphic_eq_rounded,
      ),
      (
        id: 'bass',
        title: 'Bass Boost (تضخيم الجهير)',
        desc: 'تعزيز الترددات العميقة والإيقاع',
        icon: Icons.speaker_rounded,
      ),
      (
        id: 'voice',
        title: 'Clear Voice (صوت بشري واضح)',
        desc: 'إبراز الكلمات والبودكاست والقرآن الكريم',
        icon: Icons.record_voice_over_rounded,
      ),
      (
        id: 'cinema',
        title: 'Cinema (سينمائي محيطي)',
        desc: 'عمق صوتي عريض مع وضوح التفاصيل',
        icon: Icons.surround_sound_rounded,
      ),
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Equalizer Presets',
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 10),
                ...presets.map((p) {
                  final selected = _eqPreset == p.id;
                  return ListTile(
                    leading: Icon(
                      p.icon,
                      color: selected ? accent : subTextColor,
                    ),
                    title: Text(
                      p.title,
                      style: TextStyle(
                        color: selected ? accent : textColor,
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      p.desc,
                      style: TextStyle(color: subTextColor, fontSize: 12),
                    ),
                    trailing: selected
                        ? Icon(Icons.check_circle_rounded, color: accent)
                        : null,
                    onTap: () async {
                      setState(() => _eqPreset = p.id);
                      await _exoChannel.invokeMethod('setEqPreset', p.id);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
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

  void _onTubeVolumeDragged(double percent) {
    final clamped = percent.clamp(0.0, 130.0);
    setState(() {
      _volumeBoostPercent = clamped;
      _isMuted = clamped <= 0.5;
    });

    final now = DateTime.now();
    if (now.difference(_lastNativeVolumeDispatch).inMilliseconds >= 28) {
      _lastNativeVolumeDispatch = now;
      _applyUnifiedVolume(clamped);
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
        }
      } else {
        final restore = _preMuteVolume > 5.0 ? _preMuteVolume : 70.0;
        await _applyUnifiedVolume(restore);
        if (mounted) {
          setState(() {
            _isMuted = false;
            _volumeBoostPercent = restore;
          });
        }
      }
    } catch (_) {}
  }

  Future<dynamic> _handleExoEvents(MethodCall call) async {
    if (_isDisposed || !mounted) return;
    switch (call.method) {
      case 'onExoState':
        final args = call.arguments as Map?;
        if (args != null) {
          final pos = (args['positionMs'] as num?)?.toInt() ?? _positionMs;
          final dur = (args['durationMs'] as num?)?.toInt() ?? _durationMs;
          final playing = (args['isPlaying'] as bool?) ?? _isPlaying;
          final playingChanged = playing != _isPlaying;
          if (pos != _positionMs || dur != _durationMs || playingChanged) {
            setState(() {
              _positionMs = pos;
              _durationMs = dur > 0 ? dur : _durationMs;
              _isPlaying = playing;
            });
            if (_lyrics.isNotEmpty && _showLyricsOverlay) {
              _scrollLyricsToIndex(_activeLyricIndex());
            }
          }
          if (playingChanged) {
            _syncNotification(isPlaying: playing);
          }
        }
        break;
      case 'onExoCompleted':
        _saveAudioProgress(resetToStart: true);
        if (_isLooping) {
          await _exoChannel.invokeMethod('seekTo', 0);
          await _exoChannel.invokeMethod('play');
        } else if (_autoContinueNext && _hasNext) {
          await _playIndex((_currentIndex + 1) % _queue.length);
        } else {
          setState(() {
            _positionMs = 0;
            _isPlaying = false;
          });
        }
        break;
    }
  }

  void _saveAudioProgress({bool resetToStart = false}) {
    if (_isDisposed || _mediaProvider == null || _activePath.isEmpty) return;
    if (_durationMs > 0) {
      final isNearEnd = _positionMs >= (_durationMs - 1500);
      _mediaProvider!.saveWatchProgress(
        RecentVideoItem(
          id: _currentId,
          title: _currentTitle,
          path: _activePath,
          positionMs: (resetToStart || isNearEnd) ? 0 : _positionMs,
          durationMs: _durationMs,
        ),
      );
    }
  }

  Future<dynamic> _handleNotificationCommand(MethodCall call) async {
    if (_isDisposed || !mounted) return;
    switch (call.method) {
      case 'onNotificationPrevious':
        if (_hasPrevious) {
          await _playIndex((_currentIndex - 1 + _queue.length) % _queue.length);
        }
        break;
      case 'onNotificationTogglePlay':
        if (_isPlaying) {
          await _exoChannel.invokeMethod('pause');
          setState(() => _isPlaying = false);
        } else {
          await _exoChannel.invokeMethod('play');
          setState(() => _isPlaying = true);
        }
        await _syncNotification();
        break;
      case 'onNotificationNext':
        if (_hasNext) {
          await _playIndex((_currentIndex + 1) % _queue.length);
        }
        break;
      case 'onNotificationModeChanged':
        final args = call.arguments as Map?;
        setState(() {
          _isLooping = (args?['loop'] as bool?) ?? _isLooping;
          _autoContinueNext =
              (args?['autoContinue'] as bool?) ?? _autoContinueNext;
        });
        await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
        await _syncNotification();
        break;
      case 'onNotificationClose':
        await _exoChannel.invokeMethod('pause');
        setState(() {
          _isPlaying = false;
          _backgroundAudioActive = false;
        });
        break;
    }
  }

  Future<void> _openCurrentAudio({int overrideResumeMs = 0}) async {
    if (_isDisposed) return;
    if (_mediaProvider?.bgAudioActive == true) {
      await _mediaProvider!.stopIndependentBackgroundAudio();
    }
    final item = _queue[_currentIndex];
    final path =
        await item.resolvePath(_mediaProvider?.resolveEntityPathFast);
    if (path == null || path.isEmpty || _isDisposed) return;
    _activePath = path;

    // تحميل ملف الكلمات المتزامنة (.lrc) إن وجد
    // ignore: unawaited_futures
    _loadMatchingLrcFile(path);

    _activeThumbnail = _mediaProvider?.thumbnailCache[item.id] ??
        (item.id == widget.mediaId ? widget.initialThumbnail : null);
    if (_activeThumbnail == null && _mediaProvider != null) {
      _mediaProvider!
          .getThumbnailByIdOrEntity(videoId: item.id, entity: item.asset)
          .then((bytes) {
        if (mounted && !_isDisposed && bytes != null) {
          setState(() => _activeThumbnail = bytes);
        }
      });
    }

    final rawSaved = overrideResumeMs > 1500
        ? overrideResumeMs
        : (_mediaProvider?.getSavedPositionMs(
              _activePath,
              mediaId: _currentId,
            ) ??
            0);
    final resumeMs = (_durationMs > 0 && rawSaved >= _durationMs - 1500)
        ? 0
        : rawSaved;

    await _exoChannel.invokeMethod('setPlaylistAndPlay', {
      'paths': [_activePath],
      'startIndex': 0,
      'resumeMs': resumeMs,
    });
    await _exoChannel.invokeMethod('setSpeed', _playbackSpeed);
    await _exoChannel.invokeMethod('setRepeatOne', _isLooping);
    await _exoChannel.invokeMethod('setEqPreset', _eqPreset);
    await _exoChannel.invokeMethod(
        'setVolumeBoost', _isMuted ? 0.0 : _volumeBoostPercent);
    await _exoChannel.invokeMethod('play');
    await _syncNotification(isPlaying: true);
    if (mounted) {
      setState(() {
        _isPlaying = true;
        _positionMs = resumeMs;
      });
    }
  }

  Future<void> _playIndex(int idx) async {
    if (_isDisposed || idx < 0 || idx >= _queue.length) return;
    _saveAudioProgress();
    setState(() {
      _currentIndex = idx;
      _positionMs = 0;
      _durationMs = 0;
    });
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
        'isPlaying': isPlaying ?? _isPlaying,
        'accentColor':
            AppThemeController.activeTheme.value.primaryColor.toARGB32(),
      });
    } catch (_) {}
  }

  Future<void> _exitAudioScreen() async {
    if (_isExiting) return;
    _isExiting = true;
    _saveAudioProgress();

    if (_backgroundAudioActive && _isPlaying && _mediaProvider != null) {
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
        initialPositionMs: _positionMs,
        isLooping: _isLooping,
        autoContinue: _autoContinueNext,
      );
    } else {
      try {
        await _exoChannel.invokeMethod('pause');
      } catch (_) {}
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _saveTimer?.cancel();
    _lyricsScrollCtrl.dispose();
    _volumeChannel.setMethodCallHandler(null);
    if (_mediaProvider?.bgAudioActive == true) {
      _mediaProvider!.attachBgNotificationHandler();
    } else {
      _exoChannel.setMethodCallHandler(null);
      _bgAudioChannel.setMethodCallHandler(null);
    }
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
    _exoChannel.invokeMethod('setSpeed', next);
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final bg = AppThemeController.effectiveBackground;
    final surface = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;
    final subTextColor = AppThemeController.effectiveSubText;
    final ratio = _durationMs > 0
        ? (_positionMs / _durationMs).clamp(0.0, 1.0)
        : 0.0;
    final activeLyricIdx = _activeLyricIndex();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: PopScope(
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
              if (_lyrics.isNotEmpty)
                IconButton(
                  tooltip: 'Lyrics (.lrc)',
                  icon: Icon(
                    Icons.lyrics_rounded,
                    color: _showLyricsOverlay ? accent : subTextColor,
                  ),
                  onPressed: () => setState(
                      () => _showLyricsOverlay = !_showLyricsOverlay),
                ),
              IconButton(
                tooltip: 'Equalizer',
                icon: Icon(
                  Icons.tune_rounded,
                  color: _eqPreset != 'normal' ? accent : subTextColor,
                ),
                onPressed: () => _showEqualizerSheet(accent),
              ),
              TextButton(
                onPressed: _cycleSpeed,
                child: Text(
                  '${_playbackSpeed}x',
                  style: TextStyle(color: accent, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_activeThumbnail != null && _activeThumbnail!.isNotEmpty)
                Positioned.fill(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        _activeThumbnail!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              bg.withValues(alpha: 0.72),
                              Colors.black.withValues(alpha: 0.68),
                              bg.withValues(alpha: 0.92),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.25),
                        radius: 1.1,
                        colors: [
                          accent.withValues(alpha: 0.18),
                          bg,
                        ],
                      ),
                    ),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 26),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: surface.withValues(alpha: 0.78),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.35),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.16),
                                      blurRadius: 28,
                                    ),
                                  ],
                                ),
                                child: KawlaniSnakeAudioDisc(
                                  isPlaying: _isPlaying,
                                  title: _currentTitle,
                                  thumbnailBytes: _activeThumbnail,
                                  volumePercent: _volumeBoostPercent,
                                  isMuted: _isMuted,
                                ),
                              ),
                            ),
                            if (_lyrics.isNotEmpty && _showLyricsOverlay)
                              Positioned.fill(
                                right: 34,
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 12),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: ListView.builder(
                                    controller: _lyricsScrollCtrl,
                                    itemCount: _lyrics.length,
                                    itemBuilder: (_, idx) {
                                      final line = _lyrics[idx];
                                      final isActive = idx == activeLyricIdx;
                                      return InkWell(
                                        onTap: () {
                                          setState(
                                              () => _positionMs = line.timeMs);
                                          _exoChannel.invokeMethod(
                                              'seekTo', line.timeMs);
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 6),
                                          child: Text(
                                            line.text,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: isActive
                                                  ? accent
                                                  : Colors.white70,
                                              fontSize: isActive ? 15.5 : 13,
                                              fontWeight: isActive
                                                  ? FontWeight.w900
                                                  : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 0,
                              child: KawlaniInteractiveVolumeTube(
                                volumePercent: _volumeBoostPercent,
                                isMuted: _isMuted,
                                onVolumeChanged: _onTubeVolumeDragged,
                                onToggleMute: _toggleMuteInstant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // حاوية بارتفاع ثابت تماماً لمنع أي اهتزاز عند تغير طول اسم الأغنية
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 54,
                              child: Center(
                                child: Text(
                                  _currentTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17.5,
                                    height: 1.3,
                                    shadows: const [
                                      Shadow(
                                          color: Colors.black87, blurRadius: 8),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Track ${_currentIndex + 1} of ${_queue.length}',
                              style:
                                  TextStyle(color: subTextColor, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          children: [
                            KawlaniSnakeSeekBar(
                              progress: ratio,
                              isPlaying: _isPlaying,
                              onSeekRatio: (r) {
                                if (!_isDisposed && _durationMs > 0) {
                                  final targetMs = (r * _durationMs).round();
                                  setState(() => _positionMs = targetMs);
                                  _exoChannel.invokeMethod('seekTo', targetMs);
                                }
                              },
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_fmt(Duration(milliseconds: _positionMs)),
                                    style: TextStyle(
                                        color: subTextColor, fontSize: 12)),
                                Text(_fmt(Duration(milliseconds: _durationMs)),
                                    style: TextStyle(
                                        color: subTextColor, fontSize: 12)),
                              ],
                            ),
                          ],
                        ),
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
                              await _exoChannel.invokeMethod(
                                  'setRepeatOne', _isLooping);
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
                                ? () => _playIndex(
                                    (_currentIndex - 1 + _queue.length) %
                                        _queue.length)
                                : null,
                          ),
                          IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.all(16),
                            ),
                            iconSize: 38,
                            icon: Icon(_isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded),
                            onPressed: () async {
                              if (_isPlaying) {
                                await _exoChannel.invokeMethod('pause');
                                setState(() => _isPlaying = false);
                              } else {
                                await _exoChannel.invokeMethod('play');
                                setState(() => _isPlaying = true);
                              }
                              await _syncNotification();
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
                                ? () => _playIndex(
                                    (_currentIndex + 1) % _queue.length)
                                : null,
                          ),
                          IconButton(
                            tooltip: 'Background Audio',
                            icon: Icon(
                              Icons.headphones_rounded,
                              color: _backgroundAudioActive
                                  ? accent
                                  : subTextColor,
                              size: 26,
                            ),
                            onPressed: () async {
                              setState(() => _backgroundAudioActive =
                                  !_backgroundAudioActive);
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
            ],
          ),
        ),
      ),
    );
  }
}