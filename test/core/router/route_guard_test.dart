import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/router/route_guard.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Builds a [GoRouter] whose redirect calls [RouteGuard.redirect] with the
  /// supplied [authState]. Because the onboarding flag now lives on [AuthState]
  /// there is nothing to mock — the guard is fully synchronous.
  GoRouter _buildRouter(
    AuthState authState, {
    String initialLocation = '/home',
    String? spaceEntryLocation,
  }) {
    return GoRouter(
      initialLocation: initialLocation,
      redirect: (context, state) => RouteGuard.redirect(
        context,
        state,
        authState,
        getPendingRoute: () => null,
        setPendingRoute: (_) {},
        spaceEntryLocation: spaceEntryLocation,
      ),
      routes: [
        GoRoute(path: '/home', builder: (_, __) => const Text('home')),
        GoRoute(
          path: '/onboarding',
          builder: (_, __) => const Text('onboarding'),
        ),
        GoRoute(path: '/splash', builder: (_, __) => const Text('splash')),
        GoRoute(path: '/login', builder: (_, __) => const Text('login')),
        GoRoute(
          path: '/home/timers',
          builder: (_, __) => const Text('timers'),
        ),
        GoRoute(
          path: '/home/events/:eventId',
          builder:
              (_, state) => Text('event ${state.pathParameters['eventId']}'),
        ),
      ],
    );
  }

  testWidgets('a new person goes to onboarding, never to the login page', (
    tester,
  ) async {
    for (final state in const [
      // The guest account is there, or could not be made yet.
      AuthState(
        isLoggedIn: true,
        isGuestAccount: true,
        hasCompletedOnboarding: false,
      ),
      AuthState(isLoggedIn: false, hasCompletedOnboarding: false),
    ]) {
      for (final from in ['/home', '/splash', '/home/events/e1']) {
        final router = _buildRouter(state, initialLocation: from);
        await tester.pumpWidget(
          MaterialApp.router(key: UniqueKey(), routerConfig: router),
        );
        await tester.pumpAndSettle();
        expect(find.text('onboarding'), findsOneWidget, reason: '$from $state');
      }
    }
  });

  testWidgets('sends a guest following a timer link Home', (tester) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, isGuest: true),
      initialLocation: '/home/timers',
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
    expect(find.text('timers'), findsNothing);
  });

  testWidgets('opens timers for a signed-in user', (tester) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: true),
      initialLocation: '/home/timers',
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('timers'), findsOneWidget);
  });

  testWidgets('stays on /home when onboarding is completed', (tester) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: true),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('redirects to /onboarding when onboarding is not completed', (
    tester,
  ) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: false),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('onboarding'), findsOneWidget);
  });

  testWidgets('does not enforce onboarding when status is null (e.g. offline launch)', (
    tester,
  ) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: null),
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    // null = status unknown — skip enforcement, stay on /home
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('redirects authenticated user away from /onboarding when completed', (
    tester,
  ) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: true, hasCompletedOnboarding: true),
      initialLocation: '/onboarding',
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('redirects unauthenticated user from /home to /login', (
    tester,
  ) async {
    final router = _buildRouter(const AuthState(isLoggedIn: false));

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('login'), findsOneWidget);
  });

  testWidgets('shows /splash while auth is loading', (tester) async {
    final router = _buildRouter(
      const AuthState(isLoggedIn: false, isLoading: true),
      initialLocation: '/splash',
    );

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('splash'), findsOneWidget);
  });

  group('space entry link (#1274)', () {
    const entryLocation = '/home/events/evt1?from=deep_link';

    testWidgets('keeps a signed-out user on its event page', (tester) async {
      final router = _buildRouter(
        const AuthState(isLoggedIn: false),
        initialLocation: entryLocation,
        spaceEntryLocation: entryLocation,
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('event evt1'), findsOneWidget);
    });

    testWidgets('sends a signed-out user to login without one', (tester) async {
      final router = _buildRouter(
        const AuthState(isLoggedIn: false),
        initialLocation: entryLocation,
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('login'), findsOneWidget);
    });

    testWidgets('keeps a new account on the event page, not onboarding', (
      tester,
    ) async {
      final router = _buildRouter(
        const AuthState(isLoggedIn: true, hasCompletedOnboarding: false),
        initialLocation: entryLocation,
        spaceEntryLocation: entryLocation,
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('event evt1'), findsOneWidget);
    });

    for (final from in ['/login', '/onboarding']) {
      testWidgets('sends a signed-in user from $from to the event page', (
        tester,
      ) async {
        final router = _buildRouter(
          const AuthState(isLoggedIn: true, hasCompletedOnboarding: false),
          initialLocation: from,
          spaceEntryLocation: entryLocation,
        );

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(find.text('event evt1'), findsOneWidget);
      });
    }

    testWidgets('sends a new account elsewhere to the event, via onboarding', (
      tester,
    ) async {
      final router = _buildRouter(
        const AuthState(isLoggedIn: true, hasCompletedOnboarding: false),
        spaceEntryLocation: entryLocation,
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('event evt1'), findsOneWidget);
    });

    testWidgets('does not open the event page for a guest at login', (
      tester,
    ) async {
      final router = _buildRouter(
        const AuthState(isLoggedIn: true, isGuest: true),
        initialLocation: '/login',
        spaceEntryLocation: entryLocation,
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('home'), findsOneWidget);
    });
  });
}
