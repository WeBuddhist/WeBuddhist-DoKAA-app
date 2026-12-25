// Authentication state
//
// Handles ONLY authentication concerns:
// - Login/logout status
// - Guest mode
// - Auth loading states
// - Auth errors
// - Onboarding completion (fetched once at login, owned here to avoid
//   per-navigation network calls in the route guard)
//
// User profile data is now managed by UserNotifier (userProvider)

import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';

// Sentinel used by copyWith so callers can explicitly pass null for
// hasCompletedOnboarding without it being treated as "keep current value".
const _kSentinel = Object();

class AuthState {
  final bool isLoggedIn;

  /// The launch restore is still deciding who is signed in. The route guard
  /// shows the splash for as long as this is true.
  final bool isLoading;

  /// A Google or Apple sign-in is running. Unlike [isLoading] it does not
  /// move the app to the splash: the person stays where they tapped the
  /// button, which shows a spinner, so a guest who signs in from a prompt
  /// carries on where they were, and one who cancels or fails sees why.
  final bool isSigningIn;

  /// A guest **without** a backend account: one from before guest accounts,
  /// or whose account could not be had. The app treats them as signed out
  /// for anything that needs the backend.
  ///
  /// A guest **with** an account ([isGuestAccount]) is not [isGuest]: their
  /// tokens work like any account's, so the app lets them do what a signed-in
  /// user does, and the backend refuses the few things it keeps for full
  /// accounts (`GUEST_NOT_ALLOWED`).
  final bool isGuest;

  /// Signed in as a guest with an account on the backend (`POST
  /// /auth/guest`), which the app makes by itself on a first launch.
  /// [isLoggedIn] is true and [isGuest] false. They can still sign in, which
  /// keeps what they did.
  final bool isGuestAccount;
  final String? errorMessage;

  /// null  = not yet known (offline, fetch failed, or retry pending).
  /// true  = onboarding completed.
  /// false = onboarding not completed.
  ///
  /// False without a session is someone new, whose guest account is not there
  /// yet ([isNewPerson]).
  ///
  /// The route guard reads this synchronously. Unknown status fail-opens to
  /// home; [AuthNotifier] retries the fetch in the background.
  final bool? hasCompletedOnboarding;

  /// Why the last Google or Apple sign-in failed, for the login page and
  /// drawer to show under their buttons. Like [errorMessage], cleared by the
  /// next state change. Phone sign-in shows its failures on its own screen.
  final LoginFailureReason? loginError;

  const AuthState({
    required this.isLoggedIn,
    this.isGuest = false,
    this.isGuestAccount = false,
    this.isLoading = false,
    this.isSigningIn = false,
    this.errorMessage,
    this.hasCompletedOnboarding,
    this.loginError,
  });

  AuthState copyWith({
    bool? isLoggedIn,
    bool? isLoading,
    bool? isSigningIn,
    bool? isGuest,
    bool? isGuestAccount,
    String? errorMessage,
    LoginFailureReason? loginError,
    // Use _kSentinel as default so passing null explicitly resets the field to
    // null rather than being treated as "no change".
    Object? hasCompletedOnboarding = _kSentinel,
  }) => AuthState(
    isLoggedIn: isLoggedIn ?? this.isLoggedIn,
    isLoading: isLoading ?? this.isLoading,
    isSigningIn: isSigningIn ?? this.isSigningIn,
    isGuest: isGuest ?? this.isGuest,
    isGuestAccount: isGuestAccount ?? this.isGuestAccount,
    errorMessage: errorMessage,
    loginError: loginError,
    hasCompletedOnboarding: identical(hasCompletedOnboarding, _kSentinel)
        ? this.hasCompletedOnboarding
        : hasCompletedOnboarding as bool?,
  );

  AuthState clearError() => copyWith(errorMessage: '');

  /// Has a session on the backend: a signed-in account or a guest account.
  bool get hasSession => isLoggedIn && !isGuest;

  /// Opened the app for the first time and has no guest account yet: it is
  /// being made, or could not be (offline). They go through onboarding
  /// meanwhile. Signed out for any other reason, they see the login page.
  bool get isNewPerson => !isLoggedIn && hasCompletedOnboarding == false;

  /// Is to go through onboarding, with or without a session.
  bool get needsOnboarding => !isGuest && hasCompletedOnboarding == false;

  /// Signed in with a full account, not as a guest. What sign-in prompts
  /// wait for before closing.
  bool get hasFullAccount => hasSession && !isGuestAccount;

  /// Is to log in before liking or commenting: without a session, or as a
  /// guest account in an app with `Brand.featureLoginToLike`.
  bool get mustLogInToLike =>
      Brand.featureLoginToLike ? !hasFullAccount : !hasSession;
}
