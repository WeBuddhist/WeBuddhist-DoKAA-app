import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/app_routes.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/domain/repositories/group_profile_repository.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/application/event_tradition_service.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/onboarding_provider.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/data/datasource/onboarding_remote_datasource.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_pecha/features/onboarding/domain/entities/onboarding_preferences.dart'
    show OnboardingPreferences;
import 'package:flutter_pecha/features/onboarding/domain/repositories/onboarding_repository.dart';
import 'package:flutter_pecha/features/onboarding/domain/usecases/onboarding_usecases.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_live_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_steps_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_wrapper.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/analytics/recording_analytics_service.dart';

class _OnboardingRepository extends Fake implements OnboardingRepository {
  @override
  Future<Either<Failure, OnboardingPreferences?>> getPreferences() async =>
      const Right(null);

  @override
  Future<Either<Failure, OnboardingPreferences>> savePreferences(
    OnboardingPreferences preferences,
  ) async => Right(preferences);

  @override
  Future<Either<Failure, void>> completeOnboarding() async => const Right(null);
}

class _TraditionDatasource extends OnboardingRemoteDatasource {
  _TraditionDatasource() : super(dio: Dio());

  @override
  Future<List<TraditionPath>> fetchTraditionOnboardingPaths({
    required String language,
  }) async => const [
    TraditionPath(code: 'pali', title: 'Theravada', description: ''),
  ];

  @override
  Future<void> saveUserTradition(SaveTraditionRequest request) async {}
}

class _GroupProfileRepository extends Fake
    implements GroupProfileRepositoryInterface {
  final joined = <String>[];

  @override
  Future<Either<Failure, void>> joinGroupEvent(
    String eventId, {
    GroupEventParticipationType? participationType,
  }) async {
    joined.add(eventId);
    return const Right(null);
  }
}

/// Records which events' traditions were saved; answers with [result].
class _EventTraditionService extends EventTraditionService {
  _EventTraditionService(this.log, {this.result = true})
    : super(onboarding: OnboardingRemoteDatasource(dio: Dio()));

  final List<String> log;
  final bool result;

  @override
  Future<bool> saveEventTradition(GroupEvent event) async {
    log.add('tradition:${event.traditionCode}');
    return result;
  }
}

void main() {
  const live = [
    GroupEvent(
      id: 'e1',
      groupId: 'space-pali',
      title: 'Act of kindness',
      traditionCode: 'pali',
      eventFormat: 'hybrid',
    ),
  ];

  late List<String> log;
  late _GroupProfileRepository groups;
  late ProviderContainer container;

  setUp(() {
    log = [];
    groups = _GroupProfileRepository();
  });

  Future<void> pumpWrapper(
    WidgetTester tester, {
    required List<GroupEvent> Function() liveEvents,
    bool traditionSaves = true,
  }) async {
    final onboardingRepository = _OnboardingRepository();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const OnboardingWrapper()),
        GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('Home')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Welcome stands in for Language, the page before the live events
          // slot: the earlier pages need app services.
          onboardingStepsProvider.overrideWith(
            (ref, hasLiveEvents) => [
              OnboardingStep.welcome,
              if (hasLiveEvents) OnboardingStep.liveEvents,
              OnboardingStep.tradition,
            ],
          ),
          onboardingProvider.overrideWith(
            (ref) => OnboardingNotifier(
              loadSavedPreferencesUseCase: LoadSavedPreferencesUseCase(
                onboardingRepository,
              ),
              saveOnboardingPreferencesUseCase:
                  SaveOnboardingPreferencesUseCase(onboardingRepository),
              completeOnboardingUseCase: CompleteOnboardingUseCase(
                onboardingRepository,
              ),
              clearOnboardingPreferencesUseCase:
                  ClearOnboardingPreferencesUseCase(onboardingRepository),
              analytics: OnboardingAnalytics(RecordingAnalyticsService()),
            ),
          ),
          onboardingAnalyticsProvider.overrideWithValue(
            OnboardingAnalytics(RecordingAnalyticsService()),
          ),
          traditionSelectionProvider.overrideWith(
            (ref) => TraditionSelectionNotifier(
              remoteDatasource: _TraditionDatasource(),
              language: 'en',
            ),
          ),
          onboardingLiveEventsProvider.overrideWith((ref) async {
            log.add('fetch');
            return liveEvents();
          }),
          groupProfileRepositoryProvider.overrideWithValue(groups),
          eventTraditionServiceProvider.overrideWithValue(
            _EventTraditionService(log, result: traditionSaves),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    container = ProviderScope.containerOf(
      tester.element(find.byType(OnboardingWrapper)),
    );
  }

  Future<void> continueFromWelcome(WidgetTester tester) async {
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
  }

  testWidgets('loads live events when onboarding opens, before Tradition', (
    tester,
  ) async {
    await pumpWrapper(tester, liveEvents: () => live);

    expect(log, ['fetch']);

    await continueFromWelcome(tester);

    expect(find.byType(OnboardingScreenLiveEvents), findsOneWidget);
    expect(find.text('Act of kindness'), findsOneWidget);
    expect(find.byType(OnboardingScreenTradition), findsNothing);
  });

  testWidgets(
    'picking an event saves its space tradition and skips Tradition',
    (tester) async {
      await pumpWrapper(tester, liveEvents: () => live);
      await continueFromWelcome(tester);

      await tester.tap(find.text('Act of kindness'));
      await tester.pumpAndSettle();

      expect(groups.joined, ['e1']);
      expect(log, contains('tradition:pali'));
      expect(container.read(pendingOnboardingEventProvider), (
        eventId: 'e1',
        practiceOnline: true,
      ));
      expect(find.text('Home'), findsOneWidget);
    },
  );

  testWidgets('a failed tradition save still opens the event', (tester) async {
    await pumpWrapper(tester, liveEvents: () => live, traditionSaves: false);
    await continueFromWelcome(tester);

    await tester.tap(find.text('Act of kindness'));
    await tester.pumpAndSettle();

    expect(log, contains('tradition:pali'));
    expect(container.read(pendingOnboardingEventProvider), (
      eventId: 'e1',
      practiceOnline: true,
    ));
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Maybe later goes on to Tradition, whose Continue opens Home', (tester) async {
    await pumpWrapper(tester, liveEvents: () => live);
    await continueFromWelcome(tester);

    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreenTradition), findsOneWidget);
    expect(log, isNot(contains(startsWith('tradition:'))));

    await tester.tap(find.text('Theravada'));
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('with nothing live it goes straight to Tradition', (
    tester,
  ) async {
    await pumpWrapper(tester, liveEvents: () => const []);

    await continueFromWelcome(tester);

    expect(find.byType(OnboardingScreenLiveEvents), findsNothing);
    expect(find.byType(OnboardingScreenTradition), findsOneWidget);
  });
}
