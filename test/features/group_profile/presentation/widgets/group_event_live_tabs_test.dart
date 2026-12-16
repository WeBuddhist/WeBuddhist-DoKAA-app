import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_source.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/widgets/live_indicators.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_live_utils.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/group_chat/data/datasource/group_chat_first_pages.dart';
import 'package:flutter_pecha/features/group_chat/data/datasource/group_chat_remote_datasource.dart';
import 'package:flutter_pecha/features/group_chat/data/models/chat_message_dto.dart';
import 'package:flutter_pecha/features/group_chat/domain/prayer_requests_filter.dart';
import 'package:flutter_pecha/features/group_chat/domain/prayer_room_scope.dart';
import 'package:flutter_pecha/features/group_chat/presentation/providers/group_chat_providers.dart';
import 'package:flutter_pecha/features/group_chat/presentation/providers/prayer_requests_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_tabs.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_toggles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A request list that holds whatever state it is given.
class _List extends StateNotifier<PrayerRequestsState>
    implements PrayerRequestsNotifier {
  _List(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Stored first pages: [newest] under the room's first filter.
class _Pages implements GroupChatFirstPages {
  _Pages(this.newest);

  final List<ChatMessageDTO> newest;

  @override
  ScreenCacheSource<PrayerRoomSnapshot> prayerRoom(
    PrayerRoomScope scope, {
    required PrayerRequestsFilter filter,
    required String translationLanguage,
    required int limit,
  }) {
    return _Stored(
      filter == PrayerRequestsFilter.initial
          ? PrayerRoomSnapshot(
            roomId: 'r1',
            page: ChatMessagesPage(
              messages: newest,
              skip: 0,
              limit: limit,
              total: newest.length,
            ),
          )
          : null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stored implements ScreenCacheSource<PrayerRoomSnapshot> {
  _Stored(this.snapshot);

  final PrayerRoomSnapshot? snapshot;

  @override
  PrayerRoomSnapshot? read() => snapshot;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ChatMessageDTO _request(
  String id,
  String name,
  String body, {
  String createdAt = '2026-12-14T10:00:00+00:00',
}) {
  return ChatMessageDTO(
    id: id,
    roomId: 'r1',
    senderId: 'u-$id',
    senderEmail: '$id@example.com',
    senderName: name,
    body: body,
    createdAt: createdAt,
    messageType: ChatMessageDTO.typePrayer,
  );
}

Widget _page(ProviderContainer container, Widget child) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

Widget _app(Widget child, {AuthState? auth}) => ProviderScope(
  overrides: [
    if (auth != null) authProvider.overrideWith((ref) => _Auth(auth)),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(appBar: AppBar(), body: child),
  ),
);

void main() {
  Widget panel() => GroupEventPrayerPanel(
    eventId: 'e1',
    count: 12,
    belowLabel: 'Plans',
    belowHint: 'Swipe down for the plan days',
    below: const Center(child: Text('Day 3 plan')),
  );

  const signedOut = AuthState(isLoggedIn: false);
  final closedCard = find.byKey(GroupEventPrayerPanel.closedCardKey);

  testWidgets('opens on prayer requests, with the way to the plan named', (
    tester,
  ) async {
    await tester.pumpWidget(_app(panel(), auth: signedOut));

    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);
    expect(find.text('Swipe down for the plan days'), findsOneWidget);
    expect(find.text('Plans'), findsOneWidget);
    expect(find.textContaining('12', findRichText: true), findsOneWidget);
    // The plan stays mounted under the panel, out of sight.
    expect(find.text('Day 3 plan'), findsNothing);
    expect(find.text('Day 3 plan', skipOffstage: false), findsOneWidget);
    expect(closedCard, findsNothing);
  });

  testWidgets('the Plans button closes it; the card opens it again', (
    tester,
  ) async {
    await tester.pumpWidget(_app(panel(), auth: signedOut));

    await tester.tap(find.text('Plans'));
    await tester.pump();

    expect(find.text('Day 3 plan'), findsOneWidget);
    expect(find.byType(GroupEventPrayerRequestsTab), findsNothing);
    expect(closedCard, findsOneWidget);
    // The card sits on top, the plan under it.
    expect(
      tester.getRect(closedCard).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('Day 3 plan')).top),
    );

    await tester.tap(closedCard);
    await tester.pump();

    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);
    expect(find.text('Day 3 plan'), findsNothing);
  });

  testWidgets('a swipe down on its top closes it; a short pull does not', (
    tester,
  ) async {
    await tester.pumpWidget(_app(panel(), auth: signedOut));
    final header = find.byKey(GroupEventPrayerPanel.headerKey);

    await tester.timedDrag(
      header,
      const Offset(0, 20),
      const Duration(milliseconds: 800),
    );
    await tester.pump();
    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);

    await tester.drag(header, const Offset(0, 120));
    await tester.pump();
    expect(find.text('Day 3 plan'), findsOneWidget);
    expect(closedCard, findsOneWidget);
  });

  testWidgets('a drag in the requests below the top does not close it', (
    tester,
  ) async {
    await tester.pumpWidget(_app(panel(), auth: signedOut));

    await tester.drag(
      find.byType(GroupEventPrayerRequestsTab),
      const Offset(0, 200),
    );
    await tester.pump();
    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);
  });

  testWidgets('closed stays closed for the next event page', (tester) async {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => _Auth(signedOut))],
    );
    addTearDown(container.dispose);
    Widget page() => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: panel()),
      ),
    );

    await tester.pumpWidget(page());
    await tester.tap(find.text('Plans'));
    await tester.pump();

    // Another event page, later in the same run.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    expect(closedCard, findsOneWidget);
    expect(find.byType(GroupEventPrayerRequestsTab), findsNothing);
  });

  testWidgets('the count follows requests added or deleted', (tester) async {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => _Auth(signedOut))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(_page(container, panel()));
    expect(find.textContaining('12', findRichText: true), findsOneWidget);

    // What the request list publishes once someone adds one.
    container
        .read(prayerRequestCountProvider(const PrayerRoomScope.event('e1'))
            .notifier)
        .state = 13;
    await tester.pump();
    expect(find.textContaining('13', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Plans'));
    await tester.pump();
    expect(
      find.descendant(
        of: closedCard,
        matching: find.textContaining('13', findRichText: true),
      ),
      findsOneWidget,
    );
  });

  // The stored newest page holds a request from 14 Dec.
  for (final (name, sort, listedAt, shown, hidden) in [
    (
      'newest first',
      PrayerSort.newest,
      '2026-12-10T10:00:00+00:00',
      'In the list now',
      'Stored earlier',
    ),
    (
      'sorted some other way',
      PrayerSort.mostPrayed,
      '2026-12-10T10:00:00+00:00',
      'Stored earlier',
      'In the list now',
    ),
    (
      'sorted some other way, with one just added',
      PrayerSort.mostPrayed,
      '2026-12-16T15:00:00+00:00',
      'In the list now',
      'Stored earlier',
    ),
  ]) {
    testWidgets('the closed card shows the newest request, list $name', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(
            (ref) => _Auth(const AuthState(isLoggedIn: true)),
          ),
          prayerRequestsProvider.overrideWith(
            (ref, scope) => _List(
              PrayerRequestsState(
                requests: [
                  _request(
                    'a',
                    'Pema',
                    'In the list now',
                    createdAt: listedAt,
                  ),
                ],
                filter: PrayerRequestsFilter.initial.withSort(sort),
                hasLoaded: true,
              ),
            ),
          ),
          groupChatFirstPagesProvider.overrideWithValue(
            _Pages([_request('b', 'Dolma', 'Stored earlier')]),
          ),
          prayerTranslationLanguageProvider.overrideWithValue('EN'),
        ],
      );
      addTearDown(container.dispose);
      // Closed before the page builds, so the list itself never shows.
      container.read(eventPrayerPanelOpenProvider.notifier).setOpen(false);

      await tester.pumpWidget(_page(container, panel()));

      expect(closedCard, findsOneWidget);
      expect(find.textContaining(shown, findRichText: true), findsOneWidget);
      expect(find.textContaining(hidden, findRichText: true), findsNothing);
    });
  }

  testWidgets('the requests come back where they were left', (tester) async {
    await tester.pumpWidget(_app(panel(), auth: signedOut));

    // The list scrolled 640 down, as its own scroll view reports it.
    final inList = tester.element(find.text('Sign in'));
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        pixels: 640,
        viewportDimension: 400,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1,
      ),
      context: inList,
      scrollDelta: 40,
    ).dispatch(inList);

    await tester.tap(find.text('Plans'));
    await tester.pump();
    await tester.tap(closedCard);
    await tester.pump();

    expect(
      tester
          .widget<GroupEventPrayerRequestsTab>(
            find.byType(GroupEventPrayerRequestsTab),
          )
          .initialScrollOffset,
      640,
    );
  });

  for (final (name, auth) in [
    ('signed out', const AuthState(isLoggedIn: false)),
    (
      'a guest without an account',
      const AuthState(isLoggedIn: true, isGuest: true),
    ),
  ]) {
    testWidgets('invites $name to sign in instead of listing requests', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const GroupEventPrayerRequestsTab(eventId: 'e1'), auth: auth),
      );
      expect(
        find.text('Sign in to add blessing requests and pray for others.'),
        findsOneWidget,
      );
      expect(find.text('Sign in'), findsOneWidget);
    });
  }

  testWidgets('the language menu marks the languages streaming live', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.topRight,
          child: GroupEventLanguageDropdown(
            language: 'en',
            languages: const ['en', 'bo', 'zh'],
            liveLanguages: const {'bo', 'zh'},
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.byType(LiveDot), findsNothing);

    await tester.tap(find.byType(GroupEventLanguageDropdown));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(LiveDot), findsNWidgets(2));

    // The dot comes before the language's name, as in the design.
    final zh = find.text(GroupEventLiveUtils.menuLabel('zh'));
    final zhDot = find.descendant(
      of: find.ancestor(of: zh, matching: find.byType(Row)).first,
      matching: find.byType(LiveDot),
    );
    expect(
      tester.getTopRight(zhDot).dx,
      lessThanOrEqualTo(tester.getTopLeft(zh).dx),
    );
  });
}
