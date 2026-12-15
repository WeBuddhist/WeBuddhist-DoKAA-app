import 'dart:convert';

import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/env.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The backend's own tokens: the app session since sign-in moved to Firebase.
class SessionTokens {
  const SessionTokens({required this.accessToken, required this.refreshToken});

  /// API bearer. A JWT whose `sub` is the backend user id.
  final String accessToken;

  /// Sent to `POST /auth/refresh-token` for a new [accessToken].
  final String refreshToken;

  SessionTokens withAccessToken(String accessToken) =>
      SessionTokens(accessToken: accessToken, refreshToken: refreshToken);
}

/// Where the session tokens are kept on the device.
abstract class SessionTokenStore {
  /// null when nothing is stored. Throws when the store could not be read,
  /// which says nothing about whether a session exists.
  Future<SessionTokens?> read();

  Future<void> write(SessionTokens tokens);

  Future<void> clear();
}

/// Keychain (iOS) / encrypted storage (Android), with the tokens held in
/// memory after the first read so requests do not hit the keystore each time.
///
/// The pair is kept as **one** value. Two separate entries could be left half
/// replaced by a failed or interrupted write: one account's access token
/// beside another's refresh token, which the next refresh would turn into a
/// silent switch of account.
///
/// Each server keeps its own session ([keyFor]). Every build is the same app,
/// so one phone can run builds for different servers in turn: the TestFlight
/// and Play internal builds talk to testing, the store builds to prod. Sent
/// to another server, the tokens are refused with a 500 the app cannot tell
/// from an outage, so it would look signed in while every request fails. So
/// a build only ever uses its own server's session, and switching builds
/// leaves the other server's session where it is: going back finds it again.
///
/// The value also names the server that issued it ([server]). Before each
/// server had its own entry, every build kept its session under
/// [sessionKey], which is now production's. A session found there for
/// another server is moved to that server's entry; one saved before sessions
/// named their server is removed and the person signs in again.
class SecureSessionTokenStore implements SessionTokenStore {
  SecureSessionTokenStore({FlutterSecureStorage? storage, String? server})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Readable by background work (push handling) on a locked phone.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
            // The default wipes the whole file on any read error and answers
            // the read with "Data has been reset", which reads as no session:
            // the person is signed out without a word. Kept instead, a failed
            // read is retried on the next launch. Error handling only, not
            // part of the stored cipher setup, so nothing is migrated.
            aOptions: AndroidOptions(resetOnError: false),
          ),
      _serverOverride = server;

  /// Production's entry, kept from when every server shared it, so store
  /// builds go on reading the entry they have always written.
  static const sessionKey = 'session_tokens';

  static const _productionServer = 'production';

  /// Where [server]'s session is kept.
  static String keyFor(String server) =>
      server == _productionServer ? sessionKey : '$sessionKey.$server';

  static const _accessField = 'access_token';
  static const _refreshField = 'refresh_token';
  static const _serverField = 'server';

  final FlutterSecureStorage _storage;
  final String? _serverOverride;
  final _logger = AppLogger('SessionTokenStore');

  /// The server this build talks to: the `ENVIRONMENT` of its `.env` file
  /// (`development`, `staging` or `production`). Not the URL, which can change
  /// for the same server without making its sessions invalid.
  String get server => _serverOverride ?? Env.environment;

  String get _key => keyFor(server);

  SessionTokens? _cached;
  bool _loaded = false;

  @override
  Future<SessionTokens?> read() async {
    if (_loaded) return _cached;
    var stored = _parse(await _storage.read(key: _key));
    if (stored != null && stored[_serverField] != server) {
      await _putAside(_key, stored);
      stored = null;
    } else if (stored == null && _key != sessionKey) {
      stored = await _takeFromSharedEntry();
    }
    _cached = _tokensFrom(stored);
    _loaded = true;
    return _cached;
  }

  /// A session this build cannot use, found under [key]: one of another
  /// server's, saved by a build from before each server had its own entry,
  /// goes to that server's entry, so its build still finds it. One that names
  /// no server cannot be placed and is removed.
  ///
  /// Best effort: the session reads as none here either way. If the move
  /// fails it stays where it is and the next launch tries again.
  Future<void> _putAside(String key, Map<Object?, Object?> stored) async {
    final owner = stored[_serverField];
    try {
      if (owner is String && owner.isNotEmpty) {
        final ownerKey = keyFor(owner);
        // A session already there was written by a newer build: keep it.
        if (_parse(await _storage.read(key: ownerKey)) == null) {
          await _storage.write(key: ownerKey, value: jsonEncode(stored));
        }
        _logger.info(
          'Moved the "$owner" server\'s session to its own entry; '
          'this build uses "$server"',
        );
      } else {
        _logger.info(
          'Removing a session saved for an unnamed server; '
          'this build uses "$server"',
        );
      }
      await _storage.delete(key: key);
    } catch (e) {
      _logger.warning('Could not put the other server\'s session aside: $e');
    }
  }

  /// This server's session, if a build from before each server had its own
  /// entry left it in the shared one: moved over once. Sessions of other
  /// servers there are left for their own builds.
  Future<Map<Object?, Object?>?> _takeFromSharedEntry() async {
    final shared = _parse(await _storage.read(key: sessionKey));
    if (shared == null ||
        shared[_serverField] != server ||
        _tokensFrom(shared) == null) {
      return null;
    }
    try {
      // Written before the shared entry goes, so a failure loses nothing:
      // the session is used from memory and the next launch moves it.
      await _storage.write(key: _key, value: jsonEncode(shared));
      await _storage.delete(key: sessionKey);
      _logger.info('Moved this server\'s session to its own entry');
    } catch (e) {
      _logger.warning('Could not move the session to its own entry: $e');
    }
    return shared;
  }

  @override
  Future<void> write(SessionTokens tokens) async {
    // Memory first: the session is usable even if the keystore write fails,
    // and then only the next launch asks for a sign-in.
    _cached = tokens;
    _loaded = true;
    await _storage.write(
      key: _key,
      value: jsonEncode({
        _accessField: tokens.accessToken,
        _refreshField: tokens.refreshToken,
        _serverField: server,
      }),
    );
  }

  /// Ends this server's session only: another server's stays for its build.
  /// A copy of this server's session still in the shared entry (a move that
  /// failed) goes too, or the next launch would move it back and sign the
  /// person in again.
  @override
  Future<void> clear() async {
    _cached = null;
    _loaded = true;
    await _storage.delete(key: _key);
    if (_key == sessionKey) return;
    final shared = _parse(await _storage.read(key: sessionKey));
    if (shared != null && shared[_serverField] == server) {
      await _storage.delete(key: sessionKey);
    }
  }

  /// The stored value as a map, or null when nothing (readable) is stored.
  static Map<Object?, Object?>? _parse(String? stored) {
    if (stored == null || stored.isEmpty) return null;
    try {
      final json = jsonDecode(stored);
      return json is Map ? json : null;
    } catch (_) {
      return null;
    }
  }

  /// null for nothing stored, or a value that is not a complete pair.
  static SessionTokens? _tokensFrom(Map<Object?, Object?>? json) {
    if (json == null) return null;
    final accessToken = json[_accessField];
    final refreshToken = json[_refreshField];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      return null;
    }
    return SessionTokens(accessToken: accessToken, refreshToken: refreshToken);
  }
}
