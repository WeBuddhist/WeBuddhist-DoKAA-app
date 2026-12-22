import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/domain/entities/user.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/user_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/state/user_state.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/guest_name_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _pending = StateProvider<bool>((ref) => true);

class _User extends StateNotifier<UserState> implements UserNotifier {
  _User(this._ref) : super(UserState.loaded(const User(id: 'g1')));

  final Ref _ref;
  final saved = <String>[];
  String? error;

  @override
  Future<String?> saveProfile({
    required String displayName,
    String? aboutMe,
    String? avatarUrl,
    String? title,
    String? organization,
    String? location,
    List<String>? educations,
    List<Map<String, String>>? socialProfiles,
  }) async {
    if (error != null) return error;
    saved.add(displayName);
    _ref.read(_pending.notifier).state = false;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _User user;
  late List<bool> answers;

  Future<void> pump(WidgetTester tester, {bool needsName = true}) async {
    answers = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _pending.overrideWith((ref) => needsName),
          guestNeedsNameProvider.overrideWith((ref) => ref.watch(_pending)),
          userProvider.overrideWith((ref) => user = _User(ref)),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(userProvider);
              return Scaffold(
                body: TextButton(
                  onPressed:
                      () async =>
                          answers.add(await ensureGuestNamed(context, ref)),
                  child: const Text('Send'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
  }

  testWidgets('someone with a name is not asked', (tester) async {
    await pump(tester, needsName: false);
    expect(find.byType(GuestNameSheet), findsNothing);
    expect(answers, [true]);
  });

  testWidgets('a guest who skipped it is asked once, then goes on', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('What should we call you?'), findsOneWidget);
    expect(answers, isEmpty);

    await tester.enterText(find.byType(TextField), 'Pema');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(user.saved, ['Pema']);
    expect(answers, [true]);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.byType(GuestNameSheet), findsNothing);
    expect(answers, [true, true]);
  });

  testWidgets('closing it sends nothing', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byType(GuestNameSheet), findsNothing);
    expect(answers, [false]);
  });

  testWidgets('a name that cannot be saved keeps the sheet open', (
    tester,
  ) async {
    await pump(tester);
    user.error = 'boom';
    await tester.enterText(find.byType(TextField), 'Pema');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byType(GuestNameSheet), findsOneWidget);
    expect(answers, isEmpty);
  });
}
