// Proves the brand file reaches the build: every key in
// brand/<Brand.id>/brand.json is compiled in with the file's value.
// Run with a brand file to check that brand:
//
//   flutter test --dart-define-from-file=brand/template/brand.json \
//     test/core/brand/
import 'dart:convert';
import 'dart:io';

import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_test/flutter_test.dart';

Object _parse(Object compiled, Object fromFile) => switch (compiled) {
  int() when fromFile is String => int.parse(fromFile),
  _ => fromFile,
};

void main() {
  final file = File('brand/${Brand.id}/brand.json');
  final values =
      (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object>();

  test('the brand file has exactly the brand keys', () {
    expect(values.keys.toSet(), Brand.settings.keys.toSet());
  });

  test('every value in the brand file is compiled in', () {
    final differences = [
      for (final MapEntry(:key, value: compiled) in Brand.settings.entries)
        if (values[key] case final fromFile?)
          if (_parse(compiled, fromFile) != compiled)
            '$key: file $fromFile, build $compiled',
    ];
    expect(differences, isEmpty);
  });

  test('the brand ID matches its folder', () {
    expect(values['BRAND_ID'], Brand.id);
  });

  test('a fresh install starts in a language the brand offers', () {
    expect(Brand.offersLanguage(Brand.defaultLanguage), isTrue);
  });

  test('WeBuddhist keeps its translated name, a community app its own', () {
    expect(
      Brand.displayName('translated'),
      Brand.id == 'webuddhist' ? 'translated' : Brand.appName,
    );
  });
}
