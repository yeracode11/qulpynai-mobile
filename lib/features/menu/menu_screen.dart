import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_bar.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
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
            const _CustomCakeBanner(),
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

/// Blue "Торт на заказ" banner with a photo (Figma 1.0 menu).
class _CustomCakeBanner extends StatelessWidget {
  const _CustomCakeBanner();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), boxShadow: AppGloss.card),
      child: Material(
        color: const Color(0xFF1E9CE8),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/custom-cake'),
          child: SizedBox(
            height: 141,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset('assets/images/menu/custom_cake_banner.jpg', fit: BoxFit.cover, alignment: AlignmentDirectional.centerEnd),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 15, 150, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(l10n.customCake, style: AppText.heading(20, color: AppColors.white, height: 1.0)),
                      Text(
                        l10n.customCakeSub,
                        style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
