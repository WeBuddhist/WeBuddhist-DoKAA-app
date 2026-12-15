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
  final listAsked = Completer<void>();
  final dayAsked = Completer<void>();

  @override
  Future<List<PlanDaysModel>> getPlanDaysByPlanId(String planId) {
    if (!listAsked.isCompleted) listAsked.complete();
    return list.future;
  }

  @override
  Future<PlanDaysModel> getDayContent(String planId, int dayNumber) {
    if (!dayAsked.isCompleted) dayAsked.complete();
    return day.future;
  }
}

/// Counts the repository's finished saves, so a test waits for a save
/// itself rather than for an amount of time.
class _Local extends PlansLocalDatasource {
  int listSaves = 0;
  int daySaves = 0;

  @override
  Future<void> savePlanDays(String planId, List<PlanDaysModel> days) async {
    await super.savePlanDays(planId, days);
    listSaves++;
  }

  /// The repository's last step in saving a fetched day.
  @override
  Future<void> savePlanDayLock(
    String planId,
    int dayNumber,
    DayLock lock,
  ) async {
    await super.savePlanDayLock(planId, dayNumber, lock);
    daySaves++;
  }
}

/// `/plans/{id}/days` sends each day's id, number and lock only: no tasks,
/// audio or videos.
List<PlanDaysModel> _list({int days = 5, DayLockMode? day1Lock}) => [
  for (var n = 1; n <= days; n++)
    PlanDaysModel(id: 'd$n', dayNumber: n, lockMode: n == 1 ? day1Lock : null),
];

/// `/plans/{id}/days/1`: the day with its tasks.
PlanDaysModel _fullDay({int tasks = 1, DayLockMode? lockMode}) => PlanDaysModel(
  id: 'd1',
  dayNumber: 1,
  audioUrl: 'https://example.test/day1.mp3',
  lockMode: lockMode,
  tasks: [
    for (var n = 1; n <= tasks; n++)
      PlanTasksModel.fromJson({
        'id': 't$n',
        'title': 'Recite',
        'display_order': n,
        'subtasks': <dynamic>[],
      }),
  ],
);

void main() {
  late Directory dir;
  final local = _Local();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('plan_day_content');
    Hive.init(dir.path);
    await PlansLocalDatasource.init();
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Waits until [done] holds, failing after a few seconds.
  Future<void> until(bool Function() done, String what) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!done()) {
      if (DateTime.now().isAfter(deadline)) fail('Timed out waiting for $what');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Lets a finished save's key event reach the watches: it runs only after
  /// the microtasks the save queued.
  Future<void> flush() => Future<void>.delayed(Duration.zero);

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

  group('a list copy an older version stored as a day', () {
    /// What an older version's savePlanDays wrote for every listed day.
    Future<void> storeOldListCopies() async {
      for (final day in _list()) {
        await local.savePlanDayContent('p1', day.dayNumber, day);
      }
    }

    test('reads as nothing stored', () async {
      await storeOldListCopies();

      for (var n = 1; n <= 5; n++) {
        expect(local.readPlanDayContent('p1', n), isNull);
      }
    });

    test('is dropped by the next days list save', () async {
      await storeOldListCopies();
      await local.savePlanDays('p1', _list());

      for (var n = 1; n <= 5; n++) {
        expect(
          Hive.box<String>(
            PlansLocalDatasource.boxName,
          ).containsKey(local.planDayContentKey('p1', n)),
          isFalse,
        );
      }
    });

    test('a fetched day without tasks still reads as stored', () async {
      await local.savePlanDayContent('p1', 1, _fullDay(tasks: 0));
      await local.savePlanDays('p1', _list());

      expect(local.readPlanDayContent('p1', 1)?.tasks, isEmpty);
    });

    test('offline, the day shows the error, not an empty day', () async {
      await storeOldListCopies();
      final server = _Server();
      final repo = PlanDaysRepository(
        planDaysRemoteDatasource: server,
        local: local,
      );

      final shown = <String>[];
      final daySub = repo
          .watchDayContent('p1', 2)
          .listen((e) => shown.add(e.fold((_) => 'error', (_) => 'day')));
      await server.dayAsked.future;
      server.day.completeError(const NetworkException('No internet'));
      await until(() => shown.isNotEmpty, 'the day to show something');
      await flush();
      stop([daySub]);

      expect(shown, ['error']);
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
            // What the last visit stored: 5 days, and day 1 with one task.
            // The server's replies differ (6 days, two tasks), so each check
            // below sees the new reply, not this copy.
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
          await Future.wait([server.dayAsked.future, server.listAsked.future]);

          Future<void> replyList() async {
            final saves = local.listSaves;
            server.list.complete(_list(days: 6));
            await until(() => local.listSaves > saves, 'the list save');
            await flush();
          }

          Future<void> replyDay() async {
            final saves = local.daySaves;
            server.day.complete(_fullDay(tasks: 2));
            await until(() => local.daySaves > saves, 'the day save');
            await until(
              () => shown.isNotEmpty && shown.last == '2 tasks',
              'the fetched day to show',
            );
          }

          if (listFirst) {
            await replyList();
            await replyDay();
          } else {
            await replyDay();
            await replyList();
          }
          stop([daySub, listSub]);

          expect(local.readPlanDays('p1'), hasLength(6));
          expect(local.readPlanDayContent('p1', 1)?.tasks, hasLength(2));
          expect(shown.last, '2 tasks');
          expect(
            shown,
            everyElement(reopen ? anyOf('1 tasks', '2 tasks') : '2 tasks'),
          );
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
      await server.dayAsked.future;
      server.day.completeError(const NetworkException('No internet'));
      await until(() => shown.isNotEmpty, 'the day to show something');
      await flush();
      stop([daySub]);

      expect(shown, ['error']);
    });
  });
}
