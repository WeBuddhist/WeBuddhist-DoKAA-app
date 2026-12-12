import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/recitation/data/datasource/recitation_live_client.dart';
import 'package:flutter_pecha/features/recitation/presentation/providers/recitation_live_notifier.dart';
import 'package:flutter_pecha/features/recitation/presentation/widgets/recitation_follow_live_button.dart';
import 'package:flutter_pecha/features/recitation/presentation/widgets/recitation_live_sync_toggle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../reader/fakes/fake_local_storage.dart';

class _FakeChannel implements WebSocketChannel {
  final incoming = StreamController<dynamic>();

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  late final WebSocketSink sink = _FakeSink();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeSink implements WebSocketSink {
  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _sessionInfo =
    '{"type":"session_info","event_id":"ev1","is_operator":false}';
const _position =
    '{"type":"position","event_id":"ev1","text_id":"t1",'
    '"segment_id":"s1","revision":1,"round_number":1}';
const _ended = '{"type":"session_ended"}';

/// Pumps the reader's two live controls, the Live pill at the top and Follow
/// live at the bottom, over a notifier whose socket the test feeds by hand.
Future<(RecitationLiveNotifier, _FakeChannel)> _pumpControls(
  WidgetTester tester,
) async {
  final channel = _FakeChannel();
  final notifier = RecitationLiveNotifier(
    eventId: 'ev1',
    restBaseUrl: 'https://api.example.com/api/v1',
    getToken: () async => 'tok',
    clientFactory: () => RecitationLiveClient(connect: (_) => channel),
    observeLifecycle: false,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        recitationLiveProvider.overrideWith((ref, id) => notifier),
        localStorageServiceProvider.overrideWithValue(FakeLocalStorage()),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(
            actions: const [RecitationLiveSyncToggle(eventId: 'ev1')],
          ),
          body: const Align(
            alignment: Alignment.bottomCenter,
            child: RecitationFollowLiveButton(eventId: 'ev1'),
          ),
        ),
      ),
    ),
  );
  // Token resolves and the socket opens.
  await tester.pump();
  await _send(tester, channel, _sessionInfo);
  return (notifier, channel);
}

/// One pump delivers the frame; the next draws the rebuild it caused.
Future<void> _send(
  WidgetTester tester,
  _FakeChannel channel,
  String frame,
) async {
  channel.incoming.add(frame);
  await tester.pump();
  await tester.pump();
}

/// Draws the change, lets the button's fade in or out run, and lets the
/// switch drop what faded out.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

final Finder _followLive = find.text('Follow live');

void main() {
  testWidgets('stays away while the page follows the room', (tester) async {
    final (_, channel) = await _pumpControls(tester);
    expect(_followLive, findsNothing);

    await _send(tester, channel, _position);
    await _settle(tester);

    expect(find.text('Live'), findsOneWidget);
    expect(_followLive, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows once the person leaves, and taps back in as Paused does', (
    tester,
  ) async {
    final (notifier, channel) = await _pumpControls(tester);
    await _send(tester, channel, _position);

    notifier.pauseFollowing();
    await _settle(tester);
    expect(find.text('Paused'), findsOneWidget);
    expect(_followLive, findsOneWidget);

    // Rejoining asks for a re-scroll to the live line, as the pill does.
    final requests = notifier.state.followRequest;
    await tester.tap(_followLive);
    await _settle(tester);

    expect(notifier.state.followMode, RecitationLiveFollowMode.following);
    expect(notifier.state.followRequest, requests + 1);
    expect(find.text('Live'), findsOneWidget);
    expect(_followLive, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('goes when the session ends', (tester) async {
    final (notifier, channel) = await _pumpControls(tester);
    await _send(tester, channel, _position);
    notifier.pauseFollowing();
    await _settle(tester);
    expect(_followLive, findsOneWidget);

    await _send(tester, channel, _ended);
    await _settle(tester);

    expect(_followLive, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
