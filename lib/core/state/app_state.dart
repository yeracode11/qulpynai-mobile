import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/key_value_store.dart';

/// Current app language: Russian or Kazakh. Remembered between launches.
class LocaleNotifier extends Notifier<Locale> {
  static const _supported = {'ru', 'kk'};

  @override
  Locale build() {
    final saved = ref.read(keyValueStoreProvider).getString(StoreKeys.locale);
    return Locale(_supported.contains(saved) ? saved! : 'ru');
  }

  void set(Locale locale) {
    state = locale;
    ref.read(keyValueStoreProvider).setString(StoreKeys.locale, locale.languageCode).ignore();
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);

/// Three home-screen directions from the design (1a, 1b, 1c).
/// Switchable from Profile in debug builds (or `--dart-define=DEV_MENU=true`),
/// or preset with `--dart-define=HOME_VARIANT=catalog`, so the team can compare them.
enum HomeVariant { bento, catalog, editorial }

class HomeVariantNotifier extends Notifier<HomeVariant> {
  @override
  HomeVariant build() =>
      HomeVariant.values.firstWhere((v) => v.name == const String.fromEnvironment('HOME_VARIANT'), orElse: () => HomeVariant.bento);

  void set(HomeVariant v) => state = v;
}

final homeVariantProvider = NotifierProvider<HomeVariantNotifier, HomeVariant>(HomeVariantNotifier.new);

/// Delivery vs pickup, shared by home and checkout. [dineIn] is eating in
/// at the branch (offered at checkout where the city has it); [custom]
/// opens the cake builder from home.
enum FulfilmentMode {
  delivery,
  pickup,
  dineIn,
  custom;

  /// Collected at a branch, so a store is picked.
  bool get atStore => this == pickup || this == dineIn;

  /// The ORDR `mode` value.
  String get ordrMode => switch (this) {
    delivery || custom => 'delivery',
    pickup => 'pickup',
    dineIn => 'dine_in',
  };
}

class FulfilmentNotifier extends Notifier<FulfilmentMode> {
  @override
  FulfilmentMode build() => FulfilmentMode.delivery;

  void set(FulfilmentMode m) => state = m;
}

final fulfilmentProvider = NotifierProvider<FulfilmentNotifier, FulfilmentMode>(FulfilmentNotifier.new);

/// Whether the app is on screen. Polling (order status) pauses while it is
/// in the background. Without a Flutter binding (plain unit tests) the app
/// counts as on screen.
class AppForegroundNotifier extends Notifier<bool> {
  @override
  bool build() {
    final WidgetsBinding binding;
    try {
      binding = WidgetsBinding.instance;
    } on FlutterError {
      return true;
    }
    final listener = AppLifecycleListener(binding: binding, onStateChange: (s) => state = s == AppLifecycleState.resumed);
    ref.onDispose(listener.dispose);
    final now = binding.lifecycleState;
    return now == null || now == AppLifecycleState.resumed;
  }

  /// For tests.
  @visibleForTesting
  void set(bool value) => state = value;
}

final appForegroundProvider = NotifierProvider<AppForegroundNotifier, bool>(AppForegroundNotifier.new);
