// Proves that WeBuddhist looks and reads exactly as before the brand folder.
// Runs only for the WeBuddhist brand.
//
// The fixture next to this file was recorded on the code before any brand
// work. It never changes: when this test fails, the code is wrong, not the
// fixture. To record it again on untouched code only:
//
//   flutter test --dart-define=WRITE_BRAND_SNAPSHOT=true \
//     test/core/brand/webuddhist_unchanged_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/constants/app_config.dart';
import 'package:flutter_pecha/core/l10n/generated/app_localizations.dart';
import 'package:flutter_pecha/core/l10n/l10n.dart';
import 'package:flutter_pecha/core/localization/app_language.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/theme/app_theme.dart';
import 'package:flutter_pecha/core/theme/font_config.dart';
import 'package:flutter_pecha/features/home/presentation/screens/main_navigation_screen.dart';
import 'package:flutter_pecha/features/onboarding/presentation/screens/onboarding_screen_language.dart';
import 'package:flutter_test/flutter_test.dart';

const _writeSnapshot = bool.fromEnvironment('WRITE_BRAND_SNAPSHOT');
const _fixturePath = 'test/core/brand/webuddhist_snapshot.json';

const _locales = {
  'en': Locale('en'),
  'bo': Locale('bo'),
  'zh': Locale('zh'),
  'zh-Hans': Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
};

String? _hex(Color? color) =>
    color == null
        ? null
        : '0x${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

Map<String, Object?>? _style(TextStyle? style) {
  if (style == null) return null;
  return {
    'fontFamily': style.fontFamily,
    'fontFamilyFallback': style.fontFamilyFallback,
    'fontSize': style.fontSize,
    'fontWeight': style.fontWeight?.toString(),
    'height': style.height,
    'leadingDistribution': style.leadingDistribution?.name,
    'letterSpacing': style.letterSpacing,
    'color': _hex(style.color),
  };
}

Map<String, Object?>? _button(ButtonStyle? style) {
  if (style == null) return null;
  const states = <WidgetState>{};
  return {
    'backgroundColor': _hex(style.backgroundColor?.resolve(states)),
    'foregroundColor': _hex(style.foregroundColor?.resolve(states)),
    'elevation': style.elevation?.resolve(states),
    'padding': style.padding?.resolve(states).toString(),
    'shape': style.shape?.resolve(states).toString(),
    'side': style.side?.resolve(states).toString(),
    'textStyle': _style(style.textStyle?.resolve(states)),
  };
}

Map<String, Object?> _colorScheme(ColorScheme scheme) => {
  'brightness': scheme.brightness.name,
  'primary': _hex(scheme.primary),
  'onPrimary': _hex(scheme.onPrimary),
  'primaryContainer': _hex(scheme.primaryContainer),
  'onPrimaryContainer': _hex(scheme.onPrimaryContainer),
  'secondary': _hex(scheme.secondary),
  'onSecondary': _hex(scheme.onSecondary),
  'secondaryContainer': _hex(scheme.secondaryContainer),
  'tertiary': _hex(scheme.tertiary),
  'error': _hex(scheme.error),
  'onError': _hex(scheme.onError),
  'surface': _hex(scheme.surface),
  'onSurface': _hex(scheme.onSurface),
  'onSurfaceVariant': _hex(scheme.onSurfaceVariant),
  'surfaceContainerLowest': _hex(scheme.surfaceContainerLowest),
  'surfaceContainerLow': _hex(scheme.surfaceContainerLow),
  'surfaceContainer': _hex(scheme.surfaceContainer),
  'surfaceContainerHigh': _hex(scheme.surfaceContainerHigh),
  'surfaceContainerHighest': _hex(scheme.surfaceContainerHighest),
  'outline': _hex(scheme.outline),
  'outlineVariant': _hex(scheme.outlineVariant),
  'inverseSurface': _hex(scheme.inverseSurface),
  'inversePrimary': _hex(scheme.inversePrimary),
  'surfaceTint': _hex(scheme.surfaceTint),
};

Map<String, Object?> _textTheme(TextTheme theme) => {
  'displayLarge': _style(theme.displayLarge),
  'displayMedium': _style(theme.displayMedium),
  'displaySmall': _style(theme.displaySmall),
  'headlineLarge': _style(theme.headlineLarge),
  'headlineMedium': _style(theme.headlineMedium),
  'headlineSmall': _style(theme.headlineSmall),
  'titleLarge': _style(theme.titleLarge),
  'titleMedium': _style(theme.titleMedium),
  'titleSmall': _style(theme.titleSmall),
  'bodyLarge': _style(theme.bodyLarge),
  'bodyMedium': _style(theme.bodyMedium),
  'bodySmall': _style(theme.bodySmall),
  'labelLarge': _style(theme.labelLarge),
  'labelMedium': _style(theme.labelMedium),
  'labelSmall': _style(theme.labelSmall),
};

Map<String, Object?> _theme(ThemeData theme) {
  final input = theme.inputDecorationTheme;
  final nav = theme.bottomNavigationBarTheme;
  return {
    'colorScheme': _colorScheme(theme.colorScheme),
    'scaffoldBackground': _hex(theme.scaffoldBackgroundColor),
    'textTheme': _textTheme(theme.textTheme),
    'iconTheme': {
      'color': _hex(theme.iconTheme.color),
      'size': theme.iconTheme.size,
    },
    'appBar': {
      'background': _hex(theme.appBarTheme.backgroundColor),
      'foreground': _hex(theme.appBarTheme.foregroundColor),
      'iconColor': _hex(theme.appBarTheme.iconTheme?.color),
      'titleTextStyle': _style(theme.appBarTheme.titleTextStyle),
    },
    'card': {
      'color': _hex(theme.cardTheme.color),
      'shape': theme.cardTheme.shape.toString(),
      'margin': theme.cardTheme.margin.toString(),
    },
    'input': {
      'fillColor': _hex(input.fillColor),
      'hintStyle': _style(input.hintStyle),
      'contentPadding': input.contentPadding.toString(),
      'border': input.border.toString(),
      'enabledBorder': input.enabledBorder.toString(),
      'focusedBorder': input.focusedBorder.toString(),
    },
    'bottomNav': {
      'background': _hex(nav.backgroundColor),
      'selectedItemColor': _hex(nav.selectedItemColor),
      'unselectedItemColor': _hex(nav.unselectedItemColor),
      'selectedIconSize': nav.selectedIconTheme?.size,
      'unselectedIconSize': nav.unselectedIconTheme?.size,
      'selectedLabelStyle': _style(nav.selectedLabelStyle),
      'unselectedLabelStyle': _style(nav.unselectedLabelStyle),
    },
    'elevatedButton': _button(theme.elevatedButtonTheme.style),
    'textButton': _button(theme.textButtonTheme.style),
    'outlinedButton': _button(theme.outlinedButtonTheme.style),
    'fab': {
      'background': _hex(theme.floatingActionButtonTheme.backgroundColor),
      'foreground': _hex(theme.floatingActionButtonTheme.foregroundColor),
    },
    'divider': _hex(theme.dividerTheme.color),
    'chip': {
      'background': _hex(theme.chipTheme.backgroundColor),
      'selected': _hex(theme.chipTheme.selectedColor),
      'labelStyle': _style(theme.chipTheme.labelStyle),
      'padding': theme.chipTheme.padding.toString(),
      'shape': theme.chipTheme.shape.toString(),
    },
    'snackBar': {
      'background': _hex(theme.snackBarTheme.backgroundColor),
      'contentTextStyle': _style(theme.snackBarTheme.contentTextStyle),
      'shape': theme.snackBarTheme.shape.toString(),
    },
  };
}

/// Flattens nested maps and lists into `a.b[0].c` keys, so a failure names
/// the one value that moved.
Map<String, Object?> _flatten(Object? value, [String path = '']) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        ..._flatten(
          entry.value,
          path.isEmpty ? '${entry.key}' : '$path.${entry.key}',
        ),
    };
  }
  if (value is List) {
    return {
      '$path.length': value.length,
      for (var i = 0; i < value.length; i++) ..._flatten(value[i], '$path[$i]'),
    };
  }
  return {path: value};
}

void main() {
  testWidgets(
    'WeBuddhist theme, sizes, tabs and languages are unchanged',
    (tester) async {
      late List<Map<String, Object?>> tabs;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: L10n.all,
          home: Builder(
            builder: (context) {
              tabs = [
                for (final item in mainNavigationItems(context))
                  {'type': item.type, 'label': item.label},
              ];
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final snapshot = <String, Object?>{
        'themes': {
          for (final entry in _locales.entries) ...{
            'light/${entry.key}': _theme(AppTheme.lightTheme(entry.value)),
            'dark/${entry.key}': _theme(AppTheme.darkTheme(entry.value)),
          },
        },
        'appColors': {
          'primary': _hex(AppColors.primary),
          'primaryLight': _hex(AppColors.primaryLight),
          'primaryDark': _hex(AppColors.primaryDark),
          'primaryDarkest': _hex(AppColors.primaryDarkest),
          'primaryContainer': _hex(AppColors.primaryContainer),
          'primarySurface': _hex(AppColors.primarySurface),
          'surfaceLight': _hex(AppColors.surfaceLight),
          'brandblue': _hex(AppColors.brandblue),
          'unreadBadge': _hex(AppColors.unreadBadge),
        },
        'textSizes': {
          for (final size in AppTextSize.values)
            size.name: AppFontConfig.getTextSize(size),
        },
        'fonts': {
          'englishSystemFont': AppConfig.englishSystemFont,
          'englishContentFont': AppConfig.englishContentFont,
          for (final code in [
            'en',
            'bo',
            'zh',
            'zh-Hans',
            'tib',
            'tibphono',
            'hi',
          ])
            code: {
              'system': AppFontConfig.getFontFamily(code, FontType.system),
              'content': AppFontConfig.getFontFamily(code, FontType.content),
              'contentStyle': _style(
                AppFontConfig.getContentTextStyle(
                  code,
                  const TextStyle(fontSize: 16),
                ),
              ),
            },
        },
        'bottomTabs': tabs,
        'languages': {
          'L10n.all': [for (final locale in L10n.all) locale.toLanguageTag()],
          'AppConfig.supportedLanguages': AppConfig.supportedLanguages,
          'AppLanguage.bundledFallback': [
            for (final language in AppLanguage.bundledFallback) language.code,
          ],
          'onboarding': [
            for (final option in OnboardingScreenLanguage.languages)
              option.locale.toLanguageTag(),
          ],
        },
      };

      final file = File(_fixturePath);
      if (_writeSnapshot) {
        file.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(snapshot)}\n',
        );
        return;
      }

      final expected = _flatten(jsonDecode(file.readAsStringSync()));
      final actual = _flatten(jsonDecode(jsonEncode(snapshot)));
      final changes = [
        for (final key in {...expected.keys, ...actual.keys})
          if (expected[key] != actual[key])
            '$key: was ${expected[key]}, now ${actual[key]}',
      ];
      expect(changes, isEmpty, reason: 'WeBuddhist changed');
    },
    skip: Brand.id != 'webuddhist',
  );
}
