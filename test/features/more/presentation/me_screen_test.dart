import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_source.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/user_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_pecha/features/more/domain/repositories/user_stats_repository.dart';
import 'package:flutter_pecha/features/more/presentation/me_screen.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_days_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_uploads_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/use_case_providers.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_stats_provider.dart';
import 'package:flutter_pecha/features/more/presentation/providers/user_traditions_provider.dart';
import 'package:flutter_pecha/features/more/presentation/utils/me_analytics.dart';
import 'package:flutter_pecha/features/more/presentation/widgets/me_practice_section_skeleton.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import '../../../core/analytics/recording_analytics_service.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User extends StateNotifier<UserState> implements UserNotifier {
  _User(User? user) : super(UserState(user: user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The screen refreshes stats on open; this answers with no stats.
class _StatsRepository implements UserStatsRepositoryInterface {
  int statsRefreshes = 0;
  final days = _DaysSource();

  /// Holds the stats back until it completes.
  Completer<void>? statsGate;

  @override
  Future<Either<Failure, UserStats>> refreshUserStats() async {
    statsRefreshes++;
    await statsGate?.future;
    return Right(UserStats.empty);
  }

  @override
  ScreenCacheSource<PracticeDays> practiceDaysSource({required int year}) =>
      days;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DaysSource implements ScreenCacheSource<PracticeDays> {
  int refreshes = 0;

  @override
  Future<Either<Failure, PracticeDays>> refreshAnew() async {
    refreshes++;
    return const Right(PracticeDays.empty);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Traditions extends UserTraditionsNotifier {
  _Traditions(this._traditions);

  final List<UserTradition> _traditions;

  @override
  Future<List<UserTradition>> build() async => _traditions;
}

List<Override> _profileOverrides({
  Either<Failure, UserStats>? stats,
  FutureOr<Either<Failure, PracticeDays>> days = const Right(
    PracticeDays.empty,
  ),
  List<UserTradition> traditions = const [],
  _StatsRepository? repository,
}) => [
  userStatsRepositoryProvider.overrideWithValue(
    repository ?? _StatsRepository(),
  ),
  userStatsFutureProvider.overrideWith(
    () => ScreenCacheNotifier((ref, bind) => stats ?? Right(UserStats.empty)),
  ),
  practiceDaysProvider.overrideWith(
    () => AutoDisposeScreenCacheFamilyNotifier((ref, year, bind) => days),
  ),
  userTraditionsProvider.overrideWith(() => _Traditions(traditions)),
];

Future<void> _pumpMeScreen(
  WidgetTester tester, {
  required AuthState auth,
  User? user,
  List<Override>? profile,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _Auth(auth)),
        userProvider.overrideWith((ref) => _User(user)),
        ...profile ?? _profileOverrides(),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MeScreen(),
      ),
    ),
  );
  await tester.pump();
}

/// With routes for the pages the Me page pushes, and analytics recorded.
Future<void> _pumpRoutedMeScreen(
  WidgetTester tester,
  RecordingAnalyticsService analytics, {
  AuthState auth = const AuthState(isLoggedIn: true),
  _StatsRepository? repository,
  Future<void> Function()? settleUploads,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const MeScreen()),
      GoRoute(
        path: '/home/settings',
        builder: (_, _) => const Text('settings page'),
      ),
      GoRoute(
        path: AppRoutes.myPrayerRequests,
        builder: (_, _) => const Text('prayer requests page'),
      ),
      GoRoute(
        path: AppRoutes.profile,
        builder: (_, _) => const Text('edit profile page'),
      ),
      GoRoute(path: AppRoutes.mala, builder: (_, _) => const Text('mala page')),
      GoRoute(
        path: AppRoutes.timers,
        builder: (_, _) => const Text('timers page'),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        analyticsServiceProvider.overrideWithValue(analytics),
        authProvider.overrideWith((ref) => _Auth(auth)),
        userProvider.overrideWith(
          (ref) => _User(const User(id: 'me', username: 'tenzin')),
        ),
        ..._profileOverrides(repository: repository),
        settlePracticeUploadsProvider.overrideWithValue(
          settleUploads ?? () async {},
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pump();
}

Finder _appBarText(String text) =>
    find.descendant(of: find.byType(AppBar), matching: find.text(text));

void main() {
  const signedIn = AuthState(isLoggedIn: true);

  testWidgets('app bar shows the username when signed in', (tester) async {
    await _pumpMeScreen(
      tester,
      auth: signedIn,
      user: const User(
        id: 'me',
        displayName: 'Tenzin Dolma',
        username: 'tenzin',
        email: 'tenzin@example.com',
      ),
    );

    expect(_appBarText('tenzin'), findsOneWidget);
    expect(_appBarText('Me'), findsNothing);
    expect(find.text('tenzin@example.com'), findsNothing);
  });

  testWidgets('app bar shows "Me" when the user has no username', (
    tester,
  ) async {
    await _pumpMeScreen(
      tester,
      auth: signedIn,
      user: const User(id: 'me', displayName: 'Tenzin Dolma', username: '  '),
    );

    expect(_appBarText('Me'), findsOneWidget);
  });

  testWidgets('app bar shows "Me" for guests', (tester) async {
    await _pumpMeScreen(
      tester,
      auth: const AuthState(isLoggedIn: true, isGuest: true),
      user: const User(id: 'me', username: 'tenzin'),
    );

    expect(_appBarText('Me'), findsOneWidget);
    expect(_appBarText('tenzin'), findsNothing);
  });

  testWidgets('a guest account can log in from here', (tester) async {
    final analytics = RecordingAnalyticsService();
    await _pumpRoutedMeScreen(
      tester,
      analytics,
      auth: const AuthState(isLoggedIn: true, isGuestAccount: true),
    );

    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();

    final drawer = tester.widget<LoginDrawer>(find.byType(LoginDrawer));
    expect(drawer.feature, 'me_log_in');
    expect(analytics.events.first.name, AnalyticsEvents.meItemTapped);
    expect(analytics.events.first.properties, {'item': 'log_in'});
  });

  testWidgets('a full account has no Log in', (tester) async {
    await _pumpRoutedMeScreen(tester, RecordingAnalyticsService());

    expect(find.text('Log in'), findsNothing);
  });

  testWidgets('the gear lines up with the edge of the page', (tester) async {
    await _pumpRoutedMeScreen(tester, RecordingAnalyticsService());

    final page = tester.getRect(find.byType(MeScreen));
    final gear = tester.getRect(find.byIcon(AppAssets.settings));
    expect(page.right - gear.right, 20);
  });

  testWidgets('tapping settings is tracked and still opens it', (tester) async {
    final analytics = RecordingAnalyticsService();
    await _pumpRoutedMeScreen(tester, analytics);

    await tester.tap(find.byIcon(AppAssets.settings));
    await tester.pumpAndSettle();

    expect(find.text('settings page'), findsOneWidget);
    expect(analytics.eventNames, [AnalyticsEvents.meItemTapped]);
    expect(analytics.events.single.properties, {'item': 'settings'});
  });

  testWidgets('tapping the pencil is tracked and opens Edit profile', (
    tester,
  ) async {
    final analytics = RecordingAnalyticsService();
    await _pumpRoutedMeScreen(tester, analytics);

    await tester.tap(find.byIcon(AppAssets.pencilSimple));
    await tester.pumpAndSettle();

    expect(find.text('edit profile page'), findsOneWidget);
    expect(analytics.events.single.properties, {'item': 'edit_profile'});
  });

  testWidgets('tapping prayer requests is tracked and still opens it', (
    tester,
  ) async {
    final analytics = RecordingAnalyticsService();
    await _pumpRoutedMeScreen(tester, analytics);

    await tester.ensureVisible(find.text('My prayer requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My prayer requests'));
    await tester.pumpAndSettle();

    expect(find.text('prayer requests page'), findsOneWidget);
    expect(analytics.events.single.properties, {'item': 'prayer_requests'});
  });

  for (final (row, page) in [
    ('Count mantras on a mala', 'mala page'),
    ('Time a meditation', 'timers page'),
  ]) {
    testWidgets('coming back from the $page refreshes once it is uploaded', (
      tester,
    ) async {
      final repository = _StatsRepository();
      final uploaded = Completer<void>();
      await _pumpRoutedMeScreen(
        tester,
        RecordingAnalyticsService(),
        repository: repository,
        settleUploads: () => uploaded.future,
      );
      final onOpen = repository.statsRefreshes;
      final daysOnOpen = repository.days.refreshes;

      await tester.ensureVisible(find.text(row));
      await tester.tap(find.text(row));
      await tester.pumpAndSettle();
      expect(find.text(page), findsOneWidget);

      GoRouter.of(tester.element(find.text(page))).pop();
      await tester.pumpAndSettle();
      // Read now, the stats would still miss this practice.
      expect(repository.statsRefreshes, onOpen);

      uploaded.complete();
      await tester.pumpAndSettle();
      expect(repository.statsRefreshes, onOpen + 1);
      expect(repository.days.refreshes, daysOnOpen + 1);
    });
  }

  testWidgets('on open, the days are asked for after the stats', (
    tester,
  ) async {
    // Asking for the stats records today on the server.
    final repository = _StatsRepository()..statsGate = Completer<void>();
    await _pumpRoutedMeScreen(
      tester,
      RecordingAnalyticsService(),
      repository: repository,
    );
    expect(repository.statsRefreshes, 1);
    expect(repository.days.refreshes, 0);

    repository.statsGate!.complete();
    await tester.pump();
    expect(repository.days.refreshes, 1);
  });

  testWidgets('coming back from a list refreshes its count', (tester) async {
    final repository = _StatsRepository();
    await _pumpRoutedMeScreen(
      tester,
      RecordingAnalyticsService(),
      repository: repository,
    );
    final onOpen = repository.statsRefreshes;

    await tester.ensureVisible(find.text('My prayer requests'));
    await tester.tap(find.text('My prayer requests'));
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.text('prayer requests page'))).pop();
    await tester.pumpAndSettle();

    expect(repository.statsRefreshes, onOpen + 1);
  });

  testWidgets('known stats show while the practice days still load', (
    tester,
  ) async {
    await _pumpMeScreen(
      tester,
      auth: signedIn,
      user: const User(id: 'me', displayName: 'Tenzin Dolma'),
      profile: _profileOverrides(
        stats: const Right(
          UserStats(
            streak: StreakStats(current: 5, highest: 21, week: []),
            totalTimer: 0,
            totalAccumulated: 78948,
            totalPracticeDays: 0,
            activeDays: 166,
          ),
        ),
        days: Completer<Either<Failure, PracticeDays>>().future,
      ),
    );

    expect(find.text('5-day streak'), findsOneWidget);
    expect(find.text('78,948'), findsOneWidget);
    expect(find.byType(MePracticeSectionSkeleton), findsNothing);
  });

  testWidgets('shows the user\'s traditions under the name', (tester) async {
    await _pumpMeScreen(
      tester,
      auth: signedIn,
      user: const User(id: 'me', displayName: 'Tenzin Dolma'),
      profile: _profileOverrides(
        traditions: const [
          UserTradition(id: 't', traditionCode: 'x!', traditionName: 'Kagyu'),
        ],
      ),
    );
    await tester.pump();

    expect(find.text('Kagyu'), findsOneWidget);
  });

  testWidgets('stats that could not be loaded are not shown as zeros', (
    tester,
  ) async {
    await _pumpMeScreen(
      tester,
      auth: signedIn,
      user: const User(id: 'me', displayName: 'Tenzin Dolma'),
      profile: _profileOverrides(stats: const Left(NetworkFailure('offline'))),
    );

    expect(find.textContaining('day streak'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('My prayer requests'), findsOneWidget);
  });

  test('every Me item sends its name, and nothing else', () {
    const expected = {
      MeItem.logIn: 'log_in',
      MeItem.streak: 'streak',
      MeItem.practiceDays: 'practice_days',
      MeItem.accumulation: 'accumulation',
      MeItem.prayerRequests: 'prayer_requests',
      MeItem.settings: 'settings',
      MeItem.editProfile: 'edit_profile',
      MeItem.myPractice: 'my_practice',
      MeItem.startMala: 'start_mala',
      MeItem.startTimer: 'start_timer',
      MeItem.mySpaces: 'my_spaces',
      MeItem.bookmarks: 'bookmarks',
      MeItem.meditationTime: 'meditation_time',
      MeItem.recitations: 'recitations',
      MeItem.findEvent: 'find_event',
    };
    expect(expected.keys, containsAll(MeItem.values));

    expected.forEach((item, name) {
      final analytics = RecordingAnalyticsService();
      MeAnalytics(analytics).itemTapped(item);

      expect(analytics.eventNames, [AnalyticsEvents.meItemTapped]);
      expect(analytics.events.single.properties, {'item': name});
    });
  });
}
