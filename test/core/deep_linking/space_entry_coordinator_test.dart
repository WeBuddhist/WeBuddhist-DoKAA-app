import 'dart:async';

import 'package:fpdart/fpdart.dart' hide State;
import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/config/locale/content_language_analytics.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/config/router/app_router.dart';
import 'package:flutter_pecha/core/deep_linking/space_entry_coordinator.dart';
import 'package:flutter_pecha/core/deep_linking/space_entry_link.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/domain/repositories/group_profile_repository.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/onboarding/application/event_tradition_service.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../analytics/recording_analytics_service.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth()
    : super(const AuthState(isLoggedIn: true, hasCompletedOnboarding: false));

  @override
  void markOnboardingCompleted() =>
      state = state.copyWith(hasCompletedOnboarding: true);

  void become(AuthState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Onboarding extends StateNotifier<OnboardingState>
    implements OnboardingNotifier {
  _Onboarding(this._auth) : super(OnboardingState.initial());

  final _Auth _auth;
  int submits = 0;

  @override
  Future<bool> submitPreferences() async {
    submits++;
    _auth.markOnboardingCompleted();
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Traditions implements EventTraditionService {
  bool saves = true;
  int calls = 0;

  @override
  Future<bool> saveEventTradition(GroupEvent event) async {
    calls++;
    return saves;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements GroupProfileRepositoryInterface {
  final details = <String, Completer<Either<Failure, GroupEvent>>>{};
  Either<Failure, void> joinResult = const Right(null);
  final joined = <String>[];

  Completer<Either<Failure, GroupEvent>> detail(String id) =>
      details.putIfAbsent(id, Completer.new);

  @override
  Future<Either<Failure, GroupEvent>> getGroupEventDetail(
    String eventId, {
    required String language,
  }) => detail(eventId).future;

  @override
  Future<Either<Failure, void>> joinGroupEvent(
    String eventId, {
    GroupEventParticipationType? participationType,
  }) async {
    joined.add(eventId);
    return joinResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedContentLanguage extends StateNotifier<String>
    implements ContentLanguageNotifier {
  _FixedContentLanguage() : super('en');

  final applied = <String>[];

  @override
  Future<void> setContentLanguage(
    String code, {
    ContentLanguageSource? source,
  }) async => applied.add(code);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An event with no space to join first, so joining is one repository call.
GroupEvent _event(String id) =>
    GroupEvent(id: id, groupId: '', traditionCode: 'nyingma');

const _link1 = SpaceEntryLink(eventId: 'e1', spaceId: 's1');
const _link2 = SpaceEntryLink(eventId: 'e2', spaceId: 's2');

void main() {
  late _Auth auth;
  late _Onboarding onboarding;
  late _Traditions traditions;
  late _Repo repo;
  late ProviderContainer container;
  late SpaceEntryCoordinator coordinator;
  late _FixedContentLanguage contentLanguage;

  setUp(() {
    auth = _Auth();
    onboarding = _Onboarding(auth);
    traditions = _Traditions();
    repo = _Repo();
    contentLanguage = _FixedContentLanguage();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        onboardingProvider.overrideWith((ref) => onboarding),
        eventTraditionServiceProvider.overrideWithValue(traditions),
        groupProfileRepositoryProvider.overrideWithValue(repo),
        contentLanguageProvider.overrideWith((ref) => contentLanguage),
        analyticsServiceProvider.overrideWithValue(RecordingAnalyticsService()),
        appRouterProvider.overrideWithValue(
          GoRouter(
            routes: [GoRoute(path: '/', builder: (_, __) => const SizedBox())],
          ),
        ),
      ],
    );
    coordinator = SpaceEntryCoordinator(container)..attach();
  });

  tearDown(() {
    coordinator.dispose();
    container.dispose();
  });

  SpaceEntryLink? pending() => container.read(pendingSpaceEntryProvider);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Past onboarding, as a guest with an account or as a member.
  const onboarded = AuthState(isLoggedIn: true, hasCompletedOnboarding: true);

  test('before onboarding is done the link is left to it', () async {
    // The link gate keeps it for onboarding, which joins the event itself.
    expect(coordinator.prepare(_link1), isFalse);
    await settle();

    expect(pending(), isNull);
    expect(repo.details, isEmpty);
    expect(repo.joined, isEmpty);
  });

  group('after onboarding', () {
    setUp(() => auth.become(onboarded));

    test('the event is joined, and its page goes on', () async {
      coordinator.prepare(_link1);
      repo.detail('e1').complete(Right(_event('e1')));
      await settle();

      expect(repo.joined, ['e1']);
      expect(onboarding.submits, 0);
      expect(pending(), isNull);
      expect(container.read(spaceEntryJoinedProvider), 'e1');
    });

    test('nothing is joined when the event fails to load', () async {
      coordinator.prepare(_link1);
      repo.detail('e1').complete(const Left(NetworkFailure('offline')));
      await settle();

      expect(repo.joined, isEmpty);
      expect(container.read(spaceEntryJoinedProvider), isNull);
      expect(pending(), isNull);
    });

    test('a failed join does not go on', () async {
      repo.joinResult = const Left(ServerFailure('down'));
      coordinator.prepare(_link1);
      repo.detail('e1').complete(Right(_event('e1')));
      await settle();

      expect(container.read(spaceEntryJoinedProvider), isNull);
    });
  });

  test('a second link while the first is joined is joined too', () async {
    auth.become(onboarded);
    coordinator.prepare(_link1);
    coordinator.prepare(_link2);

    repo.detail('e1').complete(Right(_event('e1')));
    repo.detail('e2').complete(Right(_event('e2')));
    await settle();

    expect(repo.joined, unorderedEquals(['e1', 'e2']));
    expect(pending(), isNull);
  });
}
