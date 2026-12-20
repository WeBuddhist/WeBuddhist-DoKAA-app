import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/screens/group_search_screen.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_discover_spaces.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/create_space_screen.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Connect for someone with no spaces: a hero with the space search, then
/// the spaces to start from, in the order picked under "Looking for".
class ConnectLandingView extends ConsumerStatefulWidget {
  const ConnectLandingView({super.key});

  @override
  ConsumerState<ConnectLandingView> createState() => _ConnectLandingViewState();
}

class _ConnectLandingViewState extends ConsumerState<ConnectLandingView> {
  static const _paginationThreshold = 200.0;

  /// Whether the hero photo is still behind the status bar.
  bool _heroUnderStatusBar = true;

  void _onScroll(ScrollMetrics metrics) {
    final hidden =
        _ConnectHero.heightOf(context) - MediaQuery.paddingOf(context).top;
    final underStatusBar = metrics.pixels < hidden;
    if (underStatusBar != _heroUnderStatusBar) {
      setState(() => _heroUnderStatusBar = underStatusBar);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(discoverGroupsProvider);
    final notifier = ref.read(discoverGroupsProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Without spaces this page lists none, so it never loads them.
    if (Brand.featureSpaces) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(discoverGroupsProvider.notifier).ensureLoaded();
      });
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White icons over the photo; once it scrolls away, the theme's.
      value:
          _heroUnderStatusBar || isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: RefreshIndicator(
          onRefresh:
              () => Future.wait([
                if (Brand.featureSpaces) notifier.refresh(),
                // A member sees this page when their spaces failed to load.
                refreshJoinedSpaces(ref.read),
              ]),
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) _onScroll(notification.metrics);
              if (Brand.featureSpaces &&
                  notification.metrics.pixels >=
                      notification.metrics.maxScrollExtent -
                          _paginationThreshold) {
                notifier.loadMoreFromScroll();
              }
              return false;
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                const SliverToBoxAdapter(child: _ConnectHero()),
                if (Brand.featureSpaces) ...[
                  const SliverToBoxAdapter(child: ConnectLookingForHeader()),
                  ...buildDiscoverSpaceSlivers(context, state, notifier),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectHero extends ConsumerWidget {
  const _ConnectHero();

  /// Full height, including the part behind the status bar.
  static double heightOf(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return (width * 0.95).clamp(280.0, 420.0) +
        MediaQuery.paddingOf(context).top;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A signed-in user with no spaces can start one here, not only join.
    final canCreate = ref.watch(
      authProvider.select((auth) => auth.isLoggedIn && !auth.isGuest),
    );
    return SizedBox(
      height: heightOf(context),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(AppAssets.connectDefault, fit: BoxFit.cover),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.4, 1],
                colors: [
                  Colors.black.withValues(alpha: 0.25),
                  Colors.black.withValues(alpha: 0),
                  Colors.black.withValues(alpha: 0.65),
                ],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.connect_landing_title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: Colors.white,
                  ),
                ),
                if (Brand.featureSpaces) ...[
                  const SizedBox(height: 16),
                  const ConnectSpaceSearchField(),
                ],
                if (Brand.featureSpaces && canCreate) ...[
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: () async {
                      // Read before the form: creating the space refreshes
                      // the joined spaces, which can replace this page (and
                      // dispose its ref) before the form returns.
                      final lastSpace = ref.read(
                        connectLastSpaceProvider.notifier,
                      );
                      final spaceId = await CreateSpaceScreen.open(
                        context,
                        source: SpaceCreateSource.connectLanding,
                      );
                      if (spaceId == null) return;
                      // Open the new space, as picking one from the list does.
                      lastSpace.select(spaceId);
                    },
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: Icon(AppAssets.plus, size: 18),
                    label: Text(
                      context.l10n.connect_create_a_space,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Looks like a search box; tapping it opens the space search.
class ConnectSpaceSearchField extends StatelessWidget {
  const ConnectSpaceSearchField({super.key});

  static void openSearch(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'group-search'),
        builder: (_) => const GroupSearchScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hintColor =
        isDark ? AppColors.textSecondaryDark : AppColors.textSecondary;

    return Semantics(
      button: true,
      label: context.l10n.search_groups,
      child: Material(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceWhite,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => openSearch(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(AppAssets.exploreUnselected, size: 20, color: hintColor),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      context.l10n.search_groups,
                      style: TextStyle(fontSize: 15, color: hintColor),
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
