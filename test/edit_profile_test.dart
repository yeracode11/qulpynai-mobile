import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/providers.dart';

import 'support/fake_backend.dart';

void main() {
  testWidgets('the customer edits name, surname and gender from the profile', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend(signedIn: true));
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/profile');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tester.tap(find.byIcon(Icons.edit_rounded));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Айгерим'), findsOneWidget);
    expect(find.text('Указывается один раз, потом изменить нельзя'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Айгерим'), 'Асель');
    await tester.enterText(find.widgetWithText(TextField, 'Фамилия'), 'Нурланова');
    await tester.enterText(find.widgetWithText(TextField, 'Эл. почта'), 'not-an-email');
    await tester.pump();
    expect(find.text('Проверьте адрес почты'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'not-an-email'), '');
    await tester.tap(find.text('Женский'));
    await tester.pump();

    await tester.tap(find.text('Сохранить'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    final me = await container.read(profileProvider.future);
    expect(me.name.ru, 'Асель');
    expect(me.surname, 'Нурланова');
    expect(me.gender, Gender.female);
    expect(find.text('Асель Нурланова'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
