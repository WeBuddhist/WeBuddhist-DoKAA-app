import 'package:flutter_pecha/core/utils/audio_url.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_group_accumulation_ref.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_subtask_audio.dart';
import 'package:flutter_pecha/features/plans/data/models/video_orientation.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';

class UserSubtasksDto {
  final String id;
  final bool isCompleted;
  final String contentType;
  final String content;
  final int? displayOrder;
  final String? duration;
  final String? audioUrl;
  final String? sourceTextId;
  final String? pechaSegmentId;
  final List<String>? segmentIds;
  final int? startMs;
  final int? endMs;
  final String? referenceId;
  final PlanGroupAccumulationRef? reference;

  /// Length of a TIMER subtask (`duration_ms`); null on every other type.
  final int? durationMs;

  /// Every recording of this subtask, in display order. [audioUrl] mirrors
  /// the first. Empty when the subtask has none.
  final List<PlanSubtaskAudio> audios;

  /// A VIDEO's shape (`video_orientation`): `VERTICAL` or `HORIZONTAL`,
  /// chosen in Studio; null on every other type and on older backends.
  final String? videoOrientation;

  UserSubtasksDto({
    required this.id,
    required this.isCompleted,
    required this.contentType,
    required this.content,
    this.displayOrder,
    this.duration,
    this.audioUrl,
    this.sourceTextId,
    this.pechaSegmentId,
    this.segmentIds,
    this.startMs,
    this.endMs,
    this.referenceId,
    this.reference,
    this.durationMs,
    this.audios = const [],
    this.videoOrientation,
  });

  /// True when this subtask carries its own audio file. A subtask-level
  /// [audioUrl] takes precedence over the day-level audio track.
  bool get hasOwnAudio => hasPlayableAudio(audioUrl);

  /// Group accumulation id when this is a GROUP_ACCUMULATION subtask.
  String? get groupAccumulationId {
    if (contentType.trim().toUpperCase() !=
        PlanContentTypes.groupAccumulation) {
      return null;
    }
    final id = reference?.id ?? referenceId;
    return (id == null || id.isEmpty) ? null : id;
  }

  /// Chant collection id when this is a GROUP_COLLECTION subtask.
  String? get groupCollectionId {
    if (contentType.trim().toUpperCase() != PlanContentTypes.groupCollection) {
      return null;
    }
    final id = reference?.id ?? referenceId;
    return (id == null || id.isEmpty) ? null : id;
  }

  /// [durationMs] when this is a TIMER with a usable length, else null.
  int? get timerDurationMs =>
      PlanContentTypes.validTimerDurationMs(contentType, durationMs);

  /// True when this VIDEO should play in a tall 9:16 player.
  bool get isVerticalVideo =>
      VideoOrientation.isVertical(videoOrientation, content);

  factory UserSubtasksDto.fromJson(Map<String, dynamic> json) {
    return UserSubtasksDto(
      id: json['id'] as String,
      isCompleted: json['is_completed'] as bool,
      contentType: json['content_type'] as String,
      content: (json['content'] as String?) ?? '',
      displayOrder: json['display_order'] as int?,
      duration: json['duration'] as String?,
      audioUrl: json['audio_url'] as String?,
      sourceTextId: json['source_text_id'] as String?,
      pechaSegmentId: json['pecha_segment_id'] as String?,
      segmentIds: (json['segment_ids'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      startMs: json['start_ms'] as int?,
      endMs: json['end_ms'] as int?,
      referenceId: json['reference_id'] as String?,
      reference:
          json['reference'] is Map<String, dynamic>
              ? PlanGroupAccumulationRef.fromJson(
                json['reference'] as Map<String, dynamic>,
              )
              : null,
      durationMs: (json['duration_ms'] as num?)?.toInt(),
      audios: PlanSubtaskAudio.listFromJson(json['audios']),
      videoOrientation: json['video_orientation'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'is_completed': isCompleted,
      'content_type': contentType,
      'content': content,
      'display_order': displayOrder,
      'duration': duration,
      'audio_url': audioUrl,
      'source_text_id': sourceTextId,
      'pecha_segment_id': pechaSegmentId,
      'segment_ids': segmentIds,
      'start_ms': startMs,
      'end_ms': endMs,
      'reference_id': referenceId,
      'reference': reference?.toJson(),
      'duration_ms': durationMs,
      'audios': audios.map((a) => a.toJson()).toList(),
      'video_orientation': videoOrientation,
    };
  }
}
