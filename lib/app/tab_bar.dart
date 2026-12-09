import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text.dart';
import '../core/utils/l10n.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/q_icons.dart';
import '../features/cart/cart_controller.dart';

/// Floating pill tab bar with icon-only tabs and a separate teal cart button.
class QTabBar extends ConsumerWidget {
  const QTabBar({super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final count = ref.watch(cartProvider.select((c) => c.count));
    // null = the Figma house glyph (QIcons.home) instead of a Material icon.
    final tabs = <(IconData?, String)>[
      (null, l10n.tabHome),
      (Icons.cake_rounded, l10n.tabMenu),
      (Icons.location_on_rounded, l10n.tabStores),
      (Icons.person_rounded, l10n.tabProfile),
    ];
    // Floating bar sits just above the home indicator instead of on top of
    // the full safe-area inset plus extra padding.
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final bottomGap = safeBottom > 0 ? (safeBottom - 12).clamp(12.0, 40.0) : 12.0;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: LiquidGlass(
                radius: 34,
                tint: const Color(0xD9FFFFFF),
                child: SizedBox(
                  height: 68,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 1),
                              child: _TabItem(icon: tabs[i].$1, label: tabs[i].$2, active: i == currentIndex, onTap: () => onTap(i)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _CartButton(count: count),
          ],
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({required this.icon, required this.label, required this.active, required this.onTap});

  final IconData? icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  Widget _glyph(Color color) {
    final icon = this.icon;
    return icon == null ? QIcon(QIcons.home, width: 24, height: 24, color: color) : Icon(icon, size: 28, color: color);
  }

  @override
  Widget build(BuildContext context) {
    // Icon-only tabs (Figma 1.0); the label stays for screen readers and as
    // a long-press tooltip.
    return Semantics(
      selected: active,
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          triggerMode: TooltipTriggerMode.longPress,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 56,
                height: 56,
                // The selected tab sits on a white disc.
                decoration: BoxDecoration(
                  color: active ? AppColors.white : Colors.transparent,
                  shape: BoxShape.circle,
                  boxShadow: active ? const [BoxShadow(color: Color(0x0D000000), blurRadius: 7, offset: Offset(0, 2))] : null,
                ),
                child: Center(child: _glyph(active ? AppColors.primary : AppColors.primaryInk)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CartButton extends StatelessWidget {
  const _CartButton({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.l10n.cartButton('$count'),
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: () => context.push('/cart'),
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.white),
              // Teal with a soft lighter sheen from the top-right (Figma 1.0).
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF1EC0BF), AppColors.primary],
                stops: [0, .5],
              ),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .35), blurRadius: 20, offset: const Offset(0, 8))],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Basket glyph 41 x 36.6 (Figma: two handles, three slots).
                const QIcon(QIcons.basket, width: 41, height: 36.6, color: AppColors.white),
                if (count > 0)
                  PositionedDirectional(
                    top: -2,
                    end: 2,
                    // White disc with the count in teal; widens into a pill
                    // for two-digit counts.
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 21),
                      height: 21,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(10.5)),
                      child: Text(
                        '$count',
                        style: AppText.num(13, weight: FontWeight.w800, color: AppColors.primary),
                      ),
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

/// Bottom padding a tab screen needs so content clears the floating bar.
double tabBarClearance(BuildContext context) => 120 + MediaQuery.paddingOf(context).bottom;
