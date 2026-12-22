import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How long onboarding waits for events before it says there is no connection.
const onboardingLoadTimeout = Duration(seconds: 10);

/// Every public event that is live or still to come, for the first onboarding
/// page, with titles in all their languages. A failure is an error, so the
/// page can tell "no connection" from "no events". A brand without spaces has
/// none.
final onboardingEventsProvider = FutureProvider.autoDispose<List<GroupEvent>>((
  ref,
) async {
  if (!Brand.featureSpaces) return const [];
  final result = await ref
      .watch(groupProfileRepositoryProvider)
      .getCurrentAndUpcomingEvents()
      .timeout(
        onboardingLoadTimeout,
        onTimeout: () => const Left(NetworkFailure('Events took too long')),
      );
  return result.fold((failure) => throw failure, (events) => events);
});
