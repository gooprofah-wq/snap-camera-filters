import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_theme.dart';

enum CropAspectPreset {
  free('حر', null),
  snap9x16('سناب 9:16', 9 / 16),
  square1x1('مربع 1:1', 1.0);

  const CropAspectPreset(this.label, this.ratio);

  final String label;
  final double? ratio;
}

/// Built-in, zero-bloat Crop & 90° Rotate screen supporting Snap 9:16, 1:1,
/// and Free aspect ratios with smooth drag/resize frame and high-res PNG export.
class PhotoCropScreen extends StatefulWidget {
  const PhotoCropScreen({
    super.key,
    required this.imagePath,
  });

  final String imagePath;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  ui.Image? _decodedImage;
  int _quarterTurns = 0;
  CropAspectPreset _preset = CropAspectPreset.free;

  /// Normalized crop rectangle inside the displayed rotated image (`0.0` .. `1.0`).
  Rect _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
  bool _isApplying = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    final bytes = await File(widget.imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    if (mounted) {
      setState(() => _decodedImage = frame.image);
    } else {
      frame.image.dispose();
    }
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  Size get _rotatedImageSize {
    final img = _decodedImage;
    if (img == null) return const Size(1, 1);
    final swap = _quarterTurns.isOdd;
    return Size(
      (swap ? img.height : img.width).toDouble(),
      (swap ? img.width : img.height).toDouble(),
    );
  }

  void _selectPreset(CropAspectPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _preset = preset;
      final targetRatio = preset.ratio;
      if (targetRatio == null) {
        _cropNorm = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
        return;
      }

      final imgSize = _rotatedImageSize;
      final currentRatio = imgSize.width / imgSize.height;

      double wNorm = 1.0;
      double hNorm = 1.0;
      if (currentRatio > targetRatio) {
        wNorm = (targetRatio / currentRatio).clamp(0.15, 1.0);
      } else {
        hNorm = (currentRatio / targetRatio).clamp(0.15, 1.0);
      }

      _cropNorm = Rect.fromLTWH(
        (1.0 - wNorm) / 2,
        (1.0 - hNorm) / 2,
        wNorm,
        hNorm,
      );
    });
  }

  void _rotate90() {
    HapticFeedback.selectionClick();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
    });
    _selectPreset(_preset);
  }

  Future<void> _applyCropAndRotate() async {
    final img = _decodedImage;
    if (img == null || _isApplying) return;

    setState(() => _isApplying = true);
    try {
      final rotSize = _rotatedImageSize;

      // 1. Render rotated full image first if rotated
      final ui.Image rotatedImage;
      if (_quarterTurns == 0) {
        rotatedImage = img;
      } else {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.translate(rotSize.width / 2, rotSize.height / 2);
        canvas.rotate(_quarterTurns * math.pi / 2);
        canvas.translate(-img.width / 2, -img.height / 2);
        canvas.drawImage(img, Offset.zero, Paint());
        final pic = recorder.endRecording();
        rotatedImage = await pic.toImage(
          rotSize.width.round(),
          rotSize.height.round(),
        );
        pic.dispose();
      }

      // 2. Crop normalized region cleanly
      final srcRect = Rect.fromLTWH(
        (_cropNorm.left * rotSize.width).clamp(0, rotSize.width - 1),
        (_cropNorm.top * rotSize.height).clamp(0, rotSize.height - 1),
        (_cropNorm.width * rotSize.width).clamp(1, rotSize.width),
        (_cropNorm.height * rotSize.height).clamp(1, rotSize.height),
      );

      final outW = srcRect.width.round().clamp(1, 4096);
      final outH = srcRect.height.round().clamp(1, 4096);

      final cropRecorder = ui.PictureRecorder();
      final cropCanvas = Canvas(cropRecorder);
      cropCanvas.drawImageRect(
        rotatedImage,
        srcRect,
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final cropPic = cropRecorder.endRecording();
      final croppedImage = await cropPic.toImage(outW, outH);
      cropPic.dispose();
      if (!identical(rotatedImage, img)) {
        rotatedImage.dispose();
      }

      final byteData =
          await croppedImage.toByteData(format: ui.ImageByteFormat.png);
      croppedImage.dispose();

      if (byteData == null) {
        if (mounted) Navigator.of(context).pop(null);
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final outPath =
          '${tempDir.path}${Platform.pathSeparator}SNAP_CROP_${DateTime.now().millisecondsSinceEpoch}.png';
      await File(outPath).writeAsBytes(
        byteData.buffer.asUint8List(),
        flush: true,
      );

      if (mounted) {
        Navigator.of(context).pop(outPath);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isApplying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text(
            'قص وتدوير الصورة',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          actions: [
            TextButton.icon(
              onPressed: _isApplying || _decodedImage == null
                  ? null
                  : _applyCropAndRotate,
              icon: _isApplying
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.snapYellow,
                      ),
                    )
                  : const Icon(Icons.check_rounded, color: AppTheme.snapYellow),
              label: const Text(
                'تطبيق',
                style: TextStyle(
                  color: AppTheme.snapYellow,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        body: _decodedImage == null
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.snapYellow),
              )
            : Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final rotSize = _rotatedImageSize;
                          final fitted = applyBoxFit(
                            BoxFit.contain,
                            rotSize,
                            constraints.biggest,
                          );
                          final displaySize = fitted.destination;

                          return Center(
                            child: SizedBox(
                              width: displaySize.width,
                              height: displaySize.height,
                              child: _InteractiveCropOverlay(
                                image: _decodedImage!,
                                quarterTurns: _quarterTurns,
                                cropNorm: _cropNorm,
                                lockedRatio: _preset.ratio,
                                imageAspectRatio:
                                    rotSize.width / rotSize.height,
                                onCropChanged: (next) =>
                                    setState(() => _cropNorm = next),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // Bottom aspect ratio & rotate controls
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                      color: const Color(0xFF121216),
                      child: Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              children: CropAspectPreset.values.map((p) {
                                final selected = p == _preset;
                                return ChoiceChip(
                                  label: Text(
                                    p.label,
                                    style: TextStyle(
                                      color: selected
                                          ? Colors.black
                                          : Colors.white70,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  selected: selected,
                                  selectedColor: AppTheme.snapYellow,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.08),
                                  onSelected: (_) => _selectPreset(p),
                                );
                              }).toList(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: _rotate90,
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.12),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(
                              Icons.rotate_right_rounded,
                              size: 20,
                            ),
                            label: const Text('90°'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _InteractiveCropOverlay extends StatefulWidget {
  const _InteractiveCropOverlay({
    required this.image,
    required this.quarterTurns,
    required this.cropNorm,
    required this.lockedRatio,
    required this.imageAspectRatio,
    required this.onCropChanged,
  });

  final ui.Image image;
  final int quarterTurns;
  final Rect cropNorm;
  final double? lockedRatio;
  final double imageAspectRatio;
  final ValueChanged<Rect> onCropChanged;

  @override
  State<_InteractiveCropOverlay> createState() =>
      _InteractiveCropOverlayState();
}

class _InteractiveCropOverlayState extends State<_InteractiveCropOverlay> {
  static const double _minSizeNorm = 0.2;
  String? _dragMode; // 'move', 'tl', 'tr', 'bl', 'br'

  String _hitTest(Offset local, Size size) {
    final rect = Rect.fromLTWH(
      widget.cropNorm.left * size.width,
      widget.cropNorm.top * size.height,
      widget.cropNorm.width * size.width,
      widget.cropNorm.height * size.height,
    );
    const hitRadius = 32.0;
    if ((local - rect.topLeft).distance <= hitRadius) return 'tl';
    if ((local - rect.topRight).distance <= hitRadius) return 'tr';
    if ((local - rect.bottomLeft).distance <= hitRadius) return 'bl';
    if ((local - rect.bottomRight).distance <= hitRadius) return 'br';
    return 'move';
  }

  void _handlePanUpdate(DragUpdateDetails details, Size size) {
    final dx = details.delta.dx / size.width;
    final dy = details.delta.dy / size.height;
    final r = widget.cropNorm;

    if (_dragMode == 'move') {
      final nextLeft = (r.left + dx).clamp(0.0, 1.0 - r.width);
      final nextTop = (r.top + dy).clamp(0.0, 1.0 - r.height);
      widget.onCropChanged(Rect.fromLTWH(nextLeft, nextTop, r.width, r.height));
      return;
    }

    double left = r.left;
    double top = r.top;
    double right = r.right;
    double bottom = r.bottom;

    switch (_dragMode) {
      case 'tl':
        left = (left + dx).clamp(0.0, right - _minSizeNorm);
        top = (top + dy).clamp(0.0, bottom - _minSizeNorm);
      case 'tr':
        right = (right + dx).clamp(left + _minSizeNorm, 1.0);
        top = (top + dy).clamp(0.0, bottom - _minSizeNorm);
      case 'bl':
        left = (left + dx).clamp(0.0, right - _minSizeNorm);
        bottom = (bottom + dy).clamp(top + _minSizeNorm, 1.0);
      case 'br':
        right = (right + dx).clamp(left + _minSizeNorm, 1.0);
        bottom = (bottom + dy).clamp(top + _minSizeNorm, 1.0);
    }

    if (widget.lockedRatio != null) {
      final normRatio = widget.lockedRatio! / widget.imageAspectRatio;
      final newW = right - left;
      final desiredH = (newW / normRatio).clamp(_minSizeNorm, 1.0);
      if (top + desiredH <= 1.0) {
        bottom = top + desiredH;
      } else {
        bottom = 1.0;
        top = (bottom - desiredH).clamp(0.0, 1.0 - _minSizeNorm);
      }
      final clampedW = ((bottom - top) * normRatio).clamp(_minSizeNorm, 1.0);
      if (left + clampedW <= 1.0) {
        right = left + clampedW;
      } else {
        right = 1.0;
        left = (right - clampedW).clamp(0.0, 1.0 - _minSizeNorm);
      }
    }

    widget.onCropChanged(Rect.fromLTRB(left, top, right, bottom));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          onPanStart: (d) => _dragMode = _hitTest(d.localPosition, size),
          onPanUpdate: (d) => _handlePanUpdate(d, size),
          onPanEnd: (_) => _dragMode = null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RotatedBox(
                quarterTurns: widget.quarterTurns,
                child: RawImage(
                  image: widget.image,
                  fit: BoxFit.contain,
                ),
              ),
              CustomPaint(
                painter: _CropMaskPainter(cropNorm: widget.cropNorm),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CropMaskPainter extends CustomPainter {
  const _CropMaskPainter({required this.cropNorm});

  final Rect cropNorm;

  @override
  void paint(Canvas canvas, Size size) {
    final cropRect = Rect.fromLTWH(
      cropNorm.left * size.width,
      cropNorm.top * size.height,
      cropNorm.width * size.width,
      cropNorm.height * size.height,
    );

    // Darken exterior region
    final overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRect(cropRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    // Rule-of-thirds subtle grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.32)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final dx = cropRect.left + cropRect.width * (i / 3);
      final dy = cropRect.top + cropRect.height * (i / 3);
      canvas.drawLine(
        Offset(dx, cropRect.top),
        Offset(dx, cropRect.bottom),
        gridPaint,
      );
      canvas.drawLine(
        Offset(cropRect.left, dy),
        Offset(cropRect.right, dy),
        gridPaint,
      );
    }

    // Outer white frame
    canvas.drawRect(
      cropRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Glowing Snap-yellow corner handles
    final cornerPaint = Paint()
      ..color = AppTheme.snapYellow
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    const len = 20.0;

    // Top-left
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(0, len), cornerPaint);
    // Top-right
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(0, len), cornerPaint);
    // Bottom-left
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(0, -len), cornerPaint);
    // Bottom-right
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(0, -len), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _CropMaskPainter oldDelegate) {
    return oldDelegate.cropNorm != cropNorm;
  }
}
