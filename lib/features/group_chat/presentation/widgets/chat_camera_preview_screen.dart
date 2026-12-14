import 'dart:async';
import 'dart:io';

import 'package:flutter_pecha/core/analytics/clarity/clarity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pecha/core/constants/app_assets.dart';
import 'package:flutter_pecha/core/extensions/context_ext.dart';
import 'package:flutter_pecha/features/group_chat/presentation/utils/chat_media_limits.dart';
import 'package:flutter_pecha/features/group_chat/presentation/widgets/chat_media_badges.dart';
import 'package:flutter_pecha/features/group_chat/presentation/widgets/chat_media_picker_sheet.dart';
import 'package:video_player/video_player.dart';

/// Shows what the phone camera just captured, or what the system photo
/// picker returned (Android), with a caption field and send, as in the
/// "Camera" frames. [files] is one video, or one to [kChatMaxPhotos] photos
/// swiped through. A video over the limits shows the red line and cannot
/// be sent.
Future<void> showChatCameraPreview(
  NavigatorState navigator, {
  required List<File> files,
  required bool isVideo,
  bool fromCamera = true,
  required void Function(List<File> files, String caption) onSend,
}) {
  return navigator.push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      // On the root navigator, above the chat route's mask.
      builder:
          (_) => ClarityMask(
            child: ChatCameraPreviewScreen(
              files: files,
              isVideo: isVideo,
              fromCamera: fromCamera,
              onSend: onSend,
            ),
          ),
    ),
  );
}

class ChatCameraPreviewScreen extends StatefulWidget {
  const ChatCameraPreviewScreen({
    super.key,
    required this.files,
    required this.isVideo,
    required this.onSend,
    this.fromCamera = true,
    this.videoControllerFactory,
  });

  /// One video, or one or more photos. Never empty.
  final List<File> files;
  final bool isVideo;
  final void Function(List<File> files, String caption) onSend;

  /// Picks the "Record a shorter clip" wording for a video over the limits;
  /// false for one chosen from the gallery.
  final bool fromCamera;

  /// Tests swap in a fake controller; the app plays the file.
  final VideoPlayerController Function(File file)? videoControllerFactory;

  @override
  State<ChatCameraPreviewScreen> createState() =>
      _ChatCameraPreviewScreenState();
}

class _ChatCameraPreviewScreenState extends State<ChatCameraPreviewScreen> {
  final _captionController = TextEditingController();
  VideoPlayerController? _video;
  ChatVideoProblem? _problem;
  bool _checked = false;

  /// The video could not be opened, so its length is unknown: Send stays
  /// off rather than pass an unchecked clip to the upload.
  bool _unreadable = false;
  int _page = 0;

  File get _file => widget.files.first;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      unawaited(_prepareVideo());
    } else {
      _checked = true;
    }
  }

  Future<void> _prepareVideo() async {
    final controller =
        widget.videoControllerFactory?.call(_file) ??
        VideoPlayerController.file(_file);
    _video = controller;
    controller.addListener(_onVideoTick);
    var opened = false;
    try {
      await controller.initialize();
      opened = controller.value.isInitialized;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _unreadable = !opened;
      _problem =
          opened
              ? validateChatVideo(duration: controller.value.duration)
              : null;
      _checked = true;
    });
  }

  void _onVideoTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _video?.removeListener(_onVideoTick);
    _video?.dispose();
    _captionController.dispose();
    super.dispose();
  }

  void _send() {
    final caption = _captionController.text.trim();
    Navigator.of(context).pop();
    widget.onSend(widget.files, caption);
  }

  void _togglePlay() {
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    video.value.isPlaying ? video.pause() : video.play();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final canSend = _checked && problem == null && !_unreadable;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: const Icon(AppAssets.x, color: Colors.white),
                tooltip: context.l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Expanded(child: widget.isVideo ? _videoPreview() : _photoPreview()),
            if (_unreadable)
              ChatMediaErrorLine(
                text: context.l10n.group_chat_media_video_unreadable,
                onDark: true,
              ),
            if (problem != null)
              ChatMediaErrorLine(
                text: chatVideoProblemMessage(
                  context,
                  problem,
                  fromCamera: widget.fromCamera,
                ),
                onDark: true,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: ChatCaptionField(
                      controller: _captionController,
                      hintText:
                          context.l10n.group_chat_media_camera_caption_hint,
                      fill: const Color(0xFF222222),
                      textColor: Colors.white,
                      hintColor: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ChatSendButton(
                    enabled: canSend,
                    onPressed: _send,
                    color: const Color(0xFFE8E8E8),
                    iconColor: Colors.black,
                    disabledColor: const Color(0xFF3A3A3A),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _photoPreview() {
    final files = widget.files;
    if (files.length == 1) return _photo(files.first);
    return Stack(
      children: [
        PageView.builder(
          itemCount: files.length,
          onPageChanged: (page) => setState(() => _page = page),
          itemBuilder: (_, index) => _photo(files[index]),
        ),
        Positioned(
          top: 8,
          left: 0,
          right: 0,
          child: Center(
            child: Text(
              context.l10n.group_chat_media_position(_page + 1, files.length),
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _photo(File file) {
    return Center(
      child: Image.file(
        file,
        fit: BoxFit.contain,
        errorBuilder:
            (_, _, _) => const Icon(AppAssets.image, color: Colors.white54),
      ),
    );
  }

  Widget _videoPreview() {
    final video = _video;
    final ready = video != null && video.value.isInitialized;
    final duration = ready ? video.value.duration : Duration.zero;

    return GestureDetector(
      onTap: _togglePlay,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (ready)
            AspectRatio(
              aspectRatio:
                  video.value.aspectRatio <= 0
                      ? 16 / 9
                      : video.value.aspectRatio,
              child: VideoPlayer(video),
            )
          else
            const SizedBox.expand(),
          if (!ready || !video.value.isPlaying) const ChatVideoPlayBadge(),
          if (ready)
            Positioned(
              left: 12,
              bottom: 12,
              child: ChatDurationBadge(duration: duration),
            ),
        ],
      ),
    );
  }
}
