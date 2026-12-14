import 'package:flutter/widgets.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/l10n/tolgee/tolgee_bridge.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final vi = lookupAppLocalizations(const Locale('vi'));

  tearDown(TolgeeBridge.reset);

  test('the key is derived from the code', () {
    expect(traditionNameKey('pali'), 'tradition_pali_name');
    expect(traditionNameKey('Pali Canon'), isNull);
  });

  test('the Tolgee translation wins over the server name', () {
    TolgeeBridge.load(
      languageCode: 'vi',
      strings: {'tradition_pali_name': 'Nguyên thủy'},
    );
    expect(traditionLabel(vi, 'pali', serverName: 'Theravada'), 'Nguyên thủy');
  });

  test('with no translation the server name shows, else the code', () {
    TolgeeBridge.load(languageCode: 'vi', strings: {'tradition_pali_name': ''});
    expect(traditionLabel(vi, 'pali', serverName: 'Theravada'), 'Theravada');
    expect(traditionLabel(vi, 'zen'), 'zen');
  });

  test('a payload for another language is not used', () {
    TolgeeBridge.load(
      languageCode: 'th',
      strings: {'tradition_pali_name': 'เถรวาท'},
    );
    expect(traditionLabel(vi, 'pali', serverName: 'Theravada'), 'Theravada');
  });
}
