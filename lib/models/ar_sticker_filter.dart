import 'package:material_ui/material_ui.dart';

/// Represents an on-demand cloud Animal or Accessory AR Face Sticker from `ar_filters.json`.
class ArStickerFilter {
  const ArStickerFilter({
    required this.id,
    required this.name,
    required this.englishName,
    required this.category,
    required this.emoji,
    required this.imageUrl,
    required this.gradientColors,
    this.defaultScale = 1.0,
    this.offsetY = -0.04,
    this.beautyTint,
    this.localFilePath,
    this.isDownloaded = false,
    this.isDownloading = false,
  });

  final String id;
  final String name;
  final String englishName;
  final String category;
  final String emoji;
  final String imageUrl;
  final List<Color> gradientColors;
  final double defaultScale;
  final double offsetY;
  final List<double>? beautyTint;
  final String? localFilePath;
  final bool isDownloaded;
  final bool isDownloading;

  ArStickerFilter copyWith({
    String? localFilePath,
    bool? isDownloaded,
    bool? isDownloading,
  }) {
    return ArStickerFilter(
      id: id,
      name: name,
      englishName: englishName,
      category: category,
      emoji: emoji,
      imageUrl: imageUrl,
      gradientColors: gradientColors,
      defaultScale: defaultScale,
      offsetY: offsetY,
      beautyTint: beautyTint,
      localFilePath: localFilePath ?? this.localFilePath,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      isDownloading: isDownloading ?? this.isDownloading,
    );
  }

  static Color _parseHexColor(String hex, Color fallback) {
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  static String _resolveUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final base = Uri.tryParse(baseUrl);
    if (base == null) return trimmed;
    return base.resolve(trimmed).toString();
  }

  factory ArStickerFilter.fromJson(
    Map<String, dynamic> json, {
    required String baseUrl,
  }) {
    final rawColors = json['gradientColors'];
    final colors = <Color>[];
    if (rawColors is List) {
      for (final item in rawColors) {
        colors.add(_parseHexColor(item.toString(), const Color(0xFFFF7A2F)));
      }
    }
    if (colors.length < 2) {
      colors.addAll(const [Color(0xFFFF7A2F), Color(0xFF9333EA)]);
    }

    List<double>? tint;
    final rawTint = json['beautyTint'];
    if (rawTint is List && rawTint.length == 20) {
      tint = rawTint
          .map((e) => (e is num) ? e.toDouble() : double.tryParse('$e') ?? 0.0)
          .toList(growable: false);
    }

    final rawUrl = (json['imageUrl'] ?? json['imagePath'] ?? '').toString();

    return ArStickerFilter(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      englishName: (json['englishName'] ?? '').toString(),
      category: (json['category'] ?? 'حيوانات').toString(),
      emoji: (json['emoji'] ?? '✨').toString(),
      imageUrl: _resolveUrl(rawUrl, baseUrl),
      gradientColors: colors.take(2).toList(growable: false),
      defaultScale: (json['defaultScale'] is num)
          ? (json['defaultScale'] as num).toDouble()
          : 1.0,
      offsetY: (json['offsetY'] is num)
          ? (json['offsetY'] as num).toDouble()
          : -0.04,
      beautyTint: tint,
    );
  }
}
