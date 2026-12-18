import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/domain/failures/login_failure.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/screens/email_login_screen.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/utils/auth_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the auth notifier: records what the screen asks for and
/// answers with what the test set.
class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth() : super(const AuthState(isLoggedIn: false));

  LoginFailure? loginResult;
  LoginFailure? registerResult;
  LoginFailure? resetResult;

  final List<({String email, String password})> logins = [];
  final List<({String first, String? last, String email, String password})>
  registrations = [];
  final List<String> resets = [];

  @override
  Future<LoginFailure?> loginWithEmail({
    required String email,
    required String password,
    AuthSource? source,
  }) async {
    logins.add((email: email, password: password));
    if (loginResult == null) signIn();
    return loginResult;
  }

  @override
  Future<LoginFailure?> registerWithEmail({
    required String firstName,
    String? lastName,
    required String email,
    required String password,
    AuthSource? source,
  }) async {
    registrations.add((
      first: firstName,
      last: lastName,
      email: email,
      password: password,
    ));
    if (registerResult == null) signIn();
    return registerResult;
  }

  @override
  Future<LoginFailure?> requestPasswordReset(
    String email, {
    AuthSource? source,
  }) async {
    resets.add(email);
    return resetResult;
  }

  void signIn() => state = state.copyWith(isLoggedIn: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('isPlausibleEmail', () {
    test('takes an address and refuses what is not one', () {
      expect(isPlausibleEmail('pema@example.com'), isTrue);
      expect(isPlausibleEmail(' pema@mail.example.org '), isTrue);
      expect(isPlausibleEmail('pema'), isFalse);
      expect(isPlausibleEmail('pema@example'), isFalse);
      expect(isPlausibleEmail('@example.com'), isFalse);
    });
  });

  group('EmailLoginScreen', () {
    late _Auth auth;

    /// Opens the screen from a button, the way the login page does, so the
    /// screen has a route of its own to close.
    Future<AppLocalizations> open(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((ref) => auth)],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder:
                  (context) => Scaffold(
                    body: TextButton(
                      onPressed:
                          () => EmailLoginScreen.open(
                            context,
                            source: AuthSource.loginPage,
                          ),
                      child: const Text('open'),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return AppLocalizations.of(
        tester.element(find.byType(EmailLoginScreen)),
      )!;
    }

    final email = find.byKey(const Key('email_login_email'));
    final password = find.byKey(const Key('email_login_password'));
    final confirm = find.byKey(const Key('email_login_confirm_password'));

    setUp(() => auth = _Auth());

    testWidgets('signs in and closes', (tester) async {
      final l10n = await open(tester);

      await tester.enterText(email, 'pema@example.com');
      await tester.enterText(password, 'secret-123');
      await tester.tap(find.text(l10n.email_login_sign_in));
      await tester.pumpAndSettle();

      expect(auth.logins.single, (
        email: 'pema@example.com',
        password: 'secret-123',
      ));
      expect(find.byType(EmailLoginScreen), findsNothing);
    });

    testWidgets('checks the email and password before sending', (tester) async {
      final l10n = await open(tester);

      await tester.enterText(email, 'pema');
      await tester.tap(find.text(l10n.email_login_sign_in));
      await tester.pump();

      expect(find.text(l10n.email_login_error_invalid_email), findsOneWidget);
      expect(
        find.text(l10n.email_login_error_password_required),
        findsOneWidget,
      );
      expect(auth.logins, isEmpty);
    });

    testWidgets('a wrong password keeps the screen up and says so', (
      tester,
    ) async {
      auth.loginResult = const LoginFailure(
        'Email login failed',
        LoginFailureReason.invalidCredentials,
      );
      final l10n = await open(tester);

      await tester.enterText(email, 'pema@example.com');
      await tester.enterText(password, 'wrong-one');
      await tester.tap(find.text(l10n.email_login_sign_in));
      await tester.pumpAndSettle();

      expect(
        find.text(l10n.email_login_error_wrong_credentials),
        findsOneWidget,
      );
      expect(find.byType(EmailLoginScreen), findsOneWidget);
    });

    testWidgets('creates an account with a name, and works at once', (
      tester,
    ) async {
      final l10n = await open(tester);
      await tester.tap(find.byKey(const Key('email_login_switch_mode')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('email_login_first_name')),
        'Pema',
      );
      await tester.enterText(email, 'pema@example.com');
      await tester.enterText(password, 'short');
      await tester.tap(find.text(l10n.email_login_create_account));
      await tester.pump();
      // Like the website: both names, and the password typed twice.
      expect(
        find.text(l10n.email_login_error_last_name_required),
        findsOneWidget,
      );
      expect(
        find.text(l10n.email_login_error_passwords_differ),
        findsOneWidget,
      );
      expect(auth.registrations, isEmpty);

      await tester.enterText(
        find.byKey(const Key('email_login_last_name')),
        'Lhamo',
      );
      await tester.enterText(password, 'long-enough');
      await tester.enterText(confirm, 'long-enough');
      await tester.tap(find.text(l10n.email_login_create_account));
      await tester.pumpAndSettle();

      expect(auth.registrations.single, (
        first: 'Pema',
        last: 'Lhamo',
        email: 'pema@example.com',
        password: 'long-enough',
      ));
      expect(find.byType(EmailLoginScreen), findsNothing);
    });

    testWidgets('a taken email on sign-up says so', (tester) async {
      auth.registerResult = const LoginFailure(
        'Email login failed',
        LoginFailureReason.emailTaken,
      );
      final l10n = await open(tester);
      await tester.tap(find.byKey(const Key('email_login_switch_mode')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('email_login_first_name')),
        'Pema',
      );
      await tester.enterText(
        find.byKey(const Key('email_login_last_name')),
        'Lhamo',
      );
      await tester.enterText(email, 'pema@example.com');
      await tester.enterText(password, 'long-enough');
      await tester.enterText(confirm, 'long-enough');
      await tester.tap(find.text(l10n.email_login_create_account));
      await tester.pumpAndSettle();

      expect(find.text(l10n.email_login_error_email_taken), findsOneWidget);
    });

    testWidgets('forgot password sends a link to the typed email', (
      tester,
    ) async {
      final l10n = await open(tester);
      await tester.enterText(email, 'pema@example.com');
      await tester.tap(find.text(l10n.email_login_forgot_password));
      await tester.pumpAndSettle();

      // The email carries over from sign-in.
      await tester.tap(find.text(l10n.email_reset_send));
      await tester.pumpAndSettle();

      expect(auth.resets.single, 'pema@example.com');
      expect(
        find.text(l10n.email_reset_sent('pema@example.com')),
        findsOneWidget,
      );

      await tester.tap(find.text(l10n.email_reset_back));
      await tester.pumpAndSettle();
      expect(find.text(l10n.email_login_sign_in), findsOneWidget);
    });

    testWidgets('a reset that fails says the link was not sent', (
      tester,
    ) async {
      auth.resetResult = const LoginFailure(
        'Server error',
        LoginFailureReason.unknown,
      );
      final l10n = await open(tester);
      await tester.enterText(email, 'pema@example.com');
      await tester.tap(find.text(l10n.email_login_forgot_password));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.email_reset_send));
      await tester.pumpAndSettle();

      expect(find.text(l10n.email_reset_error_generic), findsOneWidget);
      expect(find.text(l10n.login_error_generic), findsNothing);
      expect(find.text(l10n.email_reset_send), findsOneWidget);
    });
  });
}
