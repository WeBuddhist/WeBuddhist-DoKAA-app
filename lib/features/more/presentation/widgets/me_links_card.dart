import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/connect/presentation/screens/my_groups_screen.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/presentation/utils/me_analytics.dart';
import 'package:flutter_pecha/features/more/presentation/utils/practice_format.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The user's own lists, each with how many are in it.
class MeLinksCard extends ConsumerWidget {
  const MeLinksCard({super.key, required this.stats});

  /// Null when they could not be loaded: the rows then have no counts.
  final UserStats? stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    void trackTap(MeItem item) =>
        ref.read(meAnalyticsProvider).itemTapped(item);
    // No "0" beside a list: it opens to its own empty state.
    String? countOf(int? count) =>
        (count ?? 0) > 0 ? formatPracticeCount(context, count!) : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: MeRowsCard(
        rows: [
          if (Brand.featurePrayerRequests)
            MeRow(
              label: l10n.me_prayer_requests,
              value: countOf(stats?.prayerRequests),
              onTap: () {
                trackTap(MeItem.prayerRequests);
                context.push(AppRoutes.myPrayerRequests);
              },
            ),
          if (Brand.featureConnect)
            MeRow(
              label: l10n.my_groups,
              value: countOf(stats?.spacesJoined),
              onTap: () {
                trackTap(MeItem.mySpaces);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'my-groups'),
                    builder: (_) => const MyGroupsScreen(),
                  ),
                );
              },
            ),
          if (Brand.featurePractice)
            MeRow(
              label: l10n.bookmarks,
              value: countOf(stats?.bookmarks),
              onTap: () {
                trackTap(MeItem.bookmarks);
                context.pushNamed('bookmarks');
              },
            ),
        ],
      ),
    );
  }
}
