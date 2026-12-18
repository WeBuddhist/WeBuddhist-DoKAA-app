import 'package:flutter_pecha/core/analytics/app_open_analytics.dart';
import 'package:uuid/uuid.dart';

/// A random id for this installation of the app, sent as `install_id` on
/// every PostHog event.
///
/// PostHog's own id changes on logout, an expired login and some updates
/// (`AnalyticsService.reset`). A person who then stays signed out or goes on
/// as a guest looks like a second person, so reports counted them twice.
/// This id stays: it is kept in [AppOpenStore] (SharedPreferencesAsync),
/// which neither a reset nor the app's `SharedPreferences.clear()` touches.
/// Uninstalling the app removes it, on iOS too, unlike the keychain.
///
/// It names an installation, not a person: two accounts on one phone share
/// it, and one person on two phones has two.
abstract final class InstallId {
  static const String storageKey = 'analytics_install_id';

  /// The stored id, or a new one stored for next time. [newId] is for tests.
  static Future<String> readOrCreate(
    AppOpenStore store, {
    String Function()? newId,
  }) async {
    final String? stored = await store.getString(storageKey);
    if (stored != null && stored.isNotEmpty) return stored;
    final String id = (newId ?? const Uuid().v4)();
    await store.setString(storageKey, id);
    return id;
  }
}
