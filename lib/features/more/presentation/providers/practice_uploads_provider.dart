import 'package:flutter_pecha/features/mala/presentation/providers/mala_providers.dart';
import 'package:flutter_pecha/features/mala/presentation/providers/mala_sync_manager.dart';
import 'package:flutter_pecha/features/timer/presentation/providers/timers_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Waits until practice just done has reached the server, so that stats read
/// next include it. Gives up quietly, for example when offline.
final settlePracticeUploadsProvider = Provider<Future<void> Function()>((ref) {
  return () => Future.wait([
    ref.read(malaSyncManagerProvider).flushAfterIdle(SyncReason.screenLeave),
    _awaitTimerStops(ref),
  ]);
});

const _timerStopsTimeout = Duration(seconds: 10);
const _timerStopsPoll = Duration(milliseconds: 100);

/// Only waits. The timer screen has already started this upload, and a second
/// one beside it would send the same session twice.
Future<void> _awaitTimerStops(Ref ref) async {
  final local = ref.read(timersLocalDatasourceProvider);
  final userId = local.currentUserIdSync;
  if (userId == null || userId.isEmpty) return;

  final polls =
      _timerStopsTimeout.inMilliseconds ~/ _timerStopsPoll.inMilliseconds;
  for (var i = 0; i < polls; i++) {
    if (local.readPendingStops(userId).isEmpty) return;
    await Future<void>.delayed(_timerStopsPoll);
  }
}
