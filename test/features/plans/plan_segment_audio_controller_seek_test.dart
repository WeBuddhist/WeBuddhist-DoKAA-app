import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_audio_progress.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_segment_audio_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_player.dart';

void main() {
  setUp(() {
    PlanSegmentAudioController.preferredSpeed = 1.0;
    PlanSegmentAudioController.preferredRepeat = false;
  });

  /// A plan task playing minutes 1–3 of a file, or the whole file when
  /// [whole] is set.
  ({PlanSegmentAudioController controller, FakeAudioPlayer player, List<int> done})
  task({bool whole = false}) {
    final player = FakeAudioPlayer();
    final done = <int>[];
    final controller = PlanSegmentAudioController(
      url: 'https://cdn/audio.mp3',
      startMs: whole ? 0 : 60000,
      endMs: whole ? null : 180000,
      onSegmentComplete: () => done.add(done.length + 1),
      createPlayer: () => player,
    );
    addTearDown(controller.dispose);
    return (controller: controller, player: player, done: done);
  }

  const thirty = Duration(seconds: 30);
  const fileAtThirty = Duration(seconds: 90); // 60 s start + 30 s

  test('while playing, jumps and keeps playing', () async {
    final (:controller, :player, done: _) = task();
    await controller.maybeAutoPlay();

    await controller.seekTo(thirty);

    expect(player.seeks.last, fileAtThirty);
    expect(player.playing, isTrue);
    expect(player.playCalls, 1);
    expect(controller.buttonState, PlanAudioButtonState.pause);
    expect(controller.progress.value.position, thirty);
  });

  test('while paused, jumps and stays paused; play resumes there', () async {
    final (:controller, :player, done: _) = task();
    await controller.maybeAutoPlay();
    await controller.toggle();

    await controller.seekTo(thirty);

    expect(player.seeks.last, fileAtThirty);
    expect(player.playing, isFalse);
    expect(controller.buttonState, PlanAudioButtonState.play);
    expect(controller.progress.value.position, thirty);

    final seeksBefore = player.seeks.length;
    await controller.toggle();
    expect(player.seeks, hasLength(seeksBefore));
    expect(player.position, fileAtThirty);
    expect(controller.buttonState, PlanAudioButtonState.pause);
  });

  test('before anything has loaded, the first play starts there', () async {
    final (:controller, :player, done: _) = task();

    await controller.seekTo(thirty);
    expect(player.seeks, isEmpty);
    expect(controller.progress.value.position, thirty);

    await controller.maybeAutoPlay();
    expect(player.seeks, [fileAtThirty]);
  });

  test('a drag to the far edge while playing pauses there', () async {
    final (:controller, :player, :done) = task();
    await controller.maybeAutoPlay();

    await controller.seekTo(const Duration(minutes: 10));
    final landed = const Duration(seconds: 180) - planSeekEndGuard;
    expect(player.seeks.last, landed);
    // Playing on would reach the end a moment later and finish the task.
    expect(player.playing, isFalse);
    expect(controller.buttonState, PlanAudioButtonState.play);

    player.advanceTo(landed);
    await pumpEventQueue();
    expect(done, isEmpty);

    // Play finishes the last moment, and only then the task.
    await controller.toggle();
    expect(player.playing, isTrue);
    player.advanceTo(const Duration(seconds: 180));
    await pumpEventQueue();
    expect(done, [1]);
  });

  test('with repeat on, a drag to the far edge plays on and loops', () async {
    PlanSegmentAudioController.preferredRepeat = true;
    final (:controller, :player, :done) = task();
    await controller.maybeAutoPlay();

    await controller.seekTo(const Duration(minutes: 10));
    final landed = const Duration(seconds: 180) - planSeekEndGuard;
    expect(player.seeks.last, landed);
    expect(player.playing, isTrue);
    expect(controller.buttonState, PlanAudioButtonState.pause);

    player.advanceTo(const Duration(seconds: 180));
    await pumpEventQueue();
    expect(player.seeks.last, const Duration(seconds: 60));
    expect(player.playing, isTrue);
    expect(controller.buttonState, PlanAudioButtonState.pause);
    expect(done, isEmpty);
  });

  test('a seek short of the edge keeps playing', () async {
    final (:controller, :player, done: _) = task();
    await controller.maybeAutoPlay();

    await controller.seekTo(const Duration(seconds: 119));

    expect(player.playing, isTrue);
    expect(controller.buttonState, PlanAudioButtonState.pause);
  });

  test('after the slice ends, seeking back lets it end again', () async {
    final (:controller, :player, :done) = task();
    await controller.maybeAutoPlay();
    player.advanceTo(const Duration(seconds: 180));
    await pumpEventQueue();
    expect(done, [1]);
    expect(controller.buttonState, PlanAudioButtonState.play);

    await controller.seekTo(thirty);
    // The player was still running past the end; the seek stops it.
    expect(player.playing, isFalse);
    expect(player.seeks.last, fileAtThirty);

    await controller.toggle();
    expect(player.playing, isTrue);
    player.advanceTo(const Duration(seconds: 120));
    await pumpEventQueue();
    expect(done, [1]);

    player.advanceTo(const Duration(seconds: 180));
    await pumpEventQueue();
    expect(done, [1, 2]);
  });

  test('after a whole file ends, the next play starts at the seek', () async {
    final (:controller, :player, :done) = task(whole: true);
    await controller.maybeAutoPlay();
    player.emitDuration(const Duration(seconds: 160));
    await pumpEventQueue();
    player.finish();
    await pumpEventQueue();
    expect(done, [1]);

    final seeksBefore = player.seeks.length;
    await controller.seekTo(const Duration(seconds: 54));
    expect(player.seeks, hasLength(seeksBefore));
    expect(controller.progress.value.position, const Duration(seconds: 54));

    await controller.toggle();
    expect(player.seeks.last, const Duration(seconds: 54));
    expect(controller.buttonState, PlanAudioButtonState.pause);
  });

  test('does nothing until the length is known', () async {
    final (:controller, :player, done: _) = task(whole: true);
    await controller.maybeAutoPlay();
    final seeksBefore = player.seeks.length;

    await controller.seekTo(thirty);

    expect(player.seeks, hasLength(seeksBefore));
    expect(controller.progress.value.position, Duration.zero);
  });
}
