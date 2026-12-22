import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/utils/network_image_utils.dart';
import 'package:flutter_pecha/core/widgets/cached_network_image_widget.dart';

/// A [CircleAvatar] showing the picture at [imageUrl], or [child] when there
/// is no URL.
///
/// Use this instead of passing a network image to
/// [CircleAvatar.backgroundImage]. That paints the picture as a decoration,
/// which needs its pixels. On the web, pictures from a host without CORS
/// headers (the S3 bucket) have no readable pixels: painting throws, and
/// everything after the avatar in the same layer goes missing. The web build
/// therefore draws the picture with an [Image] widget, which can fall back to
/// an `<img>` element. iOS and Android keep the plain [CircleAvatar].
class NetworkCircleAvatar extends StatelessWidget {
  const NetworkCircleAvatar({
    super.key,
    required this.imageUrl,
    required this.radius,
    this.backgroundColor,
    this.child,
    @visibleForTesting this.paintAsWidget = kIsWeb,
  });

  final String? imageUrl;
  final double radius;

  /// Shown while the picture loads, and in its place if it fails.
  final Color? backgroundColor;

  /// Shown only when [imageUrl] is null or empty.
  final Widget? child;

  /// Whether the picture is an [Image] widget instead of a decoration.
  final bool paintAsWidget;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url == null || url.isEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: backgroundColor,
        child: child,
      );
    }

    if (paintAsWidget) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: backgroundColor,
        child: ClipOval(
          child: CachedNetworkImageWidget(
            // The web's `<img>` keeps its first address. Without a key, an
            // avatar reused for another person keeps showing the previous one.
            key: networkImageKey(url),
            imageUrl: url,
            width: radius * 2,
            height: radius * 2,
            placeholder: const SizedBox.shrink(),
            errorWidget: const SizedBox.shrink(),
          ),
        ),
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      backgroundImage: url.cachedNetworkImageProvider,
      onBackgroundImageError: reportImageLoadError,
    );
  }
}
