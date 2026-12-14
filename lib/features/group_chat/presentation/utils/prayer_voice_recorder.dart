import 'package:flutter_pecha/core/platform/platform_info.dart';
import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter_pecha/core/services/audio/microphone_in_use.dart';
import 'package:flutter_pecha/core/utils/app_logger.dart';
import 'package:flutter_pecha/features/group_chat/data/datasource/speech_to_text_remote_datasource.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

enum PrayerVoiceStatus { idle, recording, transcribing }

/// What a mic tap led to.
enum PrayerVoiceStart {
  started,

  /// The system asked and the user said no.
  denied,

  /// The system won't ask any more; only Settings can turn the microphone
  /// back on. Nothing was shown to the user.
  blocked,

  failed,
}

/// The app's microphone permission. A seam for tests; the app uses the
/// real one.
class MicrophonePermission {
  const MicrophonePermission();

  /// Where the permission stands, without asking.
  Future<PermissionStatus> status() => Permission.microphone.status;

  /// Asks for the permission when the system still can.
  Future<PermissionStatus> request() => Permission.microphone.request();
}

extension on PermissionStatus {
  bool get allowsRecording => isGranted || isLimited;

  /// The system shows no prompt any more: iOS after one refusal, Android
  /// after "Don't allow" twice or "Don't ask again", and anything a device
  /// policy restricts.
  bool get blocksPrompt => isPermanentlyDenied || isRestricted;
}

/// Records a spoken prayer request and turns it into text through the
/// speech-to-text worker. One recording at a time; the recording is deleted
/// once it has been sent or discarded.
class PrayerVoiceRecorder extends ChangeNotifier {
  PrayerVoiceRecorder({
    required this.datasource,
    AudioRecorder? recorder,
    MicrophonePermission permission = const MicrophonePermission(),
  }) : _recorderOrNull = recorder,
       _permission = permission;

  final SpeechToTextRemoteDatasource datasource;
  final MicrophonePermission _permission;
  // Made on the first mic tap: opening the sheet to type touches no audio.
  AudioRecorder? _recorderOrNull;
  AudioRecorder get _recorder => _recorderOrNull ??= AudioRecorder();
  final _logger = AppLogger('PrayerVoiceRecorder');

  /// The worker refuses longer recordings.
  static const Duration maxDuration = Duration(seconds: 60);

  /// When the timer turns into a countdown.
  static const Duration countdownFrom = Duration(seconds: 10);

  /// Bars in the waveform, as in the design.
  static const int levelCount = 19;

  static const _levelInterval = Duration(milliseconds: 90);

  // AAC mono at a speech bitrate keeps a full minute near 250 KB, far under
  // the worker's 2 MB cap; the size follows the bitrate, not the sample
  // rate. On iOS the plugin makes the sample rate the whole app's preferred
  // rate and never takes it back, so it is the iPhone's own 48 kHz: a
  // lower one would linger and dull every sound played afterwards.
  static const _config = RecordConfig(
    encoder: AudioEncoder.aacLc,
    bitRate: 32000,
    sampleRate: 48000,
    numChannels: 1,
  );

  /// The iOS audio session while recording. The app sets it here, through
  /// audio_session like the timer and the live player, rather than let the
  /// record plugin set it and leave it behind.
  static final _recordingSession = AudioSessionConfiguration(
    avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
    avAudioSessionCategoryOptions:
        AVAudioSessionCategoryOptions.defaultToSpeaker |
        AVAudioSessionCategoryOptions.allowBluetooth |
        AVAudioSessionCategoryOptions.allowBluetoothA2dp,
    avAudioSessionMode: AVAudioSessionMode.defaultMode,
  );

  PrayerVoiceStatus _status = PrayerVoiceStatus.idle;
  PrayerVoiceStatus get status => _status;

  /// Also true while a start is waiting on permission or the recorder, so a
  /// second tap can't begin another.
  bool get isBusy => _status != PrayerVoiceStatus.idle || _starting;
  bool _starting = false;

  Duration _elapsed = Duration.zero;
  Duration get elapsed => _elapsed;

  Duration get remaining => maxDuration - _elapsed;

  /// Recent input levels, oldest first, each 0 to 1.
  List<double> get levels => List.unmodifiable(_levels);
  final List<double> _levels = List.filled(levelCount, 0, growable: true);

  /// Whether the microphone is off for the app: the user refused it, or
  /// the system no longer asks. The mic then says so and points to Settings.
  bool get permissionDenied => _permissionDenied;
  bool _permissionDenied = false;

  /// Reads the permission without asking, so the mic shows as off before
  /// it is tapped, and on again when the user comes back from Settings.
  Future<void> refreshPermission() async {
    try {
      final status = await _permission.status();
      final off =
          status.allowsRecording
              ? false
              : status.blocksPrompt
              ? true
              // Still askable: the next tap asks; keep what was shown.
              : _permissionDenied;
      if (off == _permissionDenied) return;
      _permissionDenied = off;
      _notify();
    } catch (e) {
      _logger.warning('Could not read the microphone permission', e);
    }
  }

  /// Called when a recording reaches [maxDuration] and stops by itself, so
  /// the screen can transcribe it as if the user had tapped done.
  VoidCallback? onLimitReached;

  String? _path;

  /// Whether this recorder raised [microphoneInUse] and changed the iOS
  /// audio session, and the session's setup before it did.
  bool _holdingMic = false;
  bool _sessionSwitched = false;
  AudioSessionConfiguration? _sessionBefore;

  /// The recording on its way to the worker; cancelled when the screen
  /// goes away, so a clip the user left behind isn't sent.
  CancelToken? _upload;

  Timer? _ticker;
  StreamSubscription<Amplitude>? _amplitude;
  DateTime? _startedAt;
  bool _disposed = false;

  Future<PrayerVoiceStart> start() async {
    if (isBusy) return PrayerVoiceStart.failed;
    _starting = true;
    _notify();
    try {
      final before = await _permission.status();
      if (!before.allowsRecording) {
        if (before.blocksPrompt) {
          _permissionDenied = true;
          return PrayerVoiceStart.blocked;
        }
        if (!(await _permission.request()).allowsRecording) {
          _permissionDenied = true;
          return PrayerVoiceStart.denied;
        }
      }
      _permissionDenied = false;
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/prayer_${DateTime.now().millisecondsSinceEpoch}.m4a';
      if (_disposed) return PrayerVoiceStart.failed;
      // Quiets other players first, so none of their sound is recorded.
      await _holdAudio();
      await _recorder.start(_config, path: path);
      if (_disposed) {
        await _recorder.cancel();
        await _releaseAudio();
        return PrayerVoiceStart.failed;
      }
      _path = path;
      _startedAt = DateTime.now();
      _elapsed = Duration.zero;
      _levels.fillRange(0, _levels.length, 0);
      _status = PrayerVoiceStatus.recording;
      _amplitude = _recorder
          .onAmplitudeChanged(_levelInterval)
          .listen(_onAmplitude);
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        _tick();
      });
      _notify();
      return PrayerVoiceStart.started;
    } catch (e, st) {
      _logger.error('Could not start recording', e, st);
      await _reset();
      return PrayerVoiceStart.failed;
    } finally {
      _starting = false;
      _notify();
    }
  }

  /// Stops the recording and returns what was said: empty when nothing was
  /// heard. Throws [SpeechToTextException] when the worker gives no text.
  Future<String> finish({String? language}) async {
    if (_status != PrayerVoiceStatus.recording) return '';
    _stopListening();
    _status = PrayerVoiceStatus.transcribing;
    _notify();
    String? path;
    try {
      try {
        path = await _recorder.stop() ?? _path;
      } finally {
        await _releaseAudio();
      }
      // The screen closed while the recorder stopped: nothing to cancel was
      // running yet, so the clip it left behind is not sent now.
      if (path == null || _disposed) throw const SpeechToTextException();
      final upload = _upload = CancelToken();
      return await datasource.transcribe(
        path,
        language: language,
        cancelToken: upload,
      );
    } finally {
      _upload = null;
      _deleteFile(path ?? _path);
      _path = null;
      _status = PrayerVoiceStatus.idle;
      _notify();
    }
  }

  /// Discards the recording.
  Future<void> cancel() async {
    if (_status != PrayerVoiceStatus.recording) return;
    await _reset();
  }

  void _onAmplitude(Amplitude amplitude) {
    // dBFS: about -50 is a quiet room, 0 is as loud as the mic goes.
    final level = ((amplitude.current + 50) / 50).clamp(0.0, 1.0);
    _levels
      ..removeAt(0)
      ..add(level.isNaN ? 0 : level);
    _notify();
  }

  void _tick() {
    final startedAt = _startedAt;
    if (startedAt == null) return;
    _elapsed = DateTime.now().difference(startedAt);
    if (_elapsed >= maxDuration) {
      _elapsed = maxDuration;
      _stopListening();
      onLimitReached?.call();
    }
    _notify();
  }

  void _stopListening() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_amplitude?.cancel());
    _amplitude = null;
  }

  Future<void> _reset() async {
    _stopListening();
    try {
      // Cancel also deletes the file.
      await _recorder.cancel();
    } catch (e) {
      _logger.warning('Could not cancel recording', e);
    }
    await _releaseAudio();
    _deleteFile(_path);
    _path = null;
    _elapsed = Duration.zero;
    _status = PrayerVoiceStatus.idle;
    _notify();
  }

  /// Raises [microphoneInUse] and, on iOS, takes the audio session over from
  /// the record plugin, remembering the setup it replaces.
  Future<void> _holdAudio() async {
    _holdingMic = true;
    microphoneInUse.value = true;
    if (kIsWeb || !PlatformInfo.isIOS) return;
    try {
      await _recorder.ios?.manageAudioSession(false);
      final session = await AudioSession.instance;
      _sessionBefore = session.configuration;
      _sessionSwitched = true;
      await session.configure(_recordingSession);
      await session.setActive(true);
    } catch (e) {
      _logger.warning('Could not set the audio session for recording', e);
    }
  }

  /// Undoes [_holdAudio]: lowers [microphoneInUse] and puts the audio
  /// session's setup back, the timer's or the live player's or the app's
  /// usual one. The session stays active: deactivating it would stop the
  /// app's own players, such as a live stream still playing. Safe to call
  /// more than once.
  Future<void> _releaseAudio() async {
    if (_holdingMic) {
      _holdingMic = false;
      microphoneInUse.value = false;
    }
    if (!_sessionSwitched) return;
    _sessionSwitched = false;
    final before = _sessionBefore;
    _sessionBefore = null;
    try {
      final session = await AudioSession.instance;
      await session.configure(
        before ?? const AudioSessionConfiguration.music(),
      );
    } catch (e) {
      _logger.warning('Could not restore the audio session', e);
    }
  }

  void _deleteFile(String? path) {
    if (path != null) unawaited(_deleteFileAt(path));
  }

  Future<void> _deleteFileAt(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e) {
      _logger.warning('Could not delete recording', e);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopListening();
    _upload?.cancel('The prayer request screen closed');
    _upload = null;
    final path = _path;
    final recorder = _recorderOrNull;
    if (recorder != null) {
      unawaited(() async {
        try {
          await recorder.cancel();
        } catch (_) {}
        await _releaseAudio();
        try {
          await recorder.dispose();
        } catch (_) {}
      }());
    } else {
      unawaited(_releaseAudio());
    }
    _deleteFile(path);
    super.dispose();
  }
}
