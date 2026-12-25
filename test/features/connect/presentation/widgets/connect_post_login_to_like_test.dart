import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/analytics/no_op_analytics_service.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/connect/domain/entities/connect_post.dart';
import 'package:flutter_pecha/features/connect/presentation/widgets/connect_post_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _guestAccount = AuthState(isLoggedIn: true, isGuestAccount: true);

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth() : super(_guestAccount);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('who has to log in before liking', () {
    expect(const AuthState(isLoggedIn: false).mustLogInToLike, isTrue);
    expect(
      const AuthState(isLoggedIn: true, isGuest: true).mustLogInToLike,
      isTrue,
    );
    expect(const AuthState(isLoggedIn: true).mustLogInToLike, isFalse);
    // Only in an app with the switch on, such as DoKAA.
    expect(_guestAccount.mustLogInToLike, Brand.featureLoginToLike);
  });

  testWidgets(
    'a guest account tapping the heart is asked to log in',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            analyticsServiceProvider.overrideWithValue(
              const NoOpAnalyticsService(),
            ),
            authProvider.overrideWith((ref) => _Auth()),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ConnectPostCard(
                post: ConnectPost(
                  id: 'a',
                  groupId: 'g',
                  caption: 'Torgya',
                  status: 'PUBLISHED',
                  creatorName: '',
                  groupName: 'DoKAA',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byIcon(AppAssets.heart));
      await tester.pumpAndSettle();

      expect(find.byType(LoginDrawer), findsOneWidget);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(LoginDrawer)))!;
      expect(find.text(l10n.continueWithGoogle), findsOneWidget);
    },
    skip: !Brand.featureLoginToLike,
  );
}
