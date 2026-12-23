import 'package:flutter/material.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/more/presentation/me_screen.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_plans_model.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/widgets/meditation_icon.dart';
import 'package:flutter_pecha/core/widgets/reels_icon.dart';
import 'package:flutter_pecha/core/theme/app_theme.dart';
import 'package:flutter_pecha/dokaa/calendar/dokaa_calendar_screen.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_pecha/features/learn/presentation/screens/learn_screen.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/connect/presentation/screens/connect_tab_screen.dart';
import 'package:flutter_pecha/features/home/presentation/screens/home_screen.dart';
import 'package:flutter_pecha/features/home/presentation/widgets/verse_home_widget_sync.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/practice_explore_screen.dart';
import 'package:flutter_pecha/shared/widgets/appBottomNavBar/app_bottom_nav_bar.dart';
import 'package:flutter_pecha/shared/widgets/appBottomNavBar/app_bottom_nav_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_pecha/core/config/router/app_router.dart';
import 'package:go_router/go_router.dart';

/// Bottom-nav tabs. The enum index is each item's `type` in
/// [mainNavigationItems] and the int value stored in
/// [mainNavigationIndexProvider]; prefer `MainTab.x.index` over raw numbers.
///
/// New tabs go at the end so existing indexes (deep links, push routing,
/// analytics) keep their meaning; the bar draws items in list order, not
/// index order, so [MainTab.learn] can sit second, after Home.
enum MainTab { home, practice, connect, me, learn, calendar }

final mainNavigationIndexProvider = StateProvider<int>(
  (ref) => MainTab.home.index,
);

/// Holds an enrolled plan that should be opened after the home screen's
/// notification-permission flow completes. Set during onboarding completion,
/// consumed once by [HomeScreen], and cleared immediately after navigation.
final pendingOnboardingPlanProvider = StateProvider<UserPlansModel?>(
  (ref) => null,
);

/// Where onboarding ends when it is not Home: the page of the event the
/// person came for. [message] is shown there.
typedef PendingOnboardingLanding = ({String location, String? message});

/// Set as onboarding completes, consumed once by [HomeScreen] after its
/// notification-permission flow, which then opens it on top of Home.
final pendingOnboardingLandingProvider =
    StateProvider<PendingOnboardingLanding?>((ref) => null);

/// [connectHasUnread] dots the Connect tab: a joined space has unread chat or
/// prayer requests. With `LEARN_TAB_ENABLED` on the bar reads Home · Learn ·
/// Practice · Connect · Me; off, Home · Practice · Connect · Me. Only the
/// list order moves: each item's `type` stays its [MainTab] index.
List<AppBottomBarItemModel<int>> mainNavigationItems(
  BuildContext context, {
  String? meAvatarUrl,
  bool connectHasUnread = false,
}) {
  final localizations = AppLocalizations.of(context)!;
  return [
    AppBottomBarItemModel(
      type: MainTab.home.index,
      label: localizations.nav_home,
      selectedWidget: const HomeScreen(),
      selectedIconData: AppAssets.homeSelected,
      unSelectedIconData: AppAssets.homeUnselected,
    ),
    if (Brand.featureFestivalCalendar)
      AppBottomBarItemModel(
        type: MainTab.calendar.index,
        label: localizations.calendar_title,
        selectedWidget: const DokaaCalendarScreen(asTab: true),
        selectedIconData: AppAssets.calendarSelected,
        unSelectedIconData: AppAssets.calendarUnselected,
      ),
    if (Env.learnTabEnabled && Brand.featureLearn)
      AppBottomBarItemModel(
        type: MainTab.learn.index,
        label: localizations.nav_learn,
        selectedWidget: const LearnScreen(),
        selectedIcon: const ReelsIcon(fill: true),
        unSelectedIcon: const ReelsIcon(),
      ),
    if (Brand.featurePractice)
      AppBottomBarItemModel(
        type: MainTab.practice.index,
        label: localizations.nav_practice,
        selectedWidget: const PracticeExploreScreen(),
        selectedIcon: const MeditationIcon(fill: true),
        unSelectedIcon: const MeditationIcon(),
      ),
    if (Brand.featureConnect)
      AppBottomBarItemModel(
        type: MainTab.connect.index,
        label: localizations.nav_connect,
        selectedWidget: const ConnectTabScreen(),
        selectedIconData: AppAssets.connectSelected,
        unSelectedIconData: AppAssets.connectUnselected,
        hasBadge: connectHasUnread,
      ),
    AppBottomBarItemModel(
      type: MainTab.me.index,
      label: localizations.nav_me,
      selectedWidget: const MeScreen(),
      selectedIconData: AppAssets.meSelected,
      unSelectedIconData: AppAssets.meUnselected,
      avatarUrl: meAvatarUrl,
    ),
    // AppBottomBarItemModel(
    //   type: 4,
    //   label: localizations.nav_explore,
    //   selectedWidget: const ExploreScreen(),
    //   selectedIconData: AppAssets.exploreSelected,
    //   unSelectedIconData: AppAssets.exploreUnselected,
    // ),
  ];
}

class MainNavigationBottomBar extends ConsumerWidget {
  const MainNavigationBottomBar({super.key, this.onTabChanged});

  final ValueChanged<int>? onTabChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final user = ref.watch(userProvider).user;
    final meAvatarUrl =
        authState.isLoggedIn && !authState.isGuest ? user?.avatarUrl : null;
    // Any joined space with unread messages, the one Connect shows included:
    // from another tab, this is the first dot on the way to them.
    final connectHasUnread = ref.watch(
      unreadSpacesProvider.select((spaces) => spaces.isNotEmpty),
    );
    final items = mainNavigationItems(
      context,
      meAvatarUrl: meAvatarUrl,
      connectHasUnread: connectHasUnread,
    );
    final selectedIndex = ref.watch(mainNavigationIndexProvider);

    final bar = AppBottomNavBar(
      items: items,
      onChanged: (index) {
        ref.read(mainNavigationIndexProvider.notifier).state = index;
        onTabChanged?.call(index);
      },
      type: selectedIndex,
    );
    if (selectedIndex != MainTab.learn.index) return bar;

    // Learn is dark whatever the app theme, like the video under it: black
    // bar with a hairline on top (Figma "Learn / Bottom nav · dark").
    final dark = AppTheme.darkTheme(Localizations.localeOf(context));
    return Theme(
      data: dark.copyWith(cardColor: Colors.black),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0x14FFFFFF))),
        ),
        child: bar,
      ),
    );
  }
}

/// Shell scaffold used by the [ShellRoute] in the router.
/// Provides a persistent bottom navigation bar that stays fixed across
/// route transitions — the Flutter equivalent of React's layout.tsx.
///
/// On Android, intercepts the system back gesture so that:
///   1. Any pushed shell route (Settings, Calendar, …) is popped first.
///   2. If no route to pop and the current tab is not Home, return to Home.
///   3. Only when already on the Home tab with nothing to pop is the Activity
///      allowed to finish.
/// iOS is left untouched — there is no system back button and intercepting the
/// swipe-back gesture here would conflict with the native horizontal swipe.
class HomeShellScaffold extends ConsumerWidget {
  const HomeShellScaffold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.toString();
    final hideBottomNav = location.startsWith('/home/timers');

    final bool isAndroid = Theme.of(context).platform == TargetPlatform.android;
    final int selectedIndex = ref.watch(mainNavigationIndexProvider);
    final bool isHomeTab = selectedIndex == MainTab.home.index;
    final bool isAtHomeRoute = GoRouterState.of(context).uri.path == '/home';
    final bool routerCanPop = GoRouter.of(context).canPop();
    final bool shellCanPop = shellNavigatorKey.currentState?.canPop() ?? false;
    final bool hasRouteToPop = routerCanPop || shellCanPop;

    // On Android: block exit until there is nothing to pop, the Home tab is
    // selected, AND the location is actually /home. A sibling shell route
    // (e.g. /about after go()) can have an empty stack while still showing a
    // non-Home page. On iOS: never block — native swipe-back handles it.
    final bool allowPop =
        !isAndroid || (!hasRouteToPop && isHomeTab && isAtHomeRoute);

    final scaffold = Scaffold(
      body: VerseHomeWidgetSync(child: child),
      bottomNavigationBar:
          hideBottomNav
              ? null
              : MainNavigationBottomBar(
                onTabChanged: (_) {
                  final shell = shellNavigatorKey.currentState;
                  if (shell != null && shell.canPop()) {
                    shell.popUntil((route) => route.isFirst);
                  }
                  if (location != '/home') {
                    context.go('/home');
                  }
                },
              ),
    );

    if (!isAndroid) return scaffold;

    return PopScope(
      canPop: allowPop,
      onPopInvokedWithResult: (bool didPop, _) {
        if (didPop) return;
        // Pop a GoRouter-managed shell page first (e.g. /home/settings).
        if (GoRouter.of(context).canPop()) {
          GoRouter.of(context).pop();
          return;
        }
        // Pop an imperatively-pushed Navigator page on the shell stack.
        final NavigatorState? shell = shellNavigatorKey.currentState;
        if (shell != null && shell.canPop()) {
          shell.pop();
          return;
        }
        // Nothing left to pop. Return to the Home tab and /home so the
        // highlighted tab matches the visible page (sibling shell routes
        // like /about can replace /home via go() and leave an empty stack).
        if (ref.read(mainNavigationIndexProvider) != MainTab.home.index) {
          ref.read(mainNavigationIndexProvider.notifier).state =
              MainTab.home.index;
        }
        if (GoRouterState.of(context).uri.path != '/home') {
          context.go('/home');
        }
        // If already on Home tab at /home, allowPop is true so Android
        // finishes the Activity.
      },
      child: scaffold,
    );
  }
}

class MainNavigationScreen extends ConsumerWidget {
  const MainNavigationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = mainNavigationItems(context);
    final selectedIndex = ref.watch(mainNavigationIndexProvider);

    for (final item in items) {
      if (item.type == selectedIndex) {
        return item.selectedWidget ?? const SizedBox.shrink();
      }
    }
    // The selected tab is hidden in this build (Learn with its flag off).
    return items.first.selectedWidget ?? const SizedBox.shrink();
  }
}
