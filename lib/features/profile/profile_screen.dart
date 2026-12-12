import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_bar.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../data/api/api_client.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/lang_switch.dart';
import '../../core/widgets/visuals.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import 'account_deletion.dart';
import 'bonus_join.dart';

/// 1p — profile, bonus card, settings and language.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final cities = ref.watch(citiesProvider).value ?? const <City>[];
    final city = cities.where((c) => c.id == ref.watch(cityIdProvider)).firstOrNull;
    final rows = [
      // ORDR serves several cities; the menu and stores follow the one picked.
      if (cities.length > 1)
        (
          Icons.location_city_outlined,
          '${kk ? 'Қала' : 'Город'} · ${city == null ? '—' : context.tr(city.name)}',
          () => _pickCity(context, ref, cities),
        ),
      (Icons.shopping_bag_outlined, l10n.orders, () => context.go('/profile/orders')),
      (Icons.place_outlined, l10n.addresses, () => context.push('/address')),
      (Icons.favorite_border_rounded, l10n.favorites, () => context.push('/favorites')),
      (Icons.notifications_none_rounded, l10n.notifications, () => context.push('/notifications')),
      (Icons.chat_bubble_outline_rounded, l10n.support, () => context.push('/support')),
    ];
    // With ORDR the profile belongs to a signed-in customer; mocks show the demo one.
    if (ref.watch(apiClientProvider) != null && !ref.watch(isSignedInProvider)) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 20,
                children: [
                  const QLogo(),
                  Text(l10n.profileSignIn, style: AppText.heading(22, height: 1.25), textAlign: TextAlign.center),
                  PillButton(label: l10n.signIn, onPressed: () => context.push('/login?next=/profile')),
                  const LegalDocsCard(),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          onRetry: () => ref.invalidate(profileProvider),
          value: ref.watch(profileProvider),
          builder: (user) {
            // A customer who signed in through Telegram may have no name yet.
            final hasName = context.tr(user.fullName).trim().isNotEmpty;
            final name = hasName ? context.tr(user.fullName) : formatPhone(user.phone);
            return PullToRefresh(
              onRefresh: () => refreshProfile(ref),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 10, 16, tabBarClearance(context)),
                children: [
                  Semantics(
                    button: true,
                    label: l10n.editProfile,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => context.push('/profile/edit'),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Row(
                          spacing: 14,
                          children: [
                            CircleAvatar(
                              radius: 32,
                              backgroundColor: AppColors.teal,
                              child: !hasName
                                  ? const Icon(Icons.person_rounded, color: AppColors.white, size: 30)
                                  : Text(name.characters.first, style: AppText.heading(24, color: AppColors.white)),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 6,
                                children: [
                                  Text(name, style: AppText.heading(24)),
                                  if (hasName)
                                    Text(
                                      formatPhone(user.phone),
                                      style: AppText.num(13, weight: FontWeight.w600, color: AppColors.muted),
                                    ),
                                ],
                              ),
                            ),
                            Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                              child: const Icon(Icons.edit_rounded, size: 20, color: AppColors.primaryInk),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      gradient: AppGloss.fill(AppColors.primary),
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: AppGloss.glow(AppColors.primary),
                    ),
                    child: Stack(
                      children: [
                        const PositionedDirectional(
                          end: -20,
                          top: -16,
                          child: Opacity(opacity: .16, child: QLogo(height: 190, color: AppColors.white)),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 10,
                            children: [
                              Text(l10n.bonusCard, style: AppText.ui(13, color: const Color(0xD9FFFFFF))),
                              Text(formatThousands(user.bonus), style: AppText.num(40, color: AppColors.white)),
                              SizedBox(
                                width: 240,
                                child: Text(
                                  user.canJoinBonus
                                      ? joinBonusHint(kk, user.joinBonuses)
                                      : l10n.bonusHint,
                                  style: AppText.ui(12, weight: FontWeight.w500, color: const Color(0xE6FFFFFF), height: 1.33),
                                ),
                              ),
                              if (user.canJoinBonus)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Material(
                                    color: AppColors.white,
                                    shape: const StadiumBorder(),
                                    child: InkWell(
                                      customBorder: const StadiumBorder(),
                                      onTap: () => joinBonusProgramme(context, ref),
                                      child: Container(
                                        constraints: const BoxConstraints(minHeight: 44),
                                        padding: const EdgeInsets.symmetric(horizontal: 20),
                                        alignment: Alignment.center,
                                        child: Text(
                                          kk ? 'Бағдарламаға қосылу' : 'Вступить в программу',
                                          style: AppText.ui(14, weight: FontWeight.w700, color: AppColors.primaryInk),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  QCard(
                    radius: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < rows.length; i++)
                          InkWell(
                            onTap: rows[i].$3,
                            child: Container(
                              height: 54,
                              decoration: BoxDecoration(
                                border: i < rows.length - 1 ? const Border(bottom: BorderSide(color: AppColors.divider)) : null,
                              ),
                              child: Row(
                                spacing: 14,
                                children: [
                                  Icon(rows[i].$1, size: 20),
                                  Expanded(child: Text(rows[i].$2, style: AppText.ui(15))),
                                  const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.outline),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  QCard(
                    radius: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      spacing: 14,
                      children: [
                        const Icon(Icons.language_rounded, size: 20),
                        Expanded(child: Text(l10n.language, style: AppText.ui(15))),
                        const LangSwitch(long: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const LegalDocsCard(),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton.icon(
                      onPressed: () async {
                        final router = GoRouter.of(context);
                        await ref.read(authProvider.notifier).logOut();
                        ref.invalidate(profileProvider);
                        router.go('/login');
                      },
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: Text(l10n.logout, style: AppText.ui(14)),
                      style: TextButton.styleFrom(foregroundColor: AppColors.redDark, minimumSize: const Size(44, 44)),
                    ),
                  ),
                  // App Store 5.1.1(v): deletion must start inside the app.
                  if (ref.watch(isSignedInProvider))
                    Center(
                      child: TextButton(
                        onPressed: () => confirmAccountDeletion(context),
                        style: TextButton.styleFrom(foregroundColor: AppColors.muted, minimumSize: const Size(44, 44)),
                        child: Text(l10n.deleteAccount, style: AppText.ui(13, weight: FontWeight.w500)),
                      ),
                    ),
                  if (kDebugMode || const bool.fromEnvironment('DEV_MENU')) ...[
                    const SizedBox(height: 14),
                    QCard(
                      radius: 24,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          Text(l10n.homeVariant, style: AppText.ui(13, color: AppColors.muted)),
                          Segmented(
                            height: 40,
                            track: AppColors.bg,
                            value: ref.watch(homeVariantProvider),
                            onChanged: (v) => ref.read(homeVariantProvider.notifier).set(v),
                            options: const [(HomeVariant.bento, '1a'), (HomeVariant.catalog, '1b'), (HomeVariant.editorial, '1c')],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

Future<void> _pickCity(BuildContext context, WidgetRef ref, List<City> cities) async {
  final current = ref.read(cityIdProvider);
  final picked = await showModalBottomSheet<int>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final city in cities)
            ListTile(
              title: Text(c.tr(city.name), style: AppText.ui(16)),
              trailing: city.id == current ? const Icon(Icons.check_rounded, color: AppColors.primary) : null,
              onTap: () => Navigator.pop(c, city.id),
            ),
        ],
      ),
    ),
  );
  if (picked != null) ref.read(cityIdProvider.notifier).set(picked);
}

/// Offer, consents and the list of all documents on qulpynai.kz.
class LegalDocsCard extends StatelessWidget {
  const LegalDocsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final docs = [
      (LegalDoc.offer, l10n.legalOffer),
      (LegalDoc.personalData, l10n.legalPersonalData),
      (LegalDoc.marketing, l10n.legalMarketing),
      (LegalDoc.all, l10n.legalAll),
    ];
    return QCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.legalDocs,
            style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.muted),
          ),
          for (var i = 0; i < docs.length; i++)
            Semantics(
              link: true,
              child: InkWell(
                onTap: () => context.push('/legal/${docs[i].$1.name}'),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 50),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: i < docs.length - 1 ? const Border(bottom: BorderSide(color: AppColors.divider)) : null,
                  ),
                  child: Row(
                    spacing: 14,
                    children: [
                      const Icon(Icons.description_outlined, size: 20),
                      Expanded(child: Text(docs[i].$2, style: AppText.ui(15))),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.outline),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
