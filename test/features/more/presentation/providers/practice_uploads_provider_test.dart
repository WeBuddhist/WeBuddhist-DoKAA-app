import 'package:flutter_pecha/features/mala/presentation/providers/mala_providers.dart';
import 'package:flutter_pecha/features/mala/presentation/providers/mala_sync_manager.dart';
import 'package:flutter_pecha/features/more/presentation/providers/practice_uploads_provider.dart';
import 'package:flutter_pecha/features/timer/data/datasource/timers_local_datasource.dart';
import 'package:flutter_pecha/features/timer/domain/repositories/timers_repository.dart';
import 'package:flutter_pecha/features/timer/presentation/providers/timers_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MalaSync extends Fake implements MalaSyncManager {
  int flushes = 0;

  @override
  Future<void> flushAfterIdle(SyncReason reason) async => flushes++;
}

class _TimerQueue extends Fake implements TimersLocalDatasource {
  List<PendingTimerStop> pending = const [];

  @override
  String? get currentUserIdSync => 'me';

  @override
  List<PendingTimerStop> readPendingStops(String userId) => pending;
}

/// Any call fails the test: sending the queue again would count it twice.
class _NoTimerUploads extends Fake implements TimersRepositoryInterface {}

const _stop = PendingTimerStop(
  id: 's',
  timerId: 't',
  durationMs: 600000,
  createdAtMs: 0,
);

void main() {
  late _MalaSync mala;
  late _TimerQueue queue;
  late ProviderContainer container;

  setUp(() {
    mala = _MalaSync();
    queue = _TimerQueue();
    container = ProviderContainer(
      overrides: [
        malaSyncManagerProvider.overrideWithValue(mala),
        timersLocalDatasourceProvider.overrideWithValue(queue),
        timersDomainRepositoryProvider.overrideWithValue(_NoTimerUploads()),
      ],
    );
    addTearDown(container.dispose);
  });

  testWidgets('sends the mala counts and waits for the timer upload', (
    tester,
  ) async {
    queue.pending = const [_stop];
    var settled = false;
    container.read(settlePracticeUploadsProvider)().then((_) => settled = true);

    await tester.pump(const Duration(seconds: 1));
    expect(mala.flushes, 1);
    expect(settled, isFalse);

    queue.pending = const [];
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(settled, isTrue);
  });

  testWidgets('gives up on a timer that cannot upload', (tester) async {
    queue.pending = const [_stop];
    var settled = false;
    container.read(settlePracticeUploadsProvider)().then((_) => settled = true);

    for (var i = 0; i < 101; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(settled, isTrue);
  });
}
