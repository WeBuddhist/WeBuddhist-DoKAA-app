import 'package:flutter_pecha/features/connect/presentation/utils/connect_post_link_utils.dart';

/// Values of a VIDEO subtask's `video_orientation`, chosen in Studio.
abstract final class VideoOrientation {
  static const String vertical = 'VERTICAL';
  static const String horizontal = 'HORIZONTAL';

  /// Whether a VIDEO subtask plays in a tall 9:16 player.
  ///
  /// YouTube does not say a video's shape, and a vertical video longer than
  /// a Short gets a `watch?v=` link, so the plan author picks it in Studio.
  /// Without that choice (an older backend) a `/shorts/` link is vertical and
  /// anything else horizontal, as the backend does.
  static bool isVertical(String? videoOrientation, String? url) {
    switch (videoOrientation?.trim().toUpperCase()) {
      case vertical:
        return true;
      case horizontal:
        return false;
    }
    return url != null && ConnectPostLinkUtils.isYoutubeShort(url);
  }
}
