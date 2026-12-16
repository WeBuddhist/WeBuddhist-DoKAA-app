import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';

/// What to tell the person about a failed sign-in step, or null when there
/// is nothing to say: they cancelled.
String? loginFailureText(AppLocalizations l10n, LoginFailureReason reason) {
  return switch (reason) {
    LoginFailureReason.cancelled => null,
    LoginFailureReason.invalidPhoneNumber => l10n.login_error_invalid_phone,
    LoginFailureReason.invalidCode => l10n.login_error_invalid_code,
    LoginFailureReason.codeExpired => l10n.login_error_code_expired,
    LoginFailureReason.tooManyRequests => l10n.login_error_too_many_requests,
    LoginFailureReason.network => l10n.login_error_network,
    LoginFailureReason.emailNotVerified => l10n.login_error_email_not_verified,
    LoginFailureReason.guestNameRequired => l10n.guest_name_required,
    LoginFailureReason.tooManyGuestSignups => l10n.login_error_guest_too_many,
    LoginFailureReason.invalidCredentials =>
      l10n.email_login_error_wrong_credentials,
    LoginFailureReason.emailTaken => l10n.email_login_error_email_taken,
    LoginFailureReason.invalidPassword => l10n.email_login_password_length,
    LoginFailureReason.noPassword => l10n.email_login_error_no_password,
    LoginFailureReason.notConfigured ||
    LoginFailureReason.unknown => l10n.login_error_generic,
  };
}
