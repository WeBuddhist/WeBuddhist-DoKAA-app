import 'package:flutter_pecha/features/plans/data/models/plan_subtasks_model.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_tasks_model.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_subtasks_dto.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_tasks_dto.dart';
import 'package:flutter_pecha/features/plans/data/models/video_orientation.dart';
import 'package:flutter_pecha/features/plans/domain/subtask_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

const _watch = 'https://www.youtube.com/watch?v=DRMnmHhJlpY';
const _shorts = 'https://www.youtube.com/shorts/sk6yYoD7npc';

/// An enrolled VIDEO subtask as the API sends it.
Map<String, dynamic> _videoJson(String link, {String? orientation}) => {
  'id': 'video-1',
  'content_type': 'VIDEO',
  'content': link,
  'display_order': 1,
  'is_completed': false,
  if (orientation != null) 'video_orientation': orientation,
};

UserTasksDto _userTask(UserSubtasksDto subtask) => UserTasksDto(
  id: 'task-1',
  title: 'Watch',
  estimatedTime: null,
  displayOrder: 0,
  isCompleted: false,
  subTasks: [subtask],
);

void main() {
  group('VideoOrientation.isVertical', () {
    test('the Studio choice wins over the link', () {
      expect(VideoOrientation.isVertical('VERTICAL', _watch), isTrue);
      expect(VideoOrientation.isVertical('HORIZONTAL', _shorts), isFalse);
      expect(VideoOrientation.isVertical(' vertical ', _watch), isTrue);
    });

    test('with no choice a /shorts/ link is vertical, others horizontal', () {
      expect(VideoOrientation.isVertical(null, _shorts), isTrue);
      expect(VideoOrientation.isVertical(null, _watch), isFalse);
      expect(VideoOrientation.isVertical(null, null), isFalse);
      expect(VideoOrientation.isVertical('SQUARE', _watch), isFalse);
    });
  });

  group('subtask DTOs', () {
    test('UserSubtasksDto reads video_orientation and round-trips it', () {
      final dto = UserSubtasksDto.fromJson(
        _videoJson(_watch, orientation: 'VERTICAL'),
      );
      expect(dto.videoOrientation, 'VERTICAL');
      expect(dto.isVerticalVideo, isTrue);
      expect(
        UserSubtasksDto.fromJson(dto.toJson()).videoOrientation,
        'VERTICAL',
      );
    });

    test('PlanSubtasksModel reads video_orientation and round-trips it', () {
      final model = PlanSubtasksModel.fromJson(
        _videoJson(_shorts, orientation: 'HORIZONTAL'),
      );
      expect(model.isVerticalVideo, isFalse);
      expect(
        PlanSubtasksModel.fromJson(model.toJson()).videoOrientation,
        'HORIZONTAL',
      );
    });
  });

  group('inline video blocks', () {
    test('an enrolled vertical watch?v= video makes a vertical block', () {
      final items = PlanSubtaskNavigation.fromUserTasks([
        _userTask(
          UserSubtasksDto.fromJson(_videoJson(_watch, orientation: 'VERTICAL')),
        ),
      ]);
      final block = items.single.blocks.single;
      expect(block.isVideo, isTrue);
      expect(block.isVerticalVideo, isTrue);
    });

    test('an older backend: a /shorts/ link is vertical, watch?v= is not', () {
      bool verticalFor(String link) =>
          PlanSubtaskNavigation.fromUserTasks([
            _userTask(UserSubtasksDto.fromJson(_videoJson(link))),
          ]).single.blocks.single.isVerticalVideo;
      expect(verticalFor(_shorts), isTrue);
      expect(verticalFor(_watch), isFalse);
    });

    test('a plan preview carries the orientation too', () {
      final items = PlanSubtaskNavigation.fromPlanTasks([
        PlanTasksModel(
          id: 'task-1',
          title: 'Watch',
          subtasks: [
            PlanSubtasksModel.fromJson(
              _videoJson(_watch, orientation: 'VERTICAL'),
            ),
          ],
        ),
      ]);
      expect(items.single.blocks.single.isVerticalVideo, isTrue);
    });
  });
}
