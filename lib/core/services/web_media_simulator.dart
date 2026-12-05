import 'dart:async';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

class DemoMediaItem {
  final String id;
  final String title;
  final String folderName;
  final String streamUrl;
  final int durationSeconds;
  final int width;
  final int height;
  final bool isAudio;

  const DemoMediaItem({
    required this.id,
    required this.title,
    required this.folderName,
    required this.streamUrl,
    required this.durationSeconds,
    this.width = 1920,
    this.height = 1080,
    this.isAudio = false,
  });
}

class WebMediaSimulator {
  static final List<DemoMediaItem> _localPickedVideos = [];
  static final List<DemoMediaItem> _localPickedAudios = [];

  static const List<DemoMediaItem> sampleVideos = [
    DemoMediaItem(
      id: 'sim_vid_1',
      title: 'W3C MP4 Sample (Test 1).mp4',
      folderName: 'Movies',
      streamUrl:
          'https://interactive-examples.mdn.mozilla.net/media/cc0-videos/flower.mp4',
      durationSeconds: 10,
      width: 1280,
      height: 720,
    ),
    DemoMediaItem(
      id: 'sim_vid_2',
      title: 'Big Buck Bunny Sample (Test 2).mp4',
      folderName: 'Movies',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
      durationSeconds: 596,
      width: 1920,
      height: 1080,
    ),
    DemoMediaItem(
      id: 'sim_vid_3',
      title: 'For Bigger Blazes (Test 3).mp4',
      folderName: 'Downloads',
      streamUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
      durationSeconds: 15,
      width: 1280,
      height: 720,
    ),
  ];

  static const List<DemoMediaItem> sampleAudios = [
    DemoMediaItem(
      id: 'sim_aud_1',
      title: 'Sample Audio Stream 1.mp3',
      folderName: 'Music',
      streamUrl:
          'https://interactive-examples.mdn.mozilla.net/media/cc0-audio/t-rex-roar.mp3',
      durationSeconds: 3,
      isAudio: true,
    ),
  ];

  static List<DemoMediaItem> get allVideos => [
        ..._localPickedVideos,
        ...sampleVideos,
      ];

  static List<DemoMediaItem> get allAudios => [
        ..._localPickedAudios,
        ...sampleAudios,
      ];

  static Map<String, List<DemoMediaItem>> get foldersMap {
    final map = <String, List<DemoMediaItem>>{};
    for (final v in allVideos) {
      map.putIfAbsent(v.folderName, () => []).add(v);
    }
    return map;
  }

  static Future<DemoMediaItem?> pickLocalMediaFile({bool audioOnly = false}) async {
    final input = html.FileUploadInputElement()
      ..accept = audioOnly ? 'audio/*' : 'video/*,audio/*'
      ..multiple = false;

    input.click();
    await input.onChange.first;

    final file = input.files?.isNotEmpty == true ? input.files!.first : null;
    if (file == null) return null;

    final objectUrl = html.Url.createObjectUrlFromBlob(file);
    final isAud = audioOnly || file.type.startsWith('audio/');
    final item = DemoMediaItem(
      id: 'local_${DateTime.now().microsecondsSinceEpoch}',
      title: file.name,
      folderName: isAud ? 'Local Audio' : 'Local Videos',
      streamUrl: objectUrl,
      durationSeconds: 0,
      isAudio: isAud,
    );

    if (isAud) {
      _localPickedAudios.insert(0, item);
    } else {
      _localPickedVideos.insert(0, item);
    }
    return item;
  }
}

class WebPlayerStateData {
  final bool isPlaying;
  final Duration position;
  final Duration duration;

  const WebPlayerStateData({
    required this.isPlaying,
    required this.position,
    required this.duration,
  });

  static const initial = WebPlayerStateData(
    isPlaying: false,
    position: Duration.zero,
    duration: Duration.zero,
  );
}

class WebPlayerController {
  html.VideoElement? _video;
  StreamSubscription<html.Event>? _timeSub;
  StreamSubscription<html.Event>? _playSub;
  StreamSubscription<html.Event>? _pauseSub;
  StreamSubscription<html.Event>? _metaSub;

  final ValueNotifier<WebPlayerStateData> stateNotifier =
      ValueNotifier<WebPlayerStateData>(WebPlayerStateData.initial);

  bool _isDisposed = false;

  void _updateState({
    bool? isPlaying,
    Duration? position,
    Duration? duration,
  }) {
    if (_isDisposed) return;
    final current = stateNotifier.value;
    final next = WebPlayerStateData(
      isPlaying: isPlaying ?? current.isPlaying,
      position: position ?? current.position,
      duration: duration ?? current.duration,
    );
    Future<void>.microtask(() {
      if (!_isDisposed) {
        stateNotifier.value = next;
      }
    });
  }

  void attach(html.VideoElement video) {
    _video = video;
    _timeSub?.cancel();
    _playSub?.cancel();
    _pauseSub?.cancel();
    _metaSub?.cancel();

    _metaSub = video.onLoadedMetadata.listen((_) {
      if (_isDisposed) return;
      final d = video.duration;
      if (d.isFinite && d > 0) {
        _updateState(duration: Duration(milliseconds: (d * 1000).round()));
      }
    });

    _timeSub = video.onTimeUpdate.listen((_) {
      if (_isDisposed) return;
      final t = video.currentTime;
      final d = video.duration;
      _updateState(
        position: (t.isFinite && t >= 0)
            ? Duration(milliseconds: (t * 1000).round())
            : null,
        duration: (d.isFinite && d > 0)
            ? Duration(milliseconds: (d * 1000).round())
            : null,
      );
    });

    _playSub = video.onPlay.listen((_) {
      if (_isDisposed) return;
      _updateState(isPlaying: true);
    });

    _pauseSub = video.onPause.listen((_) {
      if (_isDisposed) return;
      _updateState(isPlaying: false);
    });
  }

  void playOrPause() {
    final v = _video;
    if (v == null || _isDisposed) return;
    if (v.paused) {
      v.play();
    } else {
      v.pause();
    }
  }

  void pause() {
    if (_isDisposed) return;
    _video?.pause();
  }

  void seek(Duration target) {
    final v = _video;
    if (v == null || _isDisposed) return;
    final totalMs = stateNotifier.value.duration.inMilliseconds;
    final clampedMs =
        totalMs > 0 ? target.inMilliseconds.clamp(0, totalMs) : 0;
    v.currentTime = clampedMs / 1000.0;
    _updateState(position: Duration(milliseconds: clampedMs));
  }

  void setRate(double rate) {
    if (_isDisposed) return;
    _video?.playbackRate = rate;
  }

  void setLoop(bool loop) {
    if (_isDisposed) return;
    _video?.loop = loop;
  }

  void dispose() {
    _isDisposed = true;
    _timeSub?.cancel();
    _playSub?.cancel();
    _pauseSub?.cancel();
    _metaSub?.cancel();
    stateNotifier.dispose();
  }
}

class WebVideoPlayerWidget extends StatefulWidget {
  final String url;
  final WebPlayerController? controller;
  final void Function(String error)? onError;

  const WebVideoPlayerWidget({
    super.key,
    required this.url,
    this.controller,
    this.onError,
  });

  @override
  State<WebVideoPlayerWidget> createState() => _WebVideoPlayerWidgetState();
}

class _WebVideoPlayerWidgetState extends State<WebVideoPlayerWidget> {
  late final String _viewType;
  late final html.VideoElement _videoElement;

  @override
  void initState() {
    super.initState();
    _viewType =
        'kawlani-web-video-${widget.url.hashCode}-${DateTime.now().microsecondsSinceEpoch}';
    _videoElement = html.VideoElement()
      ..src = widget.url
      ..controls = false
      ..autoplay = true
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'contain'
      ..style.backgroundColor = '#000000'
      ..style.pointerEvents = 'none';

    widget.controller?.attach(_videoElement);

    _videoElement.onError.listen((_) {
      if (!mounted) return;
      final err = _videoElement.error;
      final code = err?.code;
      final reason = switch (code) {
        1 => 'MEDIA_ERR_ABORTED (Aborted by user)',
        2 => 'MEDIA_ERR_NETWORK (Network error while downloading)',
        3 => 'MEDIA_ERR_DECODE (Media decoding failed)',
        4 =>
          'MEDIA_ERR_SRC_NOT_SUPPORTED (Source unavailable or format unsupported)',
        _ => 'Unknown HTML5 media error',
      };
      final details = err?.message ?? '';
      Future<void>.microtask(() {
        if (mounted) {
          widget.onError?.call(
            'Web Media Error code=${code ?? "unknown"}: $reason\nURL: ${widget.url}\nDetails:$details',
          );
        }
      });
    });

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _videoElement,
    );
  }

  @override
  void dispose() {
    _videoElement.pause();
    _videoElement.src = '';
    _videoElement.load();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}