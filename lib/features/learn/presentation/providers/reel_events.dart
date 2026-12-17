import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/providers/reels_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Collects the feed's view events and sends them to `POST /posts/events`
/// in batches: every [interval], when the app goes to the background, and
/// when the Learn tab closes. Events that fail to send are dropped; they only
/// feed ranking and the space's view counts.
class ReelEventsQueue with WidgetsBindingObserver {
  ReelEventsQueue(this._send) {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(interval, (_) => flush());
  }

  final Future<void> Function(List<ReelEvent> events) _send;
  final _pending = <ReelEvent>[];

  /// Told of each event as it is added: the Learn screen counts a visit's
  /// reels for PostHog from the same moments the backend gets.
  final _listeners = <void Function(String reelId, ReelEventType type)>[];

  void addListener(void Function(String reelId, ReelEventType type) l) =>
      _listeners.add(l);

  void removeListener(void Function(String reelId, ReelEventType type) l) =>
      _listeners.remove(l);
  final _logger = AppLogger('ReelEventsQueue');
  late final Timer _timer;

  static const interval = Duration(seconds: 10);
  static const maxBatch = 100;

  void add(String reelId, ReelEventType type, {int? watchMs}) {
    _pending.add(
      ReelEvent(
        postId: reelId,
        type: type,
        occurredAt: DateTime.now(),
        watchMs: watchMs,
      ),
    );
    // A listener only counts for analytics: one that fails must not keep
    // the event from the backend (WeBuddhist-app#1396).
    for (final listener in [..._listeners]) {
      try {
        listener(reelId, type);
      } catch (e, stack) {
        _logger.warning('A reel event listener failed: $e\n$stack');
      }
    }
    if (_pending.length >= maxBatch) flush();
  }

  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final batch = _pending.take(maxBatch).toList();
    _pending.removeRange(0, batch.length);
    try {
      await _send(batch);
    } catch (e) {
      _logger.warning('Dropped ${batch.length} reel events: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      flush();
    }
  }

  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    flush();
  }
}

final reelEventsQueueProvider = Provider.autoDispose<ReelEventsQueue>((ref) {
  final remote = ref.watch(reelsRemoteDatasourceProvider);
  final queue = ReelEventsQueue(remote.sendEvents);
  ref.onDispose(queue.dispose);
  return queue;
});

/// Follows one reel's time on screen and reports it: `view_started` when it
/// becomes the visible reel, `engaged_view` after [engagedAfter] of watching
/// (or the second slide), `completed` at the end (or the last slide), and
/// `watch_time` when it stops being visible.
class ReelViewSession {
  ReelViewSession({required this.reelId, required this.queue}) {
    queue.add(reelId, ReelEventType.viewStarted);
  }

  final String reelId;
  final ReelEventsQueue queue;

  static const engagedAfter = Duration(seconds: 3);

  final _watch = Stopwatch();
  bool _engaged = false;
  bool _completed = false;
  bool _ended = false;

  /// Playback (or looking at slides) started or resumed.
  void resume() {
    if (_ended) return;
    _watch.start();
  }

  /// Paused, or the reel is no longer on screen.
  void pause() {
    _watch.stop();
    _checkEngaged();
  }

  /// Video position update, so engagement counts as it happens.
  void tick() => _checkEngaged();

  void markEngaged() {
    if (_engaged || _ended) return;
    _engaged = true;
    queue.add(reelId, ReelEventType.engagedView);
  }

  void markCompleted() {
    if (_completed || _ended) return;
    markEngaged();
    _completed = true;
    queue.add(reelId, ReelEventType.completed);
  }

  void fullTeachingTapped() => queue.add(reelId, ReelEventType.fullTeachingTap);

  /// The reel left the screen; reports the time watched.
  void end() {
    if (_ended) return;
    pause();
    _ended = true;
    final ms = _watch.elapsedMilliseconds;
    if (ms > 0) queue.add(reelId, ReelEventType.watchTime, watchMs: ms);
  }

  void _checkEngaged() {
    if (!_engaged && _watch.elapsed >= engagedAfter) markEngaged();
  }
}
