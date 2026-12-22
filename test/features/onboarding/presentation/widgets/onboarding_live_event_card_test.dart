import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/presentation/widgets/onboarding_live_event_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(initializeDateFormatting);

  Future<void> pumpCard(
    WidgetTester tester,
    GroupEvent event, {
    bool isLive = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: OnboardingLiveEventCard(
            event: event,
            title: event.title,
            isLive: isLive,
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the space, title, dates with Live now, and where', (
    tester,
  ) async {
    await pumpCard(
      tester,
      GroupEvent(
        id: 'e1',
        groupId: 'g1',
        title: 'International Tipitaka Chanting',
        groupName: 'ITCC Bodhgaya',
        startDate: DateTime(2026, 12, 2, 7),
        endDate: DateTime(2026, 12, 13, 17),
        eventFormat: 'hybrid',
        location: const GroupEventLocation(
          id: 'l1',
          groupId: 'g1',
          name: 'Bodhgaya',
        ),
      ),
    );

    expect(find.text('ITCC Bodhgaya'), findsOneWidget);
    expect(find.text('International Tipitaka Chanting'), findsOneWidget);
    expect(find.text('2 – 13 Dec · Live now'), findsOneWidget);
    expect(find.text('Bodhgaya'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
  });

  testWidgets('an online-only event has no place chip', (tester) async {
    await pumpCard(
      tester,
      const GroupEvent(
        id: 'e1',
        groupId: 'g1',
        title: 'Metta',
        eventFormat: 'online',
        location: GroupEventLocation(id: 'l1', groupId: 'g1', name: 'Delhi'),
      ),
    );

    expect(find.text('Delhi'), findsNothing);
    expect(find.text('Online'), findsOneWidget);
  });

  testWidgets('one coming up shows its dates alone', (tester) async {
    await pumpCard(
      tester,
      GroupEvent(
        id: 'e1',
        groupId: 'g1',
        title: 'Puja',
        startDate: DateTime(2026, 12, 25),
        endDate: DateTime(2026, 12, 26),
      ),
      isLive: false,
    );

    expect(find.text('25 – 26 Dec'), findsOneWidget);
    expect(find.textContaining('Live now'), findsNothing);
  });

  group('formatDates', () {
    Future<String?> datesFor(WidgetTester tester, GroupEvent event) async {
      String? label;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          home: Builder(
            builder: (context) {
              label = OnboardingLiveEventCard.formatDates(context, event);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return label;
    }

    testWidgets('across months and years, and a single day', (tester) async {
      expect(
        await datesFor(
          tester,
          GroupEvent(
            id: 'e',
            groupId: 'g',
            startDate: DateTime(2026, 11, 20),
            endDate: DateTime(2026, 12, 10),
          ),
        ),
        '20 Nov – 10 Dec',
      );
      expect(
        await datesFor(
          tester,
          GroupEvent(
            id: 'e',
            groupId: 'g',
            startDate: DateTime(2026, 12, 28),
            endDate: DateTime(2027, 1, 3),
          ),
        ),
        '28 Dec 2026 – 3 Jan 2027',
      );
      expect(
        await datesFor(
          tester,
          GroupEvent(
            id: 'e',
            groupId: 'g',
            startDate: DateTime(2026, 12, 5, 9),
            endDate: DateTime(2026, 12, 5, 17),
          ),
        ),
        '5 Dec',
      );
    });

    testWidgets('a repeating event shows its current session', (tester) async {
      expect(
        await datesFor(
          tester,
          GroupEvent(
            id: 'e',
            groupId: 'g',
            isRecurring: true,
            startDate: DateTime(2026, 1, 3),
            endDate: DateTime(2027, 1, 3),
            occurrenceDate: DateTime(2026, 12, 5, 6),
          ),
        ),
        '5 Dec',
      );
    });
  });
}
