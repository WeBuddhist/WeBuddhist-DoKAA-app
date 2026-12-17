import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/widgets/verified_tick.dart';
import 'package:flutter_pecha/features/learn/domain/entities/reel.dart';
import 'package:flutter_pecha/features/learn/presentation/widgets/reel_post_info.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, {required bool isVerified}) {
  return tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ReelSpaceRow(
          space: ReelSpace(
            id: 's1',
            name: 'WeBuddhist',
            isFollowing: true,
            isVerified: isVerified,
          ),
          onOpen: () {},
          onJoin: () {},
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a verified space row shows the tick and says Verified', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, isVerified: true);

    expect(find.byType(VerifiedTick), findsOneWidget);
    // The row's children are excluded from semantics, so its own label
    // must carry "Verified".
    expect(find.bySemanticsLabel('Open WeBuddhist, Verified'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an unverified space row says only Open', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, isVerified: false);

    expect(find.byType(VerifiedTick), findsNothing);
    expect(find.bySemanticsLabel('Open WeBuddhist'), findsOneWidget);
    semantics.dispose();
  });
}
