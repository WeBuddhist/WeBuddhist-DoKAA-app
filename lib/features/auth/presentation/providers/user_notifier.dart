import 'dart:io';

import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/data/models/user_model.dart';
import 'package:flutter_pecha/features/auth/domain/entities/account_names.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/domain/entities/username_update_result.dart';
import 'package:flutter_pecha/features/auth/domain/usecases/get_current_user_usecase.dart';
import 'package:flutter_pecha/features/auth/domain/usecases/update_user_info_usecase.dart';
import 'package:flutter_pecha/features/auth/domain/usecases/update_username_usecase.dart';
import 'package:flutter_pecha/features/auth/domain/usecases/upload_avatar_usecase.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_pecha/shared/domain/base_classes/usecase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _logger = AppLogger('UserNotifier');

/// UserNotifier manages user state and provides reactive user data to app
///
/// This is single source of truth for user profile data.
/// Follows industry best practices:
/// - Separation of concerns (Auth != User Profile)
/// - Single source of truth
/// - Reactive state management
/// - Proper error handling
class UserNotifier extends StateNotifier<UserState> {
  final GetCurrentUserUseCase _getCurrentUserUseCase;
  final UpdateUserInfoUseCase _updateUserInfoUseCase;
  final UpdateUsernameUseCase _updateUsernameUseCase;
  final UploadAvatarUseCase _uploadAvatarUseCase;
  final LocalStorageService _localStorageService;

  /// Whether the user is a guest whose name the backend picked, and what to
  /// call once they have given their own.
  final bool Function()? _isGuestNamePending;
  final Future<void> Function()? _onGuestNameChosen;

  /// Load ordering: a result applies only if no newer load already applied one.
  int _loadSequence = 0;
  int _appliedSequence = 0;

  UserNotifier({
    required GetCurrentUserUseCase getCurrentUserUseCase,
    required UpdateUserInfoUseCase updateUserInfoUseCase,
    required UpdateUsernameUseCase updateUsernameUseCase,
    required UploadAvatarUseCase uploadAvatarUseCase,
    required LocalStorageService localStorageService,
    bool Function()? isGuestNamePending,
    Future<void> Function()? onGuestNameChosen,
  }) : _getCurrentUserUseCase = getCurrentUserUseCase,
       _updateUserInfoUseCase = updateUserInfoUseCase,
       _updateUsernameUseCase = updateUsernameUseCase,
       _uploadAvatarUseCase = uploadAvatarUseCase,
       _localStorageService = localStorageService,
       _isGuestNamePending = isGuestNamePending,
       _onGuestNameChosen = onGuestNameChosen,
       super(const UserState.initial());

  /// Initialize user data from API or local cache
  /// Call this after successful authentication
  Future<void> initializeUser() async {
    _logger.debug('Initializing user data');
    state = const UserState.loading();
    final sequence = ++_loadSequence;

    final userResult = await _getCurrentUserUseCase(const NoParams());
    if (sequence <= _appliedSequence) return;

    userResult.fold(
      (failure) {
        _logger.error('Error getting user from API: ${failure.message}');
        // Try local cache on error
        _loadFromLocalCache();
      },
      (user) {
        _logger.info('User data loaded from API: ${user.fullName}');
        _appliedSequence = sequence;
        state = UserState.loaded(user);
        _cacheUserLocally(user);
      },
    );
  }

  /// Refresh user data from API
  Future<void> refreshUser() async {
    final sequence = ++_loadSequence;
    final userResult = await _getCurrentUserUseCase(const NoParams());
    if (sequence <= _appliedSequence) return;

    userResult.fold(
      (failure) {
        _logger.error('Error refreshing user: ${failure.message}');
        // Keep current state on refresh error
        state = state.copyWith(errorMessage: 'Failed to refresh user data');
      },
      (user) {
        _logger.debug('User data refreshed: ${user.fullName}');
        _appliedSequence = sequence;
        state = UserState.loaded(user);
        _cacheUserLocally(user);
      },
    );
  }

  /// Update user data (optimistic update + API sync)
  Future<void> updateUser(User updatedUser) async {
    try {
      // Optimistic update
      state = UserState.loaded(updatedUser);

      // Cache locally
      await _cacheUserLocally(updatedUser);

      _logger.debug('User data updated: ${updatedUser.fullName}');
    } catch (e) {
      _logger.error('Error updating user', e);
      state = state.copyWith(errorMessage: 'Failed to update user data');
    }
  }

  /// Save profile changes to the backend (POST /users/info).
  ///
  /// The edit screen only edits [displayName], but the current first and last
  /// name are sent back unchanged: the backend requires both fields, and chat,
  /// member lists and comments still show other users by first and last name.
  /// Returns an error message on failure, or null on success.
  ///
  /// One exception: an account still carrying a name its owner never gave (the
  /// [AccountNames.placeholder] of a phone sign-up, or of a provider that
  /// shared no name; the name the backend picked for a guest) takes its first
  /// and last name from the [displayName] they have now typed, so those lists
  /// stop showing the old one.
  Future<String?> saveProfile({
    required String displayName,
    String? aboutMe,
    String? avatarUrl,
    String? title,
    String? organization,
    String? location,
    List<String>? educations,
    List<Map<String, String>>? socialProfiles,
  }) async {
    var firstName = state.user?.firstName ?? '';
    var lastName = state.user?.lastName ?? '';
    final isGuestNamePending = _isGuestNamePending?.call() ?? false;
    if (isGuestNamePending || AccountNames.isPlaceholder(firstName, lastName)) {
      final names = AccountNames.fromDisplayName(displayName);
      if (names != null) {
        firstName = names.first;
        lastName = names.last;
      }
    }
    final result = await _updateUserInfoUseCase(
      UpdateUserInfoParams(
        firstName: firstName,
        lastName: lastName,
        displayName: displayName,
        aboutMe: aboutMe,
        avatarUrl: avatarUrl,
        title: title,
        organization: organization,
        location: location,
        educations: educations,
        socialProfiles: socialProfiles,
      ),
    );

    if (result.isRight() && isGuestNamePending) {
      // Before the state changes: what follows it reads this.
      await _onGuestNameChosen?.call();
    }

    return result.fold(
      (failure) {
        _logger.error('Failed to update user info: ${failure.message}');
        return failure.message;
      },
      (savedUser) {
        _logger.info('Profile saved: ${savedUser.fullName}');
        // The POST response's avatar_url is not a loadable URL (it can be the
        // bare storage key, or missing). Keep the presigned URL we just sent
        // so the avatar stays on screen; the follow-up refreshUser() brings a
        // freshly signed one under the same image cache key.
        final updatedUser =
            _isNetworkUrl(savedUser.avatarUrl) || avatarUrl == null
                ? savedUser
                : savedUser.copyWith(avatarUrl: avatarUrl);
        state = UserState.loaded(updatedUser);
        _cacheUserLocally(updatedUser);
        return null;
      },
    );
  }

  /// Update username via PATCH /users/username.
  ///
  /// Returns [UsernameUpdateResult] on success/conflict, or null on network
  /// / auth failure.
  Future<UsernameUpdateResult?> updateUsername(String username) async {
    final result = await _updateUsernameUseCase(username);

    return result.fold(
      (failure) {
        _logger.error('Failed to update username: ${failure.message}');
        return null;
      },
      (usernameResult) {
        if (usernameResult.isAvailable &&
            usernameResult.updatedUsername != null) {
          // Optimistically update local user state with the confirmed username.
          if (state.user != null) {
            final updated = state.user!.copyWith(
              username: usernameResult.updatedUsername,
            );
            state = UserState.loaded(updated);
            _cacheUserLocally(updated);
          }
        }
        return usernameResult;
      },
    );
  }

  /// Upload a local [file] as the user's avatar via POST /users/upload.
  ///
  /// Returns the hosted URL on success, or null on failure.
  /// The caller is responsible for passing the URL to [saveProfile] so that
  /// it is included in the POST /users/info request when the user taps Save.
  Future<({String? url, String? error})> uploadAvatar(File file) async {
    final uploadResult = await _uploadAvatarUseCase(file);

    return uploadResult.fold(
      (failure) {
        _logger.error('Failed to upload avatar: ${failure.message}');
        return (url: null, error: failure.message);
      },
      (avatarUrl) {
        _logger.info('Avatar uploaded: $avatarUrl');
        return (url: avatarUrl, error: null);
      },
    );
  }

  /// Clear user data (on logout)
  Future<void> clearUser() async {
    try {
      // Every load still pending belongs to the cleared session.
      _appliedSequence = _loadSequence;
      state = const UserState.initial();

      // Clear local cache
      await _localStorageService.clearUserData();

      _logger.info('User data cleared');
    } catch (e) {
      _logger.error('Error clearing user', e);
    }
  }

  /// Load user from local cache
  Future<void> _loadFromLocalCache() async {
    try {
      final localUserData = await _localStorageService.getUserData();

      if (localUserData != null) {
        final userModel = UserModel.fromJson(localUserData);
        final user = userModel.toEntity();
        _logger.debug('Loaded user from cache: ${user.fullName}');
        state = UserState.loaded(user);
      } else {
        _logger.debug('No user data in cache');
        state = const UserState.error('No user data available');
      }
    } catch (e) {
      _logger.error('Error loading user from cache', e);
      state = const UserState.error('Failed to load user data from cache');
    }
  }

  /// Cache user data locally
  Future<void> _cacheUserLocally(User user) async {
    try {
      final userModel = UserModel.fromEntity(user);
      await _localStorageService.setUserData(userModel.toJson());
    } catch (e) {
      _logger.error('Error caching user data', e);
    }
  }

  static bool _isNetworkUrl(String? url) {
    final uri = url == null ? null : Uri.tryParse(url.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }
}
