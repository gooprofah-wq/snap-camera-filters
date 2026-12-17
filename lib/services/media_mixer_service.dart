import 'package:flutter/services.dart';

import '../core/app_constants.dart';

/// Bridges to native AndroidX Media3 Transformer (`AudioVideoMixer.kt`) to:
/// 1. Mix trimmed music into a recorded video with independent volume levels.
/// 2. Convert an edited static photo + trimmed music clip into an MP4 video.
class MediaMixerService {
  const MediaMixerService();

  static const MethodChannel _channel = MethodChannel(
    AppConstants.mediaMixerChannel,
  );

  /// Mixes [audioPath] (starting from [startMs]) with [videoPath] using
  /// independent [videoVolume] and [musicVolume] gains (`0.0` .. `1.0`).
  ///
  /// Returns the absolute file path of the exported MP4 video.
  Future<String> mixAudioWithVideo({
    required String videoPath,
    required String audioPath,
    required int startMs,
    required double videoVolume,
    required double musicVolume,
  }) async {
    final outputPath = await _channel.invokeMethod<String>(
      'mixAudioWithVideo',
      <String, dynamic>{
        'videoPath': videoPath,
        'audioPath': audioPath,
        'startMs': startMs,
        'videoVolume': videoVolume,
        'musicVolume': musicVolume,
      },
    );
    if (outputPath == null || outputPath.isEmpty) {
      throw StateError('Media3 mixer returned empty output path');
    }
    return outputPath;
  }

  /// Creates an MP4 video from an edited photo [imagePath] + [audioPath]
  /// starting at [startMs] for [durationMs] milliseconds.
  Future<String> createVideoFromPhotoAndAudio({
    required String imagePath,
    required String audioPath,
    required int startMs,
    required double musicVolume,
    int durationMs = 10000,
  }) async {
    final outputPath = await _channel.invokeMethod<String>(
      'createVideoFromPhotoAndAudio',
      <String, dynamic>{
        'imagePath': imagePath,
        'audioPath': audioPath,
        'startMs': startMs,
        'musicVolume': musicVolume,
        'durationMs': durationMs,
      },
    );
    if (outputPath == null || outputPath.isEmpty) {
      throw StateError('Media3 photo+music export returned empty path');
    }
    return outputPath;
  }
}
