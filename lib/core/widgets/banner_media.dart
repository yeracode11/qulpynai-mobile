import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'visuals.dart';

/// Banner background: the picture, and on top of it the banner's video
/// playing silently in a loop once it has loaded, like a moving picture
/// (no controls, no sound, doesn't stop the customer's music). If the video
/// can't play, or reduce motion is on, or the tab is hidden, the picture
/// (or the first frame) stays.
///
/// When the app goes to the background the player is let go and made anew
/// on return: an iPhone player kept across the background can come back
/// with an empty picture, which left the whole banner blank.
class BannerMedia extends StatefulWidget {
  const BannerMedia({super.key, required this.image, this.video, this.alignment = Alignment.center});

  /// Asset path or URL; empty when the banner has only a video.
  final String image;

  /// http(s) URL of an MP4, or null.
  final String? video;
  final Alignment alignment;

  @override
  State<BannerMedia> createState() => _BannerMediaState();
}

class _BannerMediaState extends State<BannerMedia> {
  VideoPlayerController? _video;
  var _ready = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    _load();
  }

  void _onHide() {
    if (_video == null) return;
    _drop();
    if (mounted) setState(() {});
  }

  void _onShow() {
    if (_video != null || !mounted) return;
    _load();
  }

  @override
  void didUpdateWidget(BannerMedia old) {
    super.didUpdateWidget(old);
    if (old.video != widget.video) {
      _drop();
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _load() {
    final url = Uri.tryParse(widget.video ?? '');
    if (url == null || !url.hasScheme) return;
    final video = VideoPlayerController.networkUrl(url, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _video = video;
    unawaited(_start(video));
  }

  Future<void> _start(VideoPlayerController video) async {
    try {
      await video.initialize();
      await video.setVolume(0);
      await video.setLooping(true);
    } on Object {
      // No plugin (tests), no network or a format the phone can't play:
      // the picture stays.
      return;
    }
    if (!mounted || video != _video) return;
    // A player that reports no picture size would draw nothing over the
    // picture; keep the picture instead.
    if (video.value.size.isEmpty) return;
    setState(() => _ready = true);
    _sync();
  }

  /// Plays only while visible and motion is allowed.
  void _sync() {
    final video = _video;
    if (video == null || !_ready) return;
    final play = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    if (play && !video.value.isPlaying) unawaited(video.play());
    if (!play && video.value.isPlaying) unawaited(video.pause());
  }

  void _drop() {
    unawaited(_video?.dispose());
    _video = null;
    _ready = false;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.image.isNotEmpty) AppImage(src: widget.image, alignment: widget.alignment),
        if (video != null && _ready)
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              alignment: widget.alignment,
              child: SizedBox(
                width: video.value.size.width,
                height: video.value.size.height,
                child: VideoPlayer(video),
              ),
            ),
          ),
      ],
    );
  }
}
