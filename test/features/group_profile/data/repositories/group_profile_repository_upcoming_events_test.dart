import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/group_profile/data/datasource/group_profile_remote_datasource.dart';
import 'package:flutter_pecha/features/group_profile/data/models/group_event_model.dart';
import 'package:flutter_pecha/features/group_profile/data/repositories/group_profile_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/fake_screen_cache_store.dart';

class _Remote extends GroupProfileRemoteDatasource {
  _Remote(this.items) : super(dio: Dio());

  final List<Map<String, dynamic>> items;
  final skips = <int>[];
  DateTime? from;
  DateTime? to;
  Object? error;

  @override
  Future<GroupEventsPageModel> fetchPublicEvents({
    required DateTime from,
    required DateTime to,
    int skip = 0,
    int limit = 100,
  }) async {
    if (error case final error?) throw error;
    this.from = from;
    this.to = to;
    skips.add(skip);
    return GroupEventsPageModel(
      events: [
        for (final json in items.skip(skip).take(limit))
          GroupEventModel.fromJson(json),
      ],
      total: items.length,
      skip: skip,
      limit: limit,
    );
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 22, 10);

  GroupProfileRepositoryImpl repositoryOf(_Remote remote) =>
      GroupProfileRepositoryImpl(remote: remote, store: FakeScreenCacheStore());

  test('reads every page, once per event, without those over', () async {
    final remote = _Remote([
      {'id': 'over', 'end_date': '2026-12-21T10:00:00Z'},
      for (var i = 0; i < 120; i++) {'id': 'e$i'},
      // The next session of a repeating one.
      {'id': 'e0'},
    ]);

    final result = await repositoryOf(
      remote,
    ).getCurrentAndUpcomingEvents(now: now);

    final ids = [for (final e in result.toNullable()!) e.id];
    expect(ids, hasLength(120));
    expect(ids, isNot(contains('over')));
    expect(remote.skips, [0, 100]);
    expect(remote.from!.isBefore(now), isTrue);
    expect(remote.to!.isAfter(now), isTrue);
  });

  test('keeps the title in every language', () async {
    final remote = _Remote([
      {
        'id': 'e1',
        'metadata': [
          {'language': 'EN', 'name': 'Monlam'},
          {'language': 'ZH', 'name': '祈願'},
        ],
      },
    ]);

    final result = await repositoryOf(
      remote,
    ).getCurrentAndUpcomingEvents(now: now);

    expect(result.toNullable()!.single.titles, {'EN': 'Monlam', 'ZH': '祈願'});
  });

  test('says when there is no connection', () async {
    final remote = _Remote(const [])..error = const NetworkException('offline');

    final result = await repositoryOf(
      remote,
    ).getCurrentAndUpcomingEvents(now: now);

    expect(result.getLeft().toNullable(), isA<NetworkFailure>());
  });
}
