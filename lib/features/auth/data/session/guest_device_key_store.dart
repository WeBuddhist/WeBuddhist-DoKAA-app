import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The random key that names this device's guest on the backend
/// (`POST /auth/guest`). Made once and kept: the same key brings back the
/// same guest, so a guest whose session ended gets it back without their
/// name. It is a credential for the guest, so it lives beside the session
/// tokens rather than in SharedPreferences.
abstract class GuestDeviceKeyStore {
  /// Whether a key is stored, without making one.
  Future<bool> exists();

  /// The stored key, made and stored first when there is none.
  Future<String> readOrCreate();

  /// Replaces the key with a new one, for a key the backend refused.
  Future<String> replace();

  /// Whether the guest of this key still has the name the backend picked.
  /// Kept beside the key, as on iOS both outlive the app.
  Future<bool> isNamePending();

  Future<void> setNamePending(bool pending);

  /// Forgets the key once the guest has become an account: the backend
  /// deleted it then, and the next guest gets a new one.
  Future<void> clear();
}

class SecureGuestDeviceKeyStore implements GuestDeviceKeyStore {
  SecureGuestDeviceKeyStore({FlutterSecureStorage? storage, Random? random})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
            // Same file as the session on Android: a read error here must not
            // wipe it (see `SecureSessionTokenStore`).
            aOptions: AndroidOptions(resetOnError: false),
          ),
      _random = random ?? Random.secure();

  static const storageKey = 'guest_device_key';
  static const namePendingKey = 'guest_device_name_pending';

  /// The backend takes 32 to 128 of `A-Z a-z 0-9 _ -`.
  static const keyLength = 48;
  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
  static final _valid = RegExp(r'^[A-Za-z0-9_-]{32,128}$');

  final FlutterSecureStorage _storage;
  final Random _random;
  String? _cached;

  @override
  Future<bool> exists() async =>
      _cached != null || await _storage.read(key: storageKey) != null;

  @override
  Future<String> readOrCreate() async {
    final cached = _cached;
    if (cached != null) return cached;
    final stored = await _storage.read(key: storageKey);
    if (stored != null && _valid.hasMatch(stored)) return _cached = stored;
    return replace();
  }

  @override
  Future<String> replace() async {
    final key = String.fromCharCodes(
      List.generate(
        keyLength,
        (_) => _alphabet.codeUnitAt(_random.nextInt(_alphabet.length)),
      ),
    );
    // Kept in memory only once stored: a guest made with a key that was not
    // saved could never be brought back after a restart.
    await _storage.write(key: storageKey, value: key);
    _cached = key;
    return key;
  }

  @override
  Future<bool> isNamePending() async =>
      await _storage.read(key: namePendingKey) != null;

  @override
  Future<void> setNamePending(bool pending) =>
      pending
          ? _storage.write(key: namePendingKey, value: 'true')
          : _storage.delete(key: namePendingKey);

  @override
  Future<void> clear() async {
    _cached = null;
    await _storage.delete(key: storageKey);
    await _storage.delete(key: namePendingKey);
  }
}
