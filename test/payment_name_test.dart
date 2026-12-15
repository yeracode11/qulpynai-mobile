import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_cart.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_problems.dart';
import 'package:qulpynai_mobile/data/repositories/repositories.dart';

import 'support/fake_backend.dart';

/// A customer who signed in with the phone only and never gave a name.
class _NamelessProfile implements ProfileRepository {
  UserProfile me_ = MockData.user.copyWith(changes: const ProfileChanges(name: ''));
  final saved = <ProfileChanges>[];

  @override
  Future<UserProfile> me() async => me_;

  @override
  Future<void> updateProfile(ProfileChanges changes) async {
    saved.add(changes);
    me_ = me_.copyWith(changes: changes);
  }

  @override
  Future<void> updateAddress(Address address) async {}

  @override
  Future<BonusRules> bonusRules() async => MockData.bonusRules;

  @override
  Future<void> deleteAccount() async {}
}

Future<void> _openPayment(WidgetTester tester, ProfileRepository profile) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(overrides: fakeBackend(signedIn: true, profile: profile));
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
  appRouter.go('/payment');
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('ORDR name problems read as "enter your name", a recipient one does not', () {
    expect(OrdrProblems.isName(const CartProblem('customer.name_required')), isTrue);
    expect(OrdrProblems.known('profile.name_required', 'ru'), 'Укажите имя');
    expect(OrdrProblems.isName(const CartProblem('cart.recipient_name_required')), isFalse);
    expect(OrdrProblems.isName(const CartProblem('cart.address_required')), isFalse);
  });

  testWidgets('payment asks for the name when the profile has none', (tester) async {
    await _openPayment(tester, _NamelessProfile());
    expect(find.text('Ваше имя'), findsOneWidget);
    expect(find.text('Обязательно для заказа'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Имя'), 'Асель');
    await tester.pump();
    expect(find.text('Асель'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payment does not ask for the name when the profile has one', (tester) async {
    await _openPayment(tester, const MockProfileRepository());
    expect(find.text('Ваше имя'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
