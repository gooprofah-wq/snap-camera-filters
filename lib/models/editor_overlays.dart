import 'package:material_ui/material_ui.dart';

/// Three Snapchat-style text presentation modes.
enum SnapTextStyleMode {
  /// Bold floating text with crisp drop shadow.
  shadow,

  /// Full-width semi-transparent black bar across the screen.
  classicBar,

  /// Vibrant colored rounded pill behind text.
  roundedPill,
}

/// Interactive text item placed over a photo.
class TextOverlayItem {
  const TextOverlayItem({
    required this.id,
    required this.text,
    required this.styleMode,
    required this.color,
    required this.textAlign,
    required this.fontSize,
    required this.offset,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  final String id;
  final String text;
  final SnapTextStyleMode styleMode;
  final Color color;
  final TextAlign textAlign;
  final double fontSize;
  final Offset offset;
  final double scale;
  final double rotation;

  TextOverlayItem copyWith({
    String? text,
    SnapTextStyleMode? styleMode,
    Color? color,
    TextAlign? textAlign,
    double? fontSize,
    Offset? offset,
    double? scale,
    double? rotation,
  }) {
    return TextOverlayItem(
      id: id,
      text: text ?? this.text,
      styleMode: styleMode ?? this.styleMode,
      color: color ?? this.color,
      textAlign: textAlign ?? this.textAlign,
      fontSize: fontSize ?? this.fontSize,
      offset: offset ?? this.offset,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
    );
  }
}

enum StickerKind {
  emoji,
  timeBadge,
  dateBadge,
  photoOverlay,
}

/// Interactive sticker or photo-in-photo item placed over a photo.
class StickerOverlayItem {
  const StickerOverlayItem({
    required this.id,
    required this.kind,
    required this.content,
    required this.offset,
    this.isCircularPhoto = false,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  final String id;
  final StickerKind kind;

  /// Emoji text, formatted time/date label, or local file path for [StickerKind.photoOverlay].
  final String content;
  final Offset offset;
  final bool isCircularPhoto;
  final double scale;
  final double rotation;

  StickerOverlayItem copyWith({
    String? content,
    Offset? offset,
    bool? isCircularPhoto,
    double? scale,
    double? rotation,
  }) {
    return StickerOverlayItem(
      id: id,
      kind: kind,
      content: content ?? this.content,
      offset: offset ?? this.offset,
      isCircularPhoto: isCircularPhoto ?? this.isCircularPhoto,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
    );
  }
}

/// Freehand drawing stroke supporting normal colored ink and true layer erasing.
class DrawStroke {
  DrawStroke({
    required this.color,
    required this.strokeWidth,
    required this.points,
    this.isEraser = false,
  });

  final Color color;
  final double strokeWidth;
  final bool isEraser;
  final List<Offset> points;
}
