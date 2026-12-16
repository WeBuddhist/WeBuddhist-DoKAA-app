import 'package:flutter_pecha/core/error/failures.dart';

/// Why a sign-in did not finish, for the screen to word.
enum LoginFailureReason {
  /// The person closed the sign-in sheet. Nothing to show.
  cancelled,

  invalidPhoneNumber,
  invalidCode,

  /// The SMS code is too old; a new one has to be sent.
  codeExpired,
  tooManyRequests,
  network,

  /// The provider has not verified this account's email address.
  emailNotVerified,

  /// Email sign-in: no account has this email and password.
  invalidCredentials,

  /// Email sign-up: this email already has an account.
  emailTaken,

  /// Email sign-up: the password is not one the backend takes (8 to 20
  /// characters).
  invalidPassword,

  /// Password reset: the account signs in with Google, Apple or phone and
  /// has no password.
  noPassword,

  /// Sign-in is not set up in this build.
  notConfigured,

  /// Continuing as a guest: this device has no guest yet, so it needs a name.
  guestNameRequired,

  /// Continuing as a guest: too many guests were made from this network
  /// lately.
  tooManyGuestSignups,
  unknown,
}

/// A sign-in that did not finish. An [AuthenticationFailure], so code that
/// only tells login failures from others is unaffected.
class LoginFailure extends AuthenticationFailure {
  const LoginFailure(super.message, this.reason);

  final LoginFailureReason reason;

  @override
  List<Object> get props => [...super.props, reason];
}
