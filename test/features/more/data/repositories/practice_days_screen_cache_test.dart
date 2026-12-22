import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_key.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/features/more/data/datasource/user_stats_local_datasource.dart';
import 'package:flutter_pecha/features/more/data/datasource/user_stats_remote_datasource.dart';
import 'package:flutter_pecha/features/more/data/models/user_stats_model.dart';
import 'package:flutter_pecha/features/more/data/repositories/user_stats_repository_impl.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fake_screen_cache_store.dart';

const _response = {
  'timezone': 'Asia/Kolkata',
  'days': [
    {
      'date': '2026-12-06',
      'timer_ms': 1200000,
      'accumulated': 1080,
      'recitations_completed': 1,
      'plan_days_completed': 2,
    },
    {
      'date': '2026-12-07',
      'timer_ms': 0,
      'accumulated': 0,
      'recitations_completed': 0,
      'plan_days_completed': 0,
    },
  ],
};

class _FakeRemote extends UserStatsRemoteDatasource {
  _FakeRemote() : super(dio: Dio());

  final years = <int>[];
  Exception? error;

  /// Answers the next request, in place of [_response].
  Completer<Map<String, dynamic>>? slow;

  @override
  Future<Map<String, dynamic>> fetchPracticeDaysJson({
    required int year,
  }) async {
    years.add(year);
    if (error != null) throw error!;
    if (slow case final answer?) {
      slow = null;
      return answer.future;
    }
    return _response;
  }
}

/// Answers every request, keeping what was asked.
class _Interceptor extends Interceptor {
  RequestOptions? request;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    request = options;
    handler.resolve(
      Response(requestOptions: options, statusCode: 200, data: _response),
    );
  }
}

void main() {
  late FakeScreenCacheStore store;
  late _FakeRemote remote;
  late UserStatsRepositoryImpl repo;

  setUp(() {
    store = FakeScreenCacheStore();
    remote = _FakeRemote();
    repo = UserStatsRepositoryImpl(
      remote: remote,
      local: UserStatsLocalDatasource(),
      store: store,
    );
  });

  test('reads the days, on local dates, and stores the year', () async {
    final result = await repo.practiceDaysSource(year: 2026).refresh();

    expect(
      result.getOrElse((failure) => fail('$failure')),
      PracticeDays(
        days: [
          PracticeDay(
            date: DateTime(2026, 12, 6),
            timerMs: 1200000,
            accumulated: 1080,
            recitationsCompleted: 1,
            planDaysCompleted: 2,
          ),
          PracticeDay(date: DateTime(2026, 12, 7)),
        ],
      ),
    );
    expect(remote.years, [2026]);
    expect(repo.practiceDaysSource(year: 2026).read()?.days, hasLength(2));
    expect(repo.practiceDaysSource(year: 2025).read(), isNull);
  });

  test('another account does not see the stored days', () async {
    await repo.practiceDaysSource(year: 2026).refresh();
    store.userId = 'user-2';

    expect(repo.practiceDaysSource(year: 2026).read(), isNull);
  });

  test('a failed refresh keeps the stored days', () async {
    store.entries[ScreenCacheKey.user(
      'practice_days',
      userId: 'user-1',
      language: 'all',
      params: ['2026'],
    )] = jsonEncode(_response);
    remote.error = const NetworkException('offline');

    final source = repo.practiceDaysSource(year: 2026);
    expect((await source.refresh()).isLeft(), isTrue);
    expect(source.read()?.days, hasLength(2));
  });

  test('a day recorded while the first request runs still shows', () async {
    // The page opens: its request leaves before the server has today.
    final early = remote.slow = Completer<Map<String, dynamic>>();
    final shown = <int>[];
    final sub = repo.practiceDaysSource(year: 2026).watch().listen((result) {
      shown.add(result.getOrElse((f) => fail('$f')).days.length);
    });
    addTearDown(sub.cancel);
    await pumpEventQueue();

    // The stats have recorded today; the first request answers without it.
    final refreshed = repo.practiceDaysSource(year: 2026).refreshAnew();
    early.complete({
      'timezone': 'Asia/Kolkata',
      'days': [(_response['days']! as List).first],
    });

    expect((await refreshed).getOrElse((f) => fail('$f')).days, hasLength(2));
    await pumpEventQueue();
    expect(shown, [1, 2]);
    expect(remote.years, [2026, 2026]);
  });

  test('asks for the whole calendar year', () async {
    final interceptor = _Interceptor();
    final dio = Dio()..interceptors.add(interceptor);

    await UserStatsRemoteDatasource(dio: dio).fetchPracticeDaysJson(year: 2028);

    expect(interceptor.request?.path, '/users/me/practice-days');
    expect(interceptor.request?.queryParameters, {
      'from_date': '2028-01-01',
      'to_date': '2028-12-31',
    });
  });

  test('stats keep the new counts, and default them to 0', () {
    const json = {
      'streak': {'current': 1, 'highest': 2, 'week': <String>[]},
      'total_timer': 0,
      'total_accumulated': 0,
      'total_practice_days': 3,
      'active_days': 166,
      'recitations_completed': 31,
      'prayer_requests': 2,
      'prayed_requests': 12,
      'spaces_joined': 4,
      'bookmarks': 9,
      'saved_reels': 5,
    };

    final stored = UserStatsModel.fromJson(json).toJson();
    final stats = UserStatsModel.fromJson(stored).toEntity();
    expect(
      [
        stats.activeDays,
        stats.recitationsCompleted,
        stats.prayerRequests,
        stats.prayedRequests,
        stats.spacesJoined,
        stats.bookmarks,
        stats.savedReels,
      ],
      [166, 31, 2, 12, 4, 9, 5],
    );

    final old = Map.of(json)..remove('active_days');
    expect(UserStatsModel.fromJson(old).activeDays, 0);
  });
}
