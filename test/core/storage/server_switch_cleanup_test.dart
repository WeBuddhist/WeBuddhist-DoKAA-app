import 'package:flutter_pecha/core/storage/server_switch_cleanup.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const boxes = ['text_content_cache', 'mala_counts', 'timers_local_data'];

  late List<String> deletedBoxes;
  late int pushResets;
  late int reminderCancels;

  ServerSwitchCleanupImpl cleanup({
    String server = 'production',
    Set<String> failingBoxes = const {},
    bool pushFails = false,
    bool remindersFail = false,
  }) => ServerSwitchCleanupImpl(
    server: server,
    serverBoxes: boxes,
    deleteBox: (box) async {
      if (failingBoxes.contains(box)) throw Exception('locked');
      deletedBoxes.add(box);
    },
    resetPushToken: () async {
      if (pushFails) throw Exception('offline');
      pushResets++;
    },
    cancelScheduledNotifications: () async {
      if (remindersFail) throw Exception('plugin');
      reminderCancels++;
    },
  );

  /// Account and server data, as a signed-in phone holds it.
  const serverData = <String, Object>{
    StorageKeys.userData: '{"id":"u1"}',
    StorageKeys.currentUserId: 'u1',
    StorageKeys.pushDeviceServerId: 'device-on-old-server',
    StorageKeys.fcmToken: 'fcm',
    StorageKeys.readerSettingsOwner: 'u1',
    StorageKeys.readerSettingsSynced: '{}',
    StorageKeys.connectLastSpaceId: 'space-1',
    StorageKeys.connectRecentSpaceIds: ['space-2', 'space-1'],
    StorageKeys.streakCount: 4,
    '${StorageKeys.malaLastUsedPresetPrefix}u1': 'preset-1',
    '${StorageKeys.malaAccumulationSelectionPrefix}u1': 'acc-1',
  };

  /// Settings of the device, which no server owns.
  const deviceSettings = <String, Object>{
    StorageKeys.themeMode: 'dark',
    StorageKeys.preferredLanguage: 'bo',
    StorageKeys.readerFonts: '{}',
    StorageKeys.malaSoundEnabled: false,
    StorageKeys.notificationMasterEnabled: true,
    StorageKeys.lastSignInMethod: 'google',
    'practice_recent_searches': <String>['heart sutra'],
  };

  setUp(() {
    deletedBoxes = [];
    pushResets = 0;
    reminderCancels = 0;
  });

  Future<SharedPreferences> prefsWith(String? lastServer) async {
    SharedPreferences.setMockInitialValues({
      ...serverData,
      ...deviceSettings,
      if (lastServer != null) ServerSwitchCleanupImpl.lastServerKey: lastServer,
    });
    return SharedPreferences.getInstance();
  }

  void expectNothingRemoved(SharedPreferences prefs) {
    for (final key in serverData.keys) {
      expect(prefs.containsKey(key), isTrue, reason: key);
    }
    expect(deletedBoxes, isEmpty);
    expect(pushResets, 0);
    expect(reminderCancels, 0);
  }

  test('the same server as last time removes nothing', () async {
    final prefs = await prefsWith('production');

    expect(await cleanup().run(), isFalse);

    expectNothingRemoved(prefs);
  });

  test('with no server recorded yet, it only records this one', () async {
    // A fresh install, or the first launch of a build with this check.
    final prefs = await prefsWith(null);

    expect(await cleanup().run(), isFalse);

    expectNothingRemoved(prefs);
    expect(prefs.getString(ServerSwitchCleanupImpl.lastServerKey), 'production');
  });

  group('another server than last time', () {
    test('removes the account and server data, keeps device settings', () async {
      // Ran the testing build, now the App Store (prod) one.
      final prefs = await prefsWith('staging');

      expect(await cleanup().run(), isTrue);

      for (final key in serverData.keys) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      for (final entry in deviceSettings.entries) {
        expect(prefs.get(entry.key), entry.value, reason: entry.key);
      }
      expect(deletedBoxes, boxes);
      expect(pushResets, 1);
      expect(reminderCancels, 1);
      expect(
        prefs.getString(ServerSwitchCleanupImpl.lastServerKey),
        'production',
      );
    });

    group('session preferences go with each server\'s kept session', () {
      Future<SharedPreferences> switchTo(
        String server, {
        required String from,
        Map<String, Object> flags = const {},
      }) async {
        SharedPreferences.setMockInitialValues({
          ServerSwitchCleanupImpl.lastServerKey: from,
          ...flags,
        });
        final prefs = await SharedPreferences.getInstance();
        await cleanup(server: server).run();
        return prefs;
      }

      test('a guest on testing is not a guest on prod', () async {
        // Signed in to an account on prod, a guest on the TestFlight build,
        // then the store build again: the prod account must not come back
        // as a guest.
        final prefs = await switchTo(
          'production',
          from: 'staging',
          flags: {
            StorageKeys.isGuestMode: true,
            StorageKeys.isGuestAccount: true,
          },
        );

        expect(prefs.getBool(StorageKeys.isGuestMode), isNull);
        expect(prefs.getBool(StorageKeys.isGuestAccount), isNull);
        expect(prefs.getBool('${StorageKeys.isGuestAccount}.staging'), isTrue);
      });

      test('going back brings the guest flags back', () async {
        final prefs = await switchTo(
          'production',
          from: 'staging',
          flags: {
            StorageKeys.isGuestMode: true,
            StorageKeys.isGuestAccount: true,
          },
        );
        await cleanup(server: 'staging').run();

        expect(prefs.getBool(StorageKeys.isGuestMode), isTrue);
        expect(prefs.getBool(StorageKeys.isGuestAccount), isTrue);
        expect(
          prefs.getKeys().where((k) => k.endsWith('.staging')),
          isEmpty,
          reason: 'flags in use are not also kept aside',
        );
      });

      test('a prod guest stays a guest after a testing account', () async {
        final prefs = await switchTo(
          'staging',
          from: 'production',
          flags: {
            StorageKeys.isGuestMode: true,
            StorageKeys.isGuestAccount: true,
          },
        );
        // An account on testing: no guest flags there.
        expect(prefs.getBool(StorageKeys.isGuestAccount), isNull);

        await cleanup().run();

        expect(prefs.getBool(StorageKeys.isGuestAccount), isTrue);
      });

      test('a phone account keeps its sign-in method', () async {
        // Signed in by phone on prod, onboarding not finished: its profile
        // step depends on the method, which must survive a testing build.
        final prefs = await switchTo(
          'staging',
          from: 'production',
          flags: {StorageKeys.signInMethod: 'phone'},
        );
        expect(prefs.getString(StorageKeys.signInMethod), isNull);

        await cleanup().run();

        expect(prefs.getString(StorageKeys.signInMethod), 'phone');
      });

      group('a switch the app was closed during', () {
        const guest = {
          StorageKeys.isGuestMode: true,
          StorageKeys.isGuestAccount: true,
        };

        test('finishes bringing this server\'s values back', () async {
          // Testing's values were put aside, then the app closed before
          // prod's came back.
          SharedPreferences.setMockInitialValues({
            ServerSwitchCleanupImpl.lastServerKey: 'staging',
            ServerSwitchCleanupImpl.sessionSwitchKey: 'saved:production',
            ...guest,
            '${StorageKeys.isGuestMode}.staging': true,
            '${StorageKeys.isGuestAccount}.staging': true,
            '${StorageKeys.signInMethod}.production': 'google',
          });
          final prefs = await SharedPreferences.getInstance();

          await cleanup().run();

          expect(prefs.getBool(StorageKeys.isGuestAccount), isNull);
          expect(prefs.getString(StorageKeys.signInMethod), 'google');
          expect(
            prefs.getBool('${StorageKeys.isGuestAccount}.staging'),
            isTrue,
          );
          expect(
            prefs.containsKey(ServerSwitchCleanupImpl.sessionSwitchKey),
            isFalse,
          );
        });

        test('does not put this server\'s values aside again', () async {
          // Prod's values were back, then the app closed before the server
          // marker was written.
          SharedPreferences.setMockInitialValues({
            ServerSwitchCleanupImpl.lastServerKey: 'staging',
            ServerSwitchCleanupImpl.sessionSwitchKey: 'loaded:production',
            StorageKeys.signInMethod: 'google',
            '${StorageKeys.isGuestMode}.staging': true,
            '${StorageKeys.isGuestAccount}.staging': true,
          });
          final prefs = await SharedPreferences.getInstance();

          await cleanup().run();

          expect(prefs.getString(StorageKeys.signInMethod), 'google');
          expect(prefs.getBool(StorageKeys.isGuestAccount), isNull);
          expect(
            prefs.getBool('${StorageKeys.isGuestAccount}.staging'),
            isTrue,
          );
          expect(
            prefs.getString('${StorageKeys.signInMethod}.staging'),
            isNull,
          );
        });

        test('is undone when the previous build runs again', () async {
          // Prod to testing got as far as loading testing's values, then the
          // store build ran again before the marker moved on.
          SharedPreferences.setMockInitialValues({
            ServerSwitchCleanupImpl.lastServerKey: 'production',
            ServerSwitchCleanupImpl.sessionSwitchKey: 'loaded:staging',
            StorageKeys.isGuestMode: true,
            StorageKeys.isGuestAccount: true,
            '${StorageKeys.signInMethod}.production': 'google',
          });
          final prefs = await SharedPreferences.getInstance();

          expect(await cleanup().run(), isFalse);

          expect(prefs.getBool(StorageKeys.isGuestAccount), isNull);
          expect(prefs.getString(StorageKeys.signInMethod), 'google');
          expect(
            prefs.getBool('${StorageKeys.isGuestAccount}.staging'),
            isTrue,
          );
          expect(
            prefs.containsKey(ServerSwitchCleanupImpl.sessionSwitchKey),
            isFalse,
          );
        });

        test('then going back restores the first server\'s values', () async {
          SharedPreferences.setMockInitialValues({
            ServerSwitchCleanupImpl.lastServerKey: 'staging',
            ServerSwitchCleanupImpl.sessionSwitchKey: 'loaded:production',
            '${StorageKeys.isGuestMode}.staging': true,
            '${StorageKeys.isGuestAccount}.staging': true,
          });
          final prefs = await SharedPreferences.getInstance();
          await cleanup().run();

          await cleanup(server: 'staging').run();

          expect(prefs.getBool(StorageKeys.isGuestMode), isTrue);
          expect(prefs.getBool(StorageKeys.isGuestAccount), isTrue);
        });
      });
    });

    test('runs once: the next launch on that server removes nothing', () async {
      await prefsWith('staging');
      await cleanup().run();
      deletedBoxes.clear();
      pushResets = 0;
      reminderCancels = 0;

      expect(await cleanup().run(), isFalse);

      expect(deletedBoxes, isEmpty);
    });

    group('with a box it cannot remove', () {
      /// What the person saved after the switch, signed in on this server.
      const newServerData = <String, Object>{
        StorageKeys.userData: '{"id":"u2"}',
        StorageKeys.currentUserId: 'u2',
        StorageKeys.pushDeviceServerId: 'device-on-new-server',
      };

      Future<SharedPreferences> afterAFailedSwitch() async {
        final prefs = await prefsWith('staging');
        expect(await cleanup(failingBoxes: {'mala_counts'}).run(), isTrue);
        return prefs;
      }

      Future<void> useTheApp(SharedPreferences prefs) async {
        for (final entry in newServerData.entries) {
          await prefs.setString(entry.key, entry.value as String);
        }
        deletedBoxes.clear();
        pushResets = 0;
        reminderCancels = 0;
      }

      void expectNewServerDataKept(SharedPreferences prefs) {
        for (final entry in newServerData.entries) {
          expect(prefs.get(entry.key), entry.value, reason: entry.key);
        }
        expect(pushResets, 0);
        expect(reminderCancels, 0);
      }

      test('still records this server, and lists the box', () async {
        final prefs = await afterAFailedSwitch();

        // The others still go.
        expect(deletedBoxes, ['text_content_cache', 'timers_local_data']);
        expect(
          prefs.getString(ServerSwitchCleanupImpl.lastServerKey),
          'production',
        );
        expect(prefs.getStringList(ServerSwitchCleanupImpl.leftoverBoxesKey), [
          'mala_counts',
        ]);
      });

      test('the next launch removes only that box', () async {
        final prefs = await afterAFailedSwitch();
        await useTheApp(prefs);

        expect(await cleanup().run(), isFalse);

        expect(deletedBoxes, ['mala_counts']);
        expectNewServerDataKept(prefs);
        expect(
          prefs.containsKey(ServerSwitchCleanupImpl.leftoverBoxesKey),
          isFalse,
        );

        // Nothing is left to retry.
        deletedBoxes.clear();
        expect(await cleanup().run(), isFalse);
        expect(deletedBoxes, isEmpty);
      });

      test('a box that never goes is retried alone on each launch', () async {
        final prefs = await afterAFailedSwitch();
        await useTheApp(prefs);

        for (var launch = 0; launch < 2; launch++) {
          expect(await cleanup(failingBoxes: {'mala_counts'}).run(), isFalse);
        }

        expect(deletedBoxes, isEmpty);
        expectNewServerDataKept(prefs);
        expect(prefs.getStringList(ServerSwitchCleanupImpl.leftoverBoxesKey), [
          'mala_counts',
        ]);
      });

      test('a switch to a third server starts over with every box', () async {
        final prefs = await afterAFailedSwitch();
        await useTheApp(prefs);

        expect(await cleanup(server: 'development').run(), isTrue);

        expect(deletedBoxes, boxes);
        expect(
          prefs.containsKey(ServerSwitchCleanupImpl.leftoverBoxesKey),
          isFalse,
        );
        expect(
          prefs.getString(ServerSwitchCleanupImpl.lastServerKey),
          'development',
        );
      });
    });

    test('a push or reminder failure does not hold it back', () async {
      final prefs = await prefsWith('staging');

      expect(
        await cleanup(pushFails: true, remindersFail: true).run(),
        isTrue,
      );

      expect(deletedBoxes, boxes);
      expect(
        prefs.getString(ServerSwitchCleanupImpl.lastServerKey),
        'production',
      );
    });
  });
}
