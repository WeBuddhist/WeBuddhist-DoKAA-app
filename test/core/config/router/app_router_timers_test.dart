import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/config/router/app_router.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../analytics/recording_analytics_service.dart';

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth() : super(const AuthState(isLoggedIn: true));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A router shaped like the app's: /home in a shell, /practice above it.
/// Before the fix, timers sat in the shell and this crashed with "A
/// GlobalKey was used multiple times" (the root navigator's).
GoRouter _router() {
  final root = GlobalKey<NavigatorState>(debugLabel: 'root');
  final shell = GlobalKey<NavigatorState>(debugLabel: 'shell');
  return GoRouter(
    navigatorKey: root,
    initialLocation: '/home',
    routes: [
      ShellRoute(
        navigatorKey: shell,
        builder: (context, state, child) => Scaffold(body: child),
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const Text('home'),
            routes: [
              GoRoute(
                path: 'timers',
                parentNavigatorKey: root,
                builder: (context, state) => const Text('timers'),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/practice',
        builder: (context, state) => const Text('practice explore'),
      ),
    ],
  );
}

void main() {
  test('the timer screens sit on the root navigator', () {
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Auth()),
        analyticsServiceProvider.overrideWithValue(RecordingAnalyticsService()),
      ],
    );
    addTearDown(container.dispose);
    final configuration = container.read(appRouterProvider).configuration;

    for (final path in [
      '/home/timers',
      '/home/timers/new',
      '/home/timers/edit',
      '/home/timers/active',
    ]) {
      final route = configuration.findMatch(Uri.parse(path)).routes.last;
      expect(
        (route as GoRoute).parentNavigatorKey,
        same(rootNavigatorKey),
        reason: path,
      );
    }
  });

  group('Practice explore → Timer', () {
    Future<void> openTimers(WidgetTester tester, GoRouter router) async {
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      // As in the app: Home, then Practice explore pushed over it.
      router.push('/practice');
      await tester.pumpAndSettle();
      router.push('/home/timers');
      await tester.pumpAndSettle();
    }

    testWidgets('opens the timers over Practice explore, and Back returns', (
      tester,
    ) async {
      final router = _router();
      await openTimers(tester, router);
      expect(tester.takeException(), isNull);
      expect(find.text('timers'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('practice explore'), findsOneWidget);
    });
  });
}
