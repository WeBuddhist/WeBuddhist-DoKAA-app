import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/analytics/analytics_events.dart';
import 'package:flutter_pecha/core/analytics/analytics_providers.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/practice/data/models/chant_book_owner.dart';
import 'package:flutter_pecha/features/practice/data/models/my_recitation_collection_models.dart';
import 'package:flutter_pecha/features/practice/data/repositories/my_recitation_collections_repository.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/my_recitation_collections_providers.dart';
import 'package:flutter_pecha/features/space_practices/presentation/space_practice_actions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/recording_analytics_service.dart';

/// Holds `createCollection` open until the test completes it.
class _PendingRepository implements MyRecitationCollectionsRepository {
  final created = Completer<Either<Failure, MyRecitationCollectionModel>>();

  @override
  Future<Either<Failure, MyRecitationCollectionModel>> createCollection({
    required String name,
    required String imgUrl,
    ChantBookOwner owner = ChantBookOwner.me,
  }) => created.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a book created after the admin left is still counted', (
    tester,
  ) async {
    final analytics = RecordingAnalyticsService();
    final repository = _PendingRepository();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, _) => Scaffold(
                body: Consumer(
                  builder:
                      (context, ref, _) => TextButton(
                        onPressed:
                            () => createSpaceChantBook(
                              context,
                              ref,
                              spaceId: 's1',
                            ),
                        child: const Text('New'),
                      ),
                ),
              ),
        ),
        GoRoute(
          path: '/elsewhere',
          builder: (_, _) => const Scaffold(body: Text('Elsewhere')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          analyticsServiceProvider.overrideWithValue(analytics),
          myRecitationCollectionsRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );

    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Morning chants');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    // The admin leaves while the server is still creating the book.
    router.go('/elsewhere');
    await tester.pumpAndSettle();
    expect(find.text('New'), findsNothing);

    repository.created.complete(
      const Right(
        MyRecitationCollectionModel(id: 'b1', name: 'Morning chants'),
      ),
    );
    await tester.pumpAndSettle();

    final created = [
      for (final e in analytics.events)
        if (e.name == AnalyticsEvents.collectionCreated) e.properties,
    ];
    expect(created, hasLength(1));
    expect(created.single[AnalyticsProperties.collectionId], 'b1');
    expect(created.single[AnalyticsProperties.groupId], 's1');
  });
}
