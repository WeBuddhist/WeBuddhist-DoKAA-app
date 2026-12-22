import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_provider.dart';
import 'package:flutter_pecha/features/onboarding/data/datasource/onboarding_remote_datasource.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_tradition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../reader/fakes/fake_local_storage.dart';

class _FakeRemoteDatasource extends OnboardingRemoteDatasource {
  _FakeRemoteDatasource() : super(dio: Dio());

  final saved = <String>[];

  @override
  Future<List<TraditionPath>> fetchTraditionOnboardingPaths({
    required String language,
  }) async => const [
    TraditionPath(code: 'pali', title: 'Theravada', description: ''),
    TraditionPath(code: 'tibetan', title: 'Vajrayana', description: ''),
  ];

  @override
  Future<void> saveUserTradition(SaveTraditionRequest request) async {
    saved.add(request.traditionCode);
  }
}

void main() {
  late _FakeRemoteDatasource datasource;

  setUp(() => datasource = _FakeRemoteDatasource());

  Future<void> pumpScreen(
    WidgetTester tester, {
    required VoidCallback onNext,
    GroupEvent? event,
    bool isSaving = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          traditionSelectionProvider.overrideWith((ref) {
            final notifier = TraditionSelectionNotifier(
              remoteDatasource: datasource,
              language: 'en',
            );
            if (event?.traditionCode case final code?) {
              notifier.preselect({code});
            }
            return notifier;
          }),
          contentLanguageProvider.overrideWith(
            (ref) =>
                ContentLanguageNotifier(localStorageService: FakeLocalStorage()),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OnboardingScreenTradition(
            onNext: onNext,
            onBack: () {},
            event: event,
            isSaving: isSaving,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  ElevatedButton continueButton(WidgetTester tester) =>
      tester.widget<ElevatedButton>(find.byType(ElevatedButton));

  testWidgets('without an event one has to be chosen; nothing is saved yet', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(tester, onNext: () => calls++);
    expect(continueButton(tester).onPressed, isNull);

    await tester.tap(find.text('Vajrayana'));
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();

    expect(calls, 1);
    expect(datasource.saved, isEmpty);
  });

  testWidgets("an event's tradition is checked, and the page says why", (
    tester,
  ) async {
    await pumpScreen(
      tester,
      onNext: () {},
      event: const GroupEvent(
        id: 'e1',
        groupId: 'g1',
        title: 'Kagyu Monlam',
        traditionCode: 'tibetan',
      ),
    );

    expect(
      find.text('Vajrayana is chosen to match Kagyu Monlam.'),
      findsOneWidget,
    );
    expect(continueButton(tester).onPressed, isNotNull);
  });

  testWidgets('nothing can be changed while onboarding is saved', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(
      tester,
      onNext: () => calls++,
      event: const GroupEvent(id: 'e', groupId: 'g', traditionCode: 'pali'),
      isSaving: true,
    );

    expect(continueButton(tester).onPressed, isNull);
    await tester.tap(find.text('Vajrayana'));
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OnboardingScreenTradition)),
    );
    expect(container.read(traditionSelectionProvider).selectedCodes, {'pali'});
    expect(calls, 0);
  });
}
