import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/async_view.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import '../../core/widgets/clear_button.dart';

/// Lets the customer pick the pickup store from a list, right on checkout.
/// Returns whether the store changed.
Future<bool> pickPickupStore(BuildContext context, WidgetRef ref) async {
  final current = ref.read(pickupStoreProvider).value?.id;
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _StorePickerSheet(current: current),
  );
  if (picked == null) return false;
  // Kept even when it's the store shown by default: now it's the customer's pick.
  ref.read(pickupStoreIdProvider.notifier).set(picked);
  return picked != current;
}

class _StorePickerSheet extends ConsumerStatefulWidget {
  const _StorePickerSheet({required this.current});

  final String? current;

  @override
  ConsumerState<_StorePickerSheet> createState() => _StorePickerSheetState();
}

class _StorePickerSheetState extends ConsumerState<_StorePickerSheet> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Store s) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return s.name.toLowerCase().contains(q) || s.address.ru.toLowerCase().contains(q) || s.address.kk.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = DateTime.now();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .75,
      maxChildSize: 1,
      builder: (context, scroll) => Column(
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(l10n.pickupStore, style: AppText.heading(22)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchStore,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: ClearButton(controller: _search),
                filled: true,
                fillColor: AppColors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: AsyncView(
              value: ref.watch(storesProvider),
              onRetry: () => ref.invalidate(storesProvider),
              builder: (stores) {
                final shown = stores.where(_matches).toList();
                if (shown.isEmpty) {
                  return Center(child: Text(l10n.noStoresFound, style: AppText.bodySmall));
                }
                return ListView.separated(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _StoreRow(store: shown[i], now: now, selected: shown[i].id == widget.current),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreRow extends StatelessWidget {
  const _StoreRow({required this.store, required this.now, required this.selected});

  final Store store;
  final DateTime now;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (status, color) = switch (store.statusAt(now)) {
      StoreStatus.open => (l10n.openUntil(store.closesAtLabel), AppColors.greenText),
      StoreStatus.closingSoon => (l10n.closesIn('${store.minutesToCloseAt(now)}'), AppColors.orange),
      StoreStatus.closed => (l10n.closed, AppColors.muted),
    };
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.pop(context, store.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? AppColors.primary : const Color(0x00000000), width: 2),
          ),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(store.name, style: AppText.ui(15, weight: FontWeight.w700)),
                    Text(context.tr(store.address), style: AppText.ui(13, color: AppColors.inkSoft)),
                    Text(
                      status,
                      style: AppText.ui(12, weight: FontWeight.w600, color: color),
                    ),
                  ],
                ),
              ),
              if (selected) const Icon(Icons.check_circle_rounded, color: AppColors.primary, semanticLabel: '✓'),
            ],
          ),
        ),
      ),
    );
  }
}
