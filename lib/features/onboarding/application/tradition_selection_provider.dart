import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_notifier.dart';
import 'package:flutter_pecha/features/onboarding/application/tradition_selection_state.dart';
import 'package:flutter_pecha/features/onboarding/presentation/providers/onboarding_datasource_providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final traditionSelectionProvider =
    StateNotifierProvider.autoDispose<
      TraditionSelectionNotifier,
      TraditionSelectionState
    >((ref) {
      final notifier = TraditionSelectionNotifier(
        remoteDatasource: ref.watch(onboardingRemoteDatasourceProvider),
        language: ref.read(contentLanguageProvider),
      );
      // Not watched: a new language keeps what is checked.
      ref.listen(
        contentLanguageProvider,
        (_, language) => notifier.setLanguage(language),
      );
      return notifier;
    });
