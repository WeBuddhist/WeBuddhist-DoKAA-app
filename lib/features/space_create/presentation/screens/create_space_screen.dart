import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/localization/app_language.dart';
import 'package:flutter_pecha/core/localization/languages_providers.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event_draft.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_cover_sheet.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_languages_sheet.dart';
import 'package:flutter_pecha/features/space_create/data/space_create_remote_datasource.dart';
import 'package:flutter_pecha/features/space_create/domain/space_create_draft.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_fields.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_image_sheets.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_terms_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_l10n.dart';

/// "Create practice space" (Figma 03): one scrolling form with the fields
/// Studio asks for. Creates the space through the CMS, publishes it, and pops
/// with its id once it is in the member's spaces.
class CreateSpaceScreen extends ConsumerStatefulWidget {
  const CreateSpaceScreen({super.key, required this.source});

  /// Where the form was opened from, for analytics.
  final SpaceCreateSource source;

  /// Full screen above the tab bar. Completes with the new space's id, or
  /// null when the member backed out.
  static Future<String?> open(
    BuildContext context, {
    required SpaceCreateSource source,
  }) {
    return Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'create-space'),
        builder: (_) => CreateSpaceScreen(source: source),
      ),
    );
  }

  @override
  ConsumerState<CreateSpaceScreen> createState() => _CreateSpaceScreenState();
}

class _CreateSpaceScreenState extends ConsumerState<CreateSpaceScreen> {
  final _logger = AppLogger('CreateSpaceScreen');

  SpaceImage _logo = SpaceImagePreset(SpacePresetImages.logos.first);
  SpaceImage _banner = SpaceImagePreset(SpacePresetImages.banners.first);

  /// Languages with a tab, in the language list's order.
  List<String> _languages = const [];
  String _activeLanguage = '';
  final Map<String, TextEditingController> _titles = {};
  final Map<String, TextEditingController> _descriptions = {};

  /// The language whose title is missing, shown under its title field.
  String? _titleErrorLanguage;

  /// Languages whose title the content filter may have refused. The
  /// backend doesn't say which one, so every titled language is marked
  /// until its title is changed.
  Set<String> _rejectedTitleLanguages = const {};

  bool _isPublic = false;

  /// Required: the backend files a space sent without one under Vajrayana
  /// (`tibetan`), and an edit can't clear it, so there is no "All".
  String? _traditionCode;
  bool _showTraditionError = false;
  bool _termsAccepted = false;
  bool _submitting = false;

  /// Set once the space exists, so a retry after a failed publish only
  /// publishes rather than creating a second space.
  String? _createdSpaceId;

  /// What the space was created with, for analytics: `space_created` reports
  /// the space as created, even when it is published on a retry. The form is
  /// locked after the create ([_locked]), so this only matters if that changes.
  ({
    bool isPublic,
    String traditionCode,
    int languageCount,
    bool customLogo,
    bool customBanner,
  })?
  _createdWith;

  /// Keys of images already uploaded, so a retry after a failed create
  /// doesn't upload the same logo or banner again.
  final Map<SpaceImage, String> _uploadedKeys = {};

  Future<String> _uploadOnce(
    SpaceCreateRemoteDatasource datasource,
    SpaceImage image,
  ) async {
    final uploaded = _uploadedKeys[image];
    if (uploaded != null) return uploaded;
    final key = await uploadSpaceImage(datasource, image);
    _uploadedKeys[image] = key;
    return key;
  }

  @override
  void initState() {
    super.initState();
    ref
        .read(spaceAdminAnalyticsProvider)
        .spaceCreateOpened(source: widget.source);
    final language = ref.read(contentLanguageProvider);
    _languages = [language];
    _activeLanguage = language;
    _controllersFor(language);
  }

  @override
  void dispose() {
    for (final controller in [..._titles.values, ..._descriptions.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _controllersFor(String language) {
    _titles.putIfAbsent(language, TextEditingController.new);
    _descriptions.putIfAbsent(language, TextEditingController.new);
  }

  bool get _locked => _submitting || _createdSpaceId != null;

  String _languageName(String code, List<AppLanguage> languages) {
    return languages.where((l) => l.code == code).firstOrNull?.nativeName ??
        code;
  }

  // ---------------------------------------------------------------- images

  Future<void> _changeImage({required bool banner}) async {
    final l10n = context.l10n;
    final title =
        banner
            ? l10n.space_create_change_banner
            : l10n.space_create_change_logo;
    final source = await showSpaceImageSourceSheet(context, title: title);
    if (source == null || !mounted) return;

    switch (source) {
      case SpaceImageSource.photos:
        final cover = await GroupEventCoverPicker.pick();
        if (cover is! GroupEventCoverFile || !mounted) return;
        setState(() {
          if (banner) {
            _banner = SpaceImageFile(cover.file);
          } else {
            _logo = SpaceImageFile(cover.file);
          }
        });
      case SpaceImageSource.presets:
        final current = banner ? _banner : _logo;
        final preset = await showSpacePresetSheet(
          context,
          title: title,
          presets: banner ? SpacePresetImages.banners : SpacePresetImages.logos,
          banners: banner,
          selected: current is SpaceImagePreset ? current.preset : null,
        );
        if (preset == null || !mounted) return;
        setState(() {
          if (banner) {
            _banner = SpaceImagePreset(preset);
          } else {
            _logo = SpaceImagePreset(preset);
          }
        });
    }
  }

  // ------------------------------------------------------------- languages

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
    // A language with text already written keeps its tab, so unticking it
    // can't silently throw the text away.
    for (final code in _languages) {
      final hasText =
          _titles[code]!.text.trim().isNotEmpty ||
          _descriptions[code]!.text.trim().isNotEmpty;
      if (hasText && !ordered.contains(code)) ordered.add(code);
    }
    // A newly added language opens, so its title can be written at once.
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
      if (!ordered.contains(_titleErrorLanguage)) _titleErrorLanguage = null;
    });
  }

  // ---------------------------------------------------------------- submit

  /// The metadata to send, or null after pointing at the missing title.
  List<SpaceMetadataInput>? _validatedMetadata() {
    final entries = <SpaceMetadataInput>[];
    String? missingTitle;
    for (final code in _languages) {
      final title = _titles[code]!.text.trim();
      final description = _descriptions[code]!.text.trim();
      if (title.isEmpty && description.isEmpty) continue;
      if (title.isEmpty) {
        missingTitle ??= code;
        continue;
      }
      entries.add(
        SpaceMetadataInput(
          language: code,
          title: title,
          description: description.isEmpty ? null : description,
        ),
      );
    }
    if (entries.isEmpty) missingTitle ??= _activeLanguage;
    if (missingTitle != null) {
      setState(() {
        _titleErrorLanguage = missingTitle;
        _activeLanguage = missingTitle!;
      });
      return null;
    }
    return entries;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    // After a failed publish the space exists; the retry only publishes.
    final metadata =
        _createdSpaceId == null
            ? _validatedMetadata()
            : const <SpaceMetadataInput>[];
    if (metadata == null) return;
    final traditionCode = _traditionCode;
    if (traditionCode == null) {
      setState(() => _showTraditionError = true);
      return;
    }

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final datasource = ref.read(spaceCreateRemoteDatasourceProvider);
    final analytics = ref.read(spaceAdminAnalyticsProvider);
    setState(() => _submitting = true);

    try {
      var spaceId = _createdSpaceId;
      if (spaceId == null) {
        final avatarKey = await _uploadOnce(datasource, _logo);
        final bannerKey = await _uploadOnce(datasource, _banner);
        spaceId = await datasource.createSpace(
          CreateSpaceRequest(
            metadata: metadata,
            isPublic: _isPublic,
            avatarKey: avatarKey,
            bannerKey: bannerKey,
            traditionCode: traditionCode,
          ),
        );
        _createdSpaceId = spaceId;
        _createdWith = (
          isPublic: _isPublic,
          traditionCode: traditionCode,
          languageCount: metadata.length,
          customLogo: _logo is SpaceImageFile,
          customBanner: _banner is SpaceImageFile,
        );
      }
      await datasource.publishSpace(spaceId);
      final created = _createdWith;
      if (created != null) {
        analytics.spaceCreated(
          groupId: spaceId,
          isPublic: created.isPublic,
          traditionCode: created.traditionCode,
          languageCount: created.languageCount,
          customLogo: created.customLogo,
          customBanner: created.customBanner,
        );
      }
      // The creator joins in the same step; read the list again so the
      // Connect tab can open the new space.
      await refreshJoinedSpaces(ref.read);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.space_create_success)),
      );
      Navigator.of(context).pop(spaceId);
    } on SpaceNameRejectedException {
      analytics.spaceCreateFailed(reason: SpaceCreateFailure.nameRejected);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _rejectedTitleLanguages = {
          for (final entry in metadata) entry.language,
        };
      });
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.space_create_name_rejected)),
      );
    } catch (e) {
      _logger.error('Creating a space failed', e);
      analytics.spaceCreateFailed(reason: SpaceCreateFailure.error);
      if (!mounted) return;
      setState(() => _submitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _createdSpaceId == null
                ? l10n.space_create_failed
                : l10n.space_create_publish_failed,
          ),
        ),
      );
    }
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final languages = ref.watch(resolvedContentLanguagesProvider);
    final traditions = ref.watch(spaceTraditionsProvider).valueOrNull ?? [];

    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SpaceTopBar(
                title: l10n.space_create_title,
                onBack: _submitting ? null : () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    34 + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SpaceLogoField(
                        image: _logo,
                        onChange:
                            _locked ? null : () => _changeImage(banner: false),
                      ),
                      const SizedBox(height: 16),
                      SpaceBannerField(
                        image: _banner,
                        onChange:
                            _locked ? null : () => _changeImage(banner: true),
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
                        onAdd: _locked ? null : _addLanguage,
                      ),
                      const SizedBox(height: 8),
                      SpaceLanguageCard(
                        key: ValueKey(_activeLanguage),
                        languageName: _languageName(_activeLanguage, languages),
                        title: _titles[_activeLanguage]!,
                        description: SpacePlainDescriptionField(
                          controller: _descriptions[_activeLanguage]!,
                          enabled: !_locked,
                        ),
                        enabled: !_locked,
                        titleError:
                            _titleErrorLanguage == _activeLanguage
                                ? l10n.space_create_title_required
                                : _rejectedTitleLanguages.contains(
                                  _activeLanguage,
                                )
                                ? l10n.space_create_name_rejected
                                : null,
                        onTitleChanged: () {
                          if (_titleErrorLanguage != null ||
                              _rejectedTitleLanguages.contains(
                                _activeLanguage,
                              )) {
                            setState(() {
                              _titleErrorLanguage = null;
                              _rejectedTitleLanguages = {
                                ..._rejectedTitleLanguages,
                              }..remove(_activeLanguage);
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_create_visibility),
                      const SizedBox(height: 12),
                      SpaceSelectField<bool>(
                        value: _isPublic,
                        enabled: !_locked,
                        options: [
                          SpaceSelectOption(
                            value: false,
                            label: l10n.space_create_private,
                          ),
                          SpaceSelectOption(
                            value: true,
                            label: l10n.space_create_public,
                          ),
                        ],
                        onChanged: (value) => setState(() => _isPublic = value),
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_create_tradition),
                      const SizedBox(height: 6),
                      SpaceSelectField<String?>(
                        value: _traditionCode,
                        enabled: !_locked,
                        hint: l10n.space_create_tradition_required,
                        errorText:
                            _showTraditionError && _traditionCode == null
                                ? l10n.space_create_tradition_required
                                : null,
                        options: [
                          for (final tradition in traditions)
                            SpaceSelectOption(
                              value: tradition.code,
                              label: traditionLabel(
                                l10n,
                                tradition.code,
                                serverName: tradition.name,
                              ),
                            ),
                        ],
                        onChanged:
                            (value) => setState(() => _traditionCode = value),
                      ),
                      const SizedBox(height: 16),
                      _TermsRow(
                        accepted: _termsAccepted,
                        onChanged:
                            _locked
                                ? null
                                : (value) =>
                                    setState(() => _termsAccepted = value),
                      ),
                      const SizedBox(height: 16),
                      SpacePrimaryButton(
                        label: l10n.space_create_title,
                        loading: _submitting,
                        onPressed: _termsAccepted ? _submit : null,
                      ),
                    ],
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

/// "I have read and agree to the Terms and Conditions", the link opening
/// the terms.
class _TermsRow extends StatefulWidget {
  const _TermsRow({required this.accepted, required this.onChanged});

  final bool accepted;
  final ValueChanged<bool>? onChanged;

  @override
  State<_TermsRow> createState() => _TermsRowState();
}

class _TermsRowState extends State<_TermsRow> {
  late final _linkRecognizer =
      TapGestureRecognizer()..onTap = () => showSpaceTermsSheet(context);

  @override
  void dispose() {
    _linkRecognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = SpaceFormColors.of(context);
    final link = l10n.space_create_terms_link;
    // The sentence carries the link as a placeholder, so each language can
    // put it where its grammar needs.
    const marker = '\u0000';
    final parts = l10n.space_create_terms_agree(marker).split(marker);
    final onChanged = widget.onChanged;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpaceCheckbox(value: widget.accepted, onChanged: onChanged),
        const SizedBox(width: 12),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onChanged == null ? null : () => onChanged(!widget.accepted),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: parts.first),
                  TextSpan(
                    text: link,
                    recognizer: _linkRecognizer,
                    style: TextStyle(
                      color: colors.pillText,
                      decoration: TextDecoration.underline,
                      decorationColor: colors.pillText,
                    ),
                  ),
                  if (parts.length > 1) TextSpan(text: parts.sublist(1).join()),
                ],
              ),
              style: TextStyle(
                fontSize: 14,
                height: 18 / 14,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
