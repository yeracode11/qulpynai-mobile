import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/banner_media.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';

/// Story-style promo carousel for the top of the home screen.
///
/// Swipe to change slides, tap to open the promo's link. Slides advance on
/// their own every [slideDuration]; the bar of the current slide fills up as
/// a timer. Holding a finger on the banner pauses it. With "reduce motion"
/// turned on in the system settings, slides don't advance on their own.
class PromoCarousel extends ConsumerStatefulWidget {
  const PromoCarousel({super.key, required this.height, this.textBottomInset = 36});

  final double height;

  /// Space under the title, so text clears whatever overlaps the banner.
  final double textBottomInset;

  static const slideDuration = Duration(seconds: 5);

  /// The banner videos (9:16) have the Qulpynai logo drawn into the picture,
  /// from 8.6% to 13.3% of its height. They are shown from their top edge, so
  /// that the logo comes out under the iPhone notch and isn't cropped into it.
  static const _videoAspect = 9 / 16;
  static const _videoLogoBottom = .133;

  /// Where the logo in the videos ends on a banner of [size]; the header
  /// buttons go below it. 0 when none of [promos] has a video.
  static double logoBottom(List<Promo> promos, Size size) {
    if (!promos.any((p) => p.video != null)) return 0;
    return math.max(size.width / _videoAspect, size.height) * _videoLogoBottom;
  }

  @override
  ConsumerState<PromoCarousel> createState() => _PromoCarouselState();
}

class _PromoCarouselState extends ConsumerState<PromoCarousel> with SingleTickerProviderStateMixin {
  final _pages = PageController();
  late final AnimationController _timer = AnimationController(vsync: this, duration: PromoCarousel.slideDuration)
    ..addStatusListener(_onTimerStatus);
  int _index = 0;
  int _count = 0;

  bool get _autoplay => !MediaQuery.disableAnimationsOf(context);

  void _onTimerStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _count < 2 || !_pages.hasClients) return;
    final next = (_index + 1) % _count;
    if (next == 0) {
      _pages.jumpToPage(0);
    } else {
      _pages.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  void _restartTimer() {
    _timer.reset();
    if (_autoplay && _count > 1) _timer.forward();
  }

  void _pause() => _timer.stop();

  void _resume() {
    if (_autoplay && _count > 1 && !_timer.isAnimating) _timer.forward();
  }

  @override
  void dispose() {
    _timer.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videos = ref.watch(bannerVideosAllowedProvider);
    final promos = ref.watch(promosProvider).value ?? const <Promo>[];
    if (promos.length != _count) {
      _count = promos.length;
      _index = _index.clamp(0, _count == 0 ? 0 : _count - 1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restartTimer();
      });
    }
    if (promos.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: const ColoredBox(color: AppColors.teal),
      );
    }
    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            onPointerDown: (_) => _pause(),
            onPointerUp: (_) => _resume(),
            onPointerCancel: (_) => _resume(),
            child: PageView.builder(
              controller: _pages,
              itemCount: promos.length,
              onPageChanged: (i) {
                setState(() => _index = i);
                _restartTimer();
              },
              itemBuilder: (context, i) => _Slide(
                key: ValueKey(promos[i].id),
                promo: promos[i],
                video: videos ? promos[i].video : null,
                active: i == _index,
                onTap: promos[i].link == null ? null : () => openPromoLink(context, promos[i].link!),
              ),
            ),
          ),
          PositionedDirectional(
            start: 20,
            end: 20,
            bottom: widget.textBottomInset,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    layoutBuilder: (current, previous) =>
                        Stack(alignment: AlignmentDirectional.bottomStart, children: [...previous, ?current]),
                    child: _Caption(key: ValueKey(promos[_index].id), promo: promos[_index]),
                  ),
                  if (promos.length > 1) _Bars(count: promos.length, index: _index, progress: _timer, autoplay: _autoplay),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One banner. Slides stay alive when swiped away, so coming back doesn't
/// load the video again; only the current slide plays.
class _Slide extends StatefulWidget {
  const _Slide({super.key, required this.promo, required this.video, required this.active, required this.onTap});

  final Promo promo;

  /// The promo's video, or null while the menu is still loading.
  final String? video;
  final bool active;
  final VoidCallback? onTap;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final promo = widget.promo;
    final onTap = widget.onTap;
    return Semantics(
      button: onTap != null,
      label: context.tr(promo.title),
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: AppColors.teal,
              child: RepaintBoundary(
                child: BannerMedia(
                  image: promo.image,
                  video: widget.video,
                  active: widget.active,
                  alignment: promo.video != null ? Alignment.topCenter : Alignment(0, promo.imageAlignment),
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x2E000000), Color(0x00000000), Color(0x001F1A17), Color(0xA61F1A17)],
                  stops: [0, .3, .5, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({super.key, required this.promo});

  final Promo promo;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(context.tr(promo.title), style: AppText.heading(26, color: AppColors.white, height: 1.25)),
          if (promo.subtitle case final subtitle?)
            Text(
              context.tr(subtitle),
              style: AppText.ui(14, weight: FontWeight.w500, color: const Color(0xE6FFFFFF)),
            ),
        ],
      ),
    );
  }
}

/// Story bars: past slides full, current slide filling with the timer.
class _Bars extends StatelessWidget {
  const _Bars({required this.count, required this.index, required this.progress, required this.autoplay});

  final int count;
  final int index;
  final Animation<double> progress;
  final bool autoplay;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 6,
      children: [
        for (var i = 0; i < count; i++)
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 3,
                child: i == index
                    ? AnimatedBuilder(
                        animation: progress,
                        builder: (_, _) => LinearProgressIndicator(
                          // Without autoplay the timer never runs; show the current bar full.
                          value: autoplay ? progress.value : 1,
                          minHeight: 3,
                          color: AppColors.white,
                          backgroundColor: const Color(0x73FFFFFF),
                        ),
                      )
                    : ColoredBox(color: i < index ? AppColors.white : const Color(0x73FFFFFF)),
              ),
            ),
          ),
      ],
    );
  }
}

/// Opens a banner's link: a web address from the admin in the browser
/// sheet inside the app, an in-app route on top of the current screen.
/// With [switchTab], a menu route switches to the menu tab instead.
void openPromoLink(BuildContext context, String link, {bool switchTab = false}) {
  if (link.startsWith('https://')) {
    unawaited(openExternal(context, Uri.parse(link), mode: LaunchMode.inAppBrowserView));
  } else if (switchTab && link.startsWith('/menu')) {
    context.go(link);
  } else {
    unawaited(context.push(link));
  }
}
