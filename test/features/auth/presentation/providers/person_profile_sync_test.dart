import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/no_op_analytics_service.dart';
import 'package:flutter_pecha/core/storage/storage_keys.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/person_profile_sync.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/user_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../core/analytics/recording_analytics_service.dart';
import '../../../reader/fakes/fake_local_storage.dart';
import 'auth_notifier_test.mocks.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);

  void become(AuthState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _signedOut = AuthState(isLoggedIn: false);
const _account = AuthState(isLoggedIn: true);
const _guestAccount = AuthState(isLoggedIn: true, isGuestAccount: true);

const _jane = User(
  id: 'u1',
  email: 'jane@example.com',
  firstName: 'Jane',
  lastName: 'Doe',
);

void main() {
  late FakeLocalStorage storage;
  late _Auth auth;
  late ProviderContainer container;

  /// Starts the sync. [identifiedAs] is the backend user id analytics already
  /// has on its person, which AuthNotifier notes when it identifies someone.
  void start({
    required AnalyticsService analytics,
    AuthState authState = _account,
    String? identifiedAs = 'u1',
  }) {
    if (identifiedAs != null) {
      storage.values[StorageKeys.analyticsBackendUserIdSent] = identifiedAs;
    }
    auth = _Auth(authState);
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        analyticsServiceProvider.overrideWithValue(analytics),
        authProvider.overrideWith((ref) => auth),
        userProvider.overrideWith(
          (ref) => UserNotifier(
            getCurrentUserUseCase: MockGetCurrentUserUseCase(),
            updateUserInfoUseCase: MockUpdateUserInfoUseCase(),
            updateUsernameUseCase: MockUpdateUsernameUseCase(),
            uploadAvatarUseCase: MockUploadAvatarUseCase(),
            localStorageService: storage,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(personProfileSyncProvider);
  }

  Future<void> load(User user) async {
    await container.read(userProvider.notifier).updateUser(user);
    await pumpEventQueue();
  }

  setUp(() => storage = FakeLocalStorage());

  test(
    'puts the email and name of a signed-in account on its person',
    () async {
      final analytics = RecordingAnalyticsService();
      start(analytics: analytics);

      await load(_jane);

      expect(analytics.events.single.name, r'$set');
      expect(analytics.events.single.properties, {
        r'$set': {'email': 'jane@example.com', 'name': 'Jane Doe'},
      });
    },
  );

  test('leaves out what the account does not have', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics);

    await load(const User(id: 'u1', email: '', displayName: 'Tashi'));

    expect(analytics.events.single.properties, {
      r'$set': {'name': 'Tashi'},
    });
  });

  test('sends nothing for an account with neither', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics);

    await load(const User(id: 'u1'));

    expect(analytics.events, isEmpty);
  });

  test('sends again only when the email or name changes', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics);

    await load(_jane);
    await load(_jane.copyWith(aboutMe: 'Not part of the person'));
    expect(analytics.events, hasLength(1));

    await load(_jane.copyWith(displayName: 'Jane of Dharamsala'));
    expect(analytics.events.last.properties, {
      r'$set': {'email': 'jane@example.com', 'name': 'Jane of Dharamsala'},
    });
    expect(analytics.events, hasLength(2));
  });

  test('sends nothing on the next launch when nothing changed', () async {
    start(analytics: RecordingAnalyticsService());
    await load(_jane);

    final nextLaunch = RecordingAnalyticsService();
    start(analytics: nextLaunch);
    await load(_jane);

    expect(nextLaunch.events, isEmpty);
  });

  test('sends on a later launch what analytics could not take', () async {
    start(analytics: const NoOpAnalyticsService());
    await load(_jane);

    final nextLaunch = RecordingAnalyticsService();
    start(analytics: nextLaunch);
    await load(_jane);

    expect(nextLaunch.events, hasLength(1));
  });

  test('sends nothing for a guest account', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics, authState: _guestAccount);

    await load(_jane);

    expect(analytics.events, isEmpty);
  });

  test('waits for the sign-in to finish', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics, authState: _signedOut);

    // A login loads the profile before it marks the session signed in.
    await load(_jane);
    expect(analytics.events, isEmpty);

    auth.become(_account);
    await pumpEventQueue();
    expect(analytics.events, hasLength(1));
  });

  test("does not put a cached guest's name on the account", () async {
    // The profile request failed after a guest signed in, so the app fell
    // back to the profile it had cached: the guest's.
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics, identifiedAs: 'u1');

    await load(const User(id: 'guest-9', displayName: 'Guest'));

    expect(analytics.events, isEmpty);
  });

  test('a sign-out forgets what was sent', () async {
    final analytics = RecordingAnalyticsService();
    start(analytics: analytics);
    await load(_jane);
    expect(storage.values, contains(StorageKeys.analyticsPersonProfileSent));

    auth.become(_signedOut);
    await pumpEventQueue();

    expect(
      storage.values,
      isNot(contains(StorageKeys.analyticsPersonProfileSent)),
    );
  });
}
