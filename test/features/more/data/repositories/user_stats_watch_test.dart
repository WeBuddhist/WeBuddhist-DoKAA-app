import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/more/data/datasource/user_stats_local_datasource.dart';
import 'package:flutter_pecha/features/more/data/datasource/user_stats_remote_datasource.dart';
import 'package:flutter_pecha/features/more/data/models/user_stats_model.dart';
import 'package:flutter_pecha/features/more/data/repositories/user_stats_repository_impl.dart';
import 'package:flutter_pecha/features/more/domain/entities/user_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import '../../../../helpers/fake_screen_cache_store.dart';

final _stats = UserStatsModel.fromJson(const {
  'streak': {'current': 3, 'highest': 5, 'week': <String>[]},
  'total_timer': 0,
  'total_accumulated': 0,
  'total_practice_days': 3,
});

/// Answers each request when the test says so.
class _Remote extends UserStatsRemoteDatasource {
  _Remote() : super(dio: Dio());

  final requests = <Completer<UserStatsModel>>[];

  @override
  Future<UserStatsModel> fetchUserStats() {
    requests.add(Completer());
    return requests.last.future;
  }
}

/// Keeps the stats in memory, telling listeners about a save as Hive does:
/// only those already listening.
class _Local extends UserStatsLocalDatasource {
  UserStatsModel? saved;
  final _saves = StreamController<void>.broadcast();

  @override
  Future<String?> currentUserId() async => 'user-1';

  @override
  UserStatsModel? readUserStats(String userId) => saved;

  @override
  Future<void> saveUserStats(String userId, UserStatsModel stats) async {
    saved = stats;
    _saves.add(null);
  }

  @override
  Stream<void> watchUserStats(String userId) => _saves.stream;
}

void main() {
  late _Remote remote;
  late UserStatsRepositoryImpl repo;
  late List<Either<Failure, UserStats>> events;

  setUp(() async {
    remote = _Remote();
    repo = UserStatsRepositoryImpl(
      remote: remote,
      local: _Local(),
      store: FakeScreenCacheStore(),
    );
    events = [];
    final sub = repo.watchUserStats().listen(events.add);
    // Not awaited: the watch only notices with the next save.
    addTearDown(() => unawaited(sub.cancel()));
    await pumpEventQueue();
  });

  test('stats another refresh saved show, though this one failed', () async {
    unawaited(repo.refreshUserStats());
    await pumpEventQueue();
    remote.requests[1].complete(_stats);
    await pumpEventQueue();
    remote.requests[0].completeError(const NetworkException('offline'));
    await pumpEventQueue();

    expect(events, [Right<Failure, UserStats>(_stats.toEntity())]);
  });

  test('a retry after a failure shows the stats', () async {
    remote.requests[0].completeError(const NetworkException('offline'));
    await pumpEventQueue();
    expect(events.single.isLeft(), isTrue);

    unawaited(repo.refreshUserStats());
    await pumpEventQueue();
    remote.requests[1].complete(_stats);
    await pumpEventQueue();

    expect(events.last, Right<Failure, UserStats>(_stats.toEntity()));
  });
}
