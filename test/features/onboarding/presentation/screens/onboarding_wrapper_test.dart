import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_event_link.dart';
import 'package:flutter_pecha/core/deep_linking/onboarding_link_gate.dart';
import 'package:flutter_pecha/core/di/core_providers.dart' show dioProvider;
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/network/connectivity_service.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/user_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/domain/repositories/group_profile_repository.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_state.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/data/datasource/onboarding_remote_datasource.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_guest_name.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_language.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_wrapper.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_invite_sheet.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_progress_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' hide State;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz;

import '../../../../core/analytics/recording_analytics_service.dart';
import '../../../reader/fakes/fake_local_storage.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth()
    : super(
        const AuthState(
          isLoggedIn: true,
          isGuestAccount: true,
          hasCompletedOnboarding: false,
        ),
      );

  LoginFailure? guestFailure;
  int withoutAccount = 0;

  void become(AuthState next) => state = next;

  @override
  Future<LoginFailure?> ensureGuestAccount() async => guestFailure;

  @override
  Future<void> finishOnboardingWithoutAccount() async => withoutAccount++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User extends StateNotifier<UserState> implements UserNotifier {
  _User() : super(UserState.loaded(const User(id: 'u1')));

  final saved = <String>[];
  String? error;

  @override
  Future<String?> saveProfile({
    required String displayName,
    String? aboutMe,
    String? avatarUrl,
    String? title,
    String? organization,
    String? location,
    List<String>? educations,
    List<Map<String, String>>? socialProfiles,
  }) async {
    if (error == null) saved.add(displayName);
    return error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Onboarding extends StateNotifier<OnboardingState>
    implements OnboardingNotifier {
  _Onboarding() : super(OnboardingState.initial());

  int submits = 0;
  bool completes = true;

  @override
  Future<void> setPreferredLanguage(String language) async {}

  @override
  Future<bool> submitPreferences() async {
    submits++;
    return completes;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Traditions extends OnboardingRemoteDatasource {
  _Traditions() : super(dio: Dio());

  final saved = <String>[];
  bool saves = true;

  @override
  Future<List<TraditionPath>> fetchTraditionOnboardingPaths({
    required String language,
  }) async => const [
    TraditionPath(code: 'pali', title: 'Theravada', description: ''),
    TraditionPath(code: 'tibetan', title: 'Vajrayana', description: ''),
  ];

  @override
  Future<void> saveUserTradition(SaveTraditionRequest request) async {
    if (!saves) throw Exception('down');
    saved.add(request.traditionCode);
  }
}

class _Spaces extends Fake implements GroupProfileRepositoryInterface {
  final details = <String, Either<Failure, GroupEvent>>{};
  final holds = <String, Completer<void>>{};
  final joined = <String>[];
  Either<Failure, void> joinResult = const Right(null);

  @override
  Future<Either<Failure, GroupEvent>> getGroupEventInAllLanguages(
    String eventId,
  ) async {
    await holds[eventId]?.future;
    return details[eventId] ?? const Left(NotFoundFailure('gone'));
  }

  @override
  Future<Either<Failure, void>> joinGroupEvent(
    String eventId, {
    GroupEventParticipationType? participationType,
  }) async {
    if (joinResult.isRight()) joined.add(eventId);
    return joinResult;
  }
}

class _Connectivity extends Fake implements ConnectivityService {
  bool online = true;
  Completer<void>? hold;

  @override
  Future<bool> checkConnectivity() async {
    await hold?.future;
    return online;
  }
}

/// Answers every request with 200 and keeps their paths.
class _Http implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{}',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final now = DateTime.utc(2026, 12, 22, 10);

  // No space to join first, so joining is one call.
  GroupEvent event(
    String id,
    String title, {
    String tradition = 'tibetan',
    int endDay = 30,
  }) => GroupEvent(
    id: id,
    groupId: '',
    title: title,
    traditionCode: tradition,
    startDate: DateTime.utc(2026, 12, 20),
    endDate: DateTime.utc(2026, 12, endDay),
    mainLanguage: 'BO',
    titles: {'BO': '$title bo', 'ZH': '$title zh'},
  );

  final monlam = event('e1', 'Monlam');
  final metta = event('e2', 'Metta', tradition: 'pali');

  late _Auth auth;
  late _User user;
  late _Onboarding onboarding;
  late _Traditions traditions;
  late _Spaces spaces;
  late _Connectivity connectivity;
  late _Http http;
  late List<GroupEvent> Function() events;
  late ProviderContainer container;

  setUpAll(tz.initializeTimeZones);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth();
    user = _User();
    onboarding = _Onboarding();
    traditions = _Traditions();
    spaces =
        _Spaces()
          ..details['e1'] = Right(monlam)
          ..details['e2'] = Right(metta);
    connectivity = _Connectivity();
    http = _Http();
    events = () => [monlam, metta];
  });

  Future<void> pumpWrapper(
    WidgetTester tester, {
    OnboardingEventLink? link,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = FakeLocalStorage();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => OnboardingWrapper(now: () => now),
        ),
        GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('Home')),
      ],
    );
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        userProvider.overrideWith((ref) => user),
        onboardingProvider.overrideWith((ref) => onboarding),
        traditionSelectionProvider.overrideWith(
          (ref) => TraditionSelectionNotifier(
            remoteDatasource: traditions,
            language: 'en',
          ),
        ),
        onboardingEventsProvider.overrideWith((ref) async => events()),
        groupProfileRepositoryProvider.overrideWithValue(spaces),
        connectivityServiceProvider.overrideWithValue(connectivity),
        localStorageServiceProvider.overrideWithValue(storage),
        dioProvider.overrideWithValue(
          Dio(BaseOptions(baseUrl: 'https://example.test'))
            ..httpClientAdapter = http,
        ),
        analyticsServiceProvider.overrideWithValue(RecordingAnalyticsService()),
      ],
    );
    addTearDown(container.dispose);
    if (link != null) {
      container.read(onboardingEventLinkProvider.notifier).state = link;
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) => tapText(tester, 'Continue');

  String checkedLanguage(WidgetTester tester) =>
      tester
          .widget<OnboardingScreenLanguage>(
            find.byType(OnboardingScreenLanguage),
          )
          .selected;

  Set<String> checkedTraditions() =>
      container.read(traditionSelectionProvider).selectedCodes;

  PendingOnboardingLanding? landing() =>
      container.read(pendingOnboardingLandingProvider);

  Future<void> lateLink(
    WidgetTester tester,
    String eventId, {
    bool settle = true,
  }) async {
    container
        .read(onboardingEventLinkProvider.notifier)
        .state = OnboardingEventLink(eventId: eventId);
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  testWidgets('from the store: event, language, tradition, name, event page', (
    tester,
  ) async {
    await pumpWrapper(tester);
    expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);

    await tapText(tester, 'Monlam');
    // English is not one of its languages: the event's own.
    expect(checkedLanguage(tester), 'bo');
    expect(find.textContaining('is in བོད་ཡིག and 中文.'), findsOneWidget);
    // Picking it saves nothing yet.
    expect(spaces.joined, isEmpty);

    await next(tester);
    expect(find.byType(OnboardingScreenTradition), findsOneWidget);
    expect(checkedTraditions(), {'tibetan'});

    await next(tester);
    expect(find.byType(OnboardingScreenGuestName), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  Pema ');
    await tester.pump();
    await next(tester);

    expect(find.text('Home'), findsOneWidget);
    expect(spaces.joined, ['e1']);
    expect(traditions.saved, ['tibetan']);
    expect(user.saved, ['Pema']);
    expect(onboarding.submits, 1);
    // The account gets the language too.
    expect(http.requests, isNotEmpty);
    expect(landing(), (
      location: AppRoutes.groupEventPath('e1', source: 'onboarding'),
      message:
          "Welcome, Pema. Log in any time from Me to keep what you've done.",
    ));
  });

  testWidgets('from a link: no list, three steps, no way back from the first', (
    tester,
  ) async {
    await pumpWrapper(
      tester,
      link: const OnboardingEventLink(eventId: 'e2', language: 'zh'),
    );

    expect(find.byType(OnboardingScreenLiveEvents), findsNothing);
    expect(checkedLanguage(tester), 'zh');
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    expect(
      tester
          .widget<OnboardingProgressBar>(find.byType(OnboardingProgressBar))
          .totalSteps,
      3,
    );
    expect(container.read(onboardingEventLinkProvider), isNull);

    await next(tester);
    expect(checkedTraditions(), {'pali'});
    await next(tester);
    await tapText(tester, 'Skip');

    expect(spaces.joined, ['e2']);
    expect(user.saved, isEmpty);
    expect(landing(), (
      location: AppRoutes.groupEventPath('e2', source: 'onboarding'),
      message:
          "You've joined as a guest. Log in any time from Me to keep what "
          "you've done.",
    ));
  });

  testWidgets('Maybe later ends on Home without an event or a message', (
    tester,
  ) async {
    await pumpWrapper(tester);
    await tapText(tester, 'Maybe later');
    expect(checkedLanguage(tester), 'en');
    await next(tester);
    expect(checkedTraditions(), isEmpty);
    await tapText(tester, 'Theravada');
    await next(tester);
    await tapText(tester, 'Skip');

    expect(find.text('Home'), findsOneWidget);
    expect(spaces.joined, isEmpty);
    expect(traditions.saved, ['pali']);
    expect(landing(), isNull);
  });

  testWidgets('another link opened before onboarding is left for Home', (
    tester,
  ) async {
    await pumpWrapper(tester);
    final link = Uri.parse('https://webuddhist.com/open/reader/t1?segment=s1');
    container.read(linkKeptForAfterOnboardingProvider.notifier).state = link;
    await tapText(tester, 'Maybe later');
    await next(tester);
    await tapText(tester, 'Theravada');
    await next(tester);
    // Also when finishing takes a second try.
    onboarding.completes = false;
    await tapText(tester, 'Skip');
    onboarding.completes = true;
    await tapText(tester, 'Skip');

    expect(find.text('Home'), findsOneWidget);
    expect(landing(), isNull);
    expect(container.read(linkKeptForAfterOnboardingProvider), link);
  });

  testWidgets('without any events it starts on the language', (tester) async {
    events = () => const [];
    await pumpWrapper(tester);

    expect(find.byType(OnboardingScreenLanguage), findsOneWidget);
    expect(checkedLanguage(tester), 'en');
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    expect(
      tester
          .widget<OnboardingProgressBar>(find.byType(OnboardingProgressBar))
          .totalSteps,
      3,
    );
  });

  testWidgets('going back and picking the same event keeps the changes', (
    tester,
  ) async {
    await pumpWrapper(tester);
    await tapText(tester, 'Monlam');
    await tapText(tester, '中文');
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    await tapText(tester, 'Monlam');
    expect(checkedLanguage(tester), 'zh');

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await tapText(tester, 'Metta');
    expect(checkedLanguage(tester), 'bo');
    expect(checkedTraditions(), {'pali'});
  });

  group('a link that arrives late', () {
    testWidgets('is offered, and joining goes on with its event', (
      tester,
    ) async {
      await pumpWrapper(tester);
      await lateLink(tester, 'e2');

      expect(find.byType(OnboardingInviteSheet), findsOneWidget);
      expect(find.text('You were invited to this event'), findsOneWidget);
      await tapText(tester, 'Join');

      expect(find.byType(OnboardingInviteSheet), findsNothing);
      expect(find.byType(OnboardingScreenLanguage), findsOneWidget);
      expect(checkedTraditions(), {'pali'});
      expect(landing(), isNull);
    });

    testWidgets('can be passed over for another event', (tester) async {
      await pumpWrapper(tester);
      await lateLink(tester, 'e2');
      await tapText(tester, 'Choose another event');

      expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);
      expect(checkedTraditions(), isEmpty);
    });

    testWidgets('is not offered for the event already picked', (tester) async {
      await pumpWrapper(tester);
      await tapText(tester, 'Metta');
      await lateLink(tester, 'e2');

      expect(find.byType(OnboardingInviteSheet), findsNothing);
    });

    testWidgets('says so when its event is over or gone', (tester) async {
      spaces.details['old'] = Right(event('old', 'Old', endDay: 21));
      await pumpWrapper(tester);
      await lateLink(tester, 'old');
      expect(find.byType(OnboardingInviteSheet), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);

      await lateLink(tester, 'missing');
      expect(find.byType(OnboardingInviteSheet), findsNothing);
    });

    testWidgets('gives way to a newer one', (tester) async {
      await pumpWrapper(tester);
      await lateLink(tester, 'e2');
      await lateLink(tester, 'e1');

      expect(find.byType(OnboardingInviteSheet), findsOneWidget);
      await tapText(tester, 'Join');
      expect(find.byType(OnboardingInviteSheet), findsNothing);
      expect(checkedTraditions(), {'tibetan'});
    });

    testWidgets('can be joined while a newer one still loads', (tester) async {
      await pumpWrapper(tester);
      await lateLink(tester, 'e2');
      final hold = spaces.holds['e1'] = Completer<void>();
      await lateLink(tester, 'e1');
      await tapText(tester, 'Join');
      expect(checkedTraditions(), {'pali'});

      // It must not close a sheet that is not there: that closed onboarding.
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreenLanguage), findsOneWidget);
      expect(find.byType(OnboardingInviteSheet), findsNothing);
      expect(checkedTraditions(), {'pali'});
    });

    testWidgets('can be joined after a newer one could not be loaded', (
      tester,
    ) async {
      await pumpWrapper(tester);
      await lateLink(tester, 'e2');
      await lateLink(tester, 'missing');
      await tapText(tester, 'Join');

      expect(find.byType(OnboardingScreenLanguage), findsOneWidget);
      expect(checkedTraditions(), {'pali'});
    });

    testWidgets('during the last save opens on Home', (tester) async {
      await pumpWrapper(tester);
      await tapText(tester, 'Maybe later');
      await next(tester);
      await tapText(tester, 'Theravada');
      await next(tester);
      connectivity.hold = Completer<void>();
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await lateLink(tester, 'e2', settle: false);
      connectivity.hold!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Home'), findsOneWidget);
      expect(landing()?.location, contains('e2'));
      expect(landing()?.message, isNull);
    });
  });

  testWidgets('signing in to an onboarded account keeps the event', (
    tester,
  ) async {
    await pumpWrapper(tester);
    await tapText(tester, 'Metta');
    auth.become(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: true),
    );
    await tester.pump();

    expect(landing()?.location, contains('e2'));
    expect(landing()?.message, isNull);
  });

  testWidgets("Android's back goes back a page", (tester) async {
    await pumpWrapper(tester);
    await tapText(tester, 'Metta');
    expect(find.byType(OnboardingScreenLanguage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);
  });

  group('the event of the link onboarding opened from', () {
    testWidgets('waits on the language page while it loads', (tester) async {
      final hold = spaces.holds['e1'] = Completer<void>();
      await pumpWrapper(
        tester,
        link: const OnboardingEventLink(eventId: 'e1'),
        settle: false,
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );

      hold.complete();
      await tester.pumpAndSettle();
      expect(checkedLanguage(tester), 'bo');
    });

    testWidgets('over or gone: the others are listed, with a message', (
      tester,
    ) async {
      await pumpWrapper(
        tester,
        link: const OnboardingEventLink(eventId: 'missing'),
      );

      expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('that could not be loaded is tried again at the end', (
      tester,
    ) async {
      spaces.details['e1'] = const Left(NetworkFailure('offline'));
      await pumpWrapper(tester, link: const OnboardingEventLink(eventId: 'e1'));
      await next(tester);
      await tapText(tester, 'Theravada');
      await next(tester);

      spaces.details['e1'] = Right(monlam);
      await tapText(tester, 'Skip');

      expect(spaces.joined, ['e1']);
      expect(landing()?.location, contains('e1'));
    });
  });

  group('the last page', () {
    Future<void> toLastPage(WidgetTester tester) async {
      await pumpWrapper(tester);
      await tapText(tester, 'Monlam');
      await next(tester);
      await next(tester);
    }

    testWidgets('offline: the person stays, and can finish once back', (
      tester,
    ) async {
      await toLastPage(tester);
      connectivity.online = false;
      await tapText(tester, 'Skip');

      expect(find.byType(OnboardingScreenGuestName), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(spaces.joined, isEmpty);

      connectivity.online = true;
      await tapText(tester, 'Skip');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a language the account did not take keeps the person here', (
      tester,
    ) async {
      await toLastPage(tester);
      http.status = 500;
      await tapText(tester, 'Skip');
      expect(find.byType(OnboardingScreenGuestName), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(onboarding.submits, 0);

      http.status = 200;
      await tapText(tester, 'Skip');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a retry does not join or save again what was', (tester) async {
      await toLastPage(tester);
      onboarding.completes = false;
      await tapText(tester, 'Skip');
      expect(find.byType(OnboardingScreenGuestName), findsOneWidget);
      expect(landing(), isNull);

      onboarding.completes = true;
      await tapText(tester, 'Skip');
      expect(spaces.joined, ['e1']);
      expect(traditions.saved, ['tibetan']);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a name that cannot be saved keeps the person here', (
      tester,
    ) async {
      await toLastPage(tester);
      user.error = 'boom';
      await tester.enterText(find.byType(TextField), 'Pema');
      await tester.pump();
      await next(tester);

      expect(find.byType(OnboardingScreenGuestName), findsOneWidget);
      expect(find.text('Pema'), findsOneWidget);
      expect(onboarding.submits, 0);
    });

    testWidgets('a refused join still opens the event', (tester) async {
      await toLastPage(tester);
      spaces.joinResult = const Left(ServerFailure('down'));
      await tapText(tester, 'Skip');

      expect(find.text('Home'), findsOneWidget);
      expect(landing()?.message, "Couldn't join this event. Please try again.");
    });

    testWidgets('an event taken down meanwhile leads back to the list', (
      tester,
    ) async {
      await toLastPage(tester);
      spaces.joinResult = const Left(NotFoundFailure('gone'));
      await tapText(tester, 'Skip');

      expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);
      expect(onboarding.submits, 0);
    });

    testWidgets('no guest account to be had: into the app all the same', (
      tester,
    ) async {
      await toLastPage(tester);
      auth.guestFailure = const LoginFailure('no', LoginFailureReason.unknown);
      await tapText(tester, 'Skip');

      expect(auth.withoutAccount, 1);
      expect(spaces.joined, isEmpty);
      expect(landing()?.location, contains('e1'));
      expect(find.text('Home'), findsOneWidget);
    });
  });

  testWidgets('signing in from the first page drops the name step', (
    tester,
  ) async {
    await pumpWrapper(tester);
    auth.become(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: false),
    );
    await tester.pumpAndSettle();

    await tapText(tester, 'Monlam');
    await next(tester);
    await next(tester);

    expect(find.text('Home'), findsOneWidget);
    // They have an account: nothing to log in for.
    expect(landing()?.message, isNull);
  });
}
