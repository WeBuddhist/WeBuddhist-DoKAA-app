import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/more/domain/entities/practice_day.dart';
import 'package:flutter_pecha/features/more/presentation/providers/use_case_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

/// The streak's days of a calendar year. The stored year is the first state,
/// refreshed in the background.
final practiceDaysProvider = AsyncNotifierProvider.autoDispose.family<
  AutoDisposeScreenCacheFamilyNotifier<
    PracticeDays,
    Either<Failure, PracticeDays>,
    int
  >,
  Either<Failure, PracticeDays>,
  int
>(() {
  return AutoDisposeScreenCacheFamilyNotifier((ref, year, bind) {
    final auth = ref.watch(authProvider);
    if (auth.isLoading || !auth.isLoggedIn || auth.isGuest) {
      return const Left(AuthenticationFailure('Not authenticated'));
    }

    return bind.source(
      ref.watch(userStatsRepositoryProvider).practiceDaysSource(year: year),
    );
  });
});
