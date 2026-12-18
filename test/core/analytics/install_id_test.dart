import 'package:flutter_pecha/core/analytics/app_open_analytics.dart';
import 'package:flutter_pecha/core/analytics/install_id.dart';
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
}
