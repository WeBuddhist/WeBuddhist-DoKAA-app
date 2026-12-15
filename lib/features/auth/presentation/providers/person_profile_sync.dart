import 'dart:convert';

import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _logger = AppLogger('PersonProfileSync');

/// Keeps the email and name on the analytics person the same as the signed-in
/// account's: after a login, on the first launch of an account signed in
/// before this existed, and after a profile edit. Guests are left out.
///
/// Watched once from the app root. The person itself is identified by
/// `AuthNotifier`; this only adds to it.
final personProfileSyncProvider = Provider<void>((ref) {
  final sync = _PersonProfileSync(ref);
  ref.listen<AuthState>(authProvider, (_, _) => sync.schedule());
  ref.listen<UserState>(
    userProvider,
    (_, _) => sync.schedule(),
    fireImmediately: true,
  );
});

class _PersonProfileSync {
  _PersonProfileSync(this._ref);

  final Ref _ref;

  /// One run at a time: a login changes both the session and the profile, and
  /// two runs at once would each find nothing noted and send twice.
  Future<void> _last = Future.value();

  void schedule() => _last = _last.then((_) => _run());

  Future<void> _run() async {
    try {
      final storage = _ref.read(localStorageServiceProvider);
      final auth = _ref.read(authProvider);
      if (!auth.hasFullAccount) {
        if (!auth.isLoading) {
          await storage.remove(StorageKeys.analyticsPersonProfileSent);
        }
        return;
      }

      final user = _ref.read(userProvider).user;
      if (user?.id == null) return;
      final email = _filled(user!.email);
      final name = user.visibleNameOrNull;
      if (email == null && name == null) return;

      // When the profile cannot be loaded, the one cached on the device is
      // shown, and right after a guest signs in that is still the guest's.
      final identified = await storage.get<String>(
        StorageKeys.analyticsBackendUserIdSent,
      );
      if (identified != user.id) return;

      final profile = jsonEncode([user.id, email, name]);
      final sent = await storage.get<String>(
        StorageKeys.analyticsPersonProfileSent,
      );
      if (sent == profile || !_isCurrent(user)) return;

      final analytics = _ref.read(authAnalyticsProvider);
      // Analytics off or not started: noting it now would mean never sending.
      if (!analytics.canStorePersonProperties) return;
      analytics.personProfileChanged(email: email, name: name);
      await storage.set(StorageKeys.analyticsPersonProfileSent, profile);
    } catch (e) {
      _logger.warning('Could not send the profile to analytics: $e');
    }
  }

  /// Whether [user] is still the signed-in account, after waiting on storage.
  bool _isCurrent(User user) =>
      _ref.read(authProvider).hasFullAccount &&
      _ref.read(userProvider).user == user;

  static String? _filled(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
