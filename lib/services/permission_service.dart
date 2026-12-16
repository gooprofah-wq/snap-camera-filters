import 'package:permission_handler/permission_handler.dart';

/// Encapsulates runtime permission requests for Camera, Microphone, and Media.
class PermissionService {
  const PermissionService();

  /// Checks whether the core permissions needed to run the camera are granted.
  Future<bool> hasCameraPermissions() async {
    final cameraStatus = await Permission.camera.status;
    final micStatus = await Permission.microphone.status;
    return cameraStatus.isGranted && micStatus.isGranted;
  }

  /// Requests Camera and Microphone permissions required for photos & videos.
  Future<PermissionResult> requestCameraAndMicPermissions() async {
    final statuses = await [
      Permission.camera,
      Permission.microphone,
    ].request();

    final camera = statuses[Permission.camera] ?? PermissionStatus.denied;
    final mic = statuses[Permission.microphone] ?? PermissionStatus.denied;

    final isGranted = camera.isGranted && mic.isGranted;
    final isPermanentlyDenied =
        camera.isPermanentlyDenied || mic.isPermanentlyDenied;

    return PermissionResult(
      isGranted: isGranted,
      isPermanentlyDenied: isPermanentlyDenied,
    );
  }

  /// Requests media/storage permission when needed for saving to the Gallery.
  Future<bool> requestGalleryPermissions() async {
    final statuses = await [
      Permission.photos,
      Permission.videos,
      Permission.storage,
    ].request();

    return statuses.values.any((s) => s.isGranted || s.isLimited);
  }

  Future<bool> openSettings() => openAppSettings();
}

class PermissionResult {
  const PermissionResult({
    required this.isGranted,
    required this.isPermanentlyDenied,
  });

  final bool isGranted;
  final bool isPermanentlyDenied;
}
