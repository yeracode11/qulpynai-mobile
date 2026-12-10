import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/core/widgets/banner_media.dart';
import 'package:qulpynai_mobile/core/widgets/visuals.dart';
import 'package:video_player/video_player.dart';

/// A video banner keeps its picture when the video can't play (here: no
/// native player in tests), and a video-only banner just shows its colour.
void main() {
  testWidgets('picture stays when the video cannot play', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: BannerMedia(image: 'assets/images/products/97.jpg', video: 'https://x.kz/v.mp4'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byType(AppImage), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
  });

  testWidgets('video-only banner without a picture builds', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: BannerMedia(image: '', video: 'https://x.kz/v.mp4'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byType(AppImage), findsNothing);
  });
}
