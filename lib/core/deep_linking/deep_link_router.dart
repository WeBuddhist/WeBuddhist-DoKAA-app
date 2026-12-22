import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/analytics/entry_analytics.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/mala/presentation/utils/mala_analytics.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:go_router/go_router.dart';

class DeepLinkRouter {
  DeepLinkRouter._();

  static final _logger = AppLogger('DeepLinkRouter');

  /// Opens [uri]. With [openAsBase] the destination replaces the stack
  /// instead of opening on top of the current screen.
  ///
  /// [onboardingGate] is asked first, with the link and whether Home is all it
  /// would open. When it returns true, onboarding comes first and has kept the
  /// link; nothing is opened.
  static bool route(
    Uri uri,
    GoRouter router, {
    required String source,
    EntryAnalytics? analytics,
    String? baseLocation,
    void Function(int tabIndex)? tabSetter,
    void Function(String planId, int? dayNumber, String? planLanguage)?
        planNavigator,
    void Function(String reelId)? reelOpener,
    bool openAsBase = false,
    bool Function(Uri uri, {required bool opensOnlyHome})? onboardingGate,
    bool Function(BrandFeature feature) isEnabled = Brand.isEnabled,
  }) {
    try {
      final destination = _resolveRoute(uri);
      if (destination == null) {
        _logger.warning('Unhandled deep link from $source: $uri');
        return false;
      }

      // A link into a feature this app has switched off opens Home.
      final feature = _linkFeatures[destination.routeKind];
      if (feature != null && !isEnabled(feature)) {
        _logger.info(
          'Deep link from $source -> ${destination.routeKind}, off in this app: Home ($uri)',
        );
        router.go(AppRoutes.home);
        // Tabs share /home: select Home, or another open tab stays.
        if (tabSetter != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            tabSetter(_homeTabIndex);
          });
        }
        return true;
      }

      if (onboardingGate != null &&
          onboardingGate(uri, opensOnlyHome: destination.opensOnlyHome)) {
        _logger.info('Deep link from $source kept for onboarding ($uri)');
        _trackOpened(analytics, source, destination, uri);
        return true;
      }

      // Plan links can't be expressed as a plain location: opening a specific
      // plan requires resolving the plan model from its id, which the injected
      // [planNavigator] handles (mirroring the PLAN push-notification path).
      // When no navigator is wired (e.g. the Airbridge path), fall through to
      // the destination's fallback location instead.
      final planId = destination.planId;
      if (planId != null && planNavigator != null) {
        _logger.info(
          'Deep link from $source -> plan $planId day ${destination.dayNumber} lang ${destination.planLanguage} ($uri)',
        );
        planNavigator(planId, destination.dayNumber, destination.planLanguage);
        _trackOpened(analytics, source, destination, uri);
        return true;
      }

      _logger.info('Deep link from $source -> ${destination.location} ($uri)');
      if (openAsBase) {
        // Replaces the stack, so the route guard sees this page itself, not
        // the screen it would have opened on top of (a space entry link
        // opened while signed out; see SpaceEntryCoordinator).
        router.go(destination.location, extra: destination.extra);
      } else if (destination.opensOnTop && baseLocation != null) {
        router.go(baseLocation);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _pushWithParent(router, destination);
        });
      } else if (destination.opensOnTop) {
        _pushWithParent(router, destination);
      } else {
        router.go(destination.location, extra: destination.extra);
      }

      final tabIndex = destination.tabIndex;
      if (tabIndex != null && tabSetter != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          tabSetter(tabIndex);
        });
      }

      // A reel link lands on Home; the opener then shows it in the Learn
      // feed. Without one (the Airbridge path) it stays on Home.
      final reelId = destination.reelId;
      if (reelId != null && reelOpener != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          reelOpener(reelId);
        });
      }

      _trackOpened(analytics, source, destination, uri);
      return true;
    } catch (e, stackTrace) {
      _logger.error(
        'Error routing deep link from $source: $uri',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// The feature each kind of link opens; kinds not listed open the app's
  /// frame (Home, Me, settings) and are never off.
  static const _linkFeatures = <String, BrandFeature>{
    'series': BrandFeature.plans,
    'plan': BrandFeature.plans,
    'reader': BrandFeature.reader,
    'group': BrandFeature.spaces,
    'group_collection': BrandFeature.spaces,
    'group_accumulator': BrandFeature.spaces,
    'event': BrandFeature.spaces,
    'reel': BrandFeature.learn,
    'mala': BrandFeature.mala,
    'timer': BrandFeature.timer,
    'poem': BrandFeature.poems,
    'practice': BrandFeature.practice,
  };

  static void _trackOpened(
    EntryAnalytics? analytics,
    String source,
    _DeepLinkDestination destination,
    Uri uri,
  ) {
    String? utm(String key) {
      final value = uri.queryParameters[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    analytics?.deepLinkOpened(
      source: source,
      routeKind: destination.routeKind,
      targetId: destination.targetId,
      utmSource: utm('utm_source'),
      utmMedium: utm('utm_medium'),
      utmCampaign: utm('utm_campaign'),
    );
  }

  /// Pushes [destination.location], first pushing [destination.parentLocation]
  /// (when set) so the back button unwinds through the parent screen.
  static void _pushWithParent(
    GoRouter router,
    _DeepLinkDestination destination,
  ) {
    final parentLocation = destination.parentLocation;
    if (parentLocation != null) {
      router.push(parentLocation);
    }
    router.push(destination.location, extra: destination.extra);
  }

  static bool isFirstPartyAppLink(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    return (scheme == 'https' || scheme == 'http') &&
        uri.host.toLowerCase() == 'webuddhist.com' &&
        (uri.path == '/open' || uri.path.startsWith('/open/'));
  }

  static bool isAirbridgeLink(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();

    return scheme == 'webuddhist' ||
        host == 'join.webuddhist.com' ||
        host.endsWith('.airbridge.io') ||
        host.endsWith('.abr.ge');
  }

  static _DeepLinkDestination? _resolveRoute(Uri uri) {
    if (isFirstPartyAppLink(uri)) {
      return _resolveFirstPartyAppLink(uri);
    }

    if (uri.scheme.toLowerCase() == 'webuddhist') {
      return _resolveWebuddhistSchemeLink(uri);
    }

    if (isAirbridgeLink(uri)) {
      return const _DeepLinkDestination(AppRoutes.home);
    }

    return null;
  }

  static _DeepLinkDestination _resolveFirstPartyAppLink(Uri uri) {
    final segments = uri.pathSegments;
    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'series') {
      final seriesId = segments[2];
      return _DeepLinkDestination(
        '/home/series/${Uri.encodeComponent(seriesId)}',
        routeKind: 'series',
        targetId: seriesId,
        opensOnTop: true,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'reader') {
      final textId = segments[2];
      final segmentId =
          uri.queryParameters['segment'] ?? uri.queryParameters['segmentId'];

      return _DeepLinkDestination(
        '/reader/${Uri.encodeComponent(textId)}',
        extra: NavigationContext(
          source: NavigationSource.deepLink,
          targetSegmentId: segmentId,
        ),
        routeKind: 'reader',
        targetId: textId,
        opensOnTop: true,
      );
    }

    if (segments.length >= 2 &&
        segments[0] == 'open' &&
        segments[1] == 'reader') {
      final textId = uri.queryParameters['textId'];
      final segmentId =
          uri.queryParameters['segment'] ?? uri.queryParameters['segmentId'];

      if (textId != null && textId.isNotEmpty) {
        return _DeepLinkDestination(
          '/reader/${Uri.encodeComponent(textId)}',
          extra: NavigationContext(
            source: NavigationSource.deepLink,
            targetSegmentId: segmentId,
          ),
          routeKind: 'reader',
          targetId: textId,
          opensOnTop: true,
        );
      }
    }

    if (segments.length >= 2 &&
        segments[0] == 'open' &&
        segments[1] == 'more') {
      return const _DeepLinkDestination(
        AppRoutes.home,
        routeKind: 'more',
        tabIndex: _meTabIndex,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'plan') {
      final planId = segments[2];
      // /open/plan/{planId}/day/{dayNumber}?lang={language}  — specific day deep link
      int? dayNumber;
      if (segments.length >= 5 && segments[3] == 'day') {
        dayNumber = int.tryParse(segments[4]);
      }
      // lang carries the content language the plan was enrolled in, so the
      // recipient's app can find the enrollment even across locale differences.
      final planLanguage = uri.queryParameters['lang'];
      // Fallback location (My Practices) is used only when no planNavigator is
      // wired; otherwise the navigator resolves and opens the specific plan.
      return _DeepLinkDestination(
        AppRoutes.practiceMyPractices,
        routeKind: 'plan',
        targetId: planId,
        planId: planId,
        dayNumber: dayNumber,
        planLanguage: planLanguage,
        opensOnTop: true,
      );
    }

    if (segments.length >= 5 &&
        segments[0] == 'open' &&
        segments[1] == 'group' &&
        segments[3] == 'recitation-collections') {
      final groupId = segments[2];
      final collectionId = segments[4];
      return _DeepLinkDestination(
        '/home/group/${Uri.encodeComponent(groupId)}/recitation-collections/${Uri.encodeComponent(collectionId)}',
        parentLocation: AppRoutes.groupProfilePath(
          Uri.encodeComponent(groupId),
          source: GroupViewSource.deepLinkParent,
        ),
        routeKind: 'group_collection',
        targetId: collectionId,
        opensOnTop: true,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'group') {
      return _groupDestination(segments[2]);
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'events') {
      return _eventDestination(segments[2]);
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'reels' &&
        segments[2].isNotEmpty) {
      return _DeepLinkDestination(
        AppRoutes.home,
        routeKind: 'reel',
        targetId: segments[2],
        reelId: segments[2],
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'group-accumulator') {
      final accumulatorId = segments[2];
      final groupId = uri.queryParameters['group'];
      return _DeepLinkDestination(
        '/home/group-accumulator/${Uri.encodeComponent(accumulatorId)}',
        parentLocation: groupId != null && groupId.isNotEmpty
            ? AppRoutes.groupProfilePath(
                Uri.encodeComponent(groupId),
                source: GroupViewSource.deepLinkParent,
              )
            : null,
        routeKind: 'group_accumulator',
        targetId: accumulatorId,
        opensOnTop: true,
        tabIndex: _connectTabIndex,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'mala') {
      final presetId = segments[2];
      return _DeepLinkDestination(
        AppRoutes.mala,
        extra: {'presetId': presetId, 'source': MalaOpenSource.deepLink},
        routeKind: 'mala',
        targetId: presetId,
        opensOnTop: true,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'timer') {
      return const _DeepLinkDestination(
        '/home/timers',
        routeKind: 'timer',
        opensOnTop: true,
      );
    }

    if (segments.length >= 3 &&
        segments[0] == 'open' &&
        segments[1] == 'poem') {
      final poemId = segments[2];
      return _DeepLinkDestination(
        '/home/poems',
        extra: {'initialPoemId': poemId},
        routeKind: 'poem',
        targetId: poemId,
        opensOnTop: true,
      );
    }

    // /open/verse: the Verse of the day home screen widget. Home's Home tab,
    // where the verse leads (or sits under My practices while something is
    // live), even when another tab was open.
    if (segments.length >= 2 &&
        segments[0] == 'open' &&
        segments[1] == 'verse') {
      return const _DeepLinkDestination(
        AppRoutes.home,
        routeKind: 'verse_of_day',
        tabIndex: _homeTabIndex,
      );
    }

    return const _DeepLinkDestination(AppRoutes.home);
  }

  /// The event screen, pushed on top. Shared by the website's
  /// `/open/events/{id}` link and Airbridge's `webuddhist://events/{id}`.
  static _DeepLinkDestination _eventDestination(String eventId) {
    return _DeepLinkDestination(
      AppRoutes.groupEventPath(
        Uri.encodeComponent(eventId),
        source: 'deep_link',
      ),
      routeKind: 'event',
      targetId: eventId,
      opensOnTop: true,
    );
  }

  /// The space's page, pushed on top. Shared by the website's
  /// `/open/group/{id}` link and Airbridge's `webuddhist://group/{id}`.
  static _DeepLinkDestination _groupDestination(String groupId) {
    return _DeepLinkDestination(
      AppRoutes.groupProfilePath(groupId, source: GroupViewSource.deepLink),
      routeKind: 'group',
      targetId: groupId,
      opensOnTop: true,
    );
  }

  static _DeepLinkDestination _resolveWebuddhistSchemeLink(Uri uri) {
    final host = uri.host.toLowerCase();
    // webuddhist://events/{eventId}: the deep link an Airbridge tracking link
    // carries, e.g. the website's button for a live event.
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host == 'events' && segments.isNotEmpty) {
      return _eventDestination(segments.first);
    }
    // webuddhist://group/{groupId}: what the website's Airbridge link for a
    // space carries, so a download from a space opens on it.
    if (host == 'group' && segments.isNotEmpty) {
      return _groupDestination(segments.first);
    }

    switch (host) {
      case 'open':
      case 'home':
        return const _DeepLinkDestination(AppRoutes.home);
      case 'practice':
        return const _DeepLinkDestination(
          AppRoutes.practice,
          routeKind: 'practice',
        );
      case 'more':
        return const _DeepLinkDestination(
          AppRoutes.home,
          routeKind: 'more',
          tabIndex: _meTabIndex,
        );
      case 'profile':
        return const _DeepLinkDestination(
          AppRoutes.profile,
          routeKind: 'profile',
        );
      case 'notifications':
        return const _DeepLinkDestination(
          AppRoutes.notifications,
          routeKind: 'notifications',
        );
      default:
        _logger.warning('Unknown webuddhist deep link host: $host');
        return const _DeepLinkDestination(AppRoutes.home);
    }
  }
}

/// Bottom nav tab index for the Home screen (matches MainTab.home.index == 0).
const int _homeTabIndex = 0;

/// Bottom nav tab index for the Me screen (matches MainTab.me.index == 3).
const int _meTabIndex = 3;

/// Bottom nav tab index for the Connect screen (matches MainTab.connect.index == 2).
const int _connectTabIndex = 2;

class _DeepLinkDestination {
  final String location;
  final Object? extra;
  final bool opensOnTop;

  /// When non-null, this location is pushed beneath [location] so the back
  /// button returns to the parent screen (e.g. group page beneath a group
  /// accumulation) instead of straight to the base location.
  final String? parentLocation;

  /// When non-null, the deep-link handler should switch the bottom nav bar to
  /// this tab index after navigating. Used for tab-based screens that share
  /// the `/home` route (e.g. the Me tab).
  final int? tabIndex;

  /// When non-null, this destination targets a specific plan that must be
  /// resolved from its id by the injected `planNavigator`. [location] then
  /// acts only as a fallback for callers without a navigator.
  final String? planId;

  /// When non-null, the plan navigator should open this specific day instead
  /// of computing today's day from the plan start date.
  final int? dayNumber;

  /// Content language of the shared plan (e.g. 'en', 'bo'). Passed to the
  /// plan navigator so it can find the enrollment across locale differences.
  final String? planLanguage;

  /// When non-null, the reel the injected `reelOpener` should show in the
  /// Learn feed once [location] (Home) is up.
  final String? reelId;

  /// Whether this is Home itself, not a tab or reel shown there.
  bool get opensOnlyHome =>
      location == AppRoutes.home && tabIndex == null && reelId == null;

  /// `route_kind` and `target_id` carried on `deep_link_opened`.
  final String routeKind;
  final String? targetId;

  const _DeepLinkDestination(
    this.location, {
    this.extra,
    this.opensOnTop = false,
    this.parentLocation,
    this.tabIndex,
    this.planId,
    this.dayNumber,
    this.planLanguage,
    this.reelId,
    this.routeKind = 'home',
    this.targetId,
  });
}
