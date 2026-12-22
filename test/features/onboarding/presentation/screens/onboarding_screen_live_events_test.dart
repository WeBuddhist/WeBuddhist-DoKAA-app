import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/application/event_join.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_events_provider.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_live_events.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/onboarding_analytics.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_progress_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;

import '../../../../core/analytics/recording_analytics_service.dart';
import '../../../reader/fakes/fake_local_storage.dart';

void main() {
  final live = GroupEvent(
    id: 'e1',
    groupId: 'g1',
    title: 'Kagyu Monlam',
    groupName: 'Sangha',
    startDate: DateTime.utc(2026, 12, 20),
    endDate: DateTime.utc(2026, 12, 30),
  );
  final soon = GroupEvent(
    id: 'e2',
    groupId: 'g2',
    title: 'Tara Puja',
    startDate: DateTime.utc(2027, 1, 4),
    endDate: DateTime.utc(2027, 1, 5),
  );

  late RecordingAnalyticsService analytics;
  late List<String> picked;
  late int laters;
  late int fetches;
  late DateTime clock;

  setUpAll(tz.initializeTimeZones);

  setUp(() {
    analytics = RecordingAnalyticsService();
    picked = [];
    laters = 0;
    fetches = 0;
    clock = DateTime.utc(2026, 12, 22, 10);
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required FutureOr<List<GroupEvent>> Function() events,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onboardingEventsProvider.overrideWith((ref) async {
            fetches++;
            return events();
          }),
          contentLanguageProvider.overrideWith(
            (ref) =>
                ContentLanguageNotifier(localStorageService: FakeLocalStorage()),
          ),
          onboardingAnalyticsProvider.overrideWithValue(
            OnboardingAnalytics(analytics),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: OnboardingScreenLiveEvents(
              onEventPicked: (event) => picked.add(event.id),
              onLater: () => laters++,
              now: () => clock,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists what is live, then what is coming up', (tester) async {
    await pumpScreen(tester, events: () => [soon, live]);

    expect(find.text('Ongoing Events:'), findsOneWidget);
    expect(find.text('Tap an event to join.'), findsOneWidget);
    expect(find.text('Coming up'), findsOneWidget);
    expect(find.textContaining('Live now'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Kagyu Monlam')).dy,
      lessThan(tester.getTopLeft(find.text('Coming up')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Coming up')).dy,
      lessThan(tester.getTopLeft(find.text('Tara Puja')).dy),
    );
    // The first of the counted pages, with nothing before it.
    expect(find.byType(OnboardingProgressBar), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    expect(find.textContaining('Log in', findRichText: true), findsWidgets);
  });

  testWidgets('tapping an event only picks it', (tester) async {
    await pumpScreen(tester, events: () => [live, soon]);

    await tester.tap(find.text('Tara Puja'));
    await tester.pumpAndSettle();

    expect(picked, ['e2']);
    expect(analytics.eventNames, [AnalyticsEvents.onboardingLiveEventSelected]);
    expect(analytics.events.single.properties, {
      'event_id': 'e2',
      'position': 1,
      'item_count': 2,
    });
  });

  testWidgets('with nothing live the page is about what is coming up', (
    tester,
  ) async {
    await pumpScreen(tester, events: () => [soon]);

    expect(find.text('Coming up'), findsOneWidget);
    expect(
      find.text('No events are live right now. Tap an event to be ready for it.'),
      findsOneWidget,
    );
    expect(find.text('Ongoing Events:'), findsNothing);
  });

  testWidgets('offline it can be tried again, and Maybe later still works', (
    tester,
  ) async {
    var online = false;
    await pumpScreen(
      tester,
      events:
          () => online ? [live] : throw const NetworkFailure('No connection'),
    );

    expect(find.text('Ongoing Events:'), findsOneWidget);
    expect(find.text('No connection'), findsOneWidget);
    await tester.tap(find.text('Maybe later'));
    expect(laters, 1);

    online = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Kagyu Monlam'), findsOneWidget);
  });

  testWidgets('an event over since it was drawn is not picked', (tester) async {
    await pumpScreen(tester, events: () => [live, soon]);

    clock = DateTime.utc(2026, 12, 31);
    await tester.tap(find.text('Kagyu Monlam'));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(find.text('Kagyu Monlam'), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(fetches, 2);
  });

  test('online and hybrid events are joined online, others without a format', () {
    GroupEvent withFormat(String? format) =>
        GroupEvent(id: 'e', groupId: 'g', eventFormat: format);

    expect(onboardingJoinsOnline(withFormat('online')), isTrue);
    expect(onboardingJoinsOnline(withFormat('hybrid')), isTrue);
    expect(onboardingJoinsOnline(withFormat('offline')), isFalse);
    expect(onboardingJoinsOnline(withFormat(null)), isFalse);
  });
}
