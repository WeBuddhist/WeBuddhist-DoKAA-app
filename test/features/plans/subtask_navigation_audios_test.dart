import 'package:flutter_pecha/features/plans/data/models/plan_subtask_audio.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_subtasks_dto.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_tasks_dto.dart';
import 'package:flutter_pecha/features/plans/domain/subtask_navigation.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_test/flutter_test.dart';

const _tibetan = PlanSubtaskAudio(
  id: 'bo',
  title: 'བོད་སྐད།',
  audioUrl: 'https://cdn/bo.mp3',
  durationMs: 124421,
);
const _ladakhi = PlanSubtaskAudio(
  id: 'ld',
  title: 'ལ་དྭགས་སྐད།',
  audioUrl: 'https://cdn/ld.mp3',
  durationMs: 133061,
  displayOrder: 1,
);

UserSubtasksDto _sub({
  required String id,
  String contentType = PlanContentTypes.text,
  String? audioUrl,
  List<PlanSubtaskAudio> audios = const [],
  String? sourceTextId,
}) => UserSubtasksDto(
  id: id,
  isCompleted: false,
  contentType: contentType,
  content: 'body',
  displayOrder: 0,
  audioUrl: audioUrl,
  audios: audios,
  sourceTextId: sourceTextId,
);

UserTasksDto _task(List<UserSubtasksDto> subtasks) => UserTasksDto(
  id: 'task-1',
  title: 'Task',
  estimatedTime: null,
  displayOrder: 0,
  isCompleted: false,
  subTasks: subtasks,
);

void main() {
  test('an inline task carries its subtask recordings as tracks', () {
    final item =
        PlanSubtaskNavigation.fromUserTasks([
          _task([
            _sub(
              id: 's1',
              audioUrl: 'https://cdn/bo.mp3',
              audios: const [_tibetan, _ladakhi],
            ),
          ]),
        ]).single;

    expect(item.audioUrl, 'https://cdn/bo.mp3');
    expect(item.audioTracks, const [
      ChantAudioTrack(
        id: 'bo',
        title: 'བོད་སྐད།',
        url: 'https://cdn/bo.mp3',
        durationMs: 124421,
      ),
      ChantAudioTrack(
        id: 'ld',
        title: 'ལ་དྭགས་སྐད།',
        url: 'https://cdn/ld.mp3',
        durationMs: 133061,
      ),
    ]);
  });

  test('a source task carries its subtask recordings as tracks', () {
    final item =
        PlanSubtaskNavigation.fromUserTasks([
          _task([
            _sub(
              id: 's1',
              contentType: PlanContentTypes.sourceReference,
              sourceTextId: 'text-1',
              audioUrl: 'https://cdn/bo.mp3',
              audios: const [_tibetan, _ladakhi],
            ),
          ]),
        ]).single;

    expect(item.isSourceReference, isTrue);
    expect(item.audioTracks.map((t) => t.id), ['bo', 'ld']);
    expect(item.sources.single.audioTracks.map((t) => t.id), ['bo', 'ld']);
  });

  test('a recording without a file is left out', () {
    final item =
        PlanSubtaskNavigation.fromUserTasks([
          _task([
            _sub(
              id: 's1',
              audioUrl: 'https://cdn/bo.mp3',
              audios: const [
                _tibetan,
                PlanSubtaskAudio(id: 'blank', title: 'Blank', audioUrl: ' '),
              ],
            ),
          ]),
        ]).single;

    expect(item.audioTracks.map((t) => t.id), ['bo']);
  });

  test('with no audio_url the first recording is the item audio', () {
    final item =
        PlanSubtaskNavigation.fromUserTasks([
          _task([
            _sub(id: 's1'),
            _sub(id: 's2', audioUrl: '', audios: const [_ladakhi]),
          ]),
        ]).single;

    expect(item.audioUrl, 'https://cdn/ld.mp3');
    expect(item.audioTracks.single.id, 'ld');
  });

  test('a subtask without recordings has no tracks', () {
    final item =
        PlanSubtaskNavigation.fromUserTasks([
          _task([_sub(id: 's1', audioUrl: 'https://cdn/a.mp3')]),
        ]).single;

    expect(item.audioUrl, 'https://cdn/a.mp3');
    expect(item.audioTracks, isEmpty);
  });
}
