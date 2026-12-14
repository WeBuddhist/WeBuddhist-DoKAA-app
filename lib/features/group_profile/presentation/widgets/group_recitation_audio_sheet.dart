import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/core/theme/app_colors.dart';
import 'package:flutter_pecha/core/utils/tibetan_numerals.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';
import 'package:flutter_pecha/features/plans/presentation/widgets/plan_navigation/plan_audio_progress.dart';
import 'package:flutter_pecha/features/reader/data/models/navigation_context.dart';

/// Lists the recordings for one chant. Returns the track the user picks,
/// or null when they dismiss the sheet.
///
/// [imageUrl] is the collection cover, shown on every row until each
/// recording has its own image; without one each row shows
/// [placeholderIcon]. [groupName] is the first line of each row. A track
/// with a known length shows it under its title.
Future<ChantAudioTrack?> showGroupRecitationAudioSheet(
  BuildContext context, {
  required List<ChantAudioTrack> tracks,
  String? selectedTrackId,
  String? groupName,
  String? imageUrl,
  IconData placeholderIcon = AppAssets.bookOpenText,
}) {
  return showModalBottomSheet<ChantAudioTrack>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => _GroupRecitationAudioSheet(
      tracks: tracks,
      selectedTrackId: selectedTrackId,
      groupName: groupName,
      imageUrl: imageUrl,
      placeholderIcon: placeholderIcon,
    ),
  );
}

class _GroupRecitationAudioSheet extends StatelessWidget {
  const _GroupRecitationAudioSheet({
    required this.tracks,
    this.selectedTrackId,
    this.groupName,
    this.imageUrl,
    required this.placeholderIcon,
  });

  final List<ChantAudioTrack> tracks;
  final String? selectedTrackId;
  final String? groupName;
  final String? imageUrl;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.6;
    final name = groupName?.trim() ?? '';

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.collection_audio_versions,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(AppAssets.x),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  return _AudioVersionRow(
                    track: track,
                    groupName: name,
                    imageUrl: imageUrl,
                    placeholderIcon: placeholderIcon,
                    isSelected: track.id == selectedTrackId,
                    onSelect: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop(track);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AudioVersionRow extends StatelessWidget {
  const _AudioVersionRow({
    required this.track,
    required this.groupName,
    required this.imageUrl,
    required this.placeholderIcon,
    required this.isSelected,
    required this.onSelect,
  });

  final ChantAudioTrack track;
  final String groupName;
  final String? imageUrl;
  final IconData placeholderIcon;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = Theme.of(context).colorScheme.onSurface;
    final groupNameColor = isDark
        ? AppColors.textTertiaryDark
        : AppColors.textSecondary;
    final borderColor = isDark ? AppColors.grey800 : AppColors.grey600;

    return InkWell(
      onTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            _CollectionThumbnail(
              imageUrl: imageUrl,
              placeholderIcon: placeholderIcon,
              isDark: isDark,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (groupName.isNotEmpty)
                    Text(
                      groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: groupNameColor,
                      ),
                    ),
                  Text(
                    track.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      color: color,
                      height: 1.3,
                    ),
                  ),
                  if (track.durationMs case final durationMs?)
                    Text(
                      _durationLabel(context, durationMs),
                      style: TextStyle(
                        fontSize: 13,
                        color: groupNameColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _PlayMark(color: color, borderColor: borderColor),
            const SizedBox(width: 12),
            _SelectionMark(
              isSelected: isSelected,
              isDark: isDark,
              borderColor: borderColor,
            ),
          ],
        ),
      ),
    );
  }
}

String _durationLabel(BuildContext context, int durationMs) {
  final label = formatPlanAudioClock(Duration(milliseconds: durationMs));
  return context.isTibetanLocale ? toTibetanDigits(label) : label;
}

class _CollectionThumbnail extends StatelessWidget {
  const _CollectionThumbnail({
    required this.imageUrl,
    required this.placeholderIcon,
    required this.isDark,
  });

  final String? imageUrl;
  final IconData placeholderIcon;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final fallbackColor = isDark
        ? AppColors.surfaceVariantDark
        : AppColors.grey100;
    final iconColor = isDark ? AppColors.grey500 : AppColors.grey600;
    final placeholder = ColoredBox(
      color: fallbackColor,
      child: Icon(placeholderIcon, size: 22, color: iconColor),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 56,
        child: url.isEmpty
            ? placeholder
            : CachedNetworkImageWidget(
                imageUrl: url,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                errorWidget: placeholder,
              ),
      ),
    );
  }
}

class _PlayMark extends StatelessWidget {
  const _PlayMark({required this.color, required this.borderColor});

  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor),
      ),
      alignment: Alignment.center,
      child: Icon(AppAssets.play, size: 14, color: color),
    );
  }
}

class _SelectionMark extends StatelessWidget {
  const _SelectionMark({
    required this.isSelected,
    required this.isDark,
    required this.borderColor,
  });

  final bool isSelected;
  final bool isDark;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final fillColor = isDark ? AppColors.surfaceWhite : AppColors.textPrimary;
    final checkColor = isDark ? AppColors.textPrimary : AppColors.surfaceWhite;

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isSelected ? fillColor : Colors.transparent,
        border: Border.all(
          color: isSelected ? fillColor : borderColor,
          width: 1.5,
        ),
      ),
      child: isSelected
          ? Icon(AppAssets.check, size: 13, color: checkColor)
          : null,
    );
  }
}

/// Idle play control for a group-collection chant. Tapping it starts the
/// chant's current recording, which is the first one until the reader menu
/// picks another.
class CollectionAudioPlayButton extends StatelessWidget {
  const CollectionAudioPlayButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return Material(
      color: bgColor.withAlpha(235),
      shape: const CircleBorder(),
      elevation: 4,
      shadowColor: Colors.black38,
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color.withAlpha(100), width: 1.5),
          ),
          alignment: Alignment.center,
          child: Icon(AppAssets.play, size: 26, color: color),
        ),
      ),
    );
  }
}

/// Where play would be when a chant's recordings failed to load: tapping
/// asks the library again. A spinner shows while that request runs.
class ChantAudioRetryButton extends StatelessWidget {
  const ChantAudioRetryButton({
    super.key,
    required this.onPressed,
    this.isLoading = false,
  });

  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return Semantics(
      button: true,
      label: context.l10n.retry,
      child: Material(
        color: bgColor.withAlpha(235),
        shape: const CircleBorder(),
        elevation: 4,
        shadowColor: Colors.black38,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          customBorder: const CircleBorder(),
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withAlpha(100), width: 1.5),
            ),
            alignment: Alignment.center,
            child:
                isLoading
                    ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    )
                    : Icon(
                      AppAssets.arrowCounterClockwise,
                      size: 24,
                      color: color,
                    ),
          ),
        ),
      ),
    );
  }
}
