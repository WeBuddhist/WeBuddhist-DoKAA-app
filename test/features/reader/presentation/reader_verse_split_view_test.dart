import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/utils/local_storage_service.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_notifier.dart';
import 'package:flutter_pecha/features/reader/presentation/providers/reader_settings_providers.dart';
import 'package:flutter_pecha/features/reader/presentation/widgets/reader_actions/reader_verse_sheet.dart';
import 'package:flutter_pecha/features/texts/data/models/section.dart';
import 'package:flutter_pecha/features/texts/data/models/segment.dart';
import 'package:flutter_pecha/features/texts/data/models/text/reader_response.dart';
import 'package:flutter_pecha/features/texts/data/models/text/toc.dart';
import 'package:flutter_pecha/features/texts/data/models/text_detail.dart';
import 'package:flutter_pecha/features/texts/presentation/providers/texts_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';

import '../fakes/fake_local_storage.dart';
import '../fakes/fake_reader_settings_datasource.dart';

const _textId = 't1';

final _verse = Segment(
  segmentId: '$_textId-1',
  segmentNumber: 1,
  content: 'Om tare tuttare ture soha.',
);

ReaderResponse _page() => ReaderResponse(
  textDetail: TextDetail(
    id: _textId,
    title: 'Text',
    language: 'en',
    type: 'text',
    groupId: '',
    isPublished: true,
    createdDate: '',
    updatedDate: '',
    publishedDate: '',
    publishedBy: '',
  ),
  content: Toc(
    id: _textId,
    textId: _textId,
    sections: [
      Section(
        id: _textId,
        sectionNumber: 1,
        segments: [_verse],
        sections: const [],
      ),
    ],
  ),
  size: 20,
  paginationDirection: 'next',
  currentSegmentPosition: 1,
  lastSegmentPosition: 1,
  totalSegments: 1,
);

void main() {
  // Greptile on #1350: the bottom bar is away while a verse is open, and
  // Follow live, which floats above it, went with it.
  testWidgets('what floats above the bottom bar stays on while a verse is '
      'open, and only then', (tester) async {
    // The verse sheet's header reads the app's settings.
    dotenv.testLoad(
      fileInput:
          'BASE_API_URL=https://api.example.com/api/v1\n'
          'LIBRARY_API_URL=https://library.example.com/api\n',
    );
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(FakeLocalStorage()),
        readerSettingsRemoteDatasourceProvider.overrideWithValue(
          FakeReaderSettingsDatasource(
            languages: const [],
            versions: const {'en': []},
          ),
        ),
        textDetailsFutureProvider.overrideWith(
          (ref, params) async => Right<Failure, ReaderResponse>(_page()),
        ),
      ],
    );
    addTearDown(container.dispose);
    const params = ReaderParams(textId: _textId);
    // Keeps the reader alive between frames, as the page around it does.
    final keep = container.listen(readerNotifierProvider(params), (_, _) {});
    addTearDown(keep.close);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReaderVerseSplitView(
              params: params,
              floating: const Text('Follow live'),
              mainContent: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Follow live'), findsNothing);

    final reader = container.read(readerNotifierProvider(params).notifier);
    reader.selectSegment(_verse);
    await tester.pump(const Duration(seconds: 1));
    final button = find.text('Follow live');
    expect(button, findsOneWidget);
    // In the text above the sheet, clear of it.
    final sheetTop = tester.getTopLeft(find.byType(ReaderVerseSheet)).dy;
    expect(tester.getBottomLeft(button).dy, lessThan(sheetTop));

    // Greptile on #1352: the sheet dragged up to the top leaves no text to
    // float above; the button goes to the foot of the screen, over it.
    reader.updateSplitRatio(0);
    await tester.pump(const Duration(seconds: 1));
    expect(button, findsOneWidget);
    final screen = tester.getRect(find.byType(ReaderVerseSplitView));
    final rect = tester.getRect(button);
    expect(rect.top, greaterThan(screen.top));
    expect(rect.bottom, lessThan(screen.bottom));
    expect(
      screen.bottom - rect.bottom,
      lessThan(ReaderVerseSplitView.floatingRoom),
    );

    reader.selectSegment(null);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Follow live'), findsNothing);
  });
}
