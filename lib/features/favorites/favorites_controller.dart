import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/key_value_store.dart';

/// Product ids the user hearted. Kept on the device between launches until
/// the backend has favorites.
class FavoritesController extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final raw = ref.read(keyValueStoreProvider).getString(StoreKeys.favorites);
    if (raw == null) return const {};
    try {
      final list = jsonDecode(raw);
      return list is List
          ? {
              for (final id in list)
                if (id is String) id,
            }
          : const {};
    } on FormatException {
      return const {};
    }
  }

  bool contains(String id) => state.contains(id);

  void toggle(String id) {
    state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
    ref.read(keyValueStoreProvider).setString(StoreKeys.favorites, jsonEncode(state.toList())).ignore();
  }
}

final favoritesProvider = NotifierProvider<FavoritesController, Set<String>>(FavoritesController.new);
