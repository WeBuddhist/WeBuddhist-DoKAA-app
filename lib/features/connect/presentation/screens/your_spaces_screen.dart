import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_landing_view.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_unread_dot.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/group_search_result_card.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/create_space_screen.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The member's spaces, most recently opened first, to switch which one the
/// Connect tab shows, with "Find your space" at the bottom.
///
/// Reloads the spaces each time it opens, and on pull-to-refresh, keeping the
/// list on screen meanwhile. A private space's join request is approved on
/// the server, which tells the app nothing, so the list read at launch would
/// miss that space until the next launch.
class YourSpacesScreen extends ConsumerStatefulWidget {
  const YourSpacesScreen({super.key, required this.currentSpaceId});

  final String? currentSpaceId;

  /// Slides in from the left on the tab's own navigator, so the bottom
  /// navigation bar stays.
  static Future<void> show(BuildContext context, {String? currentSpaceId}) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'your-spaces'),
        pageBuilder:
            (_, _, _) => YourSpacesScreen(currentSpaceId: currentSpaceId),
        transitionsBuilder:
            (_, animation, _, child) => SlideTransition(
              position: Tween(begin: const Offset(-1, 0), end: Offset.zero)
                  .chain(CurveTween(curve: Curves.easeOutCubic))
                  .animate(animation),
              child: child,
            ),
      ),
    );
  }

  @override
  ConsumerState<YourSpacesScreen> createState() => _YourSpacesScreenState();
}

class _YourSpacesScreenState extends ConsumerState<YourSpacesScreen> {
  @override
  void initState() {
    super.initState();
    // After the first frame: providers can't change while widgets build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  Future<void> _refresh() => ref.read(joinedSpacesRefresherProvider)();

  @override
  Widget build(BuildContext context) {
    final currentSpaceId = widget.currentSpaceId;
    final spaces = sortSpacesByRecent(
      ref.watch(joinedSpacesProvider).spaces,
      ref.watch(connectRecentSpacesProvider).ids,
    );
    final unread = ref.watch(unreadSpacesProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dividerColor = isDark ? AppColors.grey800 : AppColors.grey300;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.connect_your_spaces,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: context.l10n.close,
                    icon: const Icon(AppAssets.x),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.builder(
                  // Pull-to-refresh also works when the list is short.
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: spaces.length,
                  itemBuilder: (context, index) {
                    final space = spaces[index];
                    return ColoredBox(
                      color:
                          space.id == currentSpaceId
                              ? (isDark
                                  ? AppColors.surfaceVariantDark
                                  : AppColors.grey100)
                              : Colors.transparent,
                      child: GroupSearchResultCard(
                        group: space,
                        trailing:
                            unread.containsKey(space.id)
                                ? const ConnectUnreadDot()
                                : null,
                        onTap: () {
                          ref
                              .read(connectLastSpaceProvider.notifier)
                              .select(space.id);
                          Navigator.of(context).pop();
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
            if (Brand.featureSpaces) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: dividerColor)),
                ),
                child: _DrawerActionRow(
                  icon: AppAssets.plus,
                  label: context.l10n.connect_create_a_space,
                  onTap: () async {
                    // Read before the form, so the new space is remembered
                    // even if this list is gone when the form returns.
                    final lastSpace = ref.read(
                      connectLastSpaceProvider.notifier,
                    );
                    final spaceId = await CreateSpaceScreen.open(
                      context,
                      source: SpaceCreateSource.yourSpaces,
                    );
                    if (spaceId == null) return;
                    // Open the new space, as tapping one in the list does.
                    lastSpace.select(spaceId);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              ),
              _DrawerActionRow(
                icon: AppAssets.search,
                label: context.l10n.connect_find_your_space,
                onTap: () => ConnectSpaceSearchField.openSearch(context),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Create a space" / "Find a space" at the foot of the drawer: an icon in
/// a 40px grey circle and a 16 medium label, 73 tall.
class _DrawerActionRow extends StatelessWidget {
  const _DrawerActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isDark ? AppColors.surfaceVariantDark : AppColors.grey50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 24,
                color:
                    isDark ? AppColors.textPrimaryDark : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
