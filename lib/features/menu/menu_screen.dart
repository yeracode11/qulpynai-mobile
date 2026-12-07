import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_bar.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/product_widgets.dart';
import '../../data/providers.dart';

/// Menu tab: search + category tiles (pattern from 1b).
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: AppColors.white,
      body: PullToRefresh(
        onRefresh: () => refreshCatalog(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, tabBarClearance(context)),
          children: [
            SearchBarButton(hint: l10n.searchHint, onTap: () => context.push('/search')),
            const SizedBox(height: 12),
            AsyncView(
              value: ref.watch(categoriesProvider),
              onRetry: () => ref.invalidate(categoriesProvider),
              builder: (c) => CategoryGrid(categories: c),
            ),
          ],
        ),
      ),
    );
  }
}
