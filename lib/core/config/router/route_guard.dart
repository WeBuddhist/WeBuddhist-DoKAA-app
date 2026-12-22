import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:go_router/go_router.dart';

/// Route guard for authentication and authorization
///
/// Handles redirects based on auth state, onboarding status, and route permissions.
///
/// The onboarding completion flag is read directly from [AuthState.hasCompletedOnboarding],
/// which is prefetched during login/auth-restore in [AuthNotifier]. When the
/// status is still unknown, [AuthNotifier.refreshOnboardingStatusIfNeeded] retries
/// in the background on later navigations — the redirect itself stays synchronous.
class RouteGuard {
  RouteGuard._();

  static final _logger = AppLogger('RouteGuard');

  /// Main redirect function called by GoRouter.
  ///
  /// [getPendingRoute] — returns the currently saved pending route.
  /// [setPendingRoute] — saves or clears the pending route (pass null to clear).
  /// [holdSplash] — keep the splash up although auth has loaded (launch intro).
  /// [spaceEntryLocation] — the event page of a space entry link waiting for
  /// sign-in or setup (`pendingSpaceEntryProvider`), or null.
  static String? redirect(
    BuildContext context,
    GoRouterState state,
    AuthState authState, {
    required String? Function() getPendingRoute,
    required void Function(String?) setPendingRoute,
    bool holdSplash = false,
    String? spaceEntryLocation,
  }) {
    final currentPath = state.fullPath ?? AppRoutes.home;

    _logger.debug(
      'Route guard: path=$currentPath, '
      'loading=${authState.isLoading}, '
      'loggedIn=${authState.isLoggedIn}, '
      'guest=${authState.isGuest}',
    );

    // Show splash while auth is loading, or while the launch splash is still
    // playing its intro (see splashHoldProvider). The destination is not
    // remembered, so navigation that starts on its own (links, notification
    // taps) waits for the splash first, with runWhenOffSplash.
    if (authState.isLoading || holdSplash) return AppRoutes.splash;

    // Route based on auth state
    if (authState.isLoggedIn && !authState.isGuest) {
      // A space entry link still being set up (#1274): a new account skips
      // onboarding, so the event page stays open while the app joins the
      // space and event, and login or onboarding lead to it.
      if (spaceEntryLocation != null &&
          _leadsToSpaceEntry.contains(currentPath)) {
        return currentPath == AppRoutes.groupEvent ? null : spaceEntryLocation;
      }
      return _handleAuthenticated(
        currentPath,
        authState.hasCompletedOnboarding,
        getPendingRoute,
        setPendingRoute,
      );
    }
    if (authState.isGuest) {
      return _handleGuest(currentPath);
    }
    if (authState.isNewPerson) {
      return _handleNewPerson(currentPath);
    }
    // Signed out with a space entry link: the event page shows, with the
    // sign-in prompt over it, instead of the login page.
    if (spaceEntryLocation != null && currentPath == AppRoutes.groupEvent) {
      return null;
    }
    return _handleUnauthenticated(currentPath, setPendingRoute);
  }

  /// Where a signed-in user with a space entry link being set up stays on,
  /// or is sent to, its event page.
  static const _leadsToSpaceEntry = {
    AppRoutes.groupEvent,
    AppRoutes.login,
    AppRoutes.splash,
    AppRoutes.onboarding,
  };

  /// Authenticated user redirect logic
  static String? _handleAuthenticated(
    String path,
    bool? hasOnboarded,
    String? Function() getPendingRoute,
    void Function(String?) setPendingRoute,
  ) {
    // Force onboarding only when status was fetched and is not completed.
    // null = unknown (offline, or fetch failed and retry pending) — fail-open
    // for now; AuthNotifier retries in the background and the router will
    // re-evaluate once a definitive true/false arrives.
    if (hasOnboarded == false &&
        path != AppRoutes.onboarding &&
        path != AppRoutes.login) {
      return AppRoutes.onboarding;
    }

    // Completed users, and cases where status is unknown, go to home — not onboarding.
    if (hasOnboarded != false && path == AppRoutes.onboarding) {
      return AppRoutes.home;
    }

    // Redirect from login or splash to pending route or home
    if (path == AppRoutes.login || path == AppRoutes.splash) {
      final pending = getPendingRoute();
      setPendingRoute(null);
      return pending ?? AppRoutes.home;
    }

    return null;
  }

  /// Guest user redirect logic
  static String? _handleGuest(String path) {
    // Guests without an account are past onboarding: a first launch is not
    // one of them until onboarding has ended.
    if (path == AppRoutes.onboarding ||
        path == AppRoutes.login ||
        path == AppRoutes.splash) {
      return AppRoutes.home;
    }

    // Block protected routes for guests
    if (!AppRoutes.isGuestAccessible(path)) {
      _logger.debug('Guest blocked from protected route: $path');
      return AppRoutes.home;
    }

    return null;
  }

  /// Someone new, whose guest account is still being made: onboarding,
  /// whatever they opened. There is no login page for them; signing in is a
  /// link in onboarding.
  static String? _handleNewPerson(String path) =>
      path == AppRoutes.onboarding ? null : AppRoutes.onboarding;

  /// Unauthenticated user redirect logic
  static String? _handleUnauthenticated(
    String path,
    void Function(String?) setPendingRoute,
  ) {
    // Allow public routes; once loading is done, forward splash → login
    if (AppRoutes.isPublicRoute(path)) {
      if (path == AppRoutes.splash) return AppRoutes.login;
      return null;
    }

    // Require login for all other routes
    _logger.info('Unauthenticated access to $path, redirecting to login');
    if (path != AppRoutes.login &&
        path != AppRoutes.onboarding &&
        path != AppRoutes.splash) {
      setPendingRoute(path);
    }
    return AppRoutes.login;
  }
}
