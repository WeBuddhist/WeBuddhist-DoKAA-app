import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/error/failures.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/localization/languages_providers.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/utils/tibetan_numerals.dart';
import 'package:flutter_pecha/core/widgets/destructive_confirmation_dialog.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event_draft.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_cover_sheet.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_languages_sheet.dart';
import 'package:flutter_pecha/features/mala/domain/entities/mala_skin.dart';
import 'package:flutter_pecha/features/mala/domain/entities/space_mala_draft.dart';
import 'package:flutter_pecha/features/mala/presentation/providers/space_malas_providers.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/mala_bead_tile.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/mala_beads.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/space_bead_style_picker.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/space_mala_request_sent_sheet.dart';
import 'package:flutter_pecha/shared/widgets/language_chips.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The admin's Request a mala flow from the Practices + sheet: the form,
/// then Request sent once it went.
Future<void> openAddSpaceMala(BuildContext context, String spaceId) async {
  final sent = await SpaceMalaFormScreen.show(context, spaceId);
  if (sent == null || !context.mounted) return;
  await SpaceMalaRequestSentSheet.show(context, sent);
}

/// The Request a mala form an admin opens from the Practices + sheet (Figma
/// R4/R5). Send request asks the WeBuddhist team for the mala
/// (`POST /v2/spaces/{id}/mala-requests`); nothing is published until they
/// approve it. It closes with what was sent, or null when left.
class SpaceMalaFormScreen extends ConsumerStatefulWidget {
  const SpaceMalaFormScreen({super.key, required this.spaceId});

  final String spaceId;

  static Future<SpaceMalaRequestSent?> show(
    BuildContext context,
    String spaceId,
  ) {
    return Navigator.of(context, rootNavigator: true).push<SpaceMalaRequestSent>(
      MaterialPageRoute(
        fullscreenDialog: true,
        settings: const RouteSettings(name: 'space-mala-form'),
        builder: (_) => SpaceMalaFormScreen(spaceId: spaceId),
      ),
    );
  }

  @override
  ConsumerState<SpaceMalaFormScreen> createState() =>
      _SpaceMalaFormScreenState();
}

class _SpaceMalaFormScreenState extends ConsumerState<SpaceMalaFormScreen> {
  final _nameController = TextEditingController();
  final _scriptController = TextEditingController();
  final _pronunciationController = TextEditingController();
  final _notesController = TextEditingController();

  /// Languages with a pronunciation tab, in chip order.
  late List<String> _languages = [ref.read(contentLanguageProvider)];
  late String _activeLanguage = _languages.first;

  /// Pronunciations of the tabs not in front; the front one lives in
  /// [_pronunciationController].
  final Map<String, String> _pronunciations = {};

  MalaSkin? _skin;
  File? _image;
  int _beadsPerRound = SpaceMalaDraft.defaultBeadsPerRound;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _nameController,
      _scriptController,
      _pronunciationController,
      _notesController,
    ]) {
      controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _scriptController.dispose();
    _pronunciationController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  SpaceMalaDraft get _draft => SpaceMalaDraft(
    name: _nameController.text,
    script: _scriptController.text,
    pronunciations: {
      for (final code in _languages)
        code:
            code == _activeLanguage
                ? _pronunciationController.text
                : _pronunciations[code] ?? '',
    },
    malaSkinId: _skin?.id,
    beadsPerRound: _beadsPerRound,
    notes: _notesController.text,
  );

  /// The skin Default stands for: the backend's default, once loaded.
  MalaSkin? get _defaultSkin => switch (ref
      .read(spaceMalaSkinsProvider(widget.spaceId))
      .valueOrNull) {
    final skins? => backendDefaultSkin(skins),
    null => null,
  };

  bool get _hasInput {
    final draft = _draft;
    return draft.name.trim().isNotEmpty ||
        draft.script.trim().isNotEmpty ||
        draft.pronunciations.values.any((p) => p.trim().isNotEmpty) ||
        draft.notes.trim().isNotEmpty ||
        draft.beadsPerRound != SpaceMalaDraft.defaultBeadsPerRound ||
        _skin != null ||
        _image != null;
  }

  void _switchLanguage(String code) {
    if (code == _activeLanguage) return;
    setState(() {
      _pronunciations[_activeLanguage] = _pronunciationController.text;
      _activeLanguage = code;
      _pronunciationController.text = _pronunciations[code] ?? '';
    });
  }

  /// Closes the keyboard for good before a sheet or the send. Unfocusing
  /// the page's FocusScope would leave the field as the scope's last focus,
  /// and the scope gives it back, keyboard and all, when a sheet closes.
  void _dropKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _addLanguage() async {
    _dropKeyboard();
    final available = ref.read(resolvedContentLanguagesProvider);
    final chosen = await GroupEventLanguagesSheet.show(
      context,
      languages: available,
      selected: _languages.toSet(),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    setState(() {
      _pronunciations[_activeLanguage] = _pronunciationController.text;
      // Keep the picker's order, so chips don't jump around.
      _languages = [
        for (final language in available)
          if (chosen.contains(language.code)) language.code,
      ];
      if (!_languages.contains(_activeLanguage)) {
        _activeLanguage = _languages.first;
      }
      _pronunciationController.text = _pronunciations[_activeLanguage] ?? '';
    });
  }

  Future<void> _pickBeadStyle() async {
    _dropKeyboard();
    final pick = await SpaceBeadStylePicker.show(
      context,
      spaceId: widget.spaceId,
      selectedId: _skin?.id,
    );
    if (pick == null || !mounted) return;
    setState(() => _skin = pick.skin);
  }

  Future<void> _pickImage() async {
    _dropKeyboard();
    final picked = await GroupEventCoverPicker.pick();
    if (picked is! GroupEventCoverFile || !mounted) return;
    setState(() => _image = picked.file);
  }

  Future<void> _submit() async {
    final draft = _draft;
    if (!draft.canSubmit || _submitting) return;
    _dropKeyboard();
    setState(() => _submitting = true);
    final analytics = ref.read(spaceAdminAnalyticsProvider);
    final result = await ref
        .read(spaceMantraRepositoryProvider)
        .requestSpaceMala(widget.spaceId, draft, image: _image);
    // Sent, whether or not this screen is still open to say so.
    result.fold(
      (_) {},
      (request) => analytics.spaceMalaRequested(
        groupId: widget.spaceId,
        beadsPerRound: request.beadsPerRound,
      ),
    );
    if (!mounted) return;
    result.fold(
      (failure) {
        setState(() => _submitting = false);
        final l10n = context.l10n;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            // A 403: the admin role was taken away while the form was open.
            content: Text(
              failure is AuthorizationFailure
                  ? l10n.space_mala_request_forbidden
                  : l10n.space_mala_request_failed,
            ),
            backgroundColor: AppColors.error,
          ),
        );
      },
      (request) {
        // A request publishes nothing, so the space's malas stay as they
        // are; it joins the admins' In review tiles instead.
        ref.invalidate(spaceMalaRequestsInReviewProvider(widget.spaceId));
        Navigator.of(context).pop<SpaceMalaRequestSent>((
          name: request.name,
          beadsPerRound: request.beadsPerRound,
          skin: _skin ?? _defaultSkin,
        ));
      },
    );
  }

  Future<void> _confirmDiscard() async {
    final l10n = context.l10n;
    final discard = await showDestructiveConfirmationDialog(
      context,
      title: l10n.space_mala_request_discard_title,
      message: l10n.group_event_discard_message,
      confirmLabel: l10n.group_post_discard,
      cancelLabel: l10n.group_post_keep_editing,
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryColor =
        isDark ? AppColors.textTertiaryDark : AppColors.textSecondary;
    final dividerColor = isDark ? AppColors.cardBorderDark : AppColors.grey300;
    final canSubmit = _draft.canSubmit;

    return PopScope(
      canPop: !_hasInput && !_submitting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _submitting) return;
        _confirmDiscard();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(
                title: l10n.space_mala_request_title,
                onBack:
                    _submitting ? null : () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _RequestBanner(isDark: isDark),
                      const SizedBox(height: 20),
                      _Label(l10n.space_mala_name_label),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('space-mala-name'),
                        controller: _nameController,
                        enabled: !_submitting,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        style: const TextStyle(fontSize: 16),
                        decoration: _fieldDecoration(
                          hint: l10n.space_mala_name_hint,
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _Label(l10n.space_mala_mantra),
                      const SizedBox(height: 2),
                      Text(
                        l10n.space_mala_mantra_add_one,
                        strutStyle: context.tibetanStrutStyle(12),
                        style: TextStyle(fontSize: 12, color: secondaryColor),
                      ),
                      const SizedBox(height: 12),
                      _Label(l10n.space_mala_script_label),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('space-mala-script'),
                        controller: _scriptController,
                        enabled: !_submitting,
                        minLines: 3,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 16, height: 1.5),
                        decoration: _fieldDecoration(
                          hint: l10n.space_mala_script_hint,
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _Label(l10n.space_mala_pronunciation),
                      const SizedBox(height: 10),
                      LanguageChips(
                        languages: ref.watch(resolvedContentLanguagesProvider),
                        selected: _languages,
                        active: _activeLanguage,
                        isDark: isDark,
                        onTap: _submitting ? null : _switchLanguage,
                        onAdd: _submitting ? null : _addLanguage,
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('space-mala-pronunciation'),
                        controller: _pronunciationController,
                        enabled: !_submitting,
                        minLines: 3,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 16, height: 1.5),
                        decoration: _fieldDecoration(
                          hint: l10n.space_mala_pronunciation_hint,
                          isDark: isDark,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _Label(l10n.space_mala_beads_per_round),
                      const SizedBox(height: 10),
                      _BeadsPerRoundChips(
                        selected: _beadsPerRound,
                        isDark: isDark,
                        onSelect:
                            _submitting
                                ? null
                                : (count) =>
                                    setState(() => _beadsPerRound = count),
                      ),
                      const SizedBox(height: 20),
                      _BeadStyleRow(
                        skin: _skin,
                        defaultSkin: switch (ref
                            .watch(spaceMalaSkinsProvider(widget.spaceId))
                            .valueOrNull) {
                          final skins? => backendDefaultSkin(skins),
                          null => null,
                        },
                        isDark: isDark,
                        onTap: _submitting ? null : _pickBeadStyle,
                      ),
                      const SizedBox(height: 20),
                      _Label(l10n.space_mala_reference_image),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _ImageTile(
                          image: _image,
                          isDark: isDark,
                          onPick: _submitting ? null : _pickImage,
                          onRemove:
                              _submitting
                                  ? null
                                  : () => setState(() => _image = null),
                        ),
                      ),
                      const SizedBox(height: 20),
                      _Label(l10n.space_mala_notes_label),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('space-mala-notes'),
                        controller: _notesController,
                        enabled: !_submitting,
                        minLines: 3,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(fontSize: 16, height: 1.5),
                        decoration: _fieldDecoration(
                          hint: l10n.space_mala_notes_hint,
                          isDark: isDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: dividerColor),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!canSubmit) ...[
                      Text(
                        l10n.space_mala_send_helper,
                        textAlign: TextAlign.center,
                        strutStyle: context.tibetanStrutStyle(13),
                        style: TextStyle(fontSize: 13, color: secondaryColor),
                      ),
                      const SizedBox(height: 8),
                    ],
                    _SendButton(
                      label: l10n.space_mala_send_request,
                      busy: _submitting,
                      isDark: isDark,
                      onPressed: canSubmit ? _submit : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static InputDecoration _fieldDecoration({
    required String hint,
    required bool isDark,
  }) {
    final borderColor = isDark ? AppColors.cardBorderDark : AppColors.grey300;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 16,
        color: isDark ? AppColors.textTertiaryDark : AppColors.textSecondary,
      ),
      filled: true,
      fillColor: isDark ? AppColors.surfaceVariantDark : AppColors.surfaceWhite,
      enabledBorder: border(borderColor),
      disabledBorder: border(borderColor),
      focusedBorder: border(
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimary,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    // Full width: a Stack sized by its title alone would be centred by the
    // Column, taking the back arrow towards the middle.
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              strutStyle: context.tibetanStrutStyle(18),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          PositionedDirectional(
            start: 4,
            child: IconButton(
              onPressed: onBack,
              tooltip: context.l10n.back,
              icon: const Icon(AppAssets.arrowLeft),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      strutStyle: context.tibetanStrutStyle(14),
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
    );
  }
}

/// Figma's note at the top of the form: the request goes to the WeBuddhist
/// team for review.
class _RequestBanner extends StatelessWidget {
  const _RequestBanner({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final secondaryColor =
        isDark ? AppColors.textTertiaryDark : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceVariantDark : AppColors.grey100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.space_mala_request_banner_title,
            strutStyle: context.tibetanStrutStyle(14),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.space_mala_request_banner_body,
            strutStyle: context.tibetanStrutStyle(13),
            style: TextStyle(fontSize: 13, height: 1.4, color: secondaryColor),
          ),
        ],
      ),
    );
  }
}

/// The bead counts of [SpaceMalaDraft.beadsPerRoundOptions] as pills, the
/// chosen one filled.
class _BeadsPerRoundChips extends StatelessWidget {
  const _BeadsPerRoundChips({
    required this.selected,
    required this.isDark,
    required this.onSelect,
  });

  final int selected;
  final bool isDark;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final useTibetan = context.isTibetanLocale;
    final filled = isDark ? AppColors.surfaceWhite : AppColors.textPrimary;
    final onFilled = isDark ? AppColors.textPrimary : AppColors.surfaceWhite;
    final plain = isDark ? AppColors.surfaceVariantDark : AppColors.surfaceWhite;
    final onPlain = isDark ? AppColors.textPrimaryDark : AppColors.textPrimary;
    final border = isDark ? AppColors.cardBorderDark : AppColors.grey300;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final count in SpaceMalaDraft.beadsPerRoundOptions)
          Semantics(
            selected: count == selected,
            child: Material(
              key: ValueKey('space-mala-beads-$count'),
              color: count == selected ? filled : plain,
              shape: StadiumBorder(
                side: BorderSide(color: count == selected ? filled : border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onSelect == null ? null : () => onSelect!(count),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Text(
                    useTibetan ? toTibetanDigits(count) : '$count',
                    strutStyle: context.tibetanStrutStyle(15),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: count == selected ? onFilled : onPlain,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Bead style" with the current pick, opening [SpaceBeadStylePicker].
class _BeadStyleRow extends StatelessWidget {
  const _BeadStyleRow({
    required this.skin,
    required this.defaultSkin,
    required this.isDark,
    required this.onTap,
  });

  final MalaSkin? skin;

  /// What Default draws: the backend's default skin, while [skin] is null.
  final MalaSkin? defaultSkin;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final skin = this.skin;
    final shown = skin ?? defaultSkin;
    final secondaryColor =
        isDark ? AppColors.textTertiaryDark : AppColors.textSecondary;

    return Material(
      color: isDark ? AppColors.surfaceVariantDark : AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? AppColors.cardBorderDark : AppColors.grey300,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (shown == null)
                const MalaBeadPreview(size: 32)
              else
                MalaSkinPreview(skin: shown, size: 32),
              const SizedBox(width: 12),
              Text(
                l10n.mala_bead_style,
                strutStyle: context.tibetanStrutStyle(14),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 12),
              // The pick sits at the end, next to the caret.
              Expanded(
                child: Text(
                  skin?.displayName ?? l10n.mala_bead_default,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  strutStyle: context.tibetanStrutStyle(13),
                  style: TextStyle(fontSize: 13, color: secondaryColor),
                ),
              ),
              const SizedBox(width: 8),
              Icon(AppAssets.caretRight, size: 16, color: secondaryColor),
            ],
          ),
        ),
      ),
    );
  }
}

/// The optional picture: a dashed tile to pick one, or the picked image
/// with a button to take it away.
class _ImageTile extends StatelessWidget {
  const _ImageTile({
    required this.image,
    required this.isDark,
    required this.onPick,
    required this.onRemove,
  });

  static const double _width = 88;
  static const double _height = 110;

  final File? image;
  final bool isDark;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final image = this.image;

    // Empty: a checkered "no image yet" tile with a pencil badge (Figma R4).
    if (image == null) {
      return Semantics(
        button: true,
        label: context.l10n.space_mala_reference_image,
        child: SizedBox(
          width: _width,
          height: _height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CustomPaint(
                  painter: _CheckerPainter(
                    light:
                        isDark
                            ? AppColors.surfaceDark
                            : AppColors.surfaceWhite,
                    dark: isDark ? AppColors.cardBorderDark : AppColors.grey100,
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onPick),
                  ),
                ),
              ),
              PositionedDirectional(
                end: 6,
                bottom: 6,
                child: IgnorePointer(
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? AppColors.surfaceVariantDark
                              : AppColors.surfaceWhite,
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1F000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: const Icon(AppAssets.pencilSimple, size: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      width: _width,
      height: _height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onPick,
              child: Image.file(image, fit: BoxFit.cover),
            ),
          ),
          PositionedDirectional(
            top: 4,
            end: 4,
            child: Material(
              color: AppColors.textPrimary.withValues(alpha: 0.7),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    AppAssets.x,
                    size: 14,
                    color: AppColors.surfaceWhite,
                    semanticLabel:
                        MaterialLocalizations.of(context).deleteButtonTooltip,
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

/// Small two-tone squares, the usual "no image" backdrop.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter({required this.light, required this.dark});

  static const double _square = 8;

  final Color light;
  final Color dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    final paint = Paint()..color = dark;
    for (var y = 0; y * _square < size.height; y++) {
      for (var x = y.isEven ? 1 : 0; x * _square < size.width; x += 2) {
        canvas.drawRect(
          Rect.fromLTWH(x * _square, y * _square, _square, _square),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter oldDelegate) =>
      oldDelegate.light != light || oldDelegate.dark != dark;
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.label,
    required this.busy,
    required this.isDark,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final bool isDark;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final background = isDark ? AppColors.surfaceWhite : AppColors.textPrimary;
    final foreground = isDark ? AppColors.textPrimary : AppColors.surfaceWhite;

    return FilledButton(
      key: const ValueKey('space-mala-send'),
      // Busy keeps the enabled look; a second tap does nothing.
      onPressed: busy ? () {} : onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor:
            isDark ? AppColors.surfaceVariantDark : AppColors.grey300,
        disabledForegroundColor:
            isDark ? AppColors.textTertiaryDark : AppColors.textSecondary,
      ),
      child:
          busy
              ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: foreground,
                ),
              )
              : Text(
                label,
                strutStyle: context.tibetanStrutStyle(16),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
    );
  }
}
