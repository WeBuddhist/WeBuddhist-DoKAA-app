import 'package:flutter_pecha/features/plans/data/models/plan_subtask_audio.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_subtasks_model.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_subtasks_dto.dart';
import 'package:flutter_test/flutter_test.dart';

/// A TEXT subtask as the day endpoint sends it, with two recordings.
Map<String, dynamic> _subtaskJson() => {
  'id': 'sub-1',
  'is_completed': false,
  'content_type': 'TEXT',
  'content': 'body',
  'display_order': 1,
  'audio_url': 'https://cdn/bo.mp3',
  'audios': [
    {
      'id': 'a-ladakhi',
      'title': 'ལ་དྭགས་སྐད།',
      'audio_url': 'https://cdn/ld.mp3',
      'duration_ms': 133061,
      'display_order': 1,
      'source': 'UPLOAD',
    },
    {
      'id': 'a-tibetan',
      'title': 'བོད་སྐད།',
      'audio_url': 'https://cdn/bo.mp3',
      'duration_ms': 124421,
      'display_order': 0,
      'source': 'UPLOAD',
    },
  ],
};

void main() {
  group('PlanSubtaskAudio.listFromJson', () {
    test('reads every recording in display order', () {
      final audios = PlanSubtaskAudio.listFromJson(_subtaskJson()['audios']);

      expect(audios.map((a) => a.id), ['a-tibetan', 'a-ladakhi']);
      expect(audios.first.title, 'བོད་སྐད།');
      expect(audios.first.audioUrl, 'https://cdn/bo.mp3');
      expect(audios.first.durationMs, 124421);
    });

    test('a missing or malformed field is an empty list', () {
      expect(PlanSubtaskAudio.listFromJson(null), isEmpty);
      expect(PlanSubtaskAudio.listFromJson('nope'), isEmpty);
    });

    test('skips entries that are not objects or have no id', () {
      final audios = PlanSubtaskAudio.listFromJson([
        'bad',
        {'title': 'No id', 'audio_url': 'https://cdn/x.mp3'},
        {'id': 'ok', 'title': 'Fine', 'audio_url': 'https://cdn/ok.mp3'},
      ]);

      expect(audios.map((a) => a.id), ['ok']);
    });

    test('keeps the API order when display orders tie', () {
      final audios = PlanSubtaskAudio.listFromJson([
        {'id': 'b', 'title': 'B', 'audio_url': 'u', 'display_order': 0},
        {'id': 'a', 'title': 'A', 'audio_url': 'u', 'display_order': 0},
      ]);

      expect(audios.map((a) => a.id), ['b', 'a']);
    });
  });

  test('UserSubtasksDto reads audios and writes them back', () {
    final dto = UserSubtasksDto.fromJson(_subtaskJson());
    expect(dto.audios.map((a) => a.id), ['a-tibetan', 'a-ladakhi']);

    final again = UserSubtasksDto.fromJson(dto.toJson());
    expect(again.audios.map((a) => a.title), ['བོད་སྐད།', 'ལ་དྭགས་སྐད།']);
    expect(again.audios.last.durationMs, 133061);
  });

  test('PlanSubtasksModel reads audios and writes them back', () {
    final model = PlanSubtasksModel.fromJson(_subtaskJson());
    expect(model.audios, hasLength(2));

    final again = PlanSubtasksModel.fromJson(model.toJson());
    expect(again.audios.map((a) => a.id), ['a-tibetan', 'a-ladakhi']);
  });

  test('a subtask cached before audios existed reads as none', () {
    final json = _subtaskJson()..remove('audios');
    expect(UserSubtasksDto.fromJson(json).audios, isEmpty);
    expect(PlanSubtasksModel.fromJson(json).audios, isEmpty);
  });
}
