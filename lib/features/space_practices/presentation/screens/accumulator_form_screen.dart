import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/l10n/intl_format_locale.dart';
import 'package:flutter_pecha/core/localization/app_language.dart';
import 'package:flutter_pecha/core/localization/languages_providers.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event_draft.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_cover_sheet.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_languages_sheet.dart';
import 'package:flutter_pecha/features/mala/presentation/providers/mala_appearance_provider.dart';
import 'package:flutter_pecha/features/mala/presentation/providers/mala_providers.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/bead_style_sheet.dart';
import 'package:flutter_pecha/features/mala/presentation/widgets/mala_beads.dart';
import 'package:flutter_pecha/features/space_create/domain/space_create_draft.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_fields.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_image_sheets.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_pecha/features/space_practices/domain/space_accumulator_models.dart';
import 'package:flutter_pecha/features/space_practices/presentation/providers/space_practices_providers.dart';
import 'package:flutter_pecha/features/space_practices/presentation/widgets/space_mantra_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// "Create accumulator" (Figma 06a), and the same form to edit one: Studio's
/// fields and order, in the app's form style. The cover, a title and an
/// About text are required; the rest is optional.
class AccumulatorFormScreen extends ConsumerWidget {
  const AccumulatorFormScreen({
    super.key,
    required this.spaceId,
    this.accumulatorId,
  });

  final String spaceId;

  /// Null to create one.
  final String? accumulatorId;

  /// Completes with true once the accumulator is created or saved.
  static Future<bool?> open(
    BuildContext context, {
    required String spaceId,
    String? accumulatorId,
  }) {
    return Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        settings: RouteSettings(
          name:
              accumulatorId == null ? 'create-accumulator' : 'edit-accumulator',
        ),
        builder:
            (_) => AccumulatorFormScreen(
              spaceId: spaceId,
              accumulatorId: accumulatorId,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = accumulatorId;
    if (id == null) return _AccumulatorForm(spaceId: spaceId);

    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final detail = ref.watch(spaceAccumulatorForEditProvider(id));
    Widget frame(Widget child) => Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Column(
          children: [
            SpaceTopBar(
              title: l10n.space_accumulator_edit_title,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );

    return detail.when(
      data: (detail) => _AccumulatorForm(spaceId: spaceId, detail: detail),
      loading: () => frame(const Center(child: CircularProgressIndicator())),
      error:
          (_, _) => frame(
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.space_accumulator_load_failed,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  SpacePillButton(
                    label: l10n.retry,
                    onPressed:
                        () =>
                            ref.invalidate(spaceAccumulatorForEditProvider(id)),
                  ),
                ],
              ),
            ),
          ),
    );
  }
}

/// A link row being edited.
class _LinkDraft {
  _LinkDraft({String url = '', this.title})
    : url = TextEditingController(text: url);

  final TextEditingController url;

  /// Kept from the stored link; the app does not edit it.
  final String? title;

  SpaceAccumulatorLink toLink() =>
      SpaceAccumulatorLink(url: url.text.trim(), title: title);

  void dispose() => url.dispose();
}

class _AccumulatorForm extends ConsumerStatefulWidget {
  const _AccumulatorForm({required this.spaceId, this.detail});

  final String spaceId;

  /// The accumulator being edited; null when creating one.
  final SpaceAccumulatorDetail? detail;

  @override
  ConsumerState<_AccumulatorForm> createState() => _AccumulatorFormState();
}

class _AccumulatorFormState extends ConsumerState<_AccumulatorForm> {
  final _logger = AppLogger('AccumulatorFormScreen');

  SpaceImage? _cover;
  bool _coverChanged = false;

  List<String> _languages = const [];
  String _activeLanguage = '';
  final Map<String, TextEditingController> _titles = {};
  final Map<String, TextEditingController> _descriptions = {};

  final _target = TextEditingController();
  DateTime? _startDate;
  DateTime? _endDate;
  String? _presetId;
  SpaceMantraOption? _mantra;
  String? _mantraId;
  String? _malaSkinId;
  final List<_LinkDraft> _links = [];

  /// Set by the last save attempt, cleared as the fields change.
  bool _showErrors = false;
  bool _saving = false;

  bool get _isEdit => widget.detail != null;

  @override
  void initState() {
    super.initState();
    final detail = widget.detail;
    if (detail == null) {
      // A new accumulator starts with the first preset banner, so it always
      // has a cover; "Change image" swaps it.
      _cover = SpaceImagePreset(SpacePresetImages.banners.first);
    } else {
      final key = detail.imageKey;
      if (key != null && key.isNotEmpty) {
        _cover = SpaceImageRemote(key: key, url: detail.imageUrl);
      }
      for (final text in detail.texts) {
        _titles[text.language] = TextEditingController(text: text.title);
        _descriptions[text.language] = TextEditingController(
          text: text.description,
        );
      }
      _languages = detail.texts.map((t) => t.language).toList();
      if (detail.targetCount != null) {
        _target.text = '${detail.targetCount}';
      }
      _startDate = detail.startDate;
      _endDate = detail.endDate;
      _presetId = detail.presetId;
      _mantraId = detail.mantraId;
      _malaSkinId = detail.malaSkinId;
      for (final link in detail.links) {
        _links.add(_LinkDraft(url: link.url, title: link.title));
      }
    }
    final preferred = ref.read(contentLanguageProvider);
    if (_languages.isEmpty) {
      _languages = [preferred];
      _controllersFor(preferred);
    }
    _activeLanguage =
        _languages.contains(preferred) ? preferred : _languages.first;
  }

  @override
  void dispose() {
    for (final controller in [..._titles.values, ..._descriptions.values]) {
      controller.dispose();
    }
    _target.dispose();
    for (final link in _links) {
      link.dispose();
    }
    super.dispose();
  }

  void _controllersFor(String language) {
    _titles.putIfAbsent(language, TextEditingController.new);
    _descriptions.putIfAbsent(language, TextEditingController.new);
  }

  String _languageName(String code, List<AppLanguage> languages) {
    return languages.where((l) => l.code == code).firstOrNull?.nativeName ??
        code;
  }

  // ------------------------------------------------------------ validation

  /// The language whose title or About is missing, if any. A language with
  /// neither is left out; at least one must be filled in.
  String? get _incompleteLanguage {
    var filled = 0;
    for (final code in _languages) {
      final title = _titles[code]!.text.trim();
      final description = _descriptions[code]!.text.trim();
      if (title.isEmpty && description.isEmpty) continue;
      if (title.isEmpty || description.isEmpty) return code;
      filled++;
    }
    return filled == 0 ? _activeLanguage : null;
  }

  int? get _targetCount => int.tryParse(_target.text.trim());

  bool get _targetInvalid {
    final text = _target.text.trim();
    if (text.isEmpty) return false;
    final value = _targetCount;
    return value == null || value < 1;
  }

  bool get _datesInvalid =>
      _startDate != null && _endDate != null && _endDate!.isBefore(_startDate!);

  /// The backend refuses a preset together with a space's own mantra.
  bool get _mantraConflicts =>
      _presetId != null && (_mantra?.isSpaceOwned ?? false);

  bool get _linksInvalid =>
      _links.any((link) => !SpaceAccumulatorLink.isValid(link.url.text));

  bool get _isValid =>
      _cover != null &&
      _incompleteLanguage == null &&
      !_targetInvalid &&
      !_datesInvalid &&
      !_mantraConflicts &&
      !_linksInvalid;

  // --------------------------------------------------------------- actions

  Future<void> _changeCover() async {
    final l10n = context.l10n;
    final title = l10n.space_accumulator_change_image;
    final source = await showSpaceImageSourceSheet(context, title: title);
    if (source == null || !mounted) return;

    SpaceImage? picked;
    switch (source) {
      case SpaceImageSource.photos:
        final cover = await GroupEventCoverPicker.pick();
        if (cover is! GroupEventCoverFile) return;
        picked = SpaceImageFile(cover.file);
      case SpaceImageSource.presets:
        final current = _cover;
        final preset = await showSpacePresetSheet(
          context,
          title: title,
          presets: SpacePresetImages.banners,
          banners: true,
          selected: current is SpaceImagePreset ? current.preset : null,
        );
        if (preset == null) return;
        picked = SpaceImagePreset(preset);
    }
    if (!mounted) return;
    setState(() {
      _cover = picked;
      _coverChanged = true;
    });
  }

  Future<void> _addLanguage() async {
    final available = ref.read(resolvedContentLanguagesProvider);
    final chosen = await GroupEventLanguagesSheet.show(
      context,
      languages: available,
      selected: _languages.toSet(),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;

    final ordered = [
      for (final language in available)
        if (chosen.contains(language.code)) language.code,
    ];
    for (final code in chosen) {
      if (!ordered.contains(code)) ordered.add(code);
    }
    // A language with text keeps its tab.
    for (final code in _languages) {
      final hasText =
          _titles[code]!.text.trim().isNotEmpty ||
          _descriptions[code]!.text.trim().isNotEmpty;
      if (hasText && !ordered.contains(code)) ordered.add(code);
    }
    final added = ordered.where((c) => !_languages.contains(c)).toList();
    setState(() {
      for (final code in ordered) {
        _controllersFor(code);
      }
      _languages = ordered;
      if (added.isNotEmpty) {
        _activeLanguage = added.first;
      } else if (!ordered.contains(_activeLanguage)) {
        _activeLanguage = ordered.first;
      }
    });
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final current = start ? _startDate : _endDate;
    final first = DateTime(now.year - 5);
    final last = DateTime(now.year + 10);
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? (start ? now : (_startDate ?? now)),
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  /// The day to send for a date field. On an edit an unchanged day is left
  /// out: the form keeps only the day, and the request sends it back as
  /// 00:00 or 23:59:59 UTC, so sending it would move a stored time (an end
  /// at 00:00 UTC would gain almost a day) when only the title changed. The
  /// backend keeps a date it is not sent.
  DateTime? _dateToSend(DateTime? picked, DateTime? stored) {
    if (_isEdit && picked != null && stored != null) {
      if (DateUtils.isSameDay(picked, stored)) return null;
    }
    return picked;
  }

  Future<void> _pickMantra() async {
    final picked = await showSpaceMantraSheet(
      context,
      spaceId: widget.spaceId,
      selectedId: _mantraId,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _mantra = picked;
      _mantraId = picked.id;
    });
  }

  Future<void> _pickBead() async {
    final picked = await BeadStyleSheet.pick(context, selectedId: _malaSkinId);
    if (picked == null || !mounted) return;
    setState(() => _malaSkinId = picked.id);
  }

  void _addLink() => setState(() => _links.add(_LinkDraft()));

  void _removeLink(_LinkDraft link) {
    setState(() => _links.remove(link));
    link.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_isValid) {
      final incomplete = _incompleteLanguage;
      setState(() {
        _showErrors = true;
        if (incomplete != null) _activeLanguage = incomplete;
      });
      return;
    }

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final practices = ref.read(spacePracticesRemoteDatasourceProvider);
    final analytics = ref.read(spaceAdminAnalyticsProvider);
    setState(() => _saving = true);

    try {
      final cover = _cover!;
      final imageKey =
          !_isEdit || _coverChanged
              ? await uploadSpaceImage(
                ref.read(spaceCreateRemoteDatasourceProvider),
                cover,
              )
              : null;
      final request = SpaceAccumulatorRequest(
        texts: [
          for (final code in _languages)
            if (_titles[code]!.text.trim().isNotEmpty)
              SpaceAccumulatorText(
                language: code,
                title: _titles[code]!.text.trim(),
                description: _descriptions[code]!.text.trim(),
              ),
        ],
        imageKey: imageKey,
        targetCount: _targetCount,
        startDate: _dateToSend(_startDate, widget.detail?.startDate),
        endDate: _dateToSend(_endDate, widget.detail?.endDate),
        presetId: _presetId,
        mantraId: _mantraId,
        malaSkinId: _malaSkinId,
        links: [for (final link in _links) link.toLink()],
      );
      final detail = widget.detail;
      final String accumulatorId;
      if (detail == null) {
        accumulatorId = await practices.createAccumulator(
          widget.spaceId,
          request,
        );
      } else {
        await practices.updateAccumulator(detail.id, request);
        accumulatorId = detail.id;
      }
      analytics.groupAccumulatorSaved(
        isNew: detail == null,
        groupId: widget.spaceId,
        accumulatorId: accumulatorId,
        targetCount: _targetCount,
        hasMantra: _mantraId != null,
        hasEndDate: _endDate != null,
      );
      if (!mounted) return;
      refreshSpacePracticeLists(
        ref,
        widget.spaceId,
        changedAccumulatorId: detail?.id,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _isEdit ? l10n.space_edit_saved : l10n.space_accumulator_created,
          ),
        ),
      );
      navigator.pop(true);
    } catch (e) {
      _logger.error('Saving the accumulator failed', e);
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.space_accumulator_save_failed)),
      );
    }
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final languages = ref.watch(resolvedContentLanguagesProvider);
    final language = ref.watch(contentLanguageProvider);
    final enabled = !_saving;
    final errors = _showErrors;

    // A stored mantra is only an id until the list names it.
    final mantraId = _mantraId;
    if (_mantra == null && mantraId != null) {
      final options = ref.watch(spaceMantrasProvider(widget.spaceId));
      _mantra =
          options.valueOrNull
              ?.where((option) => option.id == mantraId)
              .firstOrNull;
    }

    final incomplete = errors ? _incompleteLanguage : null;
    final titleMissing =
        incomplete == _activeLanguage &&
        _titles[_activeLanguage]!.text.trim().isEmpty;
    final descriptionMissing =
        incomplete == _activeLanguage &&
        _descriptions[_activeLanguage]!.text.trim().isEmpty;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SpaceTopBar(
                title:
                    _isEdit
                        ? l10n.space_accumulator_edit_title
                        : l10n.space_accumulator_create_title,
                onBack: _saving ? null : () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SpaceBannerField(
                        image: _cover,
                        onChange: enabled ? _changeCover : null,
                        label: l10n.space_accumulator_cover,
                        changeLabel: l10n.space_accumulator_change_image,
                        optional: false,
                        errorText:
                            errors && _cover == null
                                ? l10n.space_accumulator_cover_required
                                : null,
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(
                        l10n.space_create_title_and_about,
                        fontWeight: FontWeight.w600,
                      ),
                      const SizedBox(height: 12),
                      SpaceLanguageTabs(
                        languages: _languages,
                        active: _activeLanguage,
                        labelFor: (code) => _languageName(code, languages),
                        onSelect:
                            (code) => setState(() => _activeLanguage = code),
                        onAdd: enabled ? _addLanguage : null,
                      ),
                      const SizedBox(height: 8),
                      SpaceLanguageCard(
                        key: ValueKey(_activeLanguage),
                        languageName: _languageName(_activeLanguage, languages),
                        title: _titles[_activeLanguage]!,
                        enabled: enabled,
                        descriptionRequired: true,
                        titleError:
                            titleMissing
                                ? l10n.space_create_title_required
                                : null,
                        onTitleChanged: () => setState(() {}),
                        description: _RequiredDescription(
                          controller: _descriptions[_activeLanguage]!,
                          enabled: enabled,
                          errorText:
                              descriptionMissing
                                  ? l10n.space_accumulator_description_required
                                  : null,
                          onChanged: () => setState(() {}),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_accumulator_target),
                      const SizedBox(height: 6),
                      FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: 0.5,
                        child: TextField(
                          controller: _target,
                          enabled: enabled,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontSize: 16,
                            color: colors.textPrimary,
                          ),
                          decoration: spaceInputDecoration(
                            context,
                            hint: l10n.space_accumulator_target_hint,
                            errorText:
                                _targetInvalid
                                    ? l10n.space_accumulator_target_invalid
                                    : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _DateField(
                              label: l10n.space_accumulator_start_date,
                              value: _startDate,
                              enabled: enabled,
                              onTap: () => _pickDate(start: true),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _DateField(
                              label: l10n.space_accumulator_end_date,
                              value: _endDate,
                              enabled: enabled,
                              onTap: () => _pickDate(start: false),
                              errorText:
                                  _datesInvalid
                                      ? l10n.space_accumulator_end_before_start
                                      : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_accumulator_preset),
                      const SizedBox(height: 6),
                      _PresetField(
                        value: _presetId,
                        language: language,
                        enabled: enabled,
                        onChanged: (value) => setState(() => _presetId = value),
                      ),
                      const SizedBox(height: 6),
                      _Help(l10n.space_accumulator_preset_help),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_accumulator_mantra),
                      const SizedBox(height: 6),
                      _MantraField(
                        label: _mantra?.titleFor(language),
                        loading: mantraId != null && _mantra == null,
                        enabled: enabled,
                        onTap: _pickMantra,
                        onClear:
                            () => setState(() {
                              _mantra = null;
                              _mantraId = null;
                            }),
                      ),
                      const SizedBox(height: 6),
                      if (_mantraConflicts)
                        _Help(
                          l10n.space_accumulator_mantra_preset_conflict,
                          error: true,
                        )
                      else
                        _Help(l10n.space_accumulator_mantra_help),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_accumulator_bead),
                      const SizedBox(height: 6),
                      _BeadRow(
                        skinId: _malaSkinId,
                        enabled: enabled,
                        onTap: _pickBead,
                      ),
                      const SizedBox(height: 16),
                      _LinksField(
                        links: _links,
                        enabled: enabled,
                        showErrors: errors,
                        onAdd: _addLink,
                        onRemove: _removeLink,
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  ),
                ),
              ),
              _Footer(
                saving: _saving,
                submitLabel:
                    _isEdit
                        ? l10n.space_edit_save
                        : l10n.my_recitation_collection_create,
                onCancel: () => Navigator.of(context).pop(),
                onSubmit: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The About box, plain as in Studio's accumulator form, with its error.
class _RequiredDescription extends StatelessWidget {
  const _RequiredDescription({
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final String? errorText;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return TextField(
      controller: controller,
      enabled: enabled,
      minLines: 5,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => onChanged(),
      style: TextStyle(
        fontSize: 16,
        height: 20 / 16,
        color: colors.textPrimary,
      ),
      decoration: spaceInputDecoration(
        context,
        errorText: errorText,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
    );
  }
}

class _Help extends StatelessWidget {
  const _Help(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        height: 16 / 12,
        color:
            error ? Theme.of(context).colorScheme.error : colors.textSecondary,
      ),
    );
  }
}

/// A tappable box that looks like the form's inputs.
class _FieldBox extends StatelessWidget {
  const _FieldBox({
    required this.child,
    required this.onTap,
    this.hasError = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final colors = SpaceFormColors.of(context);
    return Material(
      color: colors.container,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: hasError ? Theme.of(context).colorScheme.error : colors.stroke,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onTap,
    this.errorText,
  });

  final String label;
  final DateTime? value;
  final bool enabled;
  final VoidCallback onTap;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final value = this.value;
    // intl has no date data for some app languages (Tibetan): fall back.
    final locale = intlFormatLocaleOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpaceFieldLabel(label),
        const SizedBox(height: 6),
        _FieldBox(
          onTap: enabled ? onTap : null,
          hasError: errorText != null,
          child: Row(
            children: [
              Icon(
                AppAssets.calendarBlank,
                size: 18,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value == null
                      ? l10n.space_accumulator_choose_date
                      : DateFormat.yMMMd(locale).format(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color:
                        value == null
                            ? colors.textSecondary
                            : colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 4),
          _Help(errorText!, error: true),
        ],
      ],
    );
  }
}

/// "Linked preset": None, or one of the public presets.
class _PresetField extends ConsumerWidget {
  const _PresetField({
    required this.value,
    required this.language,
    required this.enabled,
    required this.onChanged,
  });

  final String? value;
  final String language;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final presets = ref.watch(spaceAccumulatorPresetsProvider).valueOrNull;
    final value = this.value;
    return SpaceSelectField<String?>(
      value: value,
      enabled: enabled,
      options: [
        SpaceSelectOption(
          value: null,
          label: l10n.space_accumulator_preset_none,
        ),
        // A stored preset keeps its row while the list loads.
        if (value != null &&
            !(presets?.any((preset) => preset.id == value) ?? false))
          SpaceSelectOption(value: value, label: '…'),
        for (final preset in presets ?? const [])
          SpaceSelectOption(
            value: preset.id,
            label: presetDisplayName(preset, language),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// "Mantra": a search box that opens the mantra list; a chosen mantra shows
/// with ✕ to take it off.
class _MantraField extends StatelessWidget {
  const _MantraField({
    required this.label,
    required this.loading,
    required this.enabled,
    required this.onTap,
    required this.onClear,
  });

  final String? label;
  final bool loading;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final label = this.label;
    final chosen = label != null || loading;
    return _FieldBox(
      onTap: enabled ? onTap : null,
      child: Row(
        children: [
          Icon(AppAssets.search, size: 18, color: colors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label ?? (loading ? '…' : l10n.space_accumulator_mantra_search),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                color: chosen ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
          if (chosen)
            IconButton(
              onPressed: enabled ? onClear : null,
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              visualDensity: VisualDensity.compact,
              icon: Icon(AppAssets.x, size: 18, color: colors.textPrimary),
            ),
        ],
      ),
    );
  }
}

/// "Mala bead": the chosen bead and "Default ›" or its name.
class _BeadRow extends ConsumerWidget {
  const _BeadRow({
    required this.skinId,
    required this.enabled,
    required this.onTap,
  });

  final String? skinId;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final skins = ref.watch(malaSkinsProvider).valueOrNull;
    final skin = skins?.where((s) => s.id == skinId).firstOrNull;
    final bytes =
        skin == null
            ? null
            : ref.watch(malaBeadImageBytesProvider(skin.url)).valueOrNull;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            const SizedBox(width: 8),
            MalaBeadPreview(imageBytes: bytes, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.mala_bead_style,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
            ),
            Text(
              skin?.displayName ?? l10n.mala_bead_default,
              style: TextStyle(fontSize: 12, color: colors.textSecondary),
            ),
            const SizedBox(width: 4),
            Icon(AppAssets.caretRight, size: 16, color: colors.textPrimary),
          ],
        ),
      ),
    );
  }
}

/// "Links · Videos and other links" with "+ Add link" and a URL row each.
class _LinksField extends StatelessWidget {
  const _LinksField({
    required this.links,
    required this.enabled,
    required this.showErrors,
    required this.onAdd,
    required this.onRemove,
    required this.onChanged,
  });

  final List<_LinkDraft> links;
  final bool enabled;
  final bool showErrors;
  final VoidCallback onAdd;
  final ValueChanged<_LinkDraft> onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpaceFieldLabel(l10n.space_edit_links, fontWeight: FontWeight.w600),
        const SizedBox(height: 2),
        _Help(l10n.space_accumulator_links_subtitle),
        for (final link in links) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: ObjectKey(link),
                  controller: link.url,
                  enabled: enabled,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => onChanged(),
                  style: TextStyle(fontSize: 15, color: colors.textPrimary),
                  decoration: spaceInputDecoration(
                    context,
                    hint: 'https://…',
                    errorText:
                        showErrors &&
                                !SpaceAccumulatorLink.isValid(link.url.text)
                            ? l10n.space_accumulator_link_invalid
                            : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: enabled ? () => onRemove(link) : null,
                tooltip: l10n.space_edit_remove_link,
                icon: Icon(AppAssets.x, size: 20, color: colors.textPrimary),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SpacePillButton(
            label: l10n.space_edit_add_link,
            onPressed: enabled ? onAdd : null,
          ),
        ),
      ],
    );
  }
}

/// Cancel and Create (or Save changes), pinned under the form.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.saving,
    required this.submitLabel,
    required this.onCancel,
    required this.onSubmit,
  });

  final bool saving;
  final String submitLabel;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.stroke)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          12 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: saving ? null : onCancel,
                  style: TextButton.styleFrom(
                    backgroundColor: colors.selectedOption,
                    foregroundColor: colors.textPrimary,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    l10n.cancel,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SpacePrimaryButton(
                label: submitLabel,
                loading: saving,
                onPressed: onSubmit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
