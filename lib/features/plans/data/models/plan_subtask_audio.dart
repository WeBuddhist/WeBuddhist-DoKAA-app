/// One recording of a plan subtask, from the subtask's `audios` list.
///
/// A subtask can offer several, such as the same text read in Tibetan and
/// in Ladakhi. The subtask's own `audio_url` mirrors the first one.
class PlanSubtaskAudio {
  final String id;
  final String title;
  final String audioUrl;
  final int? durationMs;
  final int displayOrder;

  const PlanSubtaskAudio({
    required this.id,
    required this.title,
    required this.audioUrl,
    this.durationMs,
    this.displayOrder = 0,
  });

  factory PlanSubtaskAudio.fromJson(Map<String, dynamic> json) {
    return PlanSubtaskAudio(
      id: json['id'].toString(),
      title: (json['title'] as String?) ?? '',
      audioUrl: (json['audio_url'] as String?) ?? '',
      durationMs: (json['duration_ms'] as num?)?.toInt(),
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
    );
  }

  /// The `audios` field as sent, in display order. Entries that are not
  /// objects or have no id are skipped; a missing field is an empty list.
  static List<PlanSubtaskAudio> listFromJson(Object? raw) {
    if (raw is! List) return const [];
    final audios = <PlanSubtaskAudio>[
      for (final entry in raw)
        if (entry is Map<String, dynamic> && entry['id'] != null)
          PlanSubtaskAudio.fromJson(entry),
    ];
    // Stable: the API order breaks ties.
    final indexed =
        audios.asMap().entries.toList()..sort((a, b) {
          final byOrder = a.value.displayOrder.compareTo(b.value.displayOrder);
          return byOrder != 0 ? byOrder : a.key.compareTo(b.key);
        });
    return List.unmodifiable(indexed.map((e) => e.value));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'audio_url': audioUrl,
    'duration_ms': durationMs,
    'display_order': displayOrder,
  };
}
