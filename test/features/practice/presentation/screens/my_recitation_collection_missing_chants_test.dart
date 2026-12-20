import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/features/practice/data/models/my_recitation_collection_models.dart';
import 'package:flutter_pecha/features/practice/data/services/chant_names.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/my_recitation_collections_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/my_recitation_collection_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

// v2 chant books send only each chant's edition id, and keep chants the
// library no longer has (#1416). Here 'ed-refuge' is in the library and
// 'ed-gone' is not.
const _readable = MyRecitationCollectionItemModel(
  id: 'i1',
  textId: 'ed-refuge',
);
const _gone = MyRecitationCollectionItemModel(id: 'i2', textId: 'ed-gone');

Future<void> _pumpBook(WidgetTester tester, {required bool imported}) async {
  final book = MyRecitationCollectionDetailModel(
    id: 'c1',
    name: 'Morning Prayers',
    isImported: imported,
    items: const [_readable, _gone],
  );
  // Tall enough for the header and both chants: the list builds lazily.
  tester.view.physicalSize = const Size(1170, 4000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myRecitationCollectionDetailProvider.overrideWith(
          () => AutoDisposeScreenCacheFamilyNotifier(
            (ref, id, bind) => Right(book),
          ),
        ),
        chantNameProvider.overrideWith(
          (ref, editionId) async =>
              editionId == 'ed-refuge'
                  ? const ChantName(title: 'Refuge', language: 'en')
                  : null,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MyRecitationCollectionScreen(collectionId: 'c1'),
      ),
    ),
  );
  // The book and the chant names load; no pumpAndSettle, the page may
  // animate while it loads.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // The page's providers read the app's settings.
  setUpAll(
    () => dotenv.testLoad(
      fileInput:
          'BASE_API_URL=https://api.example.com/api/v1\n'
          'LIBRARY_API_URL=https://library.example.com/api\n',
    ),
  );

  testWidgets('a reader sees only the chants the library has', (tester) async {
    await _pumpBook(tester, imported: true);

    expect(find.text('Refuge'), findsOneWidget);
    expect(find.text('No longer available'), findsNothing);
    expect(find.text('ed-gone'), findsNothing);
    // Only the readable chant has an open button.
    expect(find.byType(ChantCircleButton), findsOneWidget);
  });

  testWidgets(
    'an editor sees a chant the library lacks as gone: not opened, removable',
    (tester) async {
      await _pumpBook(tester, imported: false);

      expect(find.text('Refuge'), findsOneWidget);
      expect(find.text('No longer available'), findsOneWidget);
      expect(find.text('ed-gone'), findsNothing);
      // The gone chant has no open button…
      expect(find.byType(ChantCircleButton), findsOneWidget);
      // …and tapping it opens nothing.
      await tester.tap(find.text('No longer available'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MyRecitationCollectionScreen), findsOneWidget);
      expect(find.text('No longer available'), findsOneWidget);

      // Its ⋮ still offers to remove it.
      final options = find.byTooltip('Chant options');
      expect(options, findsNWidgets(2));
      await tester.tap(options.last);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Remove'), findsWidgets);
    },
  );
}
