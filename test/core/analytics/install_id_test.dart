import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_pecha/core/analytics/app_open_analytics.dart';
import 'package:flutter_pecha/core/analytics/install_id.dart';
import 'package:flutter_pecha/core/analytics/posthog_analytics_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements AppOpenStore {
  final Map<String, Object> values = {};

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a first start makes an id and stores it', () async {
    final store = _MemoryStore();

    final id = await InstallId.readOrCreate(store, newId: () => 'id-1');

    expect(id, 'id-1');
    expect(store.values[InstallId.storageKey], 'id-1');
  });

  test('later starts keep the same id', () async {
    final store = _MemoryStore();
    await InstallId.readOrCreate(store, newId: () => 'id-1');

    final again = await InstallId.readOrCreate(store, newId: () => 'id-2');

    expect(again, 'id-1');
  });

  test('a new id is a random UUID', () async {
    final first = await InstallId.readOrCreate(_MemoryStore());
    final second = await InstallId.readOrCreate(_MemoryStore());

    expect(first, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(first, isNot(second));
  });

  group('PostHog gets the install id', () {
    /// What the service sent the SDK, in order: `reset`, or `key=value`.
    late List<String> sdkCalls;
    late PostHogAnalyticsService service;

    setUp(() {
      // The default properties read the build's environment.
      dotenv.testLoad(fileInput: 'ENVIRONMENT=production\n');
      sdkCalls = [];
      service = PostHogAnalyticsService.forTesting(
        register: (key, value) async => sdkCalls.add('$key=$value'),
        resetSdk: () async => sdkCalls.add('reset'),
      );
    });

    test('initialization registers the stored id', () async {
      final store = _MemoryStore()..values[InstallId.storageKey] = 'id-1';

      await service.startForTesting(store);

      expect(sdkCalls, contains('install_id=id-1'));
    });

    test('a first start registers the id it stored', () async {
      final store = _MemoryStore();

      await service.startForTesting(store);

      final stored = store.values[InstallId.storageKey];
      expect(stored, isA<String>());
      expect(sdkCalls, contains('install_id=$stored'));
    });

    test('a reset registers the same id again', () async {
      final store = _MemoryStore()..values[InstallId.storageKey] = 'id-1';
      await service.startForTesting(store);
      sdkCalls.clear();

      await service.reset();

      // The SDK drops every super property on reset; the id must come back
      // after it, or the next session's events would go out without one.
      expect(sdkCalls.first, 'reset');
      expect(sdkCalls.skip(1), contains('install_id=id-1'));
    });

    test('an id that cannot be read leaves the other properties', () async {
      await service.startForTesting(_FailingStore());

      expect(sdkCalls.where((c) => c.startsWith('install_id=')), isEmpty);
      expect(sdkCalls.where((c) => c.startsWith('environment=')), hasLength(1));
    });
  });
}

class _FailingStore extends _MemoryStore {
  @override
  Future<String?> getString(String key) async =>
      throw StateError('storage unavailable');
}
