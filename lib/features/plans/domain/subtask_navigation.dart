import 'package:flutter_pecha/core/utils/audio_url.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_subtask_audio.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_subtasks_model.dart';
import 'package:flutter_pecha/features/plans/data/models/plan_tasks_model.dart';
import 'package:flutter_pecha/features/plans/data/models/task_settings.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_subtasks_dto.dart';
import 'package:flutter_pecha/features/plans/data/models/user/user_tasks_dto.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';

/// Text ids of each GROUP_COLLECTION's chants, in order, by collection id.
typedef PlanGroupCollections = Map<String, List<String>>;

/// Single source of truth for converting plan subtasks into the unified
/// [PlanTextItem] list used by the reader / plan-text navigation strip.
///
/// Each task yields at most one item:
/// - First navigable subtask is SOURCE_REFERENCE → one reader item whose
///   sources are every source subtask of the task, read in turn.
/// - GROUP_COLLECTION → its collection's texts join the task's sources, once
///   resolved through `collections`; unresolved, it adds nothing.
/// - First navigable subtask is TEXT / IMAGE / VIDEO → one inline item whose
///   blocks are every inline subtask of the task, shown on a single page.
/// - GROUP_ACCUMULATION → not a reader item; opens the group accumulator.
/// - TIMER → not a reader item; shown as a timer row that opens the timer
///   screen (see [PlanSubtaskNavigation.timerSubtasksForUserTask]). A timer
///   whose length is missing or out of range is dropped.
/// - Anything else (unknown content type, missing fields) is silently dropped.
///
/// Both task models (`UserTasksDto` for enrolled users, `PlanTasksModel` for
/// preview) are normalised through the same code path, so navigation behaves
/// identically regardless of which screen the user came from.
class PlanSubtaskNavigation {
  PlanSubtaskNavigation._();

  /// Build the unified item list for an enrolled user, sorted by task
  /// `displayOrder`. [withCompletion] false leaves `subtaskId` and
  /// `isCompleted` off, as [fromPlanTasks] does, for a read-only page that
  /// must not call completion APIs.
  static List<PlanTextItem> fromUserTasks(
    List<UserTasksDto> tasks, {
    bool withCompletion = true,
    PlanGroupCollections collections = const {},
  }) {
    final sorted = List<UserTasksDto>.from(tasks)
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

    final items = <PlanTextItem>[];
    for (final task in sorted) {
      final item = _itemForTask(
        subtasks: _sortedByDisplayOrder(task.subTasks, (s) => s.displayOrder),
        title: task.title,
        taskId: task.id,
        settings: task.settings,
        sourcesOf:
            (s) => _toSourcesFromUser(
              s,
              collections,
              withCompletion: withCompletion,
            ),
        blockOf: (s) => _toBlockFromUser(s, withCompletion: withCompletion),
        audioOf: (s) => (s.audioUrl, s.startMs, s.endMs, _tracks(s.audios)),
      );
      if (item != null) items.add(item);
    }
    return items;
  }

  /// Build the unified item list for the preview (unenrolled) flow.
  /// `subtaskId` and `isCompleted` are intentionally omitted — preview must
  /// not call completion APIs.
  static List<PlanTextItem> fromPlanTasks(
    List<PlanTasksModel> tasks, {
    PlanGroupCollections collections = const {},
  }) {
    final sorted = List<PlanTasksModel>.from(tasks)..sort((a, b) {
      final orderA = a.displayOrder ?? 0;
      final orderB = b.displayOrder ?? 0;
      return orderA.compareTo(orderB);
    });

    final items = <PlanTextItem>[];
    for (final task in sorted) {
      final item = _itemForTask(
        subtasks: _sortedByDisplayOrder(task.subtasks, (s) => s.displayOrder),
        title: task.title,
        taskId: task.id,
        settings: task.settings,
        sourcesOf: (s) => _toSourcesFromPlan(s, collections),
        blockOf: _toBlockFromPlan,
        audioOf: (s) => (s.audioUrl, s.startMs, s.endMs, _tracks(s.audios)),
      );
      if (item != null) items.add(item);
    }
    return items;
  }

  /// True if the given task has at least one navigable subtask
  /// (SOURCE_REFERENCE, GROUP_COLLECTION, TEXT, IMAGE, VIDEO,
  /// GROUP_ACCUMULATION, or a usable TIMER).
  static bool isUserTaskNavigable(UserTasksDto task) {
    return hasUserTaskReaderContent(task) ||
        groupAccumulationIdForUserTask(task) != null ||
        timerSubtasksForUserTask(task).isNotEmpty;
  }

  /// Same as [isUserTaskNavigable] for the preview model.
  static bool isPlanTaskNavigable(PlanTasksModel task) {
    return hasPlanTaskReaderContent(task) ||
        groupAccumulationIdForPlanTask(task) != null ||
        timerSubtasksForPlanTask(task).isNotEmpty;
  }

  /// True if the task has something the reader opens: a source, a chant
  /// collection or an inline block. False for a timer-only task.
  static bool hasUserTaskReaderContent(UserTasksDto task) =>
      task.subTasks.any(_isUserSubtaskNavigable);

  /// Same as [hasUserTaskReaderContent] for the preview model.
  static bool hasPlanTaskReaderContent(PlanTasksModel task) =>
      task.subtasks.any(_isPlanSubtaskNavigable);

  /// The task's TIMER subtasks with a usable length, in order.
  static List<UserSubtasksDto> timerSubtasksForUserTask(UserTasksDto task) =>
      _sortedByDisplayOrder(
        task.subTasks,
        (s) => s.displayOrder,
      ).where((s) => s.timerDurationMs != null).toList();

  /// Same as [timerSubtasksForUserTask] for the preview model.
  static List<PlanSubtasksModel> timerSubtasksForPlanTask(
    PlanTasksModel task,
  ) =>
      _sortedByDisplayOrder(
        task.subtasks,
        (s) => s.displayOrder,
      ).where((s) => s.timerDurationMs != null).toList();

  /// The timer "Start reading" should run for [task]: its first open timer
  /// once everything the reader shows is done. A timer-only task whose timers
  /// are all done runs its first one again. Null when the reader comes first.
  static UserSubtasksDto? timerToStartForUserTask(UserTasksDto task) {
    final timers = timerSubtasksForUserTask(task);
    if (timers.isEmpty) return null;
    final reader = task.subTasks.where(_isUserSubtaskNavigable);
    if (reader.any((s) => !s.isCompleted)) return null;
    for (final timer in timers) {
      if (!timer.isCompleted) return timer;
    }
    return reader.isEmpty ? timers.first : null;
  }

  /// Accumulator id of the task's first GROUP_ACCUMULATION subtask, or null.
  static String? groupAccumulationIdForUserTask(UserTasksDto task) {
    for (final subtask in task.subTasks) {
      final id = subtask.groupAccumulationId;
      if (id != null) return id;
    }
    return null;
  }

  /// Same as [groupAccumulationIdForUserTask] for the preview model.
  static String? groupAccumulationIdForPlanTask(PlanTasksModel task) {
    for (final subtask in task.subtasks) {
      final id = subtask.groupAccumulationId;
      if (id != null) return id;
    }
    return null;
  }

  /// Chant collection ids of every GROUP_COLLECTION subtask in [tasks].
  static Set<String> groupCollectionIdsForUserTasks(List<UserTasksDto> tasks) {
    return {
      for (final task in tasks)
        for (final subtask in task.subTasks)
          if (subtask.groupCollectionId != null) subtask.groupCollectionId!,
    };
  }

  /// Same as [groupCollectionIdsForUserTasks] for the preview model.
  static Set<String> groupCollectionIdsForPlanTasks(
    List<PlanTasksModel> tasks,
  ) {
    return {
      for (final task in tasks)
        for (final subtask in task.subtasks)
          if (subtask.groupCollectionId != null) subtask.groupCollectionId!,
    };
  }

  // ─── Internal helpers ───────────────────────────────────────────────

  /// One item per task: the first navigable subtask decides the kind. A
  /// source item reads every source subtask of the task in turn; an inline
  /// item has one audio control, fed by the first inline subtask with its
  /// own playable audio, else the first inline subtask's day-audio window.
  /// Blank audio URLs count as absent so day audio still wins.
  static PlanTextItem? _itemForTask<S>({
    required List<S> subtasks,
    required String title,
    required String taskId,
    required TaskSettings? settings,
    required List<PlanSourceRef> Function(S) sourcesOf,
    required PlanInlineBlock? Function(S) blockOf,
    required (
      String? url,
      int? startMs,
      int? endMs,
      List<ChantAudioTrack> tracks,
    )
    Function(S)
    audioOf,
  }) {
    final isLive = settings?.isLive ?? false;
    for (final subtask in subtasks) {
      if (sourcesOf(subtask).isNotEmpty) {
        return PlanTextItem.sources(
          sources: subtasks.expand(sourcesOf).toList(),
          title: title,
          taskId: taskId,
          autoOpenCommentary: settings?.isCommentaryOpen ?? false,
          commentaryTextId: settings?.commentaryTextId,
          autoOpenTranslation: settings?.isTranslationOpen ?? false,
          translationTextId: settings?.translationTextId,
          isLive: isLive,
        );
      }
      if (blockOf(subtask) == null) continue;
      final inline = subtasks.where((s) => blockOf(s) != null).toList();
      final audioSource = inline.firstWhere((s) {
        final audio = audioOf(s);
        return hasPlayableAudio(audio.$1) || audio.$4.isNotEmpty;
      }, orElse: () => subtask);
      final (audioUrl, startMs, endMs, tracks) = audioOf(audioSource);
      return PlanTextItem.inline(
        blocks: inline.map(blockOf).whereType<PlanInlineBlock>().toList(),
        title: title,
        taskId: taskId,
        audioUrl: normalizeAudioUrl(audioUrl) ?? tracks.firstOrNull?.url,
        startMs: startMs,
        endMs: endMs,
        audioTracks: tracks,
        isLive: isLive,
      );
    }
    return null;
  }

  /// Stable sort by `displayOrder`. If any subtask lacks one, the API order
  /// is kept as is.
  static List<T> _sortedByDisplayOrder<T>(
    List<T> subtasks,
    int? Function(T) orderOf,
  ) {
    if (subtasks.any((s) => orderOf(s) == null)) return subtasks;
    final indexed = subtasks.asMap().entries.toList()..sort((a, b) {
      final byOrder = orderOf(a.value)!.compareTo(orderOf(b.value)!);
      return byOrder != 0 ? byOrder : a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  static bool _isUserSubtaskNavigable(UserSubtasksDto s) =>
      s.groupCollectionId != null ||
      _toSourceRefFromUser(s) != null ||
      _toBlockFromUser(s) != null;

  static bool _isPlanSubtaskNavigable(PlanSubtasksModel s) =>
      s.groupCollectionId != null ||
      _toSourceRefFromPlan(s) != null ||
      _toBlockFromPlan(s) != null;

  /// A collection's texts all complete its one subtask.
  static List<PlanSourceRef> _toSourcesFromUser(
    UserSubtasksDto subtask,
    PlanGroupCollections collections, {
    bool withCompletion = true,
  }) {
    final collectionId = subtask.groupCollectionId;
    if (collectionId != null) {
      return [
        for (final textId in collections[collectionId] ?? const <String>[])
          PlanSourceRef(
            textId: textId,
            subtaskId: withCompletion ? subtask.id : null,
            isCompleted: withCompletion && subtask.isCompleted,
          ),
      ];
    }
    final source = _toSourceRefFromUser(
      subtask,
      withCompletion: withCompletion,
    );
    return source == null ? const [] : [source];
  }

  static List<PlanSourceRef> _toSourcesFromPlan(
    PlanSubtasksModel subtask,
    PlanGroupCollections collections,
  ) {
    final collectionId = subtask.groupCollectionId;
    if (collectionId != null) {
      return [
        for (final textId in collections[collectionId] ?? const <String>[])
          PlanSourceRef(textId: textId),
      ];
    }
    final source = _toSourceRefFromPlan(subtask);
    return source == null ? const [] : [source];
  }

  static PlanSourceRef? _toSourceRefFromUser(
    UserSubtasksDto subtask, {
    bool withCompletion = true,
  }) {
    if (PlanContentTypes.parse(subtask.contentType) !=
        PlanItemContentType.sourceReference) {
      return null;
    }
    if (!_hasSourceText(subtask.sourceTextId)) return null;
    return PlanSourceRef(
      textId: subtask.sourceTextId!,
      segmentIds: subtask.segmentIds,
      subtaskId: withCompletion ? subtask.id : null,
      isCompleted: withCompletion && subtask.isCompleted,
      audioUrl: _ownAudioUrl(subtask.audioUrl, subtask.audios),
      startMs: subtask.startMs,
      endMs: subtask.endMs,
      audioTracks: _tracks(subtask.audios),
    );
  }

  static PlanSourceRef? _toSourceRefFromPlan(PlanSubtasksModel subtask) {
    if (PlanContentTypes.parse(subtask.contentType) !=
        PlanItemContentType.sourceReference) {
      return null;
    }
    if (!_hasSourceText(subtask.sourceTextId)) return null;
    return PlanSourceRef(
      textId: subtask.sourceTextId!,
      segmentIds: subtask.segmentIds,
      audioUrl: _ownAudioUrl(subtask.audioUrl, subtask.audios),
      startMs: subtask.startMs,
      endMs: subtask.endMs,
      audioTracks: _tracks(subtask.audios),
    );
  }

  static PlanInlineBlock? _toBlockFromUser(
    UserSubtasksDto subtask, {
    bool withCompletion = true,
  }) {
    final type = PlanContentTypes.parse(subtask.contentType);
    if (type == null || !type.isInline) return null;
    if (!_hasInlineContent(subtask.content)) return null;
    return PlanInlineBlock(
      contentType: type,
      content: subtask.content,
      subtaskId: withCompletion ? subtask.id : null,
      isCompleted: withCompletion && subtask.isCompleted,
      isVertical: subtask.isVerticalVideo,
    );
  }

  static PlanInlineBlock? _toBlockFromPlan(PlanSubtasksModel subtask) {
    final type = PlanContentTypes.parse(subtask.contentType);
    if (type == null || !type.isInline) return null;
    if (!_hasInlineContent(subtask.content)) return null;
    return PlanInlineBlock(
      contentType: type,
      content: subtask.content!,
      isVertical: subtask.isVerticalVideo,
    );
  }

  /// A subtask's recordings that can be played, in display order.
  static List<ChantAudioTrack> _tracks(List<PlanSubtaskAudio> audios) => [
    for (final audio in audios)
      if (normalizeAudioUrl(audio.audioUrl) case final url?)
        ChantAudioTrack(
          id: audio.id,
          title: audio.title.trim(),
          url: url,
          durationMs: audio.durationMs,
        ),
  ];

  /// The subtask's `audio_url`, else its first playable recording.
  static String? _ownAudioUrl(
    String? audioUrl,
    List<PlanSubtaskAudio> audios,
  ) => normalizeAudioUrl(audioUrl) ?? _tracks(audios).firstOrNull?.url;

  static bool _hasSourceText(String? sourceTextId) =>
      sourceTextId != null && sourceTextId.isNotEmpty;

  static bool _hasInlineContent(String? content) =>
      content != null && content.trim().isNotEmpty;
}
