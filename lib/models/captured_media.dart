/// Holds metadata for a captured or gallery-imported photo/video.
class CapturedMedia {
  const CapturedMedia({
    required this.filePath,
    required this.isVideo,
    required this.capturedAt,
    this.filterName,
    this.isTemporary = true,
  });

  final String filePath;
  final bool isVideo;
  final DateTime capturedAt;
  final String? filterName;

  /// When `true`, temporary camera captures are cleaned up on preview close.
  /// Gallery-imported files set this to `false` so original user photos are never deleted.
  final bool isTemporary;
}
