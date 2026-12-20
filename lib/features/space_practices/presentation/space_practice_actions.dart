import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/core/widgets/destructive_confirmation_dialog.dart';
import 'package:flutter_pecha/features/practice/data/models/chant_book_owner.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/my_recitation_collections_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/space_chant_book_admin_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/utils/practice_analytics.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/collection_name_dialog.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_pecha/features/space_practices/presentation/providers/space_practices_providers.dart';
import 'package:flutter_pecha/features/space_practices/presentation/screens/accumulator_form_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final _logger = AppLogger('SpacePracticeActions');

enum _PracticeKind { accumulator, chantBook, requestMala }

/// The Practices sheet behind "Add practice" and the + button: Add
/// accumulator, or New chant book.
///
/// [onRequestMala], given only for a space that can ask for malas (not a
/// Page, not a Theravada space), adds "Request a new mala" and runs once the
/// sheet has closed.
Future<void> showAddSpacePracticeSheet(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  VoidCallback? onRequestMala,
}) async {
  final kind = await showSpaceSheet<_PracticeKind>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final bottom = math.max(
        34.0,
        MediaQuery.viewPaddingOf(sheetContext).bottom,
      );
      return Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SpaceSheetHeader(title: l10n.space_practices_title),
            _AddOption(
              label: l10n.space_practices_add_accumulator,
              showDivider: true,
              onTap:
                  () =>
                      Navigator.of(sheetContext).pop(_PracticeKind.accumulator),
            ),
            _AddOption(
              label: l10n.space_practices_new_chant_book,
              showDivider: onRequestMala != null,
              onTap:
                  () => Navigator.of(sheetContext).pop(_PracticeKind.chantBook),
            ),
            if (onRequestMala != null)
              _AddOption(
                label: l10n.space_mala_request_row,
                onTap:
                    () => Navigator.of(
                      sheetContext,
                    ).pop(_PracticeKind.requestMala),
              ),
          ],
        ),
      );
    },
  );
  if (kind == null || !context.mounted) return;
  switch (kind) {
    case _PracticeKind.accumulator:
      await AccumulatorFormScreen.open(context, spaceId: spaceId);
    case _PracticeKind.chantBook:
      await createSpaceChantBook(context, ref, spaceId: spaceId);
    case _PracticeKind.requestMala:
      onRequestMala?.call();
  }
}

/// New chant book (06b): names it, creates it as the space's draft and
/// opens its page to add chants.
Future<void> createSpaceChantBook(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
}) async {
  final l10n = context.l10n;
  final name = await showCollectionNameSheet(
    context,
    title: l10n.chant_book_new_title,
    actionLabel: l10n.my_recitation_collection_create,
    hintText: l10n.chant_book_name_hint,
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final analytics = ref.read(practiceAnalyticsProvider);
  final result = await ref
      .read(myRecitationCollectionsRepositoryProvider)
      .createCollection(
        name: name.trim(),
        imgUrl: '',
        owner: SpaceChantBookOwner(spaceId),
      );
  // Counted even if the admin left the page meanwhile: the book exists.
  result.fold(
    (_) {},
    (book) => analytics.collectionCreated(
      collectionId: book.id,
      itemCount: 0,
      hasImage: false,
      groupId: spaceId,
    ),
  );
  if (!context.mounted) return;
  await result.fold(
    (failure) async {
      _logger.error('Creating the space chant book failed: ${failure.message}');
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.chant_book_save_failed)),
      );
    },
    (book) async {
      ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
      await router.pushNamed(
        'home-group-recitation-collection',
        pathParameters: {'groupId': spaceId, 'collectionId': book.id},
        extra: {'title': book.name},
      );
      if (!context.mounted) return;
      // Chants added or the book published there show here on return.
      ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
      refreshSpacePracticeLists(ref, spaceId);
    },
  );
}

/// Opens a space chant book's page, where its editors change it, and
/// refreshes the tab on return.
Future<void> openSpaceChantBookForEdit(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  required String collectionId,
  required String name,
}) async {
  await context.pushNamed(
    'home-group-recitation-collection',
    pathParameters: {'groupId': spaceId, 'collectionId': collectionId},
    extra: {'title': name},
  );
  if (!context.mounted) return;
  ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
  refreshSpacePracticeLists(ref, spaceId);
}

/// Edit on an accumulator card: the form, filled in.
Future<void> editSpaceAccumulator(
  BuildContext context, {
  required String spaceId,
  required String accumulatorId,
}) {
  return AccumulatorFormScreen.open(
    context,
    spaceId: spaceId,
    accumulatorId: accumulatorId,
  );
}

/// Delete on an accumulator card, after a confirm.
Future<void> deleteSpaceAccumulator(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  required String accumulatorId,
  required String name,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final datasource = ref.read(spacePracticesRemoteDatasourceProvider);
  final analytics = ref.read(spaceAdminAnalyticsProvider);
  final deleted = await showDestructiveConfirmationDialog(
    context,
    title: l10n.chant_book_delete_named_title(name),
    message: l10n.space_accumulator_delete_message,
    confirmLabel: l10n.delete,
    cancelLabel: l10n.cancel,
    onConfirmed: () async {
      try {
        await datasource.deleteAccumulator(accumulatorId);
        analytics.groupAccumulatorDeleted(
          groupId: spaceId,
          accumulatorId: accumulatorId,
        );
        return true;
      } catch (e) {
        _logger.error('Deleting the accumulator failed', e);
        return false;
      }
    },
  );
  if (!context.mounted) return;
  _afterDelete(context, ref, messenger, deleted, spaceId: spaceId);
}

/// Delete on a chant book card (or a draft), after a confirm.
Future<void> deleteSpaceChantBook(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  required String collectionId,
  required String name,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final repository = ref.read(myRecitationCollectionsRepositoryProvider);
  final analytics = ref.read(practiceAnalyticsProvider);
  final deleted = await showDestructiveConfirmationDialog(
    context,
    title: l10n.chant_book_delete_named_title(name),
    message: l10n.chant_book_delete_space_message,
    confirmLabel: l10n.delete,
    cancelLabel: l10n.cancel,
    onConfirmed: () async {
      final result = await repository.deleteCollection(collectionId);
      if (result.isRight()) {
        analytics.collectionDeleted(
          collectionId: collectionId,
          groupId: spaceId,
        );
      }
      return result.isRight();
    },
  );
  if (deleted == true && context.mounted) {
    ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
  }
  if (!context.mounted) return;
  _afterDelete(context, ref, messenger, deleted, spaceId: spaceId);
}

void _afterDelete(
  BuildContext context,
  WidgetRef ref,
  ScaffoldMessengerState messenger,
  bool? deleted, {
  required String spaceId,
}) {
  if (deleted == null) return;
  final l10n = context.l10n;
  if (deleted) {
    refreshSpacePracticeLists(ref, spaceId);
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.space_practice_deleted)),
    );
  } else {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.space_practice_delete_failed)),
    );
  }
}

/// "+ Add accumulator" and "+ New chant book" rows, as drawn.
class _AddOption extends StatelessWidget {
  const _AddOption({
    required this.label,
    required this.onTap,
    this.showDivider = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          border:
              showDivider
                  ? Border(bottom: BorderSide(color: colors.stroke))
                  : null,
        ),
        child: Row(
          children: [
            Icon(AppAssets.plus, size: 24, color: colors.textPrimary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
