import 'dart:io';

import 'package:fpdart/fpdart.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/auth/domain/entities/auth_credentials.dart';
import 'package:flutter_pecha/features/auth/domain/entities/guest_sign_in.dart';
import 'package:flutter_pecha/features/auth/domain/entities/phone_code_start.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/domain/entities/username_update_result.dart';

/// Auth repository interface (Domain Layer)
///
/// Defines all authentication operations.
///
/// Sign-in failures are [LoginFailure]s, whose reason the screen words.
abstract class AuthRepository {
  // ========== Initialization ==========

  /// Prepare auth. Removes a session left by an earlier Auth0 build.
  Future<Either<Failure, void>> initialize();

  /// Whether [initialize] signed out such a session. Reads true once.
  bool takeLegacySessionRemoved();

  /// Whether the last sign-in was a guest's into an account that already
  /// existed, which the backend added what the guest did to. Reads true once.
  bool takeGuestMergedIntoAccount();

  // ========== Authentication Operations ==========

  /// Login with Google
  Future<Either<Failure, AuthCredentials>> loginWithGoogle();

  /// Login with Apple
  Future<Either<Failure, AuthCredentials>> loginWithApple();

  /// Send an SMS sign-in code to [phoneNumber] (E.164).
  Future<Either<Failure, PhoneCodeStart>> requestPhoneCode(
    String phoneNumber, {
    int? resendToken,
  });

  /// Drop a pending automatic phone sign-in: the person left the code
  /// screen or went back to change the number.
  void cancelPhoneSignIn();

  /// Finish a phone sign-in with the code from the SMS.
  Future<Either<Failure, AuthCredentials>> loginWithPhoneCode({
    required String verificationId,
    required String smsCode,
  });

  /// Sign in with an email and password (the website's account).
  Future<Either<Failure, AuthCredentials>> loginWithEmail({
    required String email,
    required String password,
  });

  /// Make an account that signs in with an email and password, and sign it
  /// in. It works at once; the email is not verified.
  Future<Either<Failure, AuthCredentials>> registerWithEmail({
    required String firstName,
    String? lastName,
    required String email,
    required String password,
  });

  /// Email a link to set a new password. Right also when no account has
  /// [email], so the screen does not tell who has one.
  Future<Either<Failure, void>> requestPasswordReset(String email);

  /// Logout (local - clears credentials from device)
  Future<Either<Failure, void>> localLogout();

  /// Check if user has valid credentials
  Future<Either<Failure, bool>> hasValidCredentials();

  /// Get current auth credentials
  Future<Either<Failure, AuthCredentials>> getCredentials();

  /// Get a valid access token (the API bearer); refreshes proactively if near
  /// expiry.
  Future<Either<Failure, String>> getValidAccessToken();

  /// Force a renewal and return a fresh access token (reactive 401 path).
  Future<Either<Failure, String>> forceRefreshAccessToken();

  // ========== Guest Mode Operations ==========

  /// Continue as guest mode
  Future<Either<Failure, void>> continueAsGuest();

  /// Check if in guest mode
  Future<Either<Failure, bool>> isGuestMode();

  /// Clear guest mode
  Future<Either<Failure, void>> clearGuestMode();

  /// Signs this device's guest in with their backend account, making it
  /// first (with [name]) when there is none.
  Future<Either<Failure, GuestSignIn>> loginAsGuest({String? name});

  /// Whether the guest has a backend account (see `AuthService`).
  Future<Either<Failure, bool>> isGuestAccount();

  /// New tokens for the signed-in guest from the device key. Right(false)
  /// when the backend no longer knows the guest; Left on a network failure.
  Future<Either<Failure, bool>> renewGuestSession();

  /// Marks a session kept from an earlier install as a guest's when it is
  /// one (iOS keeps tokens over a reinstall). Never fails.
  Future<void> recogniseGuestAfterReinstall();

  /// Notes that the guest has given a name, replacing the one the backend
  /// picked for them.
  Future<void> guestNameChosen();

  /// Ends the guest's backend session; guest mode stays.
  Future<Either<Failure, void>> endGuestAccount();

  // ========== User Data Operations ==========

  /// Get current user profile from backend
  Future<Either<Failure, User>> getCurrentUser();

  /// Update user profile on the backend (POST /users/info)
  Future<Either<Failure, User>> updateUserInfo({
    String? firstName,
    String? lastName,
    String? displayName,
    String? title,
    String? organization,
    String? location,
    String? aboutMe,
    String? avatarUrl,
    List<String>? educations,
    List<Map<String, String>>? socialProfiles,
  });

  /// PATCH /users/username — saves username; returns conflict with suggestions on 409.
  Future<Either<Failure, UsernameUpdateResult>> updateUsername(String username);

  /// POST /users/upload — uploads [file] as avatar and returns the hosted URL.
  Future<Either<Failure, String>> uploadAvatar(File file);

  /// DELETE /users/info — permanently deletes the authenticated user's account.
  Future<Either<Failure, void>> deleteAccount();
}
