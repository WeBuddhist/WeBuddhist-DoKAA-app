import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/config/locale/locale_notifier.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/localization/app_language.dart';
import 'package:flutter_pecha/core/localization/languages_providers.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/connect/presentation/providers/connect_space_providers.dart';
import 'package:flutter_pecha/features/group_profile/domain/entities/group_event_draft.dart';
import 'package:flutter_pecha/features/group_profile/presentation/providers/group_profile_providers.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_cover_sheet.dart';
import 'package:flutter_pecha/features/group_profile/presentation/widgets/group_event_languages_sheet.dart';
import 'package:flutter_pecha/features/space_create/data/space_create_remote_datasource.dart';
import 'package:flutter_pecha/features/space_create/domain/space_create_draft.dart';
import 'package:flutter_pecha/features/space_create/domain/space_manage_models.dart';
import 'package:flutter_pecha/features/space_create/presentation/providers/space_create_providers.dart';
import 'package:flutter_pecha/features/space_create/presentation/utils/space_admin_analytics.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_description_editor.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_fields.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_form_widgets.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_image_sheets.dart';
import 'package:flutter_pecha/features/space_create/presentation/widgets/space_links_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_pecha/features/onboarding/presentation/utils/tradition_l10n.dart';

/// "Edit space" (Figma 05.a): the create form filled with the space as it
/// is, plus its links. Owners and admins only. "Save changes" stays off
/// until something changed, and sends only what did.
class EditSpaceScreen extends ConsumerWidget {
  const EditSpaceScreen({super.key, required this.spaceId});

  final String spaceId;

  /// Completes with true once the changes are saved.
  static Future<bool?> open(BuildContext context, {required String spaceId}) {
    return Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'edit-space'),
        builder: (_) => EditSpaceScreen(spaceId: spaceId),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = SpaceFormColors.of(context);
    final detail = ref.watch(spaceManageDetailProvider(spaceId));
    return detail.when(
      data: (detail) => _EditSpaceForm(detail: detail),
      loading:
          () => Scaffold(
            backgroundColor: colors.surface,
            body: SafeArea(
              child: Column(
                children: [
                  SpaceTopBar(
                    title: context.l10n.space_edit_title,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  const Expanded(
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
              ),
            ),
          ),
      error:
          (_, _) => Scaffold(
            backgroundColor: colors.surface,
            body: SafeArea(
              child: Column(
                children: [
                  SpaceTopBar(
                    title: context.l10n.space_edit_title,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.l10n.space_edit_load_failed,
                            style: TextStyle(color: colors.textPrimary),
                          ),
                          const SizedBox(height: 12),
                          SpacePillButton(
                            label: context.l10n.retry,
                            onPressed:
                                () => ref.invalidate(
                                  spaceManageDetailProvider(spaceId),
                                ),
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

/// The form's values, to tell whether anything changed.
class _Snapshot {
  const _Snapshot({
    required this.texts,
    required this.isPublic,
    required this.traditionCode,
    required this.links,
  });

  /// language → (title, description), trimmed, empty languages left out.
  final Map<String, (String, String)> texts;
  final bool isPublic;
  final String? traditionCode;
  final List<SpaceSocialLink> links;
}

class _EditSpaceForm extends ConsumerStatefulWidget {
  const _EditSpaceForm({required this.detail});

  final SpaceManageDetail detail;

  @override
  ConsumerState<_EditSpaceForm> createState() => _EditSpaceFormState();
}

class _EditSpaceFormState extends ConsumerState<_EditSpaceForm> {
  final _logger = AppLogger('EditSpaceScreen');

  late SpaceImage _logo;
  SpaceImage? _banner;
  bool _logoChanged = false;
  bool _bannerChanged = false;

  List<String> _languages = const [];
  String _activeLanguage = '';
  final Map<String, TextEditingController> _titles = {};
  final Map<String, TextEditingController> _descriptions = {};

  /// Studio's sub-title and short description per language, sent back
  /// unchanged.
  final Map<String, SpaceLanguageText> _studioOnly = {};
  String? _titleErrorLanguage;

  /// Languages whose title the content filter may have refused. The
  /// backend doesn't say which one, so every titled language is marked
  /// until its title is changed.
  Set<String> _rejectedTitleLanguages = const {};

  late bool _isPublic;
  String? _traditionCode;
  final List<SpaceLinkDraft> _links = [];
  bool _showLinkErrors = false;

  /// What the backend holds. Moved forward when only part of a save goes
  /// through, so Save and a retry only cover what is still unsaved.
  late _Snapshot _initial;
  bool _saving = false;

  /// Keys of images already uploaded, so a retry doesn't upload them again.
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
    final detail = widget.detail;
    final avatarKey = detail.avatarKey;
    _logo =
        avatarKey != null && avatarKey.isNotEmpty
            ? SpaceImageRemote(key: avatarKey, url: detail.avatarUrl)
            : SpaceImagePreset(SpacePresetImages.logos.first);
    final bannerKey = detail.bannerKey;
    _banner =
        bannerKey != null && bannerKey.isNotEmpty
            ? SpaceImageRemote(key: bannerKey, url: detail.bannerUrl)
            : null;

    for (final text in detail.texts) {
      _titles[text.language] = TextEditingController(text: text.title);
      _descriptions[text.language] = TextEditingController(
        text: text.description ?? '',
      );
      _studioOnly[text.language] = text;
    }
    _languages = detail.texts.map((t) => t.language).toList();
    if (_languages.isEmpty) {
      final language = ref.read(contentLanguageProvider);
      _languages = [language];
      _controllersFor(language);
    }
    // Open on the reader's language when the space has it.
    final preferred = ref.read(contentLanguageProvider);
    _activeLanguage =
        _languages.contains(preferred) ? preferred : _languages.first;

    _isPublic = detail.isPublic;
    _traditionCode = detail.traditionCode;
    for (final link in detail.socialLinks) {
      _links.add(SpaceLinkDraft(platform: link.platform, url: link.url));
    }
    _initial = _snapshot();
  }

  @override
  void dispose() {
    for (final controller in [..._titles.values, ..._descriptions.values]) {
      controller.dispose();
    }
    for (final link in _links) {
      link.dispose();
    }
    super.dispose();
  }

  void _controllersFor(String language) {
    _titles.putIfAbsent(language, TextEditingController.new);
    _descriptions.putIfAbsent(language, TextEditingController.new);
  }

  _Snapshot _snapshot() {
    final texts = <String, (String, String)>{};
    for (final code in _languages) {
      final title = _titles[code]!.text.trim();
      final description = _descriptions[code]!.text.trim();
      if (title.isEmpty && description.isEmpty) continue;
      texts[code] = (title, description);
    }
    return _Snapshot(
      texts: texts,
      isPublic: _isPublic,
      traditionCode: _traditionCode,
      links: [for (final link in _links) link.toLink()],
    );
  }

  bool get _textsChanged {
    final now = _snapshot().texts;
    final before = _initial.texts;
    return now.length != before.length ||
        now.entries.any((entry) => before[entry.key] != entry.value);
  }

  bool get _linksChanged {
    final now = _snapshot().links;
    final before = _initial.links;
    if (now.length != before.length) return true;
    for (var i = 0; i < now.length; i++) {
      if (now[i] != before[i]) return true;
    }
    return false;
  }

  bool get _hasChanges =>
      _logoChanged ||
      _bannerChanged ||
      _textsChanged ||
      _linksChanged ||
      _isPublic != _initial.isPublic ||
      _traditionCode != _initial.traditionCode;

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

    SpaceImage? picked;
    switch (source) {
      case SpaceImageSource.photos:
        final cover = await GroupEventCoverPicker.pick();
        if (cover is! GroupEventCoverFile) return;
        picked = SpaceImageFile(cover.file);
      case SpaceImageSource.presets:
        final current = banner ? _banner : _logo;
        final preset = await showSpacePresetSheet(
          context,
          title: title,
          presets: banner ? SpacePresetImages.banners : SpacePresetImages.logos,
          banners: banner,
          selected: current is SpaceImagePreset ? current.preset : null,
        );
        if (preset == null) return;
        picked = SpaceImagePreset(preset);
    }
    if (!mounted) return;
    setState(() {
      if (banner) {
        _banner = picked;
        _bannerChanged = true;
      } else {
        _logo = picked!;
        _logoChanged = true;
      }
    });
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
    // A language the space already has text in keeps its tab.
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
      if (!ordered.contains(_titleErrorLanguage)) _titleErrorLanguage = null;
    });
  }

  // ----------------------------------------------------------------- links

  void _addLink() {
    setState(
      () => _links.add(SpaceLinkDraft(platform: SpaceLinkPlatforms.website)),
    );
  }

  void _removeLink(SpaceLinkDraft link) {
    setState(() => _links.remove(link));
    link.dispose();
  }

  // ------------------------------------------------------------------ save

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
      final studio = _studioOnly[code];
      entries.add(
        SpaceMetadataInput(
          language: code,
          title: title,
          description: description.isEmpty ? null : description,
          subTitle: studio?.subTitle,
          summary: studio?.summary,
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

  /// The space page and the spaces list show the new name and images.
  Future<void> _refreshSpace(String spaceId) {
    final read = ref.read;
    return Future.wait([
      read(
        groupProfileRepositoryProvider,
      ).refreshGroupProfile(spaceId, language: read(contentLanguageProvider)),
      refreshJoinedSpaces(read),
    ]);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final metadata = _validatedMetadata();
    if (metadata == null) return;
    if (_links.any((link) => !link.isValid)) {
      setState(() => _showLinkErrors = true);
      return;
    }

    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final datasource = ref.read(spaceCreateRemoteDatasourceProvider);
    final analytics = ref.read(spaceAdminAnalyticsProvider);
    final spaceId = widget.detail.id;
    setState(() => _saving = true);
    // Set once the details are saved, in case the links then fail.
    var detailsSaved = false;
    // The detail changes the server took, for analytics.
    UpdateSpaceRequest? savedDetails;

    // One `space_updated` per Save, for what the server confirmed: on a
    // links failure the details alone, and the links never.
    void reportUpdate({required bool linksSaved}) {
      final details = savedDetails;
      if (details == null && !linksSaved) return;
      analytics.spaceUpdated(
        groupId: spaceId,
        textsChanged: details?.metadata != null,
        visibilityChanged: details?.isPublic != null,
        logoChanged: details?.avatarKey != null,
        bannerChanged: details?.bannerKey != null,
        traditionChanged: details?.traditionCode != null,
        linksChanged: linksSaved,
      );
    }

    try {
      final banner = _banner;
      final request = UpdateSpaceRequest(
        metadata: _textsChanged ? metadata : null,
        isPublic: _isPublic != _initial.isPublic ? _isPublic : null,
        avatarKey: _logoChanged ? await _uploadOnce(datasource, _logo) : null,
        bannerKey:
            _bannerChanged && banner != null
                ? await _uploadOnce(datasource, banner)
                : null,
        traditionCode:
            _traditionCode != _initial.traditionCode ? _traditionCode : null,
      );
      if (!request.isEmpty) {
        await datasource.updateSpace(spaceId, request);
        savedDetails = request;
      }
      detailsSaved = true;
      if (_linksChanged) {
        await datasource.replaceSocialLinks(spaceId, [
          for (final link in _links) link.toLink(),
        ]);
      }
      final linksSaved = _linksChanged;
      reportUpdate(linksSaved: linksSaved);
      // Reported; a refresh that fails below must not report it again.
      savedDetails = null;
      await _refreshSpace(spaceId);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(l10n.space_edit_saved)));
      Navigator.of(context).pop(true);
    } on SpaceNameRejectedException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _rejectedTitleLanguages = {
          for (final entry in metadata) entry.language,
        };
      });
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.space_create_name_rejected)),
      );
    } catch (e) {
      _logger.error('Saving the space failed', e);
      // The details may be saved though the links failed: count them now,
      // since the retry sends only the links.
      reportUpdate(linksSaved: false);
      if (!mounted) return;
      if (detailsSaved) {
        // Only the links failed: the rest is saved, so Save now covers just
        // the links, and the space page shows what was saved.
        final before = _initial;
        setState(() {
          final now = _snapshot();
          _initial = _Snapshot(
            texts: now.texts,
            isPublic: now.isPublic,
            traditionCode: now.traditionCode,
            links: before.links,
          );
          _logoChanged = false;
          _bannerChanged = false;
        });
        _refreshSpace(spaceId).catchError(
          (Object e) => _logger.error('Refreshing the space failed', e),
        );
      }
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.space_edit_save_failed)),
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
    final enabled = !_saving;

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
                title: l10n.space_edit_title,
                onBack: _saving ? null : () => Navigator.of(context).pop(),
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
                            enabled ? () => _changeImage(banner: false) : null,
                      ),
                      const SizedBox(height: 16),
                      SpaceBannerField(
                        image: _banner,
                        onChange:
                            enabled ? () => _changeImage(banner: true) : null,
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
                        titleError:
                            _titleErrorLanguage == _activeLanguage
                                ? l10n.space_create_title_required
                                : _rejectedTitleLanguages.contains(
                                  _activeLanguage,
                                )
                                ? l10n.space_create_name_rejected
                                : null,
                        onTitleChanged:
                            () => setState(() {
                              _titleErrorLanguage = null;
                              _rejectedTitleLanguages = {
                                ..._rejectedTitleLanguages,
                              }..remove(_activeLanguage);
                            }),
                        description: _DescriptionListener(
                          controller: _descriptions[_activeLanguage]!,
                          onChanged: () => setState(() {}),
                          child: SpaceDescriptionEditor(
                            controller: _descriptions[_activeLanguage]!,
                            enabled: enabled,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SpaceFieldLabel(l10n.space_create_visibility),
                      const SizedBox(height: 6),
                      SpaceSelectField<bool>(
                        value: _isPublic,
                        enabled: enabled,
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
                      // An edit cannot clear the tradition, so there is no
                      // "All" here.
                      if (_traditionCode != null || traditions.isNotEmpty)
                        SpaceSelectField<String?>(
                          value: _traditionCode,
                          enabled: enabled,
                          options: [
                            if (_traditionCode != null &&
                                !traditions.any(
                                  (t) => t.code == _traditionCode,
                                ))
                              SpaceSelectOption(
                                value: _traditionCode,
                                label: _traditionCode!,
                              ),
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
                      const SizedBox(height: 24),
                      SpaceLinksField(
                        links: _links,
                        enabled: enabled,
                        showErrors: _showLinkErrors,
                        onAdd: _addLink,
                        onRemove: _removeLink,
                        onPlatformChanged:
                            (link, platform) =>
                                setState(() => link.platform = platform),
                        onUrlChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 24),
                      SpacePrimaryButton(
                        label: l10n.space_edit_save,
                        loading: _saving,
                        onPressed: _hasChanges ? _save : null,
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

/// Rebuilds the form as the description changes, so "Save changes" can
/// turn on.
class _DescriptionListener extends StatefulWidget {
  const _DescriptionListener({
    required this.controller,
    required this.onChanged,
    required this.child,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final Widget child;

  @override
  State<_DescriptionListener> createState() => _DescriptionListenerState();
}

class _DescriptionListenerState extends State<_DescriptionListener> {
  late String _text = widget.controller.text;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
  }

  @override
  void didUpdateWidget(_DescriptionListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChange);
      widget.controller.addListener(_onChange);
      _text = widget.controller.text;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    // Selection moves fire too; only text changes count.
    if (widget.controller.text == _text) return;
    _text = widget.controller.text;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
