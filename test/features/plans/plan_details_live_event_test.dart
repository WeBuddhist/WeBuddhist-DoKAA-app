import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_pecha/core/analytics/analytics_service.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/app_open_analytics.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_event_live_watch_store.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_player.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_tabs.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_live_toggles.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_not_started_card.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_replays_menu.dart';
import 'package:flutter_pecha/features/home/presentation/providers/series_enrollment_provider.dart';
import 'package:flutter_pecha/features/home/presentation/providers/series_provider.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_days_model.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_video_model.dart';
import 'package:flutter_pecha/features/plans/data/models/response/user_plan_day_detail_response.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_plans_model.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_subtasks_dto.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_tasks_dto.dart';
import 'package:flutter_pecha/features/plans/presentation/providers/plan_days_providers.dart';
import 'package:flutter_pecha/features/plans/presentation/providers/user_plans_provider.dart';
import 'package:flutter_pecha/features/plans/presentation/screens/plan_text_screen.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_cover_image.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_embedded_host.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_track/activity_list.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_track/missed_days_badge.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_track/plan_details.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:intl/intl.dart';

import '../group_profile/presentation/widgets/fake_in_app_webview_platform.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';

class _FakeAnalyticsService implements AnalyticsService {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> identify({
    required String userId,
    Map<String, Object?>? properties,
  }) async {}

  @override
  Future<void> reset() async {}

  @override
  Future<void> track(String event, {Map<String, Object?>? properties}) async {}

  @override
  Future<void> setSuperProperties(Map<String, Object?> properties) async {}

  @override
  List<NavigatorObserver> get routeObservers => [NavigatorObserver()];
}

class _FakeAppOpenStore implements AppOpenStore {
  @override
  Future<String?> getString(String key) async => null;

  @override
  Future<bool?> getBool(String key) async => null;

  @override
  Future<void> setString(String key, String value) async {}

  @override
  Future<void> setBool(String key, bool value) async {}

  @override
  Future<void> remove(String key) async {}
}

class _FakeStorage implements LocalStorageService {
  @override
  Future<void> setUserData(Map<String, dynamic> userData) async {}

  @override
  Future<Map<String, dynamic>?> getUserData() async => null;

  @override
  Future<void> clearUserData() async {}

  @override
  Future<T?> get<T>(String key) async => null;

  @override
  Future<bool> set<T>(String key, T value) async => true;

  @override
  Future<bool> remove(String key) async => true;

  @override
  Future<bool> clear() async => true;

  @override
  Future<bool> containsKey(String key) async => false;
}

UserPlansModel _makePlan() => UserPlansModel(
  id: 'plan-1',
  title: 'Green Tara',
  description: 'Test plan',
  language: 'en',
  difficultyLevel: null,
  startedAt: DateTime.now(),
  totalDays: 21,
  tags: null,
);

const _liveVideoId = 'BNDTusn8TO8';
const _session1Id = 'aaaaaaaaaaa';
const _session2Id = 'bbbbbbbbbbb';

/// An event whose stream is on, with its chat (so the prayer chip renders).
GroupEvent _liveEvent() => GroupEvent(
  id: 'event-1',
  groupId: 'group-1',
  chatEnabled: true,
  youtube: const [
    GroupEventLink(
      id: 'y1',
      type: 'youtube',
      url: 'https://youtu.be/$_liveVideoId',
      label: 'live',
    ),
  ],
);

PlanVideoModel _video(String id, String videoId, int order) => PlanVideoModel(
  id: id,
  url: 'https://youtu.be/$videoId',
  videoId: videoId,
  displayOrder: order,
);

UserPlanDayDetailResponse _makeDay({
  List<PlanVideoModel> videos = const [],
  bool taskCompleted = false,
  bool withAccumulationTask = false,
}) => UserPlanDayDetailResponse(
  id: 'day-1',
  dayNumber: 1,
  videos: videos,
  tasks: [
    UserTasksDto(
      id: 'task-1',
      title: 'Tara of the day',
      estimatedTime: null,
      displayOrder: 1,
      isCompleted: taskCompleted,
      subTasks: [
        UserSubtasksDto(
          id: 'sub-1',
          isCompleted: taskCompleted,
          contentType: 'TEXT',
          content: 'Green Tara is the swift protector.',
        ),
      ],
    ),
    if (withAccumulationTask)
      UserTasksDto(
        id: 'task-2',
        title: 'Tara Sadhana',
        estimatedTime: null,
        displayOrder: 2,
        isCompleted: false,
        subTasks: [
          UserSubtasksDto(
            id: 'sub-2',
            isCompleted: false,
            contentType: 'GROUP_ACCUMULATION',
            content: '',
            referenceId: 'accumulator-1',
          ),
        ],
      ),
  ],
  isCompleted: false,
);

Future<void> _pumpLiveEventDetails(
  WidgetTester tester, {
  bool streamKnownAbsent = false,
  bool showLiveStream = true,
  Completer<Either<Failure, GroupEvent>>? stream,
  // Answers every fetch, including the retries a started event makes.
  Future<Either<Failure, GroupEvent>> Function()? fetch,
  // Null opens the same plan outside any event.
  String? eventId = 'event-1',
  // Started today by default, so no missed-days badge crowds the narrow row.
  DateTime? startDate,
  Map<int, bool> completion = const {1: false},
  // Phone portrait: the pinned 16:9 stream must leave room for the list.
  Size viewSize = const Size(390, 844),
  // Recordings of day 1, as the backend copies them onto the plan day.
  List<PlanVideoModel> videos = const [],
  // Explored from the event page before joining.
  bool readOnly = false,
  bool taskCompleted = false,
  bool withAccumulationTask = false,
  // Languages of the event's YouTube links, for the language menu.
  List<String> streamLanguages = const ['en', 'bo', 'zh'],
  // The language list as it changes; wins over [streamLanguages].
  StateProvider<AsyncValue<List<String>>>? languageList,
  // Answers the request for every language; the list is then read from it.
  Future<Either<Failure, GroupEvent>> Function()? fetchAllLanguages,
  // Answers by the language asked for; wins over [fetch].
  Future<Either<Failure, GroupEvent>> Function(String language)? fetchIn,
}) async {
  tester.view.physicalSize = viewSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // A live stream or a replay mounts the YouTube player's WebView.
  FakeInAppWebViewPlatform.install();

  final day = _makeDay(
    videos: videos,
    taskCompleted: taskCompleted,
    withAccumulationTask: withAccumulationTask,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        analyticsServiceProvider.overrideWithValue(_FakeAnalyticsService()),
        // Signed out: the prayer requests tab invites to sign in.
        authProvider.overrideWith((ref) => _SignedOut()),
        // The player saves its watch time; no preferences plugin in tests.
        groupEventLiveWatchStoreProvider.overrideWithValue(
          GroupEventLiveWatchStore(_FakeAppOpenStore()),
        ),
        localStorageServiceProvider.overrideWithValue(_FakeStorage()),
        // Still loading counts as live; a failure means no stream.
        groupEventInLanguageProvider.overrideWith(
          () => GroupEventInLanguageNotifier(
            (ref, key, bind) =>
                fetchIn != null
                    ? fetchIn(key.language)
                    : fetch != null
                    ? fetch()
                    : streamKnownAbsent
                    ? Future.value(const Left(NetworkFailure('test')))
                    : (stream ?? Completer<Either<Failure, GroupEvent>>()).future,
          ),
        ),
        if (fetchAllLanguages != null)
          groupEventAllLanguagesProvider.overrideWith(
            () => GroupEventDetailNotifier(
              (ref, id, bind) => fetchAllLanguages(),
            ),
          )
        else
          groupEventStreamLanguagesProvider.overrideWith(
            (ref, eventId) =>
                languageList == null
                    ? AsyncData(streamLanguages)
                    : ref.watch(languageList),
          ),
        userPlanDayContentFutureProvider.overrideWith(
          () => AutoDisposeScreenCacheFamilyNotifier.fixed(Right(day)),
        ),
        userPlanDaysCompletionStatusProvider.overrideWith(
          () => AutoDisposeScreenCacheFamilyNotifier.fixed(Right(completion)),
        ),
        planDaysByPlanIdFutureProvider.overrideWith(
          () => AutoDisposeScreenCacheFamilyNotifier.fixed(const Right(<PlanDaysModel>[])),
        ),
        seriesListFutureProvider.overrideWith(
          () => ScreenCacheNotifier.fixed(const Left(NetworkFailure('test'))),
        ),
        userSeriesEnrollmentsProvider.overrideWith(
          () => ScreenCacheNotifier.fixed(<String>{}),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlanDetails(
          plan: _makePlan(),
          selectedDay: 1,
          startDate: startDate ?? DateTime.now(),
          eventId: eventId,
          showLiveStream: showLiveStream,
          readOnly: readOnly,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Finder _body() => find.textContaining('swift protector', findRichText: true);

/// The day's list, even while the live page's Plans tab is not the one
/// showing: it stays mounted behind the prayer requests.
ActivityList _activityList(WidgetTester tester) =>
    tester.widget<ActivityList>(find.byType(ActivityList, skipOffstage: false));

// The pending stream shimmers forever, so settle for a fixed time instead.
Future<void> _settle(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 400));

class _SignedOut extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedOut() : super(const AuthState(isLoggedIn: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a tapped task opens below the stream and X restores the list', (
    tester,
  ) async {
    await _pumpLiveEventDetails(tester);

    expect(find.byType(GroupEventLiveHeader), findsOneWidget);
    // Stream still loading: neither the title nor the toggles yet.
    expect(find.byType(GroupEventMediaToggle), findsNothing);
    expect(find.text('Green Tara'), findsNothing);
    expect(find.text('Tara of the day'), findsOneWidget);
    // Already practicing via the event, so no "Practice now".
    expect(find.text('Practice now'), findsNothing);
    expect(find.byType(PlanEmbeddedHeader), findsNothing);
    // Online readers keep the event for prayer requests but stay off the
    // live socket: the stream's overlays carry the text, and sync would lag
    // behind the video.
    expect(_activityList(tester).eventId, 'event-1');
    expect(_activityList(tester).isOnlineAttendee, isTrue);

    await tester.tap(find.text('Tara of the day'));
    await _settle(tester);

    // Same page: the stream header is still there, the list is replaced.
    expect(find.byType(GroupEventLiveHeader), findsOneWidget);
    expect(find.byType(PlanEmbeddedHeader), findsOneWidget);
    expect(_body(), findsOneWidget);
    expect(find.text('Practice now'), findsNothing);
    expect(find.byType(PlanDetails), findsOneWidget);

    await tester.tap(find.byIcon(AppAssets.x));
    await _settle(tester);

    expect(find.byType(PlanEmbeddedHeader), findsNothing);
    expect(_body(), findsNothing);
    expect(find.text('Tara of the day'), findsOneWidget);
    expect(find.text('Practice now'), findsNothing);

    // Let the deferred refresh after closing run out.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the live page opens on prayer requests; closed, the day', (
    tester,
  ) async {
    await _pumpLiveEventDetails(tester, fetch: () async => Right(_liveEvent()));
    await _settle(tester);

    expect(find.byType(GroupEventPrayerPanel), findsOneWidget);
    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);
    expect(find.text('Swipe down for the plan days'), findsOneWidget);
    expect(find.text('Tara of the day'), findsNothing);
    expect(find.byKey(GroupEventPrayerPanel.closedCardKey), findsNothing);

    // The labelled button closes the panel onto the day's plan.
    await tester.tap(find.text('Plans'));
    await _settle(tester);

    expect(find.text('Tara of the day'), findsOneWidget);
    expect(find.byType(GroupEventPrayerRequestsTab), findsNothing);
    expect(find.byKey(GroupEventPrayerPanel.closedCardKey), findsOneWidget);

    // The card on top opens it again.
    await tester.tap(find.byKey(GroupEventPrayerPanel.closedCardKey));
    await _settle(tester);
    expect(find.byType(GroupEventPrayerRequestsTab), findsOneWidget);
    expect(find.text('Tara of the day'), findsNothing);

    // A swipe down on the panel's top closes it too.
    await tester.drag(
      find.byKey(GroupEventPrayerPanel.headerKey),
      const Offset(0, 120),
    );
    await _settle(tester);
    expect(find.text('Tara of the day'), findsOneWidget);
    expect(find.byType(GroupEventPrayerRequestsTab), findsNothing);
  });

  testWidgets('on a small phone the requests get the space under the stream', (
    tester,
  ) async {
    await _pumpLiveEventDetails(
      tester,
      fetch: () async => Right(_liveEvent()),
      viewSize: const Size(375, 667),
    );
    await _settle(tester);

    // Slim 40pt row, 4pt gap, then the 16:9 stream.
    final stream = tester.getRect(find.byType(GroupEventLiveHeader));
    expect(stream.top, 44);
    // Below it the requests take the rest, less the panel's top (handle,
    // title row and hint). Before #1378 the days, the tabs and a 12pt gap
    // left them 255pt here.
    final requests = tester.getRect(find.byType(GroupEventPrayerRequestsTab));
    expect(requests.bottom, 667);
    expect(requests.height, greaterThan(330));
  });

  testWidgets('the slim top row slides away on scroll down, back on up', (
    tester,
  ) async {
    await _pumpLiveEventDetails(tester, fetch: () async => Right(_liveEvent()));
    await _settle(tester);
    final streamTop = tester.getRect(find.byType(GroupEventLiveHeader)).top;

    void scroll(ScrollDirection direction, {double pixels = 200}) {
      final context = tester.element(
        find.byKey(GroupEventPrayerPanel.headerKey),
      );
      UserScrollNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 1000,
          pixels: pixels,
          viewportDimension: 300,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: context,
        direction: direction,
      ).dispatch(context);
    }

    // The slide starts on the next frame and takes 500ms.
    Future<void> slide() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    // A drag down the list starts at its top: that hides the row too.
    scroll(ScrollDirection.reverse, pixels: 0);
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, 0);

    // Coming to rest back at the top brings it back.
    scroll(ScrollDirection.idle, pixels: 0);
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, streamTop);

    scroll(ScrollDirection.reverse);
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, 0);

    // Resting part way down keeps it hidden; scrolling up shows it.
    scroll(ScrollDirection.idle);
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, 0);

    scroll(ScrollDirection.forward);
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, streamTop);

    // Closing the panel brings the row back, as the plan may not scroll.
    scroll(ScrollDirection.reverse);
    await slide();
    await tester.tap(find.text('Plans'));
    await slide();
    expect(tester.getRect(find.byType(GroupEventLiveHeader)).top, streamTop);
  });

  testWidgets('without a stream the page shows the plain plan layout', (
    tester,
  ) async {
    await _pumpLiveEventDetails(tester, streamKnownAbsent: true);

    // An event page carries no plan title.
    expect(find.text('Green Tara'), findsNothing);
    expect(find.byType(GroupEventMediaToggle), findsNothing);
    expect(find.byType(GroupEventLanguageDropdown), findsNothing);
    expect(find.byType(PlanEmbeddedHeader), findsNothing);
    expect(find.text('Tara of the day'), findsOneWidget);
    // No cover image: the header says the puja has not started.
    expect(find.byType(GroupEventNotStartedCard), findsOneWidget);
    expect(find.text('Puja not started yet'), findsOneWidget);
    expect(find.byType(PlanCoverImage), findsNothing);
  });

  testWidgets('an event without English moves to the language it streams in', (
    tester,
  ) async {
    final asked = <String>[];
    await _pumpLiveEventDetails(
      tester,
      streamLanguages: const ['bo'],
      // The backend falls back to English only, so an English request finds
      // no link on a Tibetan-only event.
      fetchIn: (language) async {
        asked.add(language);
        return language == 'bo'
            ? Right(_liveEvent())
            : const Left(NotFoundFailure('no stream'));
      },
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    // Known from the start, so no English request is wasted.
    expect(asked, ['bo']);
    expect(find.byType(GroupEventMediaToggle), findsOneWidget);
    // One language: nothing to choose.
    expect(find.byType(GroupEventLanguageDropdown), findsNothing);
  });

  group('stream language', () {
    StateProvider<AsyncValue<List<String>>> listOf(
      AsyncValue<List<String>> initial,
    ) => StateProvider((ref) => initial);

    Future<void> setLanguages(
      WidgetTester tester,
      StateProvider<AsyncValue<List<String>>> provider,
      AsyncValue<List<String>> value,
    ) async {
      ProviderScope.containerOf(
        tester.element(find.byType(PlanDetails)),
      ).read(provider.notifier).state = value;
      await _settle(tester);
      await _settle(tester);
    }

    GroupEventLivePlayer player(WidgetTester tester) =>
        tester.widget<GroupEventLivePlayer>(find.byType(GroupEventLivePlayer));

    testWidgets('no recording plays while another language may be live', (
      tester,
    ) async {
      final list = listOf(const AsyncLoading());
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        videos: [_video('v1', _session1Id, 1)],
        fetchIn:
            (language) async =>
                language == 'bo'
                    ? Right(_liveEvent())
                    : const Left(NotFoundFailure('no stream')),
      );
      await _settle(tester);

      // No English stream, but the languages are not in yet.
      expect(find.byType(GroupEventLivePlayer), findsNothing);
      expect(find.byType(GroupEventNotStartedCard), findsNothing);

      await setLanguages(tester, list, const AsyncData(['bo']));
      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);
    });

    testWidgets('a failed language list does not hold the page back', (
      tester,
    ) async {
      final list = listOf(const AsyncLoading());
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        videos: [_video('v1', _session1Id, 1)],
        fetchIn: (_) async => const Left(NotFoundFailure('no stream')),
        startDate: DateTime.now().subtract(const Duration(days: 1)),
      );
      await _settle(tester);
      expect(find.byType(GroupEventLivePlayer), findsNothing);

      await setLanguages(
        tester,
        list,
        const AsyncError(NetworkFailure('test'), StackTrace.empty),
      );
      expect(player(tester).videoId, _session1Id);
      expect(player(tester).isReplay, isTrue);
    });

    testWidgets('returns to the wanted language once it is streamed', (
      tester,
    ) async {
      final list = listOf(const AsyncData(['bo', 'zh']));
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        fetchIn: (_) async => Right(_liveEvent()),
      );
      await _settle(tester);
      expect(find.text('བོད་ཡིག'), findsOneWidget);

      await setLanguages(tester, list, const AsyncData(['en', 'bo', 'zh']));
      expect(find.text('English'), findsOneWidget);
    });

    testWidgets('a picked language outlives a change of the list', (
      tester,
    ) async {
      final list = listOf(const AsyncData(['bo', 'zh']));
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        fetchIn: (_) async => Right(_liveEvent()),
      );
      await _settle(tester);
      await tester.tap(find.text('བོད་ཡིག'));
      await _settle(tester);
      await tester.tap(find.text('中文'));
      await _settle(tester);
      await _settle(tester);

      await setLanguages(tester, list, const AsyncData(['en', 'bo', 'zh']));
      expect(find.text('中文'), findsOneWidget);
      expect(find.text('English'), findsNothing);
    });

    testWidgets('a failed refresh keeps the languages last known', (
      tester,
    ) async {
      final list = listOf(const AsyncData(['bo', 'zh']));
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        fetchIn: (_) async => Right(_liveEvent()),
      );
      await _settle(tester);

      await setLanguages(
        tester,
        list,
        const AsyncError(NetworkFailure('test'), StackTrace.empty),
      );
      expect(find.text('བོད་ཡིག'), findsOneWidget);
    });

    testWidgets('the English fallback does not keep an ended stream live', (
      tester,
    ) async {
      var over = false;
      final list = listOf(const AsyncLoading());
      await _pumpLiveEventDetails(
        tester,
        languageList: list,
        videos: [
          _video('live', _liveVideoId, 1),
          _video('v1', _session1Id, 2),
        ],
        startDate: DateTime.now().subtract(const Duration(days: 1)),
        fetchIn:
            (_) async =>
                over
                    ? const Left(NotFoundFailure('gone'))
                    : Right(_liveEvent()),
      );
      await _settle(tester);
      // Seen live under a language the event turns out not to have.
      await setLanguages(tester, list, const AsyncData(['bo', 'zh']));
      expect(player(tester).isReplay, isFalse);

      over = true;
      await tester.tap(find.text('བོད་ཡིག'));
      await _settle(tester);
      await tester.tap(find.text('中文'));
      await _settle(tester);
      await _settle(tester);
      await tester.tap(find.text('中文'));
      await _settle(tester);
      await tester.tap(find.text('བོད་ཡིག'));
      await _settle(tester);
      await _settle(tester);

      // The stream that ended is now a recording like any other.
      expect(player(tester).isReplay, isTrue);
      expect(player(tester).videoId, _liveVideoId);
    });

    testWidgets('the language list is refreshed while a stream plays', (
      tester,
    ) async {
      var asked = 0;
      GroupEventLink link(String id, String language) => GroupEventLink(
        id: id,
        type: 'youtube',
        url: 'https://youtu.be/$_liveVideoId',
        language: language,
      );
      GroupEvent event(List<GroupEventLink> links) => GroupEvent(
        id: 'event-1',
        groupId: 'group-1',
        startDate: DateTime.now().subtract(const Duration(hours: 1)),
        youtube: links,
      );
      await _pumpLiveEventDetails(
        tester,
        fetchIn: (_) async => Right(event([link('a', 'EN')])),
        fetchAllLanguages: () async {
          asked++;
          if (asked == 1) return const Left(NetworkFailure('test'));
          return Right(
            event([
              link('a', 'EN'),
              link('b', 'BO'),
              if (asked > 2) link('c', 'ZH'),
            ]),
          );
        },
      );
      await _settle(tester);
      expect(player(tester).isReplay, isFalse);
      expect(find.byType(GroupEventLanguageDropdown), findsNothing);

      // The first request failed: asked again soon.
      await tester.pump(const Duration(seconds: 31));
      await _settle(tester);
      expect(asked, 2);
      expect(find.byType(GroupEventLanguageDropdown), findsOneWidget);

      // Known by now, so it is only looked at every two minutes.
      await tester.pump(const Duration(seconds: 60));
      expect(asked, 2);
      await tester.pump(const Duration(seconds: 61));
      await _settle(tester);
      expect(asked, 3);
      await tester.tap(find.text('English'));
      await _settle(tester);
      expect(find.text('中文'), findsOneWidget);
    });

    testWidgets('a new session\'s link takes over while the page is open', (
      tester,
    ) async {
      // A multi-day event adds a link per session; the newest is live.
      var sessions = 1;
      GroupEventLink link(String id, String videoId, int order) =>
          GroupEventLink(
            id: id,
            type: 'youtube',
            url: 'https://youtu.be/$videoId',
            language: 'EN',
            displayOrder: order,
          );
      GroupEvent event() => GroupEvent(
        id: 'event-1',
        groupId: 'group-1',
        startDate: DateTime.now().subtract(const Duration(hours: 1)),
        endDate: DateTime.now().add(const Duration(days: 5)),
        youtube: [
          link('morning', _session1Id, 1),
          if (sessions > 1) link('evening', _liveVideoId, 2),
        ],
      );
      await _pumpLiveEventDetails(
        tester,
        fetchIn: (_) async => Right(event()),
        fetchAllLanguages: () async => Right(event()),
      );
      await _settle(tester);
      expect(player(tester).videoId, _session1Id);
      expect(player(tester).isReplay, isFalse);

      sessions = 2;
      await tester.pump(const Duration(minutes: 2, seconds: 1));
      await _settle(tester);
      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);
      // No "Back to live": the newest link is the one playing.
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
    });
  });

  testWidgets('an in-person attendee gets the plain layout despite a stream', (
    tester,
  ) async {
    await _pumpLiveEventDetails(
      tester,
      showLiveStream: false,
      fetch:
          () async => Right(
            GroupEvent(
              id: 'event-1',
              groupId: 'group-1',
              chatEnabled: true,
              youtube: const [
                GroupEventLink(
                  id: 'y1',
                  type: 'youtube',
                  url: 'https://youtu.be/BNDTusn8TO8',
                  label: 'live',
                ),
              ],
            ),
          ),
    );
    await _settle(tester);

    // Static cover, no stream, no countdown, no toggles.
    expect(find.byType(PlanCoverImage), findsOneWidget);
    expect(find.byType(GroupEventLiveHeader), findsNothing);
    expect(find.byType(GroupEventNotStartedCard), findsNothing);
    expect(find.byType(GroupEventMediaToggle), findsNothing);
    expect(find.text('Green Tara'), findsNothing);
    // Prayer requests still belong to the event, now in the app bar.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Blessing request'),
      ),
      findsOneWidget,
    );

    // No embedded scope, so a tapped task pushes its own route.
    expect(find.byType(PlanEmbeddedScope), findsNothing);
    expect(find.text('Tara of the day'), findsOneWidget);
    // That route follows the event's live recitation.
    expect(_activityList(tester).eventId, 'event-1');
    expect(_activityList(tester).isOnlineAttendee, isFalse);
  });

  testWidgets('an event without a stream counts down to its start', (
    tester,
  ) async {
    final stream = Completer<Either<Failure, GroupEvent>>();
    await _pumpLiveEventDetails(tester, stream: stream);

    final startsAt = DateTime.now().add(
      const Duration(hours: 2, minutes: 14, seconds: 30),
    );
    stream.complete(
      Right(GroupEvent(id: 'event-1', groupId: 'group-1', startDate: startsAt)),
    );
    await _settle(tester);

    expect(find.byType(GroupEventNotStartedCard), findsOneWidget);
    expect(find.text('Puja starts in'), findsOneWidget);
    expect(find.text('02 : 14 : 30'), findsOneWidget);
    final local = startsAt.toLocal();
    final date = DateFormat('EEE d MMM').format(local);
    final time = DateFormat.jm().format(local).toLowerCase();
    expect(find.text('$date · $time ${local.timeZoneName}'), findsOneWidget);
    expect(find.byType(PlanCoverImage), findsNothing);
  });

  testWidgets('a started event without a stream keeps asking for its link', (
    tester,
  ) async {
    var fetches = 0;
    final now = DateTime.now();
    await _pumpLiveEventDetails(
      tester,
      fetch: () async {
        fetches++;
        return Right(
          GroupEvent(
            id: 'event-1',
            groupId: 'group-1',
            startDate: now.subtract(const Duration(minutes: 5)),
          ),
        );
      },
    );
    await _settle(tester);
    expect(fetches, 1);
    expect(find.text('Puja not started yet'), findsOneWidget);

    // The link is usually attached a little after the start, so poll for it.
    await tester.pump(const Duration(seconds: 31));
    await _settle(tester);
    expect(fetches, 2);
  });

  testWidgets('an event that has ended stops asking for a stream', (
    tester,
  ) async {
    var fetches = 0;
    final now = DateTime.now();
    await _pumpLiveEventDetails(
      tester,
      fetch: () async {
        fetches++;
        return Right(
          GroupEvent(
            id: 'event-1',
            groupId: 'group-1',
            startDate: now.subtract(const Duration(days: 2)),
            endDate: now.subtract(const Duration(days: 1)),
          ),
        );
      },
    );
    await _settle(tester);
    expect(fetches, 1);

    // No link is ever coming, so no request goes out however long we stay.
    await tester.pump(const Duration(minutes: 2));
    await _settle(tester);
    expect(fetches, 1);
  });

  testWidgets('a failed stream request keeps an open task in place', (
    tester,
  ) async {
    final stream = Completer<Either<Failure, GroupEvent>>();
    await _pumpLiveEventDetails(tester, stream: stream);

    await tester.tap(find.text('Tara of the day'));
    await _settle(tester);
    expect(_body(), findsOneWidget);

    // A retryable failure must not throw the user out of the task.
    stream.complete(const Left(NetworkFailure('test')));
    await _settle(tester);
    expect(_body(), findsOneWidget);
    expect(find.byType(PlanEmbeddedHeader), findsOneWidget);

    // Closing it hands over to the plain layout with the retry row.
    await tester.tap(find.byIcon(AppAssets.x));
    await _settle(tester);
    expect(_body(), findsNothing);
    expect(find.text('Tara of the day'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the page back arrow closes an open task before leaving', (
    tester,
  ) async {
    await _pumpLiveEventDetails(tester);

    await tester.tap(find.text('Tara of the day'));
    await _settle(tester);
    expect(_body(), findsOneWidget);

    await tester.tap(find.byIcon(AppAssets.arrowLeft));
    await _settle(tester);

    expect(_body(), findsNothing);
    expect(find.byType(PlanDetails), findsOneWidget);
    expect(find.text('Tara of the day'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
  });

  // Three scheduled days went by unticked; today is Day 4. Stepped back by
  // calendar date: 72 hours can land on another date across a DST change.
  final today = DateTime.now();
  final threeDaysIn = DateTime(today.year, today.month, today.day - 3);
  const threeMissed = {1: false, 2: false, 3: false};

  testWidgets('an online attendee sees no missed days on the event page', (
    tester,
  ) async {
    await _pumpLiveEventDetails(
      tester,
      startDate: threeDaysIn,
      completion: threeMissed,
    );
    await _settle(tester);

    expect(find.text('Day 1 of 21'), findsOneWidget);
    expect(find.byType(MissedDaysBadge), findsNothing);
    expect(find.textContaining('missed'), findsNothing);
  });

  testWidgets('an in-person attendee sees no missed days on the event page', (
    tester,
  ) async {
    await _pumpLiveEventDetails(
      tester,
      showLiveStream: false,
      startDate: threeDaysIn,
      completion: threeMissed,
    );
    await _settle(tester);

    expect(find.byType(PlanCoverImage), findsOneWidget);
    expect(find.text('Day 1 of 21'), findsOneWidget);
    expect(find.byType(MissedDaysBadge), findsNothing);
    expect(find.textContaining('missed'), findsNothing);
  });

  testWidgets('the same plan outside an event still counts its missed days', (
    tester,
  ) async {
    await _pumpLiveEventDetails(
      tester,
      eventId: null,
      startDate: threeDaysIn,
      completion: threeMissed,
      // The square test glyphs make the title and badge overflow a phone.
      viewSize: const Size(600, 844),
    );
    await _settle(tester);

    expect(find.text('Day 1 of 21'), findsOneWidget);
    expect(find.byType(MissedDaysBadge), findsOneWidget);
    expect(find.text('3 missed days'), findsOneWidget);
  });

  group('explored before joining (read-only)', () {
    Future<Either<Failure, GroupEvent>> liveWithChat() async =>
        Right(_liveEvent());

    Finder tick() => find.descendant(
      of: find.byType(ActivityList),
      matching: find.byIcon(AppAssets.check),
    );

    testWidgets('an attendee sees the tick and prayer requests', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        showLiveStream: false,
        fetch: liveWithChat,
        taskCompleted: true,
      );
      await _settle(tester);

      expect(tick(), findsOneWidget);
      expect(find.text('Blessing request'), findsOneWidget);
    });

    testWidgets('the in-person page has no ticks or prayer requests', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        showLiveStream: false,
        fetch: liveWithChat,
        taskCompleted: true,
        readOnly: true,
      );
      await _settle(tester);

      expect(find.byType(PlanCoverImage), findsOneWidget);
      expect(find.text('Tara of the day'), findsOneWidget);
      expect(tick(), findsNothing);
      expect(find.text('Blessing request'), findsNothing);
      expect(find.text('Practice now'), findsNothing);
      expect(_activityList(tester).readOnly, isTrue);
    });

    testWidgets('the online page keeps the stream but no prayer requests', (
      tester,
    ) async {
      await _pumpLiveEventDetails(tester, fetch: liveWithChat, readOnly: true);
      await _settle(tester);

      expect(find.byType(GroupEventLiveHeader), findsOneWidget);
      expect(find.byType(GroupEventMediaToggle), findsOneWidget);
      expect(find.text('Blessing request'), findsNothing);
      expect(find.byType(GroupEventPrayerPanel), findsNothing);
    });

    Future<List<String>> openedSubtaskIds(WidgetTester tester) async {
      await tester.tap(find.text('Tara of the day'));
      await _settle(tester);
      final screen = tester.widget<PlanTextScreen>(
        find.byType(PlanTextScreen),
      );
      return screen.navigationContext.currentItem!.subtaskIds;
    }

    testWidgets('an opened task carries nothing to mark complete', (
      tester,
    ) async {
      await _pumpLiveEventDetails(tester, readOnly: true);

      expect(await openedSubtaskIds(tester), isEmpty);
      expect(_body(), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('an attendee\'s opened task completes as it is read', (
      tester,
    ) async {
      await _pumpLiveEventDetails(tester);

      expect(await openedSubtaskIds(tester), ['sub-1']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a group accumulation task asks to join instead of counting', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        streamKnownAbsent: true,
        withAccumulationTask: true,
        readOnly: true,
      );
      await _settle(tester);

      await tester.tap(find.text('Tara Sadhana'));
      await _settle(tester);

      expect(find.text('Join the event to practice'), findsOneWidget);
      expect(find.byType(PlanDetails), findsOneWidget);
    });
  });

  GroupEventLivePlayer player(WidgetTester tester) =>
      tester.widget<GroupEventLivePlayer>(find.byType(GroupEventLivePlayer));

  // The trigger is a history icon until a recording is picked.
  final replaysTrigger = find.byIcon(AppAssets.clockCounterClockwise);

  // The popup's opening animation starts a frame after the tap, and the
  // player's shimmer never settles, so pump twice instead of pumpAndSettle.
  Future<void> openReplays(WidgetTester tester) async {
    await tester.tap(replaysTrigger);
    await _settle(tester);
    await _settle(tester);
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await _settle(tester);
    await _settle(tester);
  }

  /// Opens the language menu from the pill labelled [from] and picks [to].
  /// A language switch fetches on the next frame and renders the answer on
  /// the one after, so it settles twice.
  Future<void> pickLanguage(
    WidgetTester tester, {
    required String from,
    required String to,
  }) async {
    await tester.tap(find.text(from));
    await _settle(tester);
    await pick(tester, to);
  }

  group('replays', () {
    final twoSessions = [
      _video('v2', _session2Id, 2),
      _video('v1', _session1Id, 1),
    ];

    testWidgets('the Replays menu lists the selected day\'s recordings', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
        videos: twoSessions,
      );
      await _settle(tester);

      // Live plays; the menu waits in the title slot, no way "back" yet.
      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);
      expect(find.byType(GroupEventReplaysMenu), findsOneWidget);
      expect(replaysTrigger, findsOneWidget);
      expect(find.text('Replays'), findsNothing);
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
      // Prayer requests have their own panel, not a button by the player.
      expect(find.byType(GroupEventPrayerPanel), findsOneWidget);
      expect(find.text('Blessing request'), findsOneWidget);
      // The recordings moved out of the shorts carousel (which hides itself
      // when it is handed no videos).
      expect(_activityList(tester).videos, isEmpty);

      await openReplays(tester);

      // The menu names itself; the sessions follow display order, not
      // list order.
      expect(find.text('Replays'), findsOneWidget);
      expect(find.text('Day 1 · Session 1'), findsOneWidget);
      expect(find.text('Day 1 · Session 2'), findsOneWidget);
      expect(find.text('Recording'), findsNWidgets(2));
      final first = tester.getTopLeft(find.text('Day 1 · Session 1'));
      final second = tester.getTopLeft(find.text('Day 1 · Session 2'));
      expect(first.dy, lessThan(second.dy));
    });

    testWidgets('a picked recording plays until "Back to live"', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
        videos: twoSessions,
      );
      await _settle(tester);

      await openReplays(tester);
      await pick(tester, 'Day 1 · Session 1');

      expect(player(tester).videoId, _session1Id);
      expect(player(tester).isReplay, isTrue);
      expect(player(tester).isLive, isFalse);
      // The trigger stays the icon; the list is where the pick shows.
      expect(replaysTrigger, findsOneWidget);
      expect(find.byType(GroupEventBackToLivePill), findsOneWidget);
      // The pill alone under the player, at the left margin: prayer
      // requests are the panel below.
      final pill = tester.getRect(find.byType(GroupEventBackToLivePill));
      expect(pill.left, 16);
      final panel = tester.getRect(find.byType(GroupEventPrayerPanel));
      expect(panel.top, greaterThanOrEqualTo(pill.bottom));
      expect(find.text('Blessing request'), findsOneWidget);
      // Video / audio stays; the language switch belongs to the stream.
      expect(find.byType(GroupEventMediaToggle), findsOneWidget);
      expect(find.byType(GroupEventLanguageDropdown), findsOneWidget);

      // Reopened, the list checks the session that is playing.
      await openReplays(tester);
      final checkedRow =
          find
              .ancestor(
                of: find.byIcon(AppAssets.check),
                matching: find.byType(Row),
              )
              .first;
      expect(
        find.descendant(
          of: checkedRow,
          matching: find.text('Day 1 · Session 1'),
        ),
        findsOneWidget,
      );
      // Tap the barrier to close it again.
      await tester.tapAt(const Offset(20, 820));
      await _settle(tester);
      await _settle(tester);
      expect(find.text('Day 1 · Session 1'), findsNothing);

      await pick(tester, 'Back to live');

      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);
      expect(replaysTrigger, findsOneWidget);
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
      // Nothing checked once the stream is back.
      await openReplays(tester);
      expect(find.byIcon(AppAssets.check), findsNothing);
      await tester.tapAt(const Offset(20, 820));
      await _settle(tester);
      await _settle(tester);
    });

    testWidgets('the stream that is live is not offered as a replay', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
        videos: [
          // The sync copied today's live link onto today's day as well.
          _video('live', _liveVideoId, 1),
          _video('v1', _session1Id, 2),
        ],
      );
      await _settle(tester);

      await openReplays(tester);

      expect(find.text('Day 1 · Session 1'), findsOneWidget);
      expect(find.text('Day 1 · Session 2'), findsNothing);
    });

    testWidgets('without a stream a day with recordings plays its first', (
      tester,
    ) async {
      final now = DateTime.now();
      await _pumpLiveEventDetails(
        tester,
        fetch:
            () async => Right(
              GroupEvent(
                id: 'event-1',
                groupId: 'group-1',
                chatEnabled: true,
                startDate: now.subtract(const Duration(days: 2)),
                endDate: now.subtract(const Duration(days: 1)),
              ),
            ),
        videos: twoSessions,
      );
      await _settle(tester);

      // The slot keeps a player, not the countdown or the cover image.
      expect(player(tester).videoId, _session1Id);
      expect(player(tester).isReplay, isTrue);
      expect(find.byType(GroupEventNotStartedCard), findsNothing);
      expect(find.byType(PlanCoverImage), findsNothing);
      expect(replaysTrigger, findsOneWidget);
      // Nothing live to go back to.
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
      // Audio mode still offered; no stream language to switch.
      expect(find.byType(GroupEventMediaToggle), findsOneWidget);
      expect(find.byType(GroupEventLanguageDropdown), findsNothing);
      // Prayer requests in their tab only, not doubled in the bar.
      expect(find.text('Blessing request'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Blessing request'),
        ),
        findsNothing,
      );
    });

    testWidgets('a day with no recordings says so in the menu', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
      );
      await _settle(tester);

      expect(replaysTrigger, findsOneWidget);
      await openReplays(tester);

      expect(find.text('No recordings yet'), findsOneWidget);
      expect(find.text('Recording'), findsNothing);
    });

    testWidgets('an in-person attendee keeps the plain page, no menu', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        showLiveStream: false,
        fetch: () async => Right(_liveEvent()),
        videos: twoSessions,
      );
      await _settle(tester);

      expect(find.byType(GroupEventReplaysMenu), findsNothing);
      expect(find.byType(GroupEventLivePlayer), findsNothing);
      expect(find.byType(PlanCoverImage), findsOneWidget);
      // Their recordings still come as the shorts carousel.
      expect(_activityList(tester).videos, hasLength(2));
    });

    testWidgets('the menu and both pills fit a narrow phone', (tester) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
        videos: twoSessions,
        viewSize: const Size(360, 780),
      );
      await _settle(tester);

      expect(replaysTrigger, findsOneWidget);
      expect(find.byType(GroupEventMediaToggle), findsOneWidget);
      expect(find.byType(GroupEventLanguageDropdown), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stream in one language has no language menu', (
      tester,
    ) async {
      await _pumpLiveEventDetails(
        tester,
        fetch: () async => Right(_liveEvent()),
        streamLanguages: const ['en'],
      );
      await _settle(tester);

      expect(find.byType(GroupEventMediaToggle), findsOneWidget);
      expect(find.byType(GroupEventLanguageDropdown), findsNothing);
    });

    testWidgets('the menu waits for the stream before listing recordings', (
      tester,
    ) async {
      final stream = Completer<Either<Failure, GroupEvent>>();
      await _pumpLiveEventDetails(
        tester,
        stream: stream,
        videos: [
          // The sync copied today's live link onto today's day as well.
          _video('live', _liveVideoId, 1),
          _video('v1', _session1Id, 2),
        ],
      );
      await _settle(tester);

      // Nothing to pick from until the event says which link is live;
      // otherwise today's copy of it could be picked as a recording.
      expect(find.byType(GroupEventReplaysMenu), findsNothing);
      expect(replaysTrigger, findsNothing);

      stream.complete(Right(_liveEvent()));
      await _settle(tester);

      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);
      await openReplays(tester);
      expect(find.text('Day 1 · Session 1'), findsOneWidget);
      expect(find.text('Day 1 · Session 2'), findsNothing);
    });

    testWidgets('a stream whose link is gone yields to the first recording', (
      tester,
    ) async {
      var fetches = 0;
      final now = DateTime.now();
      await _pumpLiveEventDetails(
        tester,
        // The English stream is on at first; every later answer, in any
        // language, says the link has been taken down.
        fetch: () async {
          fetches++;
          return Right(
            fetches == 1
                ? _liveEvent()
                : GroupEvent(
                  id: 'event-1',
                  groupId: 'group-1',
                  startDate: now.subtract(const Duration(hours: 1)),
                ),
          );
        },
        videos: [
          _video('v1', _session1Id, 1),
          _video('live', _liveVideoId, 2),
        ],
      );
      await _settle(tester);
      expect(player(tester).videoId, _liveVideoId);
      expect(player(tester).isReplay, isFalse);

      // No Tibetan stream: the page stays live so the toggles stay
      // reachable, and the English stream is still kept out of the list.
      // A language switch fetches on the next frame and renders the answer
      // on the one after, so settle twice.
      await pickLanguage(tester, from: 'English', to: 'བོད་ཡིག');
      expect(fetches, 2);
      expect(find.byType(GroupEventLanguageDropdown), findsOneWidget);
      await openReplays(tester);
      expect(find.text('Day 1 · Session 1'), findsOneWidget);
      expect(find.text('Day 1 · Session 2'), findsNothing);
      await tester.tapAt(const Offset(20, 820));
      await _settle(tester);
      await _settle(tester);

      // Back in English the link is gone for good: the day's first
      // recording plays, and the stream that ended joins the list.
      await pickLanguage(tester, from: 'བོད་ཡིག', to: 'English');
      expect(fetches, 3);
      expect(player(tester).videoId, _session1Id);
      expect(player(tester).isReplay, isTrue);
      expect(find.byType(GroupEventLanguageDropdown), findsNothing);
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
      await openReplays(tester);
      expect(find.text('Day 1 · Session 1'), findsOneWidget);
      expect(find.text('Day 1 · Session 2'), findsOneWidget);
    });

    testWidgets('before the event starts, today keeps its countdown', (
      tester,
    ) async {
      final startsAt = DateTime.now().add(const Duration(hours: 2));
      await _pumpLiveEventDetails(
        tester,
        fetch:
            () async => Right(
              GroupEvent(
                id: 'event-1',
                groupId: 'group-1',
                startDate: startsAt,
              ),
            ),
        videos: twoSessions,
      );
      await _settle(tester);

      // Recordings do not pre-empt the countdown; they wait in the menu.
      expect(find.byType(GroupEventNotStartedCard), findsOneWidget);
      expect(find.text('Puja starts in'), findsOneWidget);
      expect(find.byType(GroupEventLivePlayer), findsNothing);
      expect(replaysTrigger, findsOneWidget);

      await openReplays(tester);
      await pick(tester, 'Day 1 · Session 2');

      expect(player(tester).videoId, _session2Id);
      expect(player(tester).isReplay, isTrue);
      expect(find.byType(GroupEventNotStartedCard), findsNothing);
      // Nothing live to go back to.
      expect(find.byType(GroupEventBackToLivePill), findsNothing);
    });

    testWidgets('a replay picked before the start still finds the stream', (
      tester,
    ) async {
      final startsAt = DateTime.now().add(const Duration(minutes: 2));
      var fetches = 0;
      await _pumpLiveEventDetails(
        tester,
        fetch: () async {
          fetches++;
          return Right(
            fetches == 1
                ? GroupEvent(
                  id: 'event-1',
                  groupId: 'group-1',
                  startDate: startsAt,
                )
                : _liveEvent(),
          );
        },
        videos: twoSessions,
      );
      await _settle(tester);

      // The replay takes the countdown card's place, and its start refresh.
      await openReplays(tester);
      await pick(tester, 'Day 1 · Session 2');
      expect(find.byType(GroupEventNotStartedCard), findsNothing);
      expect(fetches, 1);

      await tester.pump(const Duration(minutes: 2));
      await _settle(tester);

      // Asked again at the start; the replay keeps playing, live one tap away.
      expect(fetches, 2);
      expect(player(tester).videoId, _session2Id);
      expect(find.byType(GroupEventBackToLivePill), findsOneWidget);
    });
  });
}
