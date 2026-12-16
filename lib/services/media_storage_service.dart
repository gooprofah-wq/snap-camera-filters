import 'dart:io';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_constants.dart';
import '../models/captured_media.dart';

/// Handles temporary capture file paths, saving to the Android Gallery via `gal`,
/// and instant sharing via `share_plus`.
class MediaStorageService {
  const MediaStorageService();

  /// Builds a temporary capture file path for `camerawesome` before the user
  /// chooses to save or discard on the Preview Screen.
  Future<CaptureRequest> buildTempCaptureRequest({
    required List<Sensor> sensors,
    required bool isVideo,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final capturesDir = Directory(
      '${tempDir.path}${Platform.pathSeparator}snap_nadeen_captures',
    );
    if (!await capturesDir.exists()) {
      await capturesDir.create(recursive: true);
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final extension = isVideo ? 'mp4' : 'jpg';
    final prefix = isVideo ? 'VID' : 'IMG';
    final filePath =
        '${capturesDir.path}${Platform.pathSeparator}${prefix}_$timestamp.$extension';

    return SingleCaptureRequest(filePath, sensors.first);
  }

  /// Saves a photo or video directly into the device's Gallery using `gal`.
  Future<void> saveToGallery(CapturedMedia media) async {
    final hasPermission = await Gal.hasPermission(toAlbum: true);
    if (!hasPermission) {
      final granted = await Gal.requestPermission(toAlbum: true);
      if (!granted) {
        throw GalException(
          type: GalExceptionType.permissionDenied,
          platformException: PlatformException(
            code: GalExceptionType.permissionDenied.code,
            message: 'Gallery permission denied',
          ),
          stackTrace: StackTrace.current,
        );
      }
    }

    if (media.isVideo) {
      await Gal.putVideo(
        media.filePath,
        album: AppConstants.galleryAlbumName,
      );
    } else {
      await Gal.putImage(
        media.filePath,
        album: AppConstants.galleryAlbumName,
      );
    }
  }

  /// Opens the native Android share sheet for the captured photo or video.
  Future<ShareResult> shareMedia(CapturedMedia media) async {
    final mimeType = media.isVideo ? 'video/mp4' : 'image/jpeg';
    return SharePlus.instance.share(
      ShareParams(
        files: [XFile(media.filePath, mimeType: mimeType)],
      ),
    );
  }

  /// Cleans up a temporary capture file if the user discards it.
  Future<void> deleteTempFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors for temporary files.
    }
  }
}
