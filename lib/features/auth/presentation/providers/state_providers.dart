import 'package:flutter_pecha/core/storage/preferences_service.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/use_case_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/user_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider for Auth State Management
final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final notifier = AuthNotifier(
    loginUseCase: ref.watch(loginUseCaseProvider),
    initializeAuthUseCase: ref.watch(initializeAuthUseCaseProvider),
    hasValidCredentialsUseCase: ref.watch(hasValidCredentialsUseCaseProvider),
    getCredentialsUseCase: ref.watch(getCredentialsUseCaseProvider),
    continueAsGuestUseCase: ref.watch(continueAsGuestUseCaseProvider),
    isGuestModeUseCase: ref.watch(isGuestModeUseCaseProvider),
    clearGuestModeUseCase: ref.watch(clearGuestModeUseCaseProvider),
    localLogoutUseCase: ref.watch(localLogoutUseCaseProvider),
    clearGuestModeAndOnboardingUseCase: ref.watch(clearGuestModeAndOnboardingUseCaseProvider),
    ref: ref,
  );
  // A guest signing in sends what only this phone holds first.
  final authService = ref.watch(authServiceProvider);
  final beforeGuestSignIn = notifier.sendGuestDataBeforeSignIn;
  authService.beforeGuestSignIn = beforeGuestSignIn;
  ref.onDispose(() {
    if (authService.beforeGuestSignIn == beforeGuestSignIn) {
      authService.beforeGuestSignIn = null;
    }
  });
  return notifier;
});

/// Provider for User State Management
final userProvider = StateNotifierProvider<UserNotifier, UserState>((ref) {
  final localStorageService = ref.watch(localStorageServiceProvider);
  return UserNotifier(
    getCurrentUserUseCase: ref.watch(getCurrentUserUseCaseProvider),
    updateUserInfoUseCase: ref.watch(updateUserInfoUseCaseProvider),
    updateUsernameUseCase: ref.watch(updateUsernameUseCaseProvider),
    uploadAvatarUseCase: ref.watch(uploadAvatarUseCaseProvider),
    localStorageService: localStorageService,
    isGuestNamePending:
        () => ref.read(authProvider).isGuestAccount && _guestNamePending(),
    onGuestNameChosen: () => ref.read(authRepositoryProvider).guestNameChosen(),
  );
});

bool _guestNamePending() =>
    SharedPreferencesService.instance.getSync<bool>(
      StorageKeys.guestNamePending,
    ) ??
    false;

/// The user is a guest who has not said what to call them: the name the
/// backend gave them is not shown back to them, and they are asked before
/// others first see it (`ensureGuestNamed`).
final guestNeedsNameProvider = Provider<bool>((ref) {
  if (!ref.watch(authProvider.select((auth) => auth.isGuestAccount))) {
    return false;
  }
  // The marker is not observable; it changes with the guest and their name.
  ref.watch(userProvider);
  return _guestNamePending();
});
