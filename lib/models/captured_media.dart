/// Holds metadata for a newly captured photo or recorded video.
class CapturedMedia {
  const CapturedMedia({
    required this.filePath,
    required this.isVideo,
    required this.capturedAt,
    this.filterName,
  });

  final String filePath;
  final bool isVideo;
  final DateTime capturedAt;
  final String? filterName;
}
