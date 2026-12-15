import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/features/plans/data/datasource/plan_days_remote_datasource.dart';
import 'package:flutter_pecha/features/plans/data/datasource/plans_local_datasource.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_days_model.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_tasks_model.dart';
import 'package:flutter_pecha/features/plans/data/repositories/plan_days_repository.dart';
import 'package:flutter_pecha/features/plans/domain/day_lock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// A server whose replies the test releases, in the order it chooses.
class _Server extends PlanDaysRemoteDatasource {
  _Server() : super(dio: Dio());

  final list = Completer<List<PlanDaysModel>>();
  final day = Completer<PlanDaysModel>();

  @override
  Future<List<PlanDaysModel>> getPlanDaysByPlanId(String planId) => list.future;

  @override
  Future<PlanDaysModel> getDayContent(String planId, int dayNumber) =>
      day.future;
}

/// `/plans/{id}/days` sends each day's id, number and lock only: no tasks,
/// audio or videos.
List<PlanDaysModel> _list({DayLockMode? day1Lock}) => [
  for (var n = 1; n <= 5; n++)
    PlanDaysModel(id: 'd$n', dayNumber: n, lockMode: n == 1 ? day1Lock : null),
];

/// `/plans/{id}/days/1`: the day with its tasks.
PlanDaysModel _fullDay({DayLockMode? lockMode}) => PlanDaysModel(
  id: 'd1',
  dayNumber: 1,
  audioUrl: 'https://example.test/day1.mp3',
  lockMode: lockMode,
  tasks: [
    PlanTasksModel.fromJson({
      'id': 't1',
      'title': 'Recite',
      'display_order': 1,
      'subtasks': <dynamic>[],
    }),
  ],
);

void main() {
  late Directory dir;
  final local = PlansLocalDatasource();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('plan_day_content');
    Hive.init(dir.path);
    await PlansLocalDatasource.init();
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Hive changes a key only once its disk write is done, so wait real time
  /// for the repository's saves rather than only the event queue.
  Future<void> settle() => Future.delayed(const Duration(milliseconds: 300));

  /// Not awaited: the repository's watches wait in an `await for` on a Hive
  /// key, and an `async*` cancel completes only at its next event.
  void stop(List<StreamSubscription<Object?>> subs) {
    for (final sub in subs) {
      unawaited(sub.cancel());
    }
  }

  group('savePlanDays', () {
    test("keeps a stored day's tasks", () async {
      await local.savePlanDayContent('p1', 1, _fullDay());
      await local.savePlanDays('p1', _list());

      final stored = local.readPlanDayContent('p1', 1)!;
      expect(stored.tasks, hasLength(1));
      expect(stored.audioUrl, 'https://example.test/day1.mp3');
      expect(local.readPlanDays('p1'), hasLength(5));
    });

    test("moves the list's lock onto a stored day", () async {
      await local.savePlanDayContent(
        'p1',
        1,
        _fullDay(lockMode: DayLockMode.locked),
      );
      await local.savePlanDays('p1', _list(day1Lock: DayLockMode.open));

      final stored = local.readPlanDayContent('p1', 1)!;
      expect(stored.lock.mode, DayLockMode.open);
      expect(stored.tasks, hasLength(1));
    });

    test('stores no content for days only the list has', () async {
      await local.savePlanDays('p1', _list());

      for (var n = 1; n <= 5; n++) {
        expect(local.readPlanDayContent('p1', n), isNull);
      }
    });
  });

  group('preview of a day, with the days list loading beside it', () {
    String tasksOf(PlanDaysModel day) => '${day.tasks?.length ?? 0} tasks';

    for (final reopen in [false, true]) {
      for (final listFirst in [false, true]) {
        final visit = reopen ? 'reopen' : 'first open';
        final order = listFirst ? 'list, then day' : 'day, then list';
        test('$visit, replies $order: the day keeps its tasks', () async {
          if (reopen) {
            // What the last visit stored.
            await local.savePlanDays('p1', _list());
            await local.savePlanDayContent('p1', 1, _fullDay());
          }
          final server = _Server();
          final repo = PlanDaysRepository(
            planDaysRemoteDatasource: server,
            local: local,
          );

          final shown = <String>[];
          final daySub = repo
              .watchDayContent('p1', 1)
              .listen((e) => shown.add(e.fold((_) => 'error', tasksOf)));
          final listSub = repo.watchPlanDaysByPlanId('p1').listen((_) {});
          await settle();

          if (listFirst) {
            server.list.complete(_list());
            await settle();
            server.day.complete(_fullDay());
          } else {
            server.day.complete(_fullDay());
            await settle();
            server.list.complete(_list());
          }
          await settle();
          stop([daySub, listSub]);

          expect(shown, isNotEmpty);
          expect(shown, everyElement('1 tasks'));
          expect(local.readPlanDayContent('p1', 1)?.tasks, hasLength(1));
        });
      }
    }

    test('offline, a day only the list has shows the error', () async {
      await local.savePlanDays('p1', _list());
      final server = _Server();
      final repo = PlanDaysRepository(
        planDaysRemoteDatasource: server,
        local: local,
      );

      final shown = <String>[];
      final daySub = repo
          .watchDayContent('p1', 2)
          .listen((e) => shown.add(e.fold((_) => 'error', tasksOf)));
      server.day.completeError(const NetworkException('No internet'));
      await settle();
      stop([daySub]);

      expect(shown, ['error']);
    });
  });
}
