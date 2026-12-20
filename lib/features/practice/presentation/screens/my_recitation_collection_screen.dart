import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_pecha/core/analytics/share_analytics.dart';
import 'package:flutter_pecha/core/cache/screen_cache/screen_cache_notifier.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/deep_linking/deep_link_url_builder.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/services/share_url/share_url_service.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/core/utils/get_language.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/core/widgets/collection_completion_sheet.dart';
import 'package:flutter_pecha/core/widgets/destructive_confirmation_dialog.dart';
import 'package:flutter_pecha/core/widgets/error_state_widget.dart';
import 'package:flutter_pecha/features/auth/presentation/providers/state_providers.dart';
import 'package:flutter_pecha/features/auth/presentation/widgets/login_drawer.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_practice.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/utils/group_analytics.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_recitation_collection_row.dart';
import 'package:flutter_pecha/features/practice/data/datasource/bookmark_remote_datasource.dart';
import 'package:flutter_pecha/features/practice/data/models/chant_book_owner.dart';
import 'package:flutter_pecha/features/practice/data/models/my_recitation_collection_models.dart';
import 'package:flutter_pecha/features/practice/data/utils/collection_display_order_plan.dart';
import 'package:flutter_pecha/features/practice/presentation/controllers/bookmark_controller.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/bookmark_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/chants_page_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/my_recitation_collections_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/providers/space_chant_book_admin_providers.dart';
import 'package:flutter_pecha/features/practice/presentation/screens/add_chants_to_collection_screen.dart';
import 'package:flutter_pecha/features/practice/presentation/utils/collection_name_validation.dart';
import 'package:flutter_pecha/features/practice/presentation/utils/practice_analytics.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_audio_sheet.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_book_colors.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_options_sheet.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/chants/chant_text.dart';
import 'package:flutter_pecha/features/practice/presentation/widgets/my_recitation_collection_options_sheet.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';
import 'package:flutter_pecha/shared/domain/validators/collection_name_validator.dart';
import 'package:flutter_pecha/shared/utils/helper_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart' show Either;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const double _kCoverSize = 187;
const double _kPagePadding = 20;

/// Left edge of a chant row that has a drag handle.
const double _kHandleInset = 16;

/// The page of one of the user's chant books, or of a space's chant book
/// for someone who may edit it (`GET /chant-collections/{id}`).
///
/// The user's own book is edited in place: the camera badge changes the
/// cover, tapping the name renames it (Done saves), chants are dragged by
/// their handle to reorder and removed from their ⋮, and "Add chants" adds
/// more. Every change is saved as it is made. An imported book is someone
/// else's, so it only reads. Tapping a chant opens it in the shared reader
/// with the book's chants as its list.
///
/// A space's book (from [spaceId], or the loaded book's space) uses the
/// space's practice, bookmarks, sharing, completions and reader. With
/// [spaceEditor] it is the space's admins' view: drafts show, with who can
/// see it under the name, and those allowed edit it as the user edits their
/// own. Without it, it reads, as a member does.
class MyRecitationCollectionScreen extends ConsumerStatefulWidget {
  const MyRecitationCollectionScreen({
    super.key,
    required this.collectionId,
    this.initialTitle,
    this.spaceId,
    this.spaceEditor = false,
  }) : assert(!spaceEditor || spaceId != null);

  final String collectionId;
  final String? initialTitle;

  /// The space owning the book, when it is known to be a space's.
  final String? spaceId;

  /// The user may edit [spaceId]'s books: read the book in its admins' view.
  final bool spaceEditor;

  @override
  ConsumerState<MyRecitationCollectionScreen> createState() =>
      _MyRecitationCollectionScreenState();
}

class _MyRecitationCollectionScreenState
    extends ConsumerState<MyRecitationCollectionScreen> {
  static final _logger = AppLogger('MyRecitationCollectionScreen');

  bool _hasShownCompletionSheetThisVisit = false;
  bool _viewTracked = false;

  /// A save is running; further edits wait for it.
  bool _isSaving = false;

  /// The latest detail built, for saves started outside build (focus loss).
  MyRecitationCollectionDetailModel? _detail;

  bool _isEditingName = false;
  final _nameController = TextEditingController();
  final _nameFocus = FocusNode();

  /// Shown in place of the server's name / order while a save is on its
  /// way, so the page doesn't jump back before the refresh lands.
  String? _pendingName;

  /// Who can see a space book, while a change to it is saving.
  ChantBookStatus? _pendingStatus;
  List<MyRecitationCollectionItemModel>? _pendingOrder;

  /// The picked cover, previewed while it uploads and after.
  File? _localCover;

  /// Upright copy written for the upload; deleted once nothing shows it.
  File? _normalizedCoverTemp;

  /// The book's space: from the route, else from the loaded book.
  String? get _spaceId => widget.spaceId ?? _detail?.spaceId;

  bool get _isSpace => _spaceId != null;

  GroupRecitationCollectionKey get _spaceKey => GroupRecitationCollectionKey(
    groupId: _spaceId ?? '',
    collectionId: widget.collectionId,
  );

  AutoDisposeFamilyAsyncNotifierProvider<
    AutoDisposeScreenCacheFamilyNotifier<
      MyRecitationCollectionDetailModel,
      Either<Failure, MyRecitationCollectionDetailModel>,
      String
    >,
    Either<Failure, MyRecitationCollectionDetailModel>,
    String
  >
  get _detailProvider =>
      widget.spaceEditor
          ? spaceChantBookDetailProvider(widget.collectionId)
          : myRecitationCollectionDetailProvider(widget.collectionId);

  /// Today's completions, from the space's or the user's own records:
  /// watched in build, read once otherwise.
  _Completions _completions({bool watch = false}) {
    if (_isSpace) {
      final provider = groupRecitationCollectionCompletionProvider(_spaceKey);
      final state = watch ? ref.watch(provider) : ref.read(provider);
      return _Completions(
        completedThisSession: state.hasCompletedChantThisSession,
        isDone: (item) => state.isCompleted(item.id),
      );
    }
    final provider = myRecitationCollectionCompletionProvider(
      widget.collectionId,
    );
    final state = watch ? ref.watch(provider) : ref.read(provider);
    return _Completions(
      completedThisSession: state.hasCompletedChantThisSession,
      isDone: (item) => _isItemCompleted(state, item),
    );
  }

  /// [collection] with its chants named. v2 sends each chant's edition id
  /// only; its name and language come from the library. A chant shows no
  /// name while its name loads (rather than its id).
  ///
  /// v2 also keeps chants the library does not have, which v1 dropped.
  /// Someone who can edit the chants sees them as no longer available, to
  /// remove them; everyone else does not see them at all.
  MyRecitationCollectionDetailModel _withChantNames(
    MyRecitationCollectionDetailModel collection,
  ) {
    if (!collection.items.any((item) => item.needsText)) return collection;
    final named = [
      for (final item in collection.items)
        if (item.needsText) _named(item) else item,
    ];
    final showMissing = _canEditChants(collection);
    return collection.withItems([
      for (final item in named)
        if (showMissing || !item.isMissing) item,
    ]);
  }

  MyRecitationCollectionItemModel _named(MyRecitationCollectionItemModel item) {
    return ref
        .watch(chantNameProvider(item.textId))
        .when(
          data:
              (name) =>
                  name == null
                      ? item.withText(language: item.language, isMissing: true)
                      : item.withText(
                        title: name.title,
                        language: name.language,
                      ),
          loading: () => item.withText(title: '', language: item.language),
          // The library could not be reached: no name, but not gone.
          error: (_, _) => item.withText(title: '', language: item.language),
        );
  }

  /// The cover and name can be changed: the user's own book, or a space
  /// book they may edit. Someone else's book only reads, imported or not.
  bool _canEditBook(MyRecitationCollectionDetailModel collection) {
    if (!_isSpace) return collection.isOwn;
    if (!widget.spaceEditor) return false;
    return ref
            .watch(spaceChantBookAccessProvider(_spaceId!))
            .valueOrNull
            ?.canEdit ??
        false;
  }

  /// Who can see a space book can be changed (Owner, Admin): watched in
  /// build, read once otherwise.
  bool _canChangeVisibility({bool watch = false}) {
    final spaceId = _spaceId;
    if (spaceId == null || !widget.spaceEditor) return false;
    final provider = spaceChantBookAccessProvider(spaceId);
    final access = watch ? ref.watch(provider) : ref.read(provider);
    return access.valueOrNull?.canChangeVisibility ?? false;
  }

  /// Chants can be reordered, removed and added: on any book whose cover
  /// and name can be changed.
  bool _canEditChants(MyRecitationCollectionDetailModel collection) =>
      _canEditBook(collection);

  /// The space's name, once its profile is loaded.
  String? _watchSpaceName() {
    final spaceId = _spaceId;
    if (spaceId == null) return null;
    final name = ref
        .watch(groupProfileProvider(spaceId))
        .valueOrNull
        ?.fold((_) => null, (profile) => profile.title.trim());
    return name == null || name.isEmpty ? null : name;
  }

  @override
  void initState() {
    super.initState();
    _nameFocus.addListener(() {
      // Tapping away saves too, as Done does.
      if (!_nameFocus.hasFocus && _isEditingName) _saveName();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    final temp = _normalizedCoverTemp;
    if (temp != null) _deleteTempFile(temp);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(_detailProvider);
    final loaded = detailAsync.valueOrNull?.fold((_) => null, (value) => value);
    final detail = loaded == null ? null : _withChantNames(loaded);
    // Set first: a book opened without its space finds it here.
    _detail = detail;
    final completions = _completions(watch: true);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    _maybeShowCompletionSheet(detail, completions);
    if (detail != null && !_viewTracked) {
      _viewTracked = true;
      ref
          .read(groupAnalyticsProvider)
          .recitationCollectionOpened(
            collectionId: widget.collectionId,
            groupId: _spaceId,
            itemCount: detail.items.length,
          );
    }

    return Scaffold(
      backgroundColor: ChantBookColors.pageBottom(isDark),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.45],
            colors: [
              ChantBookColors.pageTop(isDark),
              ChantBookColors.pageBottom(isDark),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _TopBar(
                // Someone else's book (imported or public): no edit or
                // delete. A space book's menu has who can see it and
                // delete, for those allowed.
                onMenuTap:
                    detail == null
                        ? null
                        : _isSpace
                        ? (_canEditBook(detail)
                            ? () => _showSpaceBookMenu(detail)
                            : null)
                        : !detail.isOwn
                        ? null
                        : () => MyRecitationCollectionOptionsSheet.show(
                          context,
                          collection: detail,
                        ),
              ),
              SizedBox(
                height: 2,
                child: _isSaving ? const LinearProgressIndicator() : null,
              ),
              Expanded(
                child: detailAsync.when(
                  data:
                      (either) => either.fold(
                        (failure) =>
                            ErrorStateWidget(error: failure, onRetry: _reload),
                        (collection) =>
                            _buildContent(_withChantNames(collection), isDark),
                      ),
                  loading:
                      () => const Center(child: CircularProgressIndicator()),
                  error:
                      (error, _) =>
                          ErrorStateWidget(error: error, onRetry: _reload),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _reload() => ref.invalidate(_detailProvider);

  Widget _buildContent(
    MyRecitationCollectionDetailModel collection,
    bool isDark,
  ) {
    _clearPendingOnceSaved();
    final isOwn = _canEditChants(collection);
    final items = _pendingOrder ?? collection.items;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    Widget row(int index) {
      final item = items[index];
      final key = ValueKey(item.id.isNotEmpty ? item.id : item.textId);
      final chantRow = _ChantRow(
        key: _isSpace && isOwn ? null : key,
        item: item,
        index: index,
        isDark: isDark,
        isOwn: isOwn,
        onOpen: () => _openItem(collection, item),
        onPlay:
            _isSpace && item.hasAudio
                ? () => _openItem(collection, item, play: true)
                : null,
        onMore: () => _showChantOptions(collection, item),
      );
      if (!_isSpace || !isOwn) return chantRow;
      // A full swipe left removes the chant, as Remove in its ⋮ does.
      return Dismissible(
        key: key,
        direction: DismissDirection.endToStart,
        background: const _RemoveSwipeBackground(),
        confirmDismiss: (_) => _confirmSpaceRemoval(collection, items),
        onDismissed: (_) => _removeSpaceChant(collection, items, item),
        child: chantRow,
      );
    }

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            _kPagePadding,
            8,
            _kPagePadding,
            12,
          ),
          sliver: SliverToBoxAdapter(
            child: _buildHeader(collection, items, isDark),
          ),
        ),
        if (isOwn)
          SliverReorderableList(
            itemCount: items.length,
            itemBuilder: (context, index) => row(index),
            // onReorder's newIndex still counts the moved chant in its old
            // slot; _onReorder wants the index after it is removed.
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex -= 1;
              _onReorder(collection, items, oldIndex, newIndex);
            },
            proxyDecorator:
                (child, _, _) => Material(
                  color: ChantBookColors.pageBottom(isDark),
                  elevation: 4,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
          )
        else
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) => row(index),
          ),
        if (items.isEmpty && isOwn)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              _kPagePadding,
              4,
              _kPagePadding,
              4,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                context.l10n.chant_book_no_chants_yet,
                style: TextStyle(
                  fontSize: 15,
                  color: ChantBookColors.secondaryText(isDark),
                ),
              ),
            ),
          ),
        if (_canEditBook(collection))
          SliverToBoxAdapter(
            child: _AddChantsRow(
              isDark: isDark,
              onTap: () => _addChants(collection),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: 32 + bottomInset)),
      ],
    );
  }

  Widget _buildHeader(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> items,
    bool isDark,
  ) {
    final l10n = context.l10n;
    final canEdit = _canEditBook(collection);
    final secondary = ChantBookColors.secondaryText(isDark);
    final titleColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final count = l10n.my_recitation_collection_chant_count(items.length);
    final spaceName = _watchSpaceName();
    final owner =
        _isSpace ? spaceName ?? '' : collection.ownerName?.trim() ?? '';
    final visibility = _visibilityOf(collection, spaceName);
    final isDraft =
        _isSpace &&
        (_pendingStatus ?? collection.status) == ChantBookStatus.draft;
    final bookmarkTarget = BookmarkTarget(
      type:
          _isSpace
              ? BookmarkType.groupRecitationCollection
              : BookmarkType.recitationCollection,
      sourceId: collection.id,
    );
    final isBookmarked = ref.watch(isBookmarkedProvider(bookmarkTarget));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: _Cover(
            imageUrl: collection.imgUrl,
            localFile: _localCover,
            isDark: isDark,
            onChange: canEdit ? () => _changeCover(collection) : null,
          ),
        ),
        const SizedBox(height: 16),
        _buildName(collection, canEdit, isDark, titleColor),
        const SizedBox(height: 6),
        Text(
          !_isSpace && canEdit
              ? '$count · ${l10n.chant_book_yours}'
              : owner.isEmpty
              ? count
              : '$count · $owner',
          style: TextStyle(fontSize: 13, color: secondary),
        ),
        if (visibility != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      visibility.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      visibility.note,
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                  ],
                ),
              ),
              if (_canChangeVisibility(watch: true))
                TextButton(
                  onPressed: () => _changeVisibility(collection),
                  style: TextButton.styleFrom(foregroundColor: titleColor),
                  child: Text(
                    l10n.chant_book_change,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        // A draft is still being put together and only its admins can open
        // it: there is nothing yet to practise from, keep or send.
        if (!isDraft) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ActionChip(
                icon: AppAssets.plus,
                label: l10n.nav_practice,
                isDark: isDark,
                onTap: () => _addToPractices(collection),
              ),
              _ActionChip(
                icon:
                    isBookmarked
                        ? AppAssets.bookmarkSimpleFill
                        : AppAssets.bookmarkSimple,
                label: l10n.bookmark,
                isDark: isDark,
                onTap: () {
                  final bookmarks = BookmarkController(
                    ref: ref,
                    context: context,
                  );
                  if (_isSpace) {
                    bookmarks.toggleGroupRecitationCollection(
                      collection.id,
                      name: collection.name,
                    );
                  } else {
                    bookmarks.toggleRecitationCollection(
                      collection.id,
                      name: collection.name,
                    );
                  }
                },
              ),
              _ActionChip(
                icon: AppAssets.share,
                label: l10n.share,
                isDark: isDark,
                onTap: () => _share(collection, items),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Builder(
          builder: (context) {
            // A space book with audio plays from the top; others start
            // reading. Chants the library no longer has are skipped.
            final first = _firstReadable(items);
            final plays = _isSpace && first != null && first.hasAudio;
            return _StartButton(
              isDark: isDark,
              plays: plays,
              onPressed:
                  first == null
                      ? null
                      : () => _openItem(collection, first, play: plays),
            );
          },
        ),
      ],
    );
  }

  /// Who can see the book, as shown under its name: "Only you" on the
  /// user's own, a space book's status for its editors, else nothing.
  _Visibility? _visibilityOf(
    MyRecitationCollectionDetailModel collection,
    String? spaceName,
  ) {
    final l10n = context.l10n;
    if (!_isSpace) {
      if (!collection.isOwn) return null;
      return _Visibility(
        l10n.chant_book_only_you,
        l10n.chant_book_private_note,
      );
    }
    // Members see no status: what they can see is the book.
    if (!widget.spaceEditor) return null;
    return _visibilityFor(_pendingStatus ?? collection.status, spaceName);
  }

  /// A space book's [status] as a title and a line under it.
  _Visibility? _visibilityFor(ChantBookStatus? status, String? spaceName) {
    final l10n = context.l10n;
    return switch (status) {
      ChantBookStatus.draft => _Visibility(
        l10n.chant_book_status_draft,
        l10n.chant_book_status_draft_note,
      ),
      ChantBookStatus.private => _Visibility(
        l10n.chant_book_status_members,
        spaceName == null
            ? l10n.chant_book_status_members_note_no_space
            : l10n.chant_book_status_members_note(spaceName),
      ),
      ChantBookStatus.public => _Visibility(
        l10n.chant_book_status_everyone,
        l10n.chant_book_status_everyone_note,
      ),
      null => null,
    };
  }

  Widget _buildName(
    MyRecitationCollectionDetailModel collection,
    bool canEdit,
    bool isDark,
    Color titleColor,
  ) {
    final name = _pendingName ?? collection.name;
    final style = TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w700,
      color: titleColor,
    );
    if (!canEdit) return Text(name, style: style);

    if (_isEditingName) {
      final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: titleColor, width: 1.5),
      );
      return TextField(
        controller: _nameController,
        focusNode: _nameFocus,
        style: style,
        textInputAction: TextInputAction.done,
        maxLength: CollectionNameValidator.maxLength,
        buildCounter:
            (
              context, {
              required currentLength,
              required isFocused,
              required maxLength,
            }) => null,
        onSubmitted: (_) => _saveName(),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: isDark ? AppColors.surfaceDark : AppColors.surfaceWhite,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          border: border,
          enabledBorder: border,
          focusedBorder: border,
        ),
      );
    }

    return Semantics(
      button: true,
      label: context.l10n.chant_book_rename,
      child: Material(
        color: ChantBookColors.nameFill(isDark),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _startRename(name),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Text(
              name,
              style: style,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }

  // --- Saving -------------------------------------------------------------

  /// Every write needs a session. This screen can outlive one, so check
  /// before each and offer sign-in instead of letting the request fail.
  bool _ensureSignedIn() {
    final auth = ref.read(authProvider);
    if (auth.isLoggedIn && !auth.isGuest) return true;
    LoginDrawer.show(context, ref, feature: 'recitation_collection_edit');
    return false;
  }

  /// Runs [write] with the saving bar showing, then reloads the book so the
  /// page shows what the server holds. Returns whether [write] succeeded;
  /// a failure is logged and said in a snackbar.
  ///
  /// The user may leave while it runs, so nothing after the first wait goes
  /// through `ref`: the refresh still lands in the cache for next time.
  ///
  /// With [retry], the failure says the change wasn't saved and offers
  /// Retry, which calls it.
  Future<bool> _save(
    String what,
    Future<Failure?> Function() write, {
    VoidCallback? retry,
  }) async {
    if (_isSaving || !_ensureSignedIn()) return false;
    final failure = await _saveQuietly(what, write);
    if (!mounted) return false;
    if (failure != null) {
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            retry == null
                ? l10n.something_went_wrong
                : l10n.chant_book_save_failed,
          ),
          action:
              retry == null
                  ? null
                  : SnackBarAction(label: l10n.retry, onPressed: retry),
        ),
      );
      return false;
    }
    return true;
  }

  /// [_save] without its message: the failure is returned for the caller
  /// to show (the Audio sheet says it over itself), null once saved. A save
  /// already running, or no session, is a failure too.
  Future<Failure?> _saveQuietly(
    String what,
    Future<Failure?> Function() write,
  ) async {
    if (_isSaving) return const UnknownFailure('Another change is saving');
    if (!_ensureSignedIn()) return const AuthenticationFailure('Signed out');
    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    final collectionId = widget.collectionId;
    final manage = widget.spaceEditor;
    final spaceId = _spaceId;
    setState(() => _isSaving = true);
    final failure = await write();
    await repository.refreshCollectionDetail(collectionId, manage: manage);
    if (!mounted) return failure;
    setState(() => _isSaving = false);
    if (failure != null) {
      _logger.error('Failed to $what: ${failure.message}');
      return failure;
    }
    // The lists showing the book (its name, cover, chant count) may stay
    // open under this page: the space's (Add to chant book, the Chants
    // page's drafts), or the user's own.
    if (spaceId != null) {
      ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
    } else {
      ref.invalidate(myChantBooksProvider);
      ref.invalidate(myChantBooksPagedProvider);
    }
    return null;
  }

  /// Drops the stand-ins once no save is running: [_save] has refreshed the
  /// detail by then, so the server's values take over (after a failed save
  /// too, which puts the old ones back).
  void _clearPendingOnceSaved() {
    if (_isSaving) return;
    _pendingName = null;
    _pendingOrder = null;
    _pendingStatus = null;
  }

  void _startRename(String name) {
    if (_isSaving) return;
    _nameController.text = name;
    _nameController.selection = TextSelection.collapsed(offset: name.length);
    setState(() => _isEditingName = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  Future<void> _saveName() async {
    final collection = _detail;
    if (!_isEditingName || collection == null) return;
    setState(() => _isEditingName = false);

    final error = CollectionNameValidator.validate(_nameController.text);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(collectionNameErrorMessage(context.l10n, error)),
        ),
      );
      return;
    }
    final name = CollectionNameValidator.sanitize(_nameController.text)!;
    if (name == collection.name) return;

    setState(() => _pendingName = name);
    final saved = await _save(
      'rename collection',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .updateCollection(collectionId: collection.id, name: name),
      ),
    );
    if (saved) _trackUpdate(collection, renamed: true);
  }

  Future<void> _changeCover(
    MyRecitationCollectionDetailModel collection,
  ) async {
    // A name being edited is saved first: the sheet below would take focus
    // and start that save mid-way, and the cover's write sends a name too.
    if (_isEditingName) await _saveName();
    if (!mounted || _isSaving || !_ensureSignedIn()) return;
    final source = await _pickCoverSource();
    if (source == null || !mounted) return;

    final xFile = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (xFile == null || !mounted) return;

    final File file;
    try {
      file = await _normalizeCoverOrientation(xFile.path);
    } catch (e, st) {
      _logger.error('Failed to normalize cover image: $e', e, st);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.something_went_wrong)),
      );
      return;
    }
    if (!mounted) return;

    // The previous cover and its temp file stay until the new one saves, so
    // a failed save can put it back.
    final previousTemp = _normalizedCoverTemp;
    final previousCover = _localCover;
    final newTemp = file.path != xFile.path ? file : null;
    setState(() => _localCover = file);

    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    final saved = await _save('change collection cover', () async {
      final upload = await repository.uploadImage(file);
      final uploadFailure = _failureOf(upload);
      if (uploadFailure != null) return uploadFailure;
      final key = upload.fold((_) => '', (value) => value.key);
      return _failureOf(
        await repository.updateCollection(
          collectionId: collection.id,
          // A personal book's update replaced the name too: send the
          // latest saved one.
          name: _detail?.name ?? collection.name,
          imgUrl: key,
        ),
      );
    });
    if (!mounted) {
      // dispose() already let go of what it knew; the new temp is unused.
      if (newTemp != null) _deleteTempFile(newTemp);
      return;
    }
    if (saved) {
      _normalizedCoverTemp = newTemp;
      if (previousTemp != null) _deleteTempFile(previousTemp);
      _trackUpdate(collection, imageChanged: true);
    } else {
      if (newTemp != null) _deleteTempFile(newTemp);
      setState(() => _localCover = previousCover);
    }
  }

  /// The Cover image sheet: a photo from the library, or a new one.
  Future<ImageSource?> _pickCoverSource() {
    final l10n = context.l10n;
    return showChantOptionsSheet<ImageSource>(
      context,
      title: l10n.chant_book_cover_image,
      options:
          (sheetContext) => [
            ChantSheetOption(
              label: l10n.edit_profile_choose_from_library,
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            ChantSheetOption(
              label: l10n.edit_profile_take_photo,
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
          ],
    );
  }

  /// Phone photos can carry landscape pixels plus an EXIF orientation tag
  /// that the cover pipeline may ignore, so upload upright pixels.
  Future<File> _normalizeCoverOrientation(String sourcePath) async {
    final tmpDir = await getTemporaryDirectory();
    final destPath =
        '${tmpDir.path}/collection_cover_normalized_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final result = await FlutterImageCompress.compressAndGetFile(
      sourcePath,
      destPath,
      quality: 90,
      autoCorrectionAngle: true,
    );
    if (result == null) {
      _logger.warning(
        'Cover orientation normalization returned no file; using the original',
      );
      return File(sourcePath);
    }
    return File(result.path);
  }

  /// Best-effort: a failed delete only leaves the file for the OS to clear.
  void _deleteTempFile(File file) {
    file.delete().catchError((Object e) {
      _logger.warning('Failed to delete normalized cover temp file: $e');
      return file;
    });
  }

  Future<void> _onReorder(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> items,
    int oldIndex,
    int newIndex,
  ) async {
    if (_isSaving) return;
    if (newIndex == oldIndex) return;
    final reordered = [...items];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    if (reordered.any((item) => item.id.isEmpty)) return;
    if (_isSpace) return _saveSpaceOrder(collection, reordered);

    final Map<String, double> updates;
    try {
      updates = planDisplayOrderUpdates(
        orderedKeys: [for (final item in reordered) item.id],
        currentOrders: {for (final item in items) item.id: item.displayOrder},
      );
    } on ArgumentError catch (e) {
      _logger.error('Failed to plan chant order: $e');
      return;
    }
    if (updates.isEmpty) return;

    setState(() => _pendingOrder = reordered);
    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    final saved = await _save('reorder chants', () async {
      for (final update in updates.entries) {
        final failure = _failureOf(
          await repository.updateCollectionItemDisplayOrder(
            collectionId: collection.id,
            itemId: update.key,
            displayOrder: update.value,
          ),
        );
        if (failure != null) return failure;
      }
      return null;
    });
    if (saved) _trackUpdate(collection, reordered: true);
  }

  /// A space book's chants are ordered all at once, in one call.
  Future<void> _saveSpaceOrder(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> reordered,
  ) async {
    setState(() => _pendingOrder = reordered);
    final saved = await _save(
      'reorder chants',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .reorderCollectionItems(
              collectionId: collection.id,
              itemIds: [for (final item in reordered) item.id],
            ),
      ),
      retry: () => _saveSpaceOrder(collection, reordered),
    );
    if (saved) _trackUpdate(collection, reordered: true);
  }

  /// A space chant's ⋮: its title, then Remove chant.
  Future<void> _showSpaceChantOptions(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item,
  ) async {
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final remove = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => ChantOptionsSheet(
            title: _titleOf(context, item),
            isDark: isDark,
            options: [
              // A chant the library no longer has can only be removed.
              if (!item.isMissing)
                ChantSheetOption(
                  label:
                      item.hasAudio
                          ? l10n.chant_book_update_audio
                          : l10n.chant_book_add_audio,
                  onTap: () => Navigator.of(sheetContext).pop(false),
                ),
              ChantSheetOption(
                label: l10n.chant_book_remove_chant_short,
                onTap: () => Navigator.of(sheetContext).pop(true),
              ),
            ],
          ),
    );
    if (remove == false && mounted) return _openAudioSheet(collection, item);
    if (remove != true || !mounted || _isSaving) return;
    final items = _pendingOrder ?? collection.items;
    if (await _confirmSpaceRemoval(collection, items) != true || !mounted) {
      return;
    }
    await _removeSpaceChant(collection, items, item);
  }

  /// The Audio sheet for a space chant: the space's recordings to offer,
  /// each tick saved at once.
  Future<void> _openAudioSheet(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item,
  ) async {
    final spaceId = _spaceId;
    if (spaceId == null || _isSaving || !_ensureSignedIn()) return;
    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    await showChantAudioSheet(
      context,
      chantTitle: _titleOf(context, item),
      spaceId: spaceId,
      spaceName: _watchSpaceNameOnce(),
      offered: item.audio,
      fallbackImageUrl: collection.imgUrl,
      onSave:
          (assetIds) => _saveQuietly(
            'set the audio of ${item.textId}',
            () async => _failureOf(
              await repository.setCollectionItemAudio(
                collectionId: collection.id,
                itemId: item.id,
                assetIds: assetIds,
              ),
            ),
          ),
    );
  }

  /// Whether a space chant may go. Removing the last one first asks: delete
  /// the book now, or keep it empty (then the chant goes).
  Future<bool?> _confirmSpaceRemoval(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> items,
  ) async {
    // A row let go here must leave the list at once, so the save that
    // follows has to be able to start.
    if (_isSaving || !_ensureSignedIn()) return false;
    if (items.length > 1) return true;
    final l10n = context.l10n;
    final choice = await showDialog<_LastChantChoice>(
      context: context,
      builder:
          (dialogContext) => _LastChantDialog(
            title: l10n.chant_book_empty_title(_pendingName ?? collection.name),
            message: l10n.chant_book_empty_message,
            deleteLabel: l10n.chant_book_delete,
            keepLabel: l10n.chant_book_keep_it,
          ),
    );
    if (!mounted) return false;
    switch (choice) {
      case _LastChantChoice.delete:
        await _deleteSpaceBook(collection);
        return false;
      case _LastChantChoice.keep:
        return true;
      case null:
        return false;
    }
  }

  /// Removes a space chant at once, then offers Undo. Its recordings are
  /// unlinked by the server, so they are kept here to put back.
  Future<void> _removeSpaceChant(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> items,
    MyRecitationCollectionItemModel item,
  ) async {
    final order = [for (final i in items) i.id];
    final assetIds = [for (final audio in item.audio) audio.id];
    setState(() => _pendingOrder = [...items.where((i) => i.id != item.id)]);
    final saved = await _save(
      'remove chant ${item.textId}',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .deleteCollectionItem(collectionId: collection.id, itemId: item.id),
      ),
      retry: () {
        final latest = _detail;
        if (latest == null || !latest.items.any((i) => i.id == item.id)) {
          return;
        }
        _removeSpaceChant(latest, latest.items, item);
      },
    );
    if (!saved || !mounted) return;
    _trackUpdate(collection, itemsRemoved: 1);
    final l10n = context.l10n;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.chant_book_removed_chant(_titleOf(context, item))),
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () => _undoSpaceRemoval(collection, item, order, assetIds),
        ),
      ),
    );
  }

  /// Puts a removed space chant back where it was, with its recordings in
  /// their order. The server has no restore, so it is added again (a new
  /// item), its recordings set, and the book reordered.
  Future<void> _undoSpaceRemoval(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item,
    List<String> order,
    List<String> assetIds,
  ) async {
    if (!mounted || _isSaving) return;
    final current = _detail?.items ?? collection.items;
    final at = order.indexOf(item.id).clamp(0, current.length);
    setState(() => _pendingOrder = [...current]..insert(at, item));
    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    final saved = await _save('undo removing ${item.textId}', () async {
      final added = await repository.addItemsToCollection(
        collectionId: collection.id,
        textIds: [item.textId],
      );
      final addFailure = _failureOf(added);
      if (addFailure != null) return addFailure;
      final newId = added.fold(
        (_) => null,
        (response) =>
            response.items
                .where((i) => i.textId == item.textId)
                .map((i) => i.id)
                .firstOrNull,
      );
      if (newId == null) return null;
      if (assetIds.isNotEmpty) {
        final audioFailure = _failureOf(
          await repository.setCollectionItemAudio(
            collectionId: collection.id,
            itemId: newId,
            assetIds: assetIds,
          ),
        );
        if (audioFailure != null) return audioFailure;
      }
      return _failureOf(
        await repository.reorderCollectionItems(
          collectionId: collection.id,
          itemIds: [for (final id in order) id == item.id ? newId : id],
        ),
      );
    });
    if (saved) _trackUpdate(collection, itemsAdded: 1);
  }

  /// Deletes the space book and leaves its page.
  Future<void> _deleteSpaceBook(
    MyRecitationCollectionDetailModel collection,
  ) async {
    if (_isSaving || !_ensureSignedIn()) return;
    final repository = ref.read(myRecitationCollectionsRepositoryProvider);
    final analytics = ref.read(practiceAnalyticsProvider);
    final spaceId = _spaceId;
    setState(() => _isSaving = true);
    final result = await repository.deleteCollection(collection.id);
    if (result.isRight()) {
      analytics.collectionDeleted(
        collectionId: collection.id,
        groupId: spaceId,
      );
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
    final failure = _failureOf(result);
    if (failure != null) {
      _logger.error('Failed to delete chant book: ${failure.message}');
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.chant_book_save_failed),
          action: SnackBarAction(
            label: l10n.retry,
            onPressed: () => _deleteSpaceBook(collection),
          ),
        ),
      );
      return;
    }
    if (spaceId != null) {
      ref.invalidate(spaceChantBooksForEditorsProvider(spaceId));
    }
    if (context.canPop()) context.pop();
  }

  /// A space book's ⋮: who can see it (Owner, Admin) and delete.
  Future<void> _showSpaceBookMenu(
    MyRecitationCollectionDetailModel collection,
  ) async {
    if (_isSaving) return;
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final status = _pendingStatus ?? collection.status;
    final current = _visibilityFor(status, _watchSpaceNameOnce());
    final choice = await showModalBottomSheet<_BookMenuChoice>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => ChantOptionsSheet(
            title: _pendingName ?? collection.name,
            isDark: isDark,
            options: [
              if (_canChangeVisibility())
                ChantSheetOption(
                  label: l10n.chant_book_who_can_see,
                  subtitle: current?.title,
                  onTap:
                      () => Navigator.of(
                        sheetContext,
                      ).pop(_BookMenuChoice.visibility),
                ),
              ChantSheetOption(
                label: l10n.chant_book_delete,
                destructive: true,
                onTap:
                    () =>
                        Navigator.of(sheetContext).pop(_BookMenuChoice.delete),
              ),
            ],
          ),
    );
    if (!mounted) return;
    switch (choice) {
      case _BookMenuChoice.visibility:
        await _changeVisibility(collection);
      case _BookMenuChoice.delete:
        await _confirmDeleteSpaceBook(collection);
      case null:
        break;
    }
  }

  /// Who can see it: Draft, Only members, Everyone. Tapping one applies it.
  Future<void> _changeVisibility(
    MyRecitationCollectionDetailModel collection,
  ) async {
    if (_isSaving || !_canChangeVisibility()) return;
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spaceName = _watchSpaceNameOnce();
    final previous = _pendingStatus ?? collection.status;
    final picked = await showModalBottomSheet<ChantBookStatus>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => ChantOptionsSheet(
            title: l10n.chant_book_who_can_see,
            isDark: isDark,
            options: [
              for (final status in ChantBookStatus.values)
                if (_visibilityFor(status, spaceName) case final v?)
                  ChantSheetOption(
                    label: v.title,
                    subtitle: v.note,
                    selected: status == previous,
                    onTap: () => Navigator.of(sheetContext).pop(status),
                  ),
            ],
          ),
    );
    if (picked == null || picked == previous || !mounted) return;
    await _setSpaceStatus(collection, picked, undoTo: previous);
  }

  /// Saves who can see the book, then says who can now with Undo back to
  /// [undoTo] (none when this is the undo).
  Future<void> _setSpaceStatus(
    MyRecitationCollectionDetailModel collection,
    ChantBookStatus status, {
    ChantBookStatus? undoTo,
  }) async {
    setState(() => _pendingStatus = status);
    final saved = await _save(
      'change who can see it',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .updateCollectionStatus(
              collectionId: collection.id,
              status: status,
            ),
      ),
      retry: () => _setSpaceStatus(collection, status, undoTo: undoTo),
    );
    if (!saved || !mounted || undoTo == null) return;
    final l10n = context.l10n;
    final spaceName = _watchSpaceNameOnce();
    final message = switch (status) {
      ChantBookStatus.draft => l10n.chant_book_visible_draft_toast,
      ChantBookStatus.private =>
        spaceName == null
            ? l10n.chant_book_visible_members_toast_no_space
            : l10n.chant_book_visible_members_toast(spaceName),
      ChantBookStatus.public => l10n.chant_book_visible_everyone_toast,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () {
            if (!mounted || _isSaving) return;
            _setSpaceStatus(_detail ?? collection, undoTo);
          },
        ),
      ),
    );
  }

  /// Delete chant book from the ⋮: asked once, as it can't be undone.
  Future<void> _confirmDeleteSpaceBook(
    MyRecitationCollectionDetailModel collection,
  ) async {
    final l10n = context.l10n;
    final choice = await showDialog<_LastChantChoice>(
      context: context,
      builder:
          (dialogContext) => _LastChantDialog(
            title: l10n.chant_book_delete_named_title(
              _pendingName ?? collection.name,
            ),
            message: l10n.chant_book_delete_space_message,
            deleteLabel: l10n.chant_book_delete,
            keepLabel: l10n.cancel,
          ),
    );
    if (choice != _LastChantChoice.delete || !mounted) return;
    await _deleteSpaceBook(collection);
  }

  Future<void> _showChantOptions(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item,
  ) async {
    if (_isSpace) return _showSpaceChantOptions(collection, item);
    final l10n = context.l10n;
    // The chant's own sheet, as a space chant has: its name, then Remove
    // chant.
    final remove = await showChantOptionsSheet<bool>(
      context,
      title: _titleOf(context, item),
      options:
          (sheetContext) => [
            ChantSheetOption(
              label: l10n.chant_book_remove_chant_short,
              onTap: () => Navigator.of(sheetContext).pop(true),
            ),
          ],
    );
    if (remove != true || !mounted) return;

    final confirmed = await showDestructiveConfirmationDialog(
      context,
      title: l10n.chant_book_remove_chant_title,
      message: l10n.chant_book_remove_chant_message(_titleOf(context, item)),
      confirmLabel: l10n.chant_book_remove,
    );
    if (confirmed != true || !mounted) return;

    final saved = await _save(
      'remove chant ${item.textId}',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .deleteCollectionItem(collectionId: collection.id, itemId: item.id),
      ),
    );
    if (saved) _trackUpdate(collection, itemsRemoved: 1);
  }

  /// The add-chants picker: chants already in the book are shown but
  /// locked, and only the new picks are added, at the end. It never
  /// removes: a chant leaves the book from its own row. (A book refuses a
  /// chant twice - a personal one with a 400, a space's with a 500 - so
  /// none is sent again.)
  Future<void> _addChants(MyRecitationCollectionDetailModel collection) async {
    if (_isSaving) return;
    final picked = await openAddChantsToCollectionScreen(
      context,
      alreadyAdded: {for (final item in collection.items) item.textId},
    );
    if (picked == null || picked.isEmpty || !mounted) return;

    final added = [for (final chant in picked) chant.textId];
    final saved = await _save(
      'add chants',
      () async => _failureOf(
        await ref
            .read(myRecitationCollectionsRepositoryProvider)
            .addItemsToCollection(collectionId: collection.id, textIds: added),
      ),
    );
    if (saved) _trackUpdate(collection, itemsAdded: added.length);
  }

  void _trackUpdate(
    MyRecitationCollectionDetailModel collection, {
    int itemsAdded = 0,
    int itemsRemoved = 0,
    bool reordered = false,
    bool renamed = false,
    bool imageChanged = false,
  }) {
    ref
        .read(practiceAnalyticsProvider)
        .collectionUpdated(
          collectionId: collection.id,
          itemCount: collection.items.length + itemsAdded - itemsRemoved,
          itemsAdded: itemsAdded,
          itemsRemoved: itemsRemoved,
          reordered: reordered,
          renamed: renamed,
          imageChanged: imageChanged,
        );
  }

  // --- Actions ------------------------------------------------------------

  /// Hands the collection to the routine editor, which injects it as a
  /// RECITATION_COLLECTION (or, for a space's, GROUP_RECITATION_COLLECTION)
  /// session and lets the user place its time block.
  void _addToPractices(MyRecitationCollectionDetailModel collection) {
    if (ref.read(authProvider).isGuest) {
      LoginDrawer.show(
        context,
        ref,
        feature: 'recitation_collection_add_to_practices',
      );
      return;
    }
    context.pushNamed(
      'edit-routine',
      extra:
          _isSpace
              ? {'initialGroupCollection': _asSpaceBook(collection)}
              : {'initialMyCollection': collection},
    );
  }

  /// A space book is shared by its link, as its members' page shares it.
  Future<void> _shareSpaceBook(
    MyRecitationCollectionDetailModel collection,
  ) async {
    final l10n = context.l10n;
    final spaceId = _spaceId!;
    final spaceName = _watchSpaceNameOnce();
    final message =
        spaceName == null
            ? l10n.group_recitation_collection_share_message_no_group(
              collection.name,
            )
            : l10n.group_recitation_collection_share_message(
              collection.name,
              spaceName,
            );
    final shareUrl = await resolveShareUrlRef(
      ref,
      DeepLinkUrlBuilder.groupRecitationCollectionLink(
        groupId: spaceId,
        collectionId: collection.id,
      ).toString(),
    );
    if (!mounted) return;
    final shareAnalytics = ref.read(shareAnalyticsProvider);
    final result = await SharePlus.instance.share(
      ShareParams(
        text: '$message\n\n$shareUrl',
        sharePositionOrigin: getSharePositionOrigin(context: context),
      ),
    );
    if (ShareAnalytics.wasUsed(result)) {
      shareAnalytics.contentShared(
        surface: ShareSurface.recitationCollection,
        targetId: collection.id,
        format: 'text',
        groupId: spaceId,
      );
    }
  }

  /// The space's name outside build, from its loaded profile.
  String? _watchSpaceNameOnce() {
    final spaceId = _spaceId;
    if (spaceId == null) return null;
    final name = ref
        .read(groupProfileProvider(spaceId))
        .valueOrNull
        ?.fold((_) => null, (profile) => profile.title.trim());
    return name == null || name.isEmpty ? null : name;
  }

  /// A personal chant book is private, so there is no link to it: the
  /// share is its name and its chants, with a link to the app.
  Future<void> _share(
    MyRecitationCollectionDetailModel collection,
    List<MyRecitationCollectionItemModel> items,
  ) async {
    if (_isSpace) return _shareSpaceBook(collection);
    final l10n = context.l10n;
    final appUrl = await resolveShareUrlRef(
      ref,
      DeepLinkUrlBuilder.homeLink().toString(),
    );
    if (!mounted) return;
    final lines = [
      l10n.chant_book_share_message(collection.name),
      for (final item in items)
        if (!item.isMissing) '• ${_titleOf(context, item)}',
      '',
      appUrl,
    ];
    final shareAnalytics = ref.read(shareAnalyticsProvider);
    final result = await SharePlus.instance.share(
      ShareParams(
        text: lines.join('\n'),
        sharePositionOrigin: getSharePositionOrigin(context: context),
      ),
    );
    if (ShareAnalytics.wasUsed(result)) {
      shareAnalytics.contentShared(
        surface: ShareSurface.recitationCollection,
        targetId: collection.id,
        format: 'text',
      );
    }
  }

  /// Opens [item] in the reader; with [play] (space books) its default
  /// voice starts at once.
  Future<void> _openItem(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item, {
    bool play = false,
  }) async {
    // The library has no such chant: nothing to read.
    if (item.isMissing) return;
    if (_isSpace) {
      await _openSpaceChantReader(collection, item, play: play);
    } else {
      await _openChantReader(
        context,
        ref,
        widget.collectionId,
        collection,
        item,
      );
    }
    if (!mounted) return;
    _maybeShowCompletionSheet(collection, _completions());
  }

  /// Opens a space book's chant the way its members' page does, so next /
  /// previous step through the book and completions are the space's.
  Future<void> _openSpaceChantReader(
    MyRecitationCollectionDetailModel collection,
    MyRecitationCollectionItemModel item, {
    bool play = false,
  }) async {
    final textId = item.textId.trim();
    if (textId.isEmpty || item.id.trim().isEmpty) return;
    final book = _asSpaceBook(collection);
    final navigationContext = groupRecitationCollectionNavigationContext(
      key: _spaceKey,
      collection: book,
      item: book.items.firstWhere((i) => i.id == item.id),
      completionState: ref.read(
        groupRecitationCollectionCompletionProvider(_spaceKey),
      ),
      play: play,
      groupName: _watchSpaceNameOnce(),
    );
    await context.push('/reader/$textId', extra: navigationContext);
  }

  /// The book as the space screens and the routine editor know it, without
  /// the chants the library no longer has.
  GroupRecitationCollection _asSpaceBook(
    MyRecitationCollectionDetailModel collection,
  ) {
    final readable = [
      for (final item in collection.items)
        if (!item.isMissing) item,
    ];
    return GroupRecitationCollection(
      id: collection.id,
      groupId: widget.spaceId ?? collection.spaceId ?? '',
      name: collection.name,
      imageUrl: collection.imgUrl,
      createdAt: collection.createdAt,
      itemCount: readable.length,
      items: [
        for (final item in readable)
          GroupRecitationCollectionItem(
            id: item.id,
            textId: item.textId,
            title: _titleOf(context, item),
            language: item.language ?? '',
            type: item.type ?? '',
            displayOrder: item.displayOrder.round(),
            audio: [
              for (final audio in item.audio)
                GroupRecitationCollectionItemAudio(
                  id: audio.id,
                  title: (audio.reciterName ?? audio.title).trim(),
                  url: audio.url,
                ),
            ],
          ),
      ],
    );
  }

  void _maybeShowCompletionSheet(
    MyRecitationCollectionDetailModel? collection,
    _Completions completions,
  ) {
    if (_hasShownCompletionSheetThisVisit) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (collection == null || collection.items.isEmpty) return;
    if (!completions.completedThisSession) return;

    final readable = collection.items.where((item) => !item.isMissing);
    if (readable.isEmpty) return;
    final isFullyCompleted = readable.every(completions.isDone);
    if (!isFullyCompleted) return;

    _hasShownCompletionSheetThisVisit = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showCompletionSheet(collection.name);
    });
  }

  Future<void> _showCompletionSheet(String collectionName) async {
    final result =
        _isSpace
            ? await ref.read(
              groupRecitationCollectionDaysCountProvider(_spaceKey).future,
            )
            : await ref
                .read(myRecitationCollectionsRepositoryProvider)
                .refreshCompletionDaysCount(widget.collectionId);
    if (!mounted) return;

    final dayCount = result.fold((_) => null, (count) => count);
    if (dayCount == null) {
      _hasShownCompletionSheetThisVisit = false;
      return;
    }

    showCollectionCompletionSheet(
      context,
      collectionName: collectionName,
      dayCount: dayCount,
    );
  }
}

Failure? _failureOf<T>(Either<Failure, T> result) =>
    result.fold((failure) => failure, (_) => null);

/// The chant's name; none while it loads (an empty title), and No longer
/// available when the library has no such chant.
String _titleOf(BuildContext context, MyRecitationCollectionItemModel item) =>
    item.isMissing
        ? context.l10n.my_recitation_collection_unavailable
        : item.title?.trim() ?? '';

/// The first chant in [items] that can be opened, or null when none can.
MyRecitationCollectionItemModel? _firstReadable(
  List<MyRecitationCollectionItemModel> items,
) {
  for (final item in items) {
    if (!item.isMissing) return item;
  }
  return null;
}

Future<void> _openChantReader(
  BuildContext context,
  WidgetRef ref,
  String collectionId,
  MyRecitationCollectionDetailModel collection,
  MyRecitationCollectionItemModel item,
) async {
  final textId = item.textId.trim();
  if (textId.isEmpty) return;

  final completionState = ref.read(
    myRecitationCollectionCompletionProvider(collectionId),
  );
  // Next and previous step over chants the library no longer has.
  final readable = [
    for (final collectionItem in collection.items)
      if (!collectionItem.isMissing) collectionItem,
  ];
  final currentIndex = readable.indexWhere((i) => i.id == item.id);
  final planTextItems =
      readable.map((collectionItem) {
        final itemTextId = collectionItem.textId.trim();
        final title =
            collectionItem.title?.trim().isNotEmpty == true
                ? collectionItem.title!
                : itemTextId;
        return PlanTextItem.sourceReference(
          textId: itemTextId,
          title: title,
          language: collectionItem.language,
          subtaskId: collectionItem.id,
          isCompleted: _isItemCompleted(completionState, collectionItem),
        );
      }).toList();

  final language = item.language?.trim();
  final navigationContext = NavigationContext(
    source: NavigationSource.myRecitationCollection,
    planTextItems: planTextItems,
    currentTextIndex: currentIndex >= 0 ? currentIndex : 0,
    collectionId: collectionId,
    language: language != null && language.isNotEmpty ? language : null,
  );

  await context.push('/reader/$textId', extra: navigationContext);
}

/// Completion is keyed by the chant ID we POST (`item.id`), but the
/// `complete/today` payload has been seen carrying text IDs, so both are
/// matched.
bool _isItemCompleted(
  MyRecitationCollectionCompletionState completionState,
  MyRecitationCollectionItemModel item,
) {
  return completionState.isCompleted(item.id) ||
      completionState.isCompleted(item.textId);
}

enum _LastChantChoice { delete, keep }

enum _BookMenuChoice { visibility, delete }

/// A choice between deleting the book (red) and not: removing its last
/// chant (delete or keep it) or deleting it from its ⋮ (delete or cancel).
class _LastChantDialog extends StatelessWidget {
  const _LastChantDialog({
    required this.title,
    required this.message,
    required this.deleteLabel,
    required this.keepLabel,
  });

  final String title;
  final String message;
  final String deleteLabel;
  final String keepLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    Widget button(String label, Color color, _LastChantChoice choice) {
      return SizedBox(
        height: 48,
        child: OutlinedButton(
          onPressed: () => Navigator.of(context).pop(choice),
          style: OutlinedButton.styleFrom(
            foregroundColor: color,
            side: BorderSide(
              color: isDark ? AppColors.grey800 : AppColors.grey300,
            ),
            shape: const StadiumBorder(),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: ChantBookColors.sheet(isDark),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: TextStyle(
                fontSize: 14,
                color: ChantBookColors.secondaryText(isDark),
              ),
            ),
            const SizedBox(height: 16),
            button(deleteLabel, AppColors.error, _LastChantChoice.delete),
            const SizedBox(height: 10),
            button(keepLabel, titleColor, _LastChantChoice.keep),
          ],
        ),
      ),
    );
  }
}

/// What shows behind a chant swiped left: Remove on red.
class _RemoveSwipeBackground extends StatelessWidget {
  const _RemoveSwipeBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.error,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(
        context.l10n.chant_book_remove,
        style: const TextStyle(
          color: AppColors.surfaceWhite,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Today's completions, whichever records they come from.
class _Completions {
  const _Completions({
    required this.completedThisSession,
    required this.isDone,
  });

  /// A chant was completed while this screen was open.
  final bool completedThisSession;
  final bool Function(MyRecitationCollectionItemModel item) isDone;
}

/// Who can see a book: a title and a line under it.
class _Visibility {
  const _Visibility(this.title, this.note);

  final String title;
  final String note;
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.onMenuTap});

  final VoidCallback? onMenuTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(AppAssets.arrowLeft),
            onPressed: () {
              if (context.canPop()) context.pop();
            },
          ),
          const Spacer(),
          if (onMenuTap != null)
            IconButton(
              icon: const Icon(AppAssets.dotsThreeVerticalBold),
              onPressed: onMenuTap,
            ),
        ],
      ),
    );
  }
}

/// The square cover: the image, or a book on grey without one. With
/// [onChange] a camera badge sits on its corner.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.imageUrl,
    required this.localFile,
    required this.isDark,
    this.onChange,
  });

  final String? imageUrl;
  final File? localFile;
  final bool isDark;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final Widget image;
    if (localFile != null) {
      image = Image.file(
        localFile!,
        width: _kCoverSize,
        height: _kCoverSize,
        fit: BoxFit.cover,
        cacheWidth:
            (_kCoverSize * MediaQuery.devicePixelRatioOf(context)).round(),
      );
    } else if (url.isNotEmpty) {
      image = CachedNetworkImageWidget(
        imageUrl: url,
        fallbackAsset: AppAssets.myCollectionDefault,
        width: _kCoverSize,
        height: _kCoverSize,
        fit: BoxFit.cover,
      );
    } else {
      image = Container(
        width: _kCoverSize,
        height: _kCoverSize,
        color: ChantBookColors.coverPlaceholder(isDark),
        alignment: Alignment.center,
        child: Icon(
          AppAssets.bookOpen,
          size: 56,
          color: ChantBookColors.secondaryText(isDark),
        ),
      );
    }

    return SizedBox.square(
      dimension: _kCoverSize,
      child: Stack(
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(16), child: image),
          if (onChange != null)
            Positioned(
              right: 10,
              bottom: 10,
              child: Semantics(
                button: true,
                label: context.l10n.chant_book_change_cover,
                child: Material(
                  color: AppColors.surfaceWhite,
                  shape: const CircleBorder(),
                  elevation: 1,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onChange,
                    child: const SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        AppAssets.camera,
                        size: 20,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.isDark,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: ChantBookColors.tint(isDark),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 76),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton({
    required this.isDark,
    this.plays = false,
    this.onPressed,
  });

  final bool isDark;

  /// Play (the first chant's voice) rather than Start.
  final bool plays;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(plays ? AppAssets.play : AppAssets.caretRight2, size: 16),
        label: Text(
          plays ? context.l10n.player_play : context.l10n.chant_book_start,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor:
              isDark ? AppColors.surfaceWhite : AppColors.textPrimary,
          foregroundColor:
              isDark ? AppColors.textPrimary : AppColors.surfaceWhite,
          disabledBackgroundColor:
              isDark ? AppColors.grey800 : AppColors.grey300,
          shape: const StadiumBorder(),
        ),
      ),
    );
  }
}

/// One chant of the book: on the user's own book a drag handle and a ⋮
/// frame the title, its line under it, and the open arrow.
class _ChantRow extends StatelessWidget {
  const _ChantRow({
    super.key,
    required this.item,
    required this.index,
    required this.isDark,
    required this.isOwn,
    required this.onOpen,
    required this.onMore,
    this.onPlay,
  });

  final MyRecitationCollectionItemModel item;
  final int index;
  final bool isDark;
  final bool isOwn;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  /// Plays the chant's default voice; without it the button opens it.
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final secondary = ChantBookColors.secondaryText(isDark);
    final language = item.language?.trim() ?? '';
    final firstAudio = item.audio.isEmpty ? null : item.audio.first;
    final listenLine =
        firstAudio == null
            ? l10n.chant_book_read_along
            : (firstAudio.reciterName ?? firstAudio.title).trim();
    // The library no longer has it: it cannot be opened, only removed.
    final missing = item.isMissing;
    final subtitle =
        missing
            ? ''
            : [
              if (language.isNotEmpty) getLanguageName(language, context),
              if (listenLine.isNotEmpty) listenLine,
            ].join(' · ');

    return InkWell(
      onTap: missing ? null : onOpen,
      child: Padding(
        // A handle's own box pads its dots, so its row starts nearer the
        // edge than the page's column; the ⋮ does the same on the right.
        padding: EdgeInsets.fromLTRB(
          isOwn ? _kHandleInset : _kPagePadding,
          10,
          isOwn ? 8 : _kPagePadding,
          10,
        ),
        child: Row(
          children: [
            if (isOwn)
              ReorderableDragStartListener(
                index: index,
                child: Semantics(
                  label: l10n.chant_book_reorder_chant,
                  child: SizedBox(
                    width: 32,
                    height: 44,
                    child: Icon(
                      AppAssets.dotsSixVertical,
                      size: 18,
                      color: secondary,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (missing)
                    Text(
                      _titleOf(context, item),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    )
                  else
                    ChantContentText(
                      _titleOf(context, item),
                      language: item.language,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (!missing)
              ChantCircleButton(
                icon: onPlay == null ? AppAssets.caretRight : AppAssets.play,
                iconSize: 16,
                semanticLabel:
                    onPlay == null ? l10n.chants_open_chant : l10n.player_play,
                onPressed: onPlay ?? onOpen,
              ),
            if (isOwn)
              IconButton(
                tooltip: l10n.chant_book_chant_options,
                icon: const Icon(AppAssets.dotsThreeVerticalBold, size: 22),
                onPressed: onMore,
              ),
          ],
        ),
      ),
    );
  }
}

class _AddChantsRow extends StatelessWidget {
  const _AddChantsRow({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_kPagePadding, 12, _kPagePadding, 0),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: ChantBookColors.tint(isDark),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: const Icon(AppAssets.plus, size: 22),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Container(
                height: 60,
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isDark ? AppColors.grey800 : AppColors.grey100,
                    ),
                  ),
                ),
                child: Text(
                  context.l10n.my_recitation_collection_add_chants,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
