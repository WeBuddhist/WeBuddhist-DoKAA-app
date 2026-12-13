import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/tolgee_sync.dart' show localTranslations;

void main() {
  test('a pushed key carries the translations the ARBs hold', () {
    final translations = localTranslations(Directory.current, const [
      'calendar_type_myanmar',
      'calendar_observance_uposatha_eve',
    ]);

    // By Tolgee language tag; English goes as the key's base value.
    expect(translations['calendar_type_myanmar'], {
      'bo-IN': 'མྱན་མར།',
      'zh-Hant-TW': '緬甸曆',
      'zh-Hans-CN': '缅甸历',
      'hi': 'म्यांमार',
      'mn': 'Мьянмар',
      'ne': 'म्यानमार',
      'th': 'เมียนมา',
      'my': 'မြန်မာ',
      'vi-VN': 'Myanmar',
      'mr': 'म्यानमार',
      'si': 'මියන්මාර',
      'it': 'Myanmar',
    });
    expect(translations['calendar_observance_uposatha_eve']?['th'], 'วันโกน');
  });

  test('a key no ARB translates carries none', () {
    expect(
      localTranslations(Directory.current, const ['no_such_key']),
      isEmpty,
    );
  });
}
