import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_pecha/features/space_create/data/space_create_remote_datasource.dart';
import 'package:flutter_pecha/features/space_create/domain/space_create_draft.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/create_space_screen.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/analytics/recording_analytics_service.dart';

class _FixedContentLanguage extends StateNotifier<String>
    implements ContentLanguageNotifier {
  _FixedContentLanguage() : super('en');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Signed out, so the joined-spaces refresh after publishing is a no-op.
class _SignedOutAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedOutAuth() : super(const AuthState(isLoggedIn: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDatasource extends SpaceCreateRemoteDatasource {
  _FakeDatasource() : super(dio: Dio());

  final uploads = <String>[];
  CreateSpaceRequest? created;
  final published = <String>[];
  Object? publishError;
  Object? createError;

  @override
  Future<List<Tradition>> fetchTraditions() async => const [
    Tradition(code: 'tibetan', name: 'Vajrayana'),
    Tradition(code: 'pali', name: 'Theravada'),
  ];

  @override
  Future<String> uploadImageFile(File file) async {
    uploads.add(file.path);
    return 'key-${uploads.length}';
  }

  @override
  Future<String> uploadImageBytes(List<int> bytes, String filename) async {
    uploads.add(filename);
    return 'key-${uploads.length}';
  }

  @override
  Future<String> createSpace(CreateSpaceRequest request) async {
    final error = createError;
    if (error != null) {
      createError = null;
      throw error;
    }
    created = request;
    return 'space-1';
  }

  @override
  Future<void> publishSpace(String spaceId) async {
    final error = publishError;
    if (error != null) {
      publishError = null;
      throw error;
    }
    published.add(spaceId);
  }
}

Future<void> _pumpHost(
  WidgetTester tester,
  _FakeDatasource datasource,
  ValueChanged<String?> onResult, {
  RecordingAnalyticsService? analytics,
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contentLanguageProvider.overrideWith((ref) => _FixedContentLanguage()),
        authProvider.overrideWith((ref) => _SignedOutAuth()),
        spaceCreateRemoteDatasourceProvider.overrideWithValue(datasource),
        analyticsServiceProvider.overrideWithValue(
          analytics ?? RecordingAnalyticsService(),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed:
                      () async =>
                          onResult(
                            await CreateSpaceScreen.open(
                              context,
                              source: SpaceCreateSource.yourSpaces,
                            ),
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
}

Finder get _createButton => find.text('Create practice space').last;

Future<void> _tapCreate(WidgetTester tester) async {
  await tester.ensureVisible(_createButton);
  await tester.tap(_createButton);
  await tester.pumpAndSettle();
}

Future<void> _pickTradition(WidgetTester tester, String name) async {
  // The hint, not the error under the field.
  final field = find.text('Choose a tradition').first;
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

void _dismissSnackBar(WidgetTester tester) {
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar();
}

Future<void> _acceptTerms(WidgetTester tester) async {
  final terms = find.textContaining('I have read and agree');
  await tester.ensureVisible(terms);
  // Left of the link, on the sentence.
  await tester.tapAt(tester.getTopLeft(terms) + const Offset(10, 8));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the Figma form with presets and Private by default', (
    tester,
  ) async {
    await _pumpHost(tester, _FakeDatasource(), (_) {});

    expect(find.text('Logo'), findsOneWidget);
    expect(find.text('Change logo'), findsOneWidget);
    expect(find.text('Change banner'), findsOneWidget);
    expect(find.text('Title & About'), findsOneWidget);
    expect(find.text('English title'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    // No "All": the backend would file the space under Vajrayana.
    expect(find.text('All'), findsNothing);
    expect(find.text('Choose a tradition'), findsOneWidget);
  });

  testWidgets('needs a tradition before creating', (tester) async {
    final datasource = _FakeDatasource();
    await _pumpHost(tester, datasource, (_) {});

    await tester.enterText(find.byType(TextField).first, 'Morning Sit');
    await _acceptTerms(tester);
    await _tapCreate(tester);

    // The hint and the error under the field.
    expect(find.text('Choose a tradition'), findsNWidgets(2));
    expect(datasource.created, isNull);
    expect(datasource.uploads, isEmpty);

    await _pickTradition(tester, 'Theravada');
    expect(find.text('Choose a tradition'), findsNothing);
  });

  testWidgets('a refused name is shown on the title, not as missing', (
    tester,
  ) async {
    final datasource =
        _FakeDatasource()
          ..createError = const SpaceNameRejectedException('bad word');
    await _pumpHost(tester, datasource, (_) {});

    await tester.enterText(find.byType(TextField).first, 'Bad name');
    await _pickTradition(tester, 'Theravada');
    await _acceptTerms(tester);
    await _tapCreate(tester);
    _dismissSnackBar(tester);
    await tester.pumpAndSettle();

    expect(find.text('Enter a title'), findsNothing);
    expect(
      find.text(
        'The space name contains inappropriate language. Please change it '
        'and try again.',
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).first, 'Good name');
    await tester.pump();
    expect(
      find.textContaining('inappropriate language'),
      findsNothing,
      reason: 'changing the title clears the error',
    );
  });

  testWidgets('a failed create retries without uploading the images again', (
    tester,
  ) async {
    final datasource = _FakeDatasource()..createError = Exception('down');
    String? result;
    await _pumpHost(tester, datasource, (id) => result = id);

    await tester.enterText(find.byType(TextField).first, 'Morning Sit');
    await _pickTradition(tester, 'Theravada');
    await _acceptTerms(tester);
    await _tapCreate(tester);
    expect(datasource.uploads, hasLength(2));
    expect(result, isNull);

    _dismissSnackBar(tester);
    await tester.pumpAndSettle();
    await _tapCreate(tester);

    expect(datasource.uploads, hasLength(2), reason: 'no second upload');
    expect(datasource.created!.avatarKey, 'key-1');
    expect(result, 'space-1');
  });

  testWidgets('needs the terms, then a title, before creating', (tester) async {
    final datasource = _FakeDatasource();
    await _pumpHost(tester, datasource, (_) {});

    // Disabled until the terms are accepted.
    await _tapCreate(tester);
    expect(find.text('Enter a title'), findsNothing);

    await _acceptTerms(tester);
    await _tapCreate(tester);

    expect(find.text('Enter a title'), findsOneWidget);
    expect(datasource.created, isNull);
    expect(datasource.uploads, isEmpty);
  });

  testWidgets('uploads the presets, creates, publishes and pops the id', (
    tester,
  ) async {
    final datasource = _FakeDatasource();
    String? result;
    await _pumpHost(tester, datasource, (id) => result = id);

    await tester.enterText(find.byType(TextField).first, '  Morning Sit  ');
    await _pickTradition(tester, 'Theravada');
    await _acceptTerms(tester);
    await _tapCreate(tester);

    expect(datasource.uploads, ['logo_lotus.png', 'banner_sunset.png']);
    final request = datasource.created!;
    expect(request.isPublic, isFalse);
    expect(request.traditionCode, 'pali');
    expect(request.avatarKey, 'key-1');
    expect(request.bannerKey, 'key-2');
    expect(request.metadata.single.title, 'Morning Sit');
    expect(request.metadata.single.language, 'en');
    expect(datasource.published, ['space-1']);
    expect(result, 'space-1');
  });

  testWidgets('a failed publish retries without creating a second space', (
    tester,
  ) async {
    final datasource = _FakeDatasource()..publishError = Exception('down');
    String? result;
    await _pumpHost(tester, datasource, (id) => result = id);

    await tester.enterText(find.byType(TextField).first, 'Morning Sit');
    await _pickTradition(tester, 'Vajrayana');
    await _acceptTerms(tester);
    await _tapCreate(tester);

    expect(
      find.text("Your space was saved but couldn't go live. Please try again."),
      findsOneWidget,
    );
    expect(result, isNull);

    datasource.created = null;
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await _tapCreate(tester);

    expect(datasource.created, isNull, reason: 'no second create');
    expect(datasource.uploads, hasLength(2));
    expect(datasource.published, ['space-1']);
    expect(result, 'space-1');
  });

  group('analytics', () {
    late RecordingAnalyticsService analytics;

    setUp(() => analytics = RecordingAnalyticsService());

    List<TrackedEvent> spaceEvents() => [
      for (final e in analytics.events)
        if (e.name.startsWith('space_')) e,
    ];

    testWidgets('opening the form says where from', (tester) async {
      await _pumpHost(
        tester,
        _FakeDatasource(),
        (_) {},
        analytics: analytics,
      );

      final opened = spaceEvents().single;
      expect(opened.name, AnalyticsEvents.spaceCreateOpened);
      expect(opened.properties, {AnalyticsProperties.source: 'your_spaces'});
    });

    testWidgets('a published space sends space_created, no names', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        _FakeDatasource(),
        (_) {},
        analytics: analytics,
      );

      await tester.enterText(find.byType(TextField).first, 'Morning Sit');
      await _pickTradition(tester, 'Theravada');
      await _acceptTerms(tester);
      await _tapCreate(tester);

      final created = spaceEvents().last;
      expect(created.name, AnalyticsEvents.spaceCreated);
      expect(created.properties, {
        AnalyticsProperties.groupId: 'space-1',
        AnalyticsProperties.isPublic: false,
        AnalyticsProperties.spaceTradition: 'theravada',
        AnalyticsProperties.languageCount: 1,
        AnalyticsProperties.customLogo: false,
        AnalyticsProperties.customBanner: false,
      });
    });

    testWidgets('a refused name sends name_rejected and no space_created', (
      tester,
    ) async {
      final datasource =
          _FakeDatasource()
            ..createError = const SpaceNameRejectedException('bad word');
      await _pumpHost(tester, datasource, (_) {}, analytics: analytics);

      await tester.enterText(find.byType(TextField).first, 'Bad name');
      await _pickTradition(tester, 'Theravada');
      await _acceptTerms(tester);
      await _tapCreate(tester);

      expect(spaceEvents().map((e) => e.name), [
        AnalyticsEvents.spaceCreateOpened,
        AnalyticsEvents.spaceCreateFailed,
      ]);
      expect(spaceEvents().last.properties, {
        AnalyticsProperties.reason: 'name_rejected',
      });
    });

    testWidgets('a publish retry still counts the languages it was named in', (
      tester,
    ) async {
      final datasource = _FakeDatasource()..publishError = Exception('down');
      await _pumpHost(tester, datasource, (_) {}, analytics: analytics);

      await tester.enterText(find.byType(TextField).first, 'Morning Sit');
      await _pickTradition(tester, 'Vajrayana');
      await _acceptTerms(tester);
      await _tapCreate(tester);
      _dismissSnackBar(tester);
      await tester.pumpAndSettle();
      await _tapCreate(tester);

      expect(spaceEvents().map((e) => e.name), [
        AnalyticsEvents.spaceCreateOpened,
        AnalyticsEvents.spaceCreateFailed,
        AnalyticsEvents.spaceCreated,
      ]);
      expect(spaceEvents()[1].properties[AnalyticsProperties.reason], 'error');
      expect(
        spaceEvents().last.properties[AnalyticsProperties.languageCount],
        1,
      );
      expect(
        spaceEvents().last.properties[AnalyticsProperties.spaceTradition],
        'vajrayana',
      );
    });
  });
}
