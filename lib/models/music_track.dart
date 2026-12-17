import 'camera_filter.dart';

/// Origin of a music/audio track selected in Snap Nadeen.
enum MusicSource {
  githubCloud,
  deezerSearch,
  deviceFile,
}

/// Unified audio track model used across GitHub cloud library, Deezer search,
/// and local phone files.
class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.source,
    required this.durationSeconds,
    this.category,
    this.remoteUrl,
    this.localPath,
    this.coverUrl,
    this.sizeKb,
    this.deezerTrackId,
  });

  final String id;
  final String title;
  final String artist;
  final MusicSource source;
  final int durationSeconds;
  final String? category;
  final String? remoteUrl;
  final String? localPath;
  final String? coverUrl;
  final int? sizeKb;
  final int? deezerTrackId;

  bool get isLocalFile => localPath != null && localPath!.isNotEmpty;

  MusicTrack copyWith({
    String? localPath,
    String? remoteUrl,
    int? durationSeconds,
  }) {
    return MusicTrack(
      id: id,
      title: title,
      artist: artist,
      source: source,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      category: category,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      localPath: localPath ?? this.localPath,
      coverUrl: coverUrl,
      sizeKb: sizeKb,
      deezerTrackId: deezerTrackId,
    );
  }

  factory MusicTrack.fromCloudJson(
    Map<String, dynamic> json, {
    required String baseCatalogUrl,
  }) {
    final rawUrl = (json['url'] ?? json['downloadUrl']) as String?;
    final deezerId = (json['deezerTrackId'] as num?)?.toInt();
    return MusicTrack(
      id: json['id'] as String,
      title: (json['title'] ?? json['name'] ?? 'مقطع صوتي') as String,
      artist: (json['artist'] ?? 'مكتبة سناب نادين') as String,
      category: json['category'] as String?,
      source: deezerId != null
          ? MusicSource.deezerSearch
          : MusicSource.githubCloud,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 10,
      remoteUrl: CameraFilter.resolveUrl(
        rawUrl,
        baseCatalogUrl: baseCatalogUrl,
      ),
      coverUrl: CameraFilter.resolveUrl(
        json['coverUrl'] as String?,
        baseCatalogUrl: baseCatalogUrl,
      ),
      sizeKb: (json['sizeKb'] as num?)?.toInt(),
      deezerTrackId: deezerId,
    );
  }

  /// Parses an item from Deezer's free public search API (`https://api.deezer.com/search`).
  factory MusicTrack.fromDeezerJson(Map<String, dynamic> json) {
    final artistMap = json['artist'] as Map<String, dynamic>?;
    final albumMap = json['album'] as Map<String, dynamic>?;
    final rawId = (json['id'] as num?)?.toInt();
    return MusicTrack(
      id: 'deezer_${json['id']}',
      title: (json['title_short'] ?? json['title'] ?? 'مقطع صوتي').toString(),
      artist: (artistMap?['name'] ?? 'فنان').toString(),
      category: 'Deezer',
      source: MusicSource.deezerSearch,
      // Deezer public API always delivers 30-second high-quality MP3 previews.
      durationSeconds: 30,
      remoteUrl: (json['preview'] as String?)?.trim(),
      coverUrl: (albumMap?['cover_medium'] ?? albumMap?['cover'])?.toString(),
      deezerTrackId: rawId,
    );
  }
}

/// Active audio attachment settings synced with the video/photo preview and
/// passed into Media3 Transformer when exporting.
class AttachedAudioConfig {
  const AttachedAudioConfig({
    required this.track,
    required this.localFilePath,
    this.startSeconds = 0.0,
    this.musicVolume = 0.85,
    this.originalVideoVolume = 0.7,
  });

  final MusicTrack track;
  final String localFilePath;
  final double startSeconds;
  final double musicVolume;
  final double originalVideoVolume;

  AttachedAudioConfig copyWith({
    double? startSeconds,
    double? musicVolume,
    double? originalVideoVolume,
  }) {
    return AttachedAudioConfig(
      track: track,
      localFilePath: localFilePath,
      startSeconds: startSeconds ?? this.startSeconds,
      musicVolume: musicVolume ?? this.musicVolume,
      originalVideoVolume: originalVideoVolume ?? this.originalVideoVolume,
    );
  }
}
