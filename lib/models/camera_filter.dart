import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:material_ui/material_ui.dart';

/// Represents whether a filter is bundled locally or fetched from the cloud.
enum FilterSource {
  local,
  cloud,
}

/// Identifies the rendering backend for a filter.
///
/// Keeping [FilterEngineType] on the model makes adding Snap Camera Kit AR lenses
/// seamless without changing any UI widgets.
enum FilterEngineType {
  colorMatrix,
  arLens,
}

/// Download lifecycle state for cloud filters.
enum FilterDownloadStatus {
  ready,
  notDownloaded,
  downloading,
  error,
}

/// Unified filter model used across the camera carousel and [FilterService].
class CameraFilter {
  const CameraFilter({
    required this.id,
    required this.name,
    required this.source,
    required this.previewColors,
    required this.iconName,
    this.engineType = FilterEngineType.colorMatrix,
    this.matrix,
    this.downloadUrl,
    this.localFilePath,
    this.lensId,
    this.lensGroupId,
    this.sizeKb,
    this.downloadStatus = FilterDownloadStatus.ready,
    this.downloadProgress = 0.0,
    this.fallbackMatrix,
  });

  final String id;
  final String name;
  final FilterSource source;
  final FilterEngineType engineType;

  /// Two gradient colors used to render a clean visual swatch in the carousel.
  final List<Color> previewColors;

  /// Symbolic icon identifier (e.g., `sun`, `moon`, `sparkles`, `film`, `palette`).
  final String iconName;

  /// 20-element 4x5 RGBA color matrix applied natively on Android via CameraAwesome.
  final List<double>? matrix;

  /// Remote GitHub Raw file URL for downloading the filter payload (cloud filters only).
  final String? downloadUrl;

  /// Local cached file path inside app documents directory once downloaded.
  final String? localFilePath;

  /// Optional identifiers reserved for future Snap Camera Kit AR Lens integration.
  final String? lensId;
  final String? lensGroupId;

  /// Approximate download size in KB displayed in settings/details.
  final int? sizeKb;

  final FilterDownloadStatus downloadStatus;
  final double downloadProgress;

  /// Optional matrix included inside the mock catalog for offline/demo downloads
  /// before a real GitHub repository URL is configured.
  final List<double>? fallbackMatrix;

  bool get isLocal => source == FilterSource.local;
  bool get isCloud => source == FilterSource.cloud;
  bool get isArLens => engineType == FilterEngineType.arLens;
  bool get isDownloaded =>
      isLocal ||
      (downloadStatus == FilterDownloadStatus.ready &&
          (localFilePath != null || matrix != null));

  /// Converts this filter into an [AwesomeFilter] usable by `camerawesome`.
  AwesomeFilter toAwesomeFilter() {
    if (matrix == null || matrix!.length != 20) {
      return AwesomeFilter.None;
    }
    return AwesomeFilter(
      name: id,
      outputFilter: AwesomeFilter.None.output,
      matrix: matrix!,
    );
  }

  CameraFilter copyWith({
    String? id,
    String? name,
    FilterSource? source,
    FilterEngineType? engineType,
    List<Color>? previewColors,
    String? iconName,
    List<double>? matrix,
    String? downloadUrl,
    String? localFilePath,
    String? lensId,
    String? lensGroupId,
    int? sizeKb,
    FilterDownloadStatus? downloadStatus,
    double? downloadProgress,
    List<double>? fallbackMatrix,
  }) {
    return CameraFilter(
      id: id ?? this.id,
      name: name ?? this.name,
      source: source ?? this.source,
      engineType: engineType ?? this.engineType,
      previewColors: previewColors ?? this.previewColors,
      iconName: iconName ?? this.iconName,
      matrix: matrix ?? this.matrix,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      localFilePath: localFilePath ?? this.localFilePath,
      lensId: lensId ?? this.lensId,
      lensGroupId: lensGroupId ?? this.lensGroupId,
      sizeKb: sizeKb ?? this.sizeKb,
      downloadStatus: downloadStatus ?? this.downloadStatus,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      fallbackMatrix: fallbackMatrix ?? this.fallbackMatrix,
    );
  }

  factory CameraFilter.fromCloudJson(Map<String, dynamic> json) {
    final rawColors = (json['previewColors'] as List<dynamic>? ?? const [])
        .map((c) => _parseHexColor(c.toString()))
        .toList();

    final rawFallbackMatrix = (json['matrix'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();

    final engineRaw = (json['engineType'] as String?) ?? 'colorMatrix';
    final engineType = engineRaw == 'arLens'
        ? FilterEngineType.arLens
        : FilterEngineType.colorMatrix;

    return CameraFilter(
      id: json['id'] as String,
      name: json['name'] as String,
      source: FilterSource.cloud,
      engineType: engineType,
      previewColors: rawColors.length >= 2
          ? rawColors
          : const [Color(0xFF6C63FF), Color(0xFF00D2FF)],
      iconName: (json['icon'] as String?) ?? 'sparkles',
      downloadUrl: json['downloadUrl'] as String?,
      lensId: json['lensId'] as String?,
      lensGroupId: json['lensGroupId'] as String?,
      sizeKb: (json['sizeKb'] as num?)?.toInt(),
      downloadStatus: FilterDownloadStatus.notDownloaded,
      fallbackMatrix: rawFallbackMatrix,
    );
  }

  Map<String, dynamic> toPayloadJson() {
    return {
      'id': id,
      'name': name,
      'engineType': engineType.name,
      if (matrix != null) 'matrix': matrix,
      if (lensId != null) 'lensId': lensId,
      if (lensGroupId != null) 'lensGroupId': lensGroupId,
    };
  }

  static Color _parseHexColor(String hex) {
    final cleaned = hex.replaceFirst('#', '').trim();
    final value = int.tryParse(
      cleaned.length == 6 ? 'FF$cleaned' : cleaned,
      radix: 16,
    );
    return Color(value ?? 0xFF6C63FF);
  }
}
