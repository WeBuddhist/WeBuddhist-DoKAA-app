import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/brand/brand.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_accumulator.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_practice.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_accumulator_providers.dart';
import 'package:flutter_pecha/features/practice/domain/entities/chant_book.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/chants_page_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/practice_spaces_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/all_plans_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/chant_books_see_all_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/space_accumulations_see_all_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/utils/chants_page_actions.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_book_card.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/practice_explore_skeleton.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/practice_section_container.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/practice_space_cards.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/space_filter_pills.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

List<T> _valueOr<T>(AsyncValue<Either<Failure, List<T>>> value) =>
    value.valueOrNull?.getOrElse((_) => <T>[]) ?? <T>[];

/// Joined-space practices for one row; empty while loading or on failure,
/// and for the Plans row when this app has plans off.
final _joinedRowProvider = Provider.autoDispose
    .family<List<GroupPractice>, PracticeSpaceRow>((ref, row) {
      if (row == PracticeSpaceRow.plans && !Brand.featurePlans) return const [];
      return _valueOr(
        ref.watch(practiceSpacePracticesProvider((row: row, joined: true))),
      );
    });

/// Chant books from the spaces the user joined (or the rest).
final practiceSpaceChantBooksProvider = Provider.autoDispose
    .family<List<ChantBook>, bool>((ref, joined) {
      final books = ref.watch(spaceChantBooksProvider).valueOrNull;
      return books?.fold(
            (_) => const <ChantBook>[],
            (books) => joined ? books.yours : books.others,
          ) ??
          const <ChantBook>[];
    });

/// Whether "From your spaces" has anything to show. The Practice tab uses
/// it to choose between the simple layout and the grouped one.
final practiceHasJoinedSpaceContentProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(_joinedRowProvider(PracticeSpaceRow.plans)).isNotEmpty ||
      ref
          .watch(_joinedRowProvider(PracticeSpaceRow.accumulations))
          .isNotEmpty ||
      ref.watch(practiceSpaceChantBooksProvider(true)).isNotEmpty;
});

/// Whether the Practice tab is still finding out which layout to use: an
/// [AsyncValue] on its first read, or read again because sign-in, the
/// language or the user's spaces changed. Pull-to-refresh does not count:
/// the layout it shows stays until the new answer.
bool practiceLayoutPending<T>(AsyncValue<T> value) =>
    value.isLoading && !value.isRefreshing;

/// Whether the user is signed in with an account. A guest has no joined
/// spaces, so their rows are never pending or failed: the tab must not
/// wait on the public chant-book feed to show them the catalog.
final _signedInProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
    authProvider.select((auth) => auth.isLoggedIn && !auth.isGuest),
  );
});

/// Whether a "From your spaces" row could not be read, so its emptiness
/// says nothing about the user's spaces.
final practiceJoinedSpaceContentFailedProvider = Provider.autoDispose<bool>((
  ref,
) {
  if (!ref.watch(_signedInProvider)) return false;
  bool failed<T>(AsyncValue<Either<Failure, T>> value) =>
      value.hasError || (value.valueOrNull?.isLeft() ?? false);
  return (Brand.featurePlans &&
          failed(
            ref.watch(
              practiceSpacePracticesProvider((
                row: PracticeSpaceRow.plans,
                joined: true,
              )),
            ),
          )) ||
      failed(
        ref.watch(
          practiceSpacePracticesProvider((
            row: PracticeSpaceRow.accumulations,
            joined: true,
          )),
        ),
      ) ||
      failed(ref.watch(spaceChantBooksProvider));
});

/// Whether a "From your spaces" row is still loading, so the Practice tab
/// cannot yet tell which layout to use (see [practiceLayoutPending]).
final practiceJoinedSpaceContentLoadingProvider = Provider.autoDispose<bool>((
  ref,
) {
  if (!ref.watch(_signedInProvider)) return false;
  return (Brand.featurePlans &&
          practiceLayoutPending(
            ref.watch(
              practiceSpacePracticesProvider((
                row: PracticeSpaceRow.plans,
                joined: true,
              )),
            ),
          )) ||
      practiceLayoutPending(
        ref.watch(
          practiceSpacePracticesProvider((
            row: PracticeSpaceRow.accumulations,
            joined: true,
          )),
        ),
      ) ||
      practiceLayoutPending(ref.watch(spaceChantBooksProvider));
});

/// "From your spaces": plans, chant books and accumulations from the
/// spaces the user joined. Rows with nothing in them are left out, and so
/// is the whole group when every row is empty.
class PracticeSpacesSection extends ConsumerWidget {
  const PracticeSpacesSection({super.key, this.loading = false});

  /// The tab expects this group (it showed last time) and the joined spaces
  /// are still loading: a skeleton holds its place until they answer.
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final plans = ref.watch(_joinedRowProvider(PracticeSpaceRow.plans));
    final books = ref.watch(practiceSpaceChantBooksProvider(true));
    final accumulations = ref.watch(
      _joinedRowProvider(PracticeSpaceRow.accumulations),
    );
    if (plans.isEmpty && books.isEmpty && accumulations.isEmpty) {
      return loading ? const PracticeSpacesSkeleton() : const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PracticeGroupHeading(title: l10n.practice_from_your_spaces),
        if (plans.isNotEmpty)
          PracticeSectionContainer(
            title: l10n.home_shortcut_plans,
            isSubsection: true,
            seeAllLabel: l10n.see_all,
            onSeeAll: () => openPlansSeeAll(context, SpaceFilter.mySpaces),
            child: PracticeSpacePlanRail(practices: plans),
          ),
        if (books.isNotEmpty)
          PracticeSectionContainer(
            title: l10n.home_chants,
            isSubsection: true,
            seeAllLabel: l10n.see_all,
            onSeeAll:
                () =>
                    openChantBooksSeeAll(context, ChantBooksSeeAll.yourSpaces),
            child: PracticeChantBookRail(
              books: books.take(practiceSpacePreviewLimit).toList(),
            ),
          ),
        if (accumulations.isNotEmpty)
          PracticeSectionContainer(
            title: l10n.practice_space_accumulations,
            isSubsection: true,
            seeAllLabel: l10n.see_all,
            onSeeAll:
                () =>
                    openSpaceAccumulationsSeeAll(context, SpaceFilter.mySpaces),
            child: PracticeSpaceAccumulatorRail(practices: accumulations),
          ),
      ],
    );
  }
}

/// Opens the Plans screen on [filter].
void openPlansSeeAll(BuildContext context, SpaceFilter filter) {
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'all-plans'),
      builder: (_) => AllPlansScreen(initialFilter: filter),
    ),
  );
}

/// Opens the Space accumulations screen on [filter].
void openSpaceAccumulationsSeeAll(BuildContext context, SpaceFilter filter) {
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'space-accumulations-see-all'),
      builder: (_) => SpaceAccumulationsSeeAllScreen(initialFilter: filter),
    ),
  );
}

/// [spaceId] is the space whose books [ChantBooksSeeAll.space] lists.
void openChantBooksSeeAll(
  BuildContext context,
  ChantBooksSeeAll list, {
  String? spaceId,
}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'chant-books-see-all'),
      builder: (_) => ChantBooksSeeAllScreen(list: list, spaceId: spaceId),
    ),
  );
}

/// Height of a rail of [PracticeSpacePlanCard]s and catalog plan cards at
/// the device's text size.
double practicePlanRailHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final height = PracticeSpacePlanCard.imageHeight + 30 + scaler.scale(60);
  return height < 240 ? 240 : height;
}

/// Space plans and series in a horizontal rail.
class PracticeSpacePlanRail extends StatelessWidget {
  const PracticeSpacePlanRail({super.key, required this.practices});

  final List<GroupPractice> practices;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: practicePlanRailHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: practices.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder:
            (context, index) => Align(
              alignment: Alignment.topCenter,
              child: PracticeSpacePlanCard(practice: practices[index]),
            ),
      ),
    );
  }
}

/// Space accumulations in a horizontal rail.
///
/// The rail is as tall as the tallest card can be rather than a fixed
/// height, so the count under the progress bar never clips at a large
/// system text size (Android scales big text nonlinearly, which no fixed
/// budget keeps up with). A hidden prototype card — space name, 2-line
/// title, count — measures that height at the current text size and font;
/// every card fills it, so counts line up. The card pins its line heights,
/// so no name or title in another script makes a card taller than the
/// prototype. The cards themselves are built lazily, as a search can match
/// hundreds.
class PracticeSpaceAccumulatorRail extends StatelessWidget {
  const PracticeSpaceAccumulatorRail({super.key, required this.practices});

  final List<GroupPractice> practices;

  /// The tallest card: a space name, a 2-line title and a target. What the
  /// text says is no matter, as the card pins its line heights.
  static final _prototype = GroupPractice(
    type: GroupPracticeType.accumulator,
    groupName: 'A',
    accumulator: GroupAccumulator(
      id: '',
      presetAccumulatorId: '',
      groupId: '',
      title: 'A\nA',
      targetCount: 1,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final withBodies = [
      for (final practice in practices)
        if (practice.accumulator != null) practice,
    ];
    return SizedBox(
      width: double.infinity,
      child: Stack(
        children: [
          // Sizes the rail; never seen, tapped or read out. Its total is
          // given, so it fetches no accumulator.
          ExcludeSemantics(
            child: IgnorePointer(
              child: Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: ProviderScope(
                  overrides: [
                    groupAccumulatorTotalCountProvider.overrideWith(
                      (ref, _) => 0,
                    ),
                  ],
                  child: PracticeSpaceAccumulatorCard(
                    practice: _prototype,
                    accumulator: _prototype.accumulator!,
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: withBodies.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder:
                  (context, index) => PracticeSpaceAccumulatorCard(
                    practice: withBodies[index],
                    accumulator: withBodies[index].accumulator!,
                    fillHeight: true,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Space chant books in a horizontal rail, as on the Chants page.
class PracticeChantBookRail extends ConsumerWidget {
  const PracticeChantBookRail({super.key, required this.books});

  final List<ChantBook> books;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: ChantBookCard.railHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: books.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final book = books[index];
          return Align(
            alignment: Alignment.topCenter,
            child: ChantBookCard(
              name: book.name,
              chantCount: book.chantCount,
              // A draft says so in place of its space, and shows its own
              // cover or none.
              subtitle:
                  book.isDraft
                      ? context.l10n.chant_book_status_draft
                      : book.subtitle,
              subtitleIsVerified: !book.isDraft && book.isVerifiedSpace,
              imageUrl:
                  book.isDraft
                      ? book.imageUrl
                      : book.imageUrl ?? book.groupAvatarUrl,
              hasAudio: book.hasAudio,
              onTap: () => openChantBook(context, ref, book),
            ),
          );
        },
      ),
    );
  }
}
