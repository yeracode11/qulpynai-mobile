import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';

import 'package:qulpynai_mobile/core/widgets/banner_media.dart';
import 'package:qulpynai_mobile/core/widgets/lang_switch.dart';
import 'package:qulpynai_mobile/data/models/models.dart';

import 'support/fake_backend.dart';

Future<ProviderContainer> _openHome(WidgetTester tester, {List<Promo>? promos, Size size = const Size(390, 844), double notch = 0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(top: notch);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(overrides: fakeBackend(promos: promos));
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
  appRouter.go('/home');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400)); // mock latency
  await tester.pump();
  return container;
}

/// Steps the clock in small frames so scroll physics and switchers can run;
/// `pumpAndSettle` would never settle because the slide timer keeps ticking.
Future<void> _frames(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 50);
  for (var t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

void main() {
  final first = MockData.promos[0].title.ru;
  final second = MockData.promos[1].title.ru;

  testWidgets('promo carousel advances on its own', (tester) async {
    await _openHome(tester);
    expect(find.text(first), findsOneWidget);
    await _frames(tester, const Duration(milliseconds: 5900));
    expect(find.text(second), findsOneWidget);
    expect(find.text(first), findsNothing);
  });

  testWidgets('promo carousel swipes and opens the promo link', (tester) async {
    await _openHome(tester);
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await _frames(tester, const Duration(seconds: 1));
    expect(find.text(second), findsOneWidget);

    await tester.tap(find.byType(PageView), warnIfMissed: false);
    await _frames(tester, const Duration(seconds: 1));
    // Pizza promo opens the pizza category screen.
    expect(MockData.promos[1].link, '/menu/category/18');
    expect(find.text('Пицца'), findsWidgets);
    expect(find.text('Пицца «Пепперони»'), findsOneWidget);
  });

  // The logo is part of the video: 8.6%–13.3% of a 9:16 frame's height.
  for (final (name, size, notch) in [
    ('iPhone SE', const Size(375, 667), 20.0),
    ('iPhone 14', const Size(390, 844), 47.0),
    ('iPhone 14 Plus', const Size(428, 926), 47.0),
    ('iPhone 15', const Size(393, 852), 59.0),
  ]) {
    testWidgets('logo in a banner video is clear of the notch and the header on $name', (tester) async {
      const video = Promo(id: 'v', title: LocalizedText('Торт', 'Торт'), image: '', video: 'https://example.com/v.mp4');
      await _openHome(tester, promos: const [video], size: size, notch: notch);
      final media = find.descendant(of: find.byType(PageView), matching: find.byType(BannerMedia));
      expect(tester.widget<BannerMedia>(media).alignment, Alignment.topCenter);
      final videoHeight = size.width * 16 / 9;
      expect(videoHeight * .086, greaterThanOrEqualTo(notch));
      expect(tester.getTopLeft(find.byType(LangBadge)).dy, greaterThan(videoHeight * .133));
    });
  }

  testWidgets('header stays right under the status bar when banners are pictures', (tester) async {
    await _openHome(tester, notch: 47);
    expect(tester.getTopLeft(find.byType(LangBadge)).dy, 53);
  });
}
