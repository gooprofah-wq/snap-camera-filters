import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_constants.dart';

/// Plays clean camera sound effects and haptics without interfering with
/// Android microphone audio focus during video recording.
class SoundService extends ChangeNotifier {
  SoundService();

  static const String _shutterAsset = 'sounds/shutter.wav';
  static const String _recordStartAsset = 'sounds/record_start.wav';
  static const String _recordStopAsset = 'sounds/record_stop.wav';

  /// Delay after starting the record-start chime before opening the microphone
  /// so the chime never bleeds into the recorded video track.
  static const Duration recordMicDelay = Duration(milliseconds: 150);

  late final AudioPlayer _player;
  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _soundEnabled = true;

  bool get soundEnabled => _soundEnabled;

  Future<void> initialize() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    _soundEnabled =
        _prefs?.getBool(AppConstants.prefSoundEffectsEnabledKey) ?? true;

    _player = AudioPlayer();
    await _player.setPlayerMode(PlayerMode.lowLatency);
    await _player.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          audioFocus: AndroidAudioFocus.none,
          usageType: AndroidUsageType.assistanceSonification,
          contentType: AndroidContentType.sonification,
          isSpeakerphoneOn: false,
          stayAwake: false,
        ),
      ),
    );
    _initialized = true;
    notifyListeners();
  }

  Future<void> toggleSoundEnabled() async {
    _soundEnabled = !_soundEnabled;
    await _prefs?.setBool(
      AppConstants.prefSoundEffectsEnabledKey,
      _soundEnabled,
    );
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  Future<void> playShutter() async {
    HapticFeedback.lightImpact();
    await _playAsset(_shutterAsset);
  }

  /// Plays the record-start tone and waits 150ms before the caller starts the
  /// microphone/recorder so the chime is not recorded into the video.
  Future<void> playRecordStartAndWait() async {
    HapticFeedback.mediumImpact();
    if (!_soundEnabled) return;
    await _playAsset(_recordStartAsset);
    await Future<void>.delayed(recordMicDelay);
  }

  Future<void> playRecordStop() async {
    HapticFeedback.lightImpact();
    await _playAsset(_recordStopAsset);
  }

  void triggerFilterSelectionHaptic() {
    HapticFeedback.selectionClick();
  }

  Future<void> _playAsset(String assetPath) async {
    if (!_soundEnabled || !_initialized) return;
    try {
      await _player.stop();
      await _player.play(AssetSource(assetPath));
    } catch (_) {
      // Never block camera capture if audio playback fails on an unusual device.
    }
  }

  @override
  void dispose() {
    if (_initialized) {
      _player.dispose();
    }
    super.dispose();
  }
}
