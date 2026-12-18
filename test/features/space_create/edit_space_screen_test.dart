import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/auth_notifier.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/state/auth_state.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_profile.dart';
import 'package:flutter_pecha/features/group_profile/domain/repositories/group_profile_repository.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/onboarding/data/models/tradition_models.dart';
import 'package:flutter_pecha/features/space_create/data/space_create_remote_datasource.dart';
import 'package:flutter_pecha/features/space_create/domain/space_manage_models.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/screens/edit_space_screen.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import '../../core/analytics/recording_analytics_service.dart';

class _FixedContentLanguage extends StateNotifier<String>
    implements ContentLanguageNotifier {
  _FixedContentLanguage() : super('en');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Signed out, so the joined-spaces refresh after saving is a no-op.
class _SignedOutAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedOutAuth() : super(const AuthState(isLoggedIn: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProfileRepository implements GroupProfileRepositoryInterface {
  final refreshed = <String>[];

  @override
  Future<Either<Failure, GroupProfile>> refreshGroupProfile(
    String groupId, {
    required String language,
  }) async {
    refreshed.add(groupId);
    return const Left(ServerFailure('not needed'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDatasource extends SpaceCreateRemoteDatasource {
  _FakeDatasource() : super(dio: Dio());

  final updates = <UpdateSpaceRequest>[];
  final linkWrites = <List<SpaceSocialLink>>[];
  Object? linksError;

  @override
  Future<List<Tradition>> fetchTraditions() async => const [
    Tradition(code: 'tibetan', name: 'Vajrayana'),
    Tradition(code: 'pali', name: 'Theravada'),
  ];

  @override
  Future<SpaceManageDetail> fetchSpaceForEdit(String spaceId) async {
    return SpaceManageDetail.fromJson({
      'id': spaceId,
      'is_public': true,
      'tradition': {'code': 'pali'},
      'metadata': [
        {
          'title': 'Morning Sit',
          'sub_title': 'Daily',
          'description': 'Short',
          'description_long': 'We sit.',
          'language': 'EN',
        },
      ],
      'social_links': [
        {'platform': 'website', 'url': 'https://sit.org'},
      ],
    });
  }

  @override
  Future<void> updateSpace(String spaceId, UpdateSpaceRequest request) async {
    updates.add(request);
  }

  @override
  Future<void> replaceSocialLinks(
    String spaceId,
    List<SpaceSocialLink> links,
  ) async {
    final error = linksError;
    if (error != null) {
      linksError = null;
      throw error;
    }
    linkWrites.add(links);
  }
}

Future<void> _pumpHost(
  WidgetTester tester,
  _FakeDatasource datasource,
  _FakeProfileRepository repository,
  ValueChanged<bool?> onResult, {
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
        groupProfileRepositoryProvider.overrideWithValue(repository),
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
                      () async => onResult(
                        await EditSpaceScreen.open(context, spaceId: 'space-1'),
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

SpacePrimaryButton _saveButton(WidgetTester tester) =>
    tester.widget<SpacePrimaryButton>(find.byType(SpacePrimaryButton));

void main() {
  testWidgets('fills the form and keeps Save off until something changes', (
    tester,
  ) async {
    final datasource = _FakeDatasource();
    await _pumpHost(tester, datasource, _FakeProfileRepository(), (_) {});

    expect(find.text('Edit space'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Morning Sit'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'https://sit.org'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Morning Sit'),
      'Evening Sit',
    );
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNotNull);

    // Back to what it was: nothing to save again.
    await tester.enterText(
      find.widgetWithText(TextField, 'Evening Sit'),
      'Morning Sit',
    );
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('saves only the text, keeping the Studio-only fields', (
    tester,
  ) async {
    final datasource = _FakeDatasource();
    final repository = _FakeProfileRepository();
    bool? result;
    await _pumpHost(tester, datasource, repository, (value) => result = value);

    await tester.enterText(
      find.widgetWithText(TextField, 'Morning Sit'),
      'Evening Sit',
    );
    await tester.pump();
    final save = find.byType(SpacePrimaryButton);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(datasource.updates.single.toJson(), {
      'metadata': [
        {
          'language': 'EN',
          'title': 'Evening Sit',
          'sub_title': 'Daily',
          'description': 'Short',
          'description_long': 'We sit.',
        },
      ],
    });
    expect(datasource.linkWrites, isEmpty);
    expect(repository.refreshed, ['space-1']);
    expect(result, isTrue);
  });

  testWidgets('when only the links fail, a retry saves just the links', (
    tester,
  ) async {
    final datasource = _FakeDatasource()..linksError = Exception('down');
    final repository = _FakeProfileRepository();
    bool? result;
    await _pumpHost(tester, datasource, repository, (value) => result = value);

    await tester.enterText(
      find.widgetWithText(TextField, 'Morning Sit'),
      'Evening Sit',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'https://sit.org'),
      'www.evening.org',
    );
    await tester.pump();
    final save = find.byType(SpacePrimaryButton);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(datasource.updates, hasLength(1));
    expect(datasource.linkWrites, isEmpty);
    expect(result, isNull);
    // The saved title shows on the space page already.
    expect(repository.refreshed, ['space-1']);
    // Only the links are left to save.
    expect(_saveButton(tester).onPressed, isNotNull);

    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(datasource.updates, hasLength(1), reason: 'details not sent again');
    expect(datasource.linkWrites.single.single.url, 'https://www.evening.org');
    expect(result, isTrue);
  });

  testWidgets('a link that does not fit its type blocks the save', (
    tester,
  ) async {
    final datasource = _FakeDatasource();
    await _pumpHost(tester, datasource, _FakeProfileRepository(), (_) {});

    final addLink = find.text('+ Add link');
    await tester.ensureVisible(addLink);
    await tester.tap(addLink);
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNotNull);

    final save = find.byType(SpacePrimaryButton);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid link for this type'), findsOneWidget);
    expect(datasource.updates, isEmpty);
    expect(datasource.linkWrites, isEmpty);
  });

  testWidgets('saved details count when the links fail; the retry adds links', (
    tester,
  ) async {
    final analytics = RecordingAnalyticsService();
    final datasource = _FakeDatasource()..linksError = Exception('down');
    await _pumpHost(
      tester,
      datasource,
      _FakeProfileRepository(),
      (_) {},
      analytics: analytics,
    );
    List<Map<String, Object?>> updates() => [
      for (final e in analytics.events)
        if (e.name == AnalyticsEvents.spaceUpdated) e.properties,
    ];

    await tester.enterText(
      find.widgetWithText(TextField, 'Morning Sit'),
      'Evening Sit',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'https://sit.org'),
      'www.evening.org',
    );
    await tester.pump();
    final save = find.byType(SpacePrimaryButton);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    // The title was saved, the links were not.
    expect(updates(), hasLength(1));
    expect(updates().single[AnalyticsProperties.textsChanged], isTrue);
    expect(updates().single[AnalyticsProperties.linksChanged], isFalse);

    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    // The retry sends only the links, and counts only them.
    expect(updates(), hasLength(2));
    expect(updates().last[AnalyticsProperties.textsChanged], isFalse);
    expect(updates().last[AnalyticsProperties.linksChanged], isTrue);
  });
}
