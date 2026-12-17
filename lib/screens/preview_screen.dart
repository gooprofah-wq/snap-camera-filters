import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../core/app_theme.dart';
import '../models/captured_media.dart';
import '../services/media_storage_service.dart';

/// Instant full-screen preview displayed right after capturing a photo or video.
/// - For photos: supports draggable/scalable Arabic & English text overlays and
///   colored freehand brush drawing, composited via [RepaintBoundary] before
///   saving to Gallery (`gal`) or sharing (`share_plus`).
/// - For videos: auto-looping playback with tap play/pause and mute/unmute
///   (no heavy video-editing bloat).
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({
    super.key,
    required this.media,
    required this.storageService,
  });

  final CapturedMedia media;
  final MediaStorageService storageService;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  static const List<Color> _paletteColors = [
    Colors.white,
    AppTheme.snapYellow,
    Color(0xFFFF3B5C),
    Color(0xFF00E5FF),
    Color(0xFF8B3DFF),
    Color(0xFF22C55E),
    Colors.black,
  ];

  final GlobalKey _photoBoundaryKey = GlobalKey();
  final List<String> _generatedTempFiles = [];

  // Video state
  VideoPlayerController? _videoController;
  bool _isVideoReady = false;
  bool _isMuted = false;

  // Save / share state
  bool _isSaving = false;
  bool _isSaved = false;
  bool _isSharing = false;

  // Photo creative editor state (photos only)
  bool _isDrawingMode = false;
  Color _selectedBrushColor = AppTheme.snapYellow;
  double _brushWidth = 6.0;
  final List<_DrawStroke> _strokes = [];
  _DrawStroke? _activeStroke;
  final List<_TextSticker> _textStickers = [];
  String? _selectedTextId;

  bool get _hasPhotoEdits => _strokes.isNotEmpty || _textStickers.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.media.isVideo) {
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    final controller = VideoPlayerController.file(File(widget.media.filePath));
    _videoController = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (mounted) {
        setState(() => _isVideoReady = true);
      }
    } catch (_) {
      if (mounted) {
        _showToast('تعذر تشغيل معاينة الفيديو');
      }
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    widget.storageService.deleteTempFile(widget.media.filePath);
    for (final path in _generatedTempFiles) {
      widget.storageService.deleteTempFile(path);
    }
    super.dispose();
  }

  /// Renders the photo + drawing strokes + text stickers into a single flat PNG
  /// via [RepaintBoundary] when the user has added photo edits.
  Future<CapturedMedia> _resolveExportMedia() async {
    if (widget.media.isVideo || !_hasPhotoEdits) {
      return widget.media;
    }

    // Clear selection highlight ring before flattening image.
    if (_selectedTextId != null) {
      setState(() => _selectedTextId = null);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    if (!mounted) return widget.media;

    final boundary = _photoBoundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) return widget.media;

    final pixelRatio = MediaQuery.of(context).devicePixelRatio.clamp(2.0, 3.0);
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    if (byteData == null) return widget.media;

    final tempDir = await getTemporaryDirectory();
    final outPath =
        '${tempDir.path}${Platform.pathSeparator}SNAP_EDIT_${DateTime.now().millisecondsSinceEpoch}.png';
    final file = File(outPath);
    await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    _generatedTempFiles.add(outPath);

    return CapturedMedia(
      filePath: outPath,
      isVideo: false,
      capturedAt: widget.media.capturedAt,
      filterName: widget.media.filterName,
    );
  }

  Future<void> _handleSave() async {
    if (_isSaving || _isSaved) return;
    HapticFeedback.lightImpact();
    setState(() {
      _isSaving = true;
      _isDrawingMode = false;
    });

    try {
      final exportMedia = await _resolveExportMedia();
      await widget.storageService.saveToGallery(exportMedia);
      if (mounted) {
        setState(() => _isSaved = true);
        _showToast(
          widget.media.isVideo
              ? 'تم حفظ الفيديو في الاستوديو بنجاح'
              : 'تم حفظ الصورة في الاستوديو بنجاح',
        );
      }
    } catch (_) {
      if (mounted) {
        _showToast('تعذر الحفظ — تأكد من منح صلاحية التخزين');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _handleShare() async {
    if (_isSharing) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isSharing = true;
      _isDrawingMode = false;
    });
    try {
      final exportMedia = await _resolveExportMedia();
      await widget.storageService.shareMedia(exportMedia);
    } catch (_) {
      if (mounted) {
        _showToast('تعذر فتح نافذة المشاركة');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  void _togglePlayPause() {
    final controller = _videoController;
    if (controller == null || !_isVideoReady) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  void _toggleMute() {
    final controller = _videoController;
    if (controller == null || !_isVideoReady) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isMuted = !_isMuted;
      controller.setVolume(_isMuted ? 0.0 : 1.0);
    });
  }

  void _toggleDrawingMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _isDrawingMode = !_isDrawingMode;
      _selectedTextId = null;
    });
  }

  void _undoStroke() {
    if (_strokes.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _strokes.removeLast();
      _isSaved = false;
    });
  }

  void _clearStrokes() {
    if (_strokes.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _strokes.clear();
      _isSaved = false;
    });
  }

  Future<void> _openTextEditor({_TextSticker? existing}) async {
    HapticFeedback.selectionClick();
    setState(() => _isDrawingMode = false);

    final controller = TextEditingController(text: existing?.text ?? '');
    Color chosenColor = existing?.color ?? Colors.white;
    bool hasBackground = existing?.hasBackground ?? true;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final inset = MediaQuery.of(ctx).viewInsets.bottom;
            return Directionality(
              textDirection: TextDirection.rtl,
              child: Container(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + inset),
                decoration: const BoxDecoration(
                  color: Color(0xF0141418),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(top: BorderSide(color: AppTheme.glassBorder)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'إضافة نص على الصورة',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FilterChip(
                              label: const Text(
                                'خلفية',
                                style: TextStyle(fontSize: 12),
                              ),
                              selected: hasBackground,
                              selectedColor: AppTheme.snapYellow,
                              labelStyle: TextStyle(
                                color:
                                    hasBackground ? Colors.black : Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                              onSelected: (v) =>
                                  setSheetState(() => hasBackground = v),
                            ),
                            if (existing != null) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: () {
                                  setState(() {
                                    _textStickers.removeWhere(
                                      (t) => t.id == existing.id,
                                    );
                                    _isSaved = false;
                                  });
                                  Navigator.of(sheetCtx).pop(false);
                                },
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppTheme.recordRed,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      maxLines: 3,
                      minLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: chosenColor,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        hintText: 'اكتب نصك هنا (عربي / English)...',
                        hintStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 16,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.08),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _paletteColors.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, idx) {
                          final color = _paletteColors[idx];
                          final isSelected = color == chosenColor;
                          return GestureDetector(
                            onTap: () =>
                                setSheetState(() => chosenColor = color),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? AppTheme.snapYellow
                                      : Colors.white38,
                                  width: isSelected ? 3 : 1.5,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.snapYellow,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        existing == null ? 'إضافة النص' : 'تحديث النص',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final text = controller.text.trim();
    controller.dispose();

    if (confirmed != true || text.isEmpty || !mounted) return;

    final screenSize = MediaQuery.of(context).size;
    setState(() {
      if (existing != null) {
        final idx = _textStickers.indexWhere((t) => t.id == existing.id);
        if (idx != -1) {
          _textStickers[idx] = _textStickers[idx].copyWith(
            text: text,
            color: chosenColor,
            hasBackground: hasBackground,
          );
        }
      } else {
        final id = 'txt_${DateTime.now().microsecondsSinceEpoch}';
        _textStickers.add(
          _TextSticker(
            id: id,
            text: text,
            color: chosenColor,
            hasBackground: hasBackground,
            offset: Offset(screenSize.width * 0.5, screenSize.height * 0.42),
          ),
        );
        _selectedTextId = id;
      }
      _isSaved = false;
    });
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, textAlign: TextAlign.center),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Main preview (Video auto-looping OR Photo with RepaintBoundary editor)
          if (widget.media.isVideo)
            _buildVideoPreview()
          else
            _buildEditablePhotoPreview(),

          // Top subtle gradient for button visibility
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 120,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom subtle gradient for action buttons
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 190,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Top floating toolbar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _PreviewGlassButton(
                      icon: Icons.close_rounded,
                      tooltip: 'إغلاق والعودة للكاميرا',
                      onTap: () => Navigator.of(context).pop(),
                    ),

                    // Video: Mute/Unmute ONLY | Photo: Text & Colored Brush Tools
                    if (widget.media.isVideo)
                      if (_isVideoReady)
                        _PreviewGlassButton(
                          icon: _isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          tooltip: _isMuted ? 'تشغيل صوت الفيديو' : 'كتم صوت الفيديو',
                          iconColor:
                              _isMuted ? Colors.white60 : AppTheme.snapYellow,
                          onTap: _toggleMute,
                        )
                      else
                        const SizedBox.shrink()
                    else
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isDrawingMode && _strokes.isNotEmpty) ...[
                            _PreviewGlassButton(
                              icon: Icons.undo_rounded,
                              tooltip: 'تراجع',
                              onTap: _undoStroke,
                            ),
                            const SizedBox(width: 8),
                            _PreviewGlassButton(
                              icon: Icons.delete_sweep_rounded,
                              tooltip: 'مسح الرسم',
                              onTap: _clearStrokes,
                            ),
                            const SizedBox(width: 8),
                          ],
                          _PreviewGlassButton(
                            icon: Icons.text_fields_rounded,
                            tooltip: 'إضافة نص',
                            onTap: () => _openTextEditor(),
                          ),
                          const SizedBox(width: 10),
                          _PreviewGlassButton(
                            icon: Icons.brush_rounded,
                            tooltip: _isDrawingMode
                                ? 'إنهاء الرسم'
                                : 'الرسم بالقلم الملون',
                            isHighlighted: _isDrawingMode,
                            onTap: _toggleDrawingMode,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Drawing color & brush size bar when drawing mode is active on a photo
          if (!widget.media.isVideo && _isDrawingMode)
            Positioned(
              left: 18,
              right: 18,
              bottom: 104,
              child: SafeArea(
                top: false,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.glassDark,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppTheme.glassBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 32,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _paletteColors.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 10),
                                itemBuilder: (_, idx) {
                                  final color = _paletteColors[idx];
                                  final isSelected =
                                      color == _selectedBrushColor;
                                  return GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(
                                        () => _selectedBrushColor = color,
                                      );
                                    },
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      width: isSelected ? 32 : 26,
                                      height: isSelected ? 32 : 26,
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isSelected
                                              ? AppTheme.snapYellow
                                              : Colors.white54,
                                          width: isSelected ? 3 : 1.5,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _brushWidth = _brushWidth == 6.0
                                    ? 11.0
                                    : (_brushWidth == 11.0 ? 3.5 : 6.0);
                              });
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.white12,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Center(
                                child: Container(
                                  width: _brushWidth + 3,
                                  height: _brushWidth + 3,
                                  decoration: BoxDecoration(
                                    color: _selectedBrushColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Bottom action dock: Save to Gallery + Quick Share
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Row(
                  children: [
                    // Primary Save to Gallery button
                    Expanded(
                      flex: 3,
                      child: SizedBox(
                        height: 56,
                        child: FilledButton.icon(
                          onPressed: _isSaving ? null : _handleSave,
                          style: FilledButton.styleFrom(
                            backgroundColor: _isSaved
                                ? const Color(0xFF22C55E)
                                : AppTheme.snapYellow,
                            foregroundColor:
                                _isSaved ? Colors.white : Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                            elevation: 4,
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.black,
                                  ),
                                )
                              : Icon(
                                  _isSaved
                                      ? Icons.check_circle_rounded
                                      : Icons.save_alt_rounded,
                                  size: 24,
                                ),
                          label: Text(
                            _isSaved ? 'تم الحفظ' : 'حفظ في الاستوديو',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Quick Share button
                    Expanded(
                      flex: 2,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: SizedBox(
                            height: 56,
                            child: OutlinedButton.icon(
                              onPressed: _isSharing ? null : _handleShare,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: AppTheme.glassDark,
                                foregroundColor: Colors.white,
                                side: const BorderSide(
                                  color: AppTheme.glassBorder,
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                              icon: _isSharing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.share_rounded, size: 22),
                              label: const Text(
                                'مشاركة',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditablePhotoPreview() {
    return RepaintBoundary(
      key: _photoBoundaryKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Base captured photo
          GestureDetector(
            onTap: () {
              if (_selectedTextId != null) {
                setState(() => _selectedTextId = null);
              }
            },
            child: Image.file(
              File(widget.media.filePath),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
            ),
          ),

          // Colored freehand brush drawing layer
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_isDrawingMode,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) {
                  final stroke = _DrawStroke(
                    color: _selectedBrushColor,
                    strokeWidth: _brushWidth,
                    points: [details.localPosition],
                  );
                  setState(() {
                    _activeStroke = stroke;
                    _strokes.add(stroke);
                    _isSaved = false;
                  });
                },
                onPanUpdate: (details) {
                  final stroke = _activeStroke;
                  if (stroke == null) return;
                  setState(() {
                    stroke.points.add(details.localPosition);
                  });
                },
                onPanEnd: (_) => _activeStroke = null,
                child: CustomPaint(
                  painter: _DrawingCanvasPainter(strokes: _strokes),
                ),
              ),
            ),
          ),

          // Draggable, pinch-scalable, rotatable Arabic/English text stickers
          ..._textStickers.map((sticker) {
            final isSelected = sticker.id == _selectedTextId;
            return _DraggableTextStickerWidget(
              key: ValueKey(sticker.id),
              sticker: sticker,
              isSelected: isSelected,
              interactive: !_isDrawingMode,
              onSelect: () => setState(() => _selectedTextId = sticker.id),
              onDoubleTapEdit: () => _openTextEditor(existing: sticker),
              onTransform: (updated) {
                final idx = _textStickers.indexWhere((t) => t.id == sticker.id);
                if (idx != -1) {
                  setState(() {
                    _textStickers[idx] = updated;
                    _isSaved = false;
                  });
                }
              },
            );
          }),
        ],
      ),
    );
  }

  Widget _buildVideoPreview() {
    final controller = _videoController;
    if (!_isVideoReady || controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.snapYellow),
      );
    }

    return GestureDetector(
      onTap: _togglePlayPause,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
          if (!controller.value.isPlaying)
            Center(
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DrawStroke {
  _DrawStroke({
    required this.color,
    required this.strokeWidth,
    required this.points,
  });

  final Color color;
  final double strokeWidth;
  final List<Offset> points;
}

class _DrawingCanvasPainter extends CustomPainter {
  const _DrawingCanvasPainter({required this.strokes});

  final List<_DrawStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        canvas.drawCircle(
          stroke.points.first,
          stroke.strokeWidth / 2,
          paint..style = PaintingStyle.fill,
        );
        continue;
      }

      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (var i = 1; i < stroke.points.length - 1; i++) {
        final mid = Offset(
          (stroke.points[i].dx + stroke.points[i + 1].dx) / 2,
          (stroke.points[i].dy + stroke.points[i + 1].dy) / 2,
        );
        path.quadraticBezierTo(
          stroke.points[i].dx,
          stroke.points[i].dy,
          mid.dx,
          mid.dy,
        );
      }
      path.lineTo(stroke.points.last.dx, stroke.points.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DrawingCanvasPainter oldDelegate) => true;
}

class _TextSticker {
  const _TextSticker({
    required this.id,
    required this.text,
    required this.color,
    required this.hasBackground,
    required this.offset,
    this.scale = 1.0,
    this.rotation = 0.0,
  });

  final String id;
  final String text;
  final Color color;
  final bool hasBackground;
  final Offset offset;
  final double scale;
  final double rotation;

  _TextSticker copyWith({
    String? text,
    Color? color,
    bool? hasBackground,
    Offset? offset,
    double? scale,
    double? rotation,
  }) {
    return _TextSticker(
      id: id,
      text: text ?? this.text,
      color: color ?? this.color,
      hasBackground: hasBackground ?? this.hasBackground,
      offset: offset ?? this.offset,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
    );
  }
}

class _DraggableTextStickerWidget extends StatefulWidget {
  const _DraggableTextStickerWidget({
    super.key,
    required this.sticker,
    required this.isSelected,
    required this.interactive,
    required this.onSelect,
    required this.onDoubleTapEdit,
    required this.onTransform,
  });

  final _TextSticker sticker;
  final bool isSelected;
  final bool interactive;
  final VoidCallback onSelect;
  final VoidCallback onDoubleTapEdit;
  final ValueChanged<_TextSticker> onTransform;

  @override
  State<_DraggableTextStickerWidget> createState() =>
      _DraggableTextStickerWidgetState();
}

class _DraggableTextStickerWidgetState
    extends State<_DraggableTextStickerWidget> {
  late Offset _startOffset;
  late Offset _startFocalPoint;
  late double _startScale;
  late double _startRotation;

  @override
  Widget build(BuildContext context) {
    final s = widget.sticker;
    return Positioned(
      left: s.offset.dx - 140,
      top: s.offset.dy - 40,
      width: 280,
      child: IgnorePointer(
        ignoring: !widget.interactive,
        child: GestureDetector(
          onTap: widget.onSelect,
          onDoubleTap: widget.onDoubleTapEdit,
          onScaleStart: (details) {
            widget.onSelect();
            _startOffset = s.offset;
            _startFocalPoint = details.focalPoint;
            _startScale = s.scale;
            _startRotation = s.rotation;
          },
          onScaleUpdate: (details) {
            final delta = details.focalPoint - _startFocalPoint;
            widget.onTransform(
              s.copyWith(
                offset: _startOffset + delta,
                scale: (_startScale * details.scale).clamp(0.5, 3.2),
                rotation: _startRotation + details.rotation,
              ),
            );
          },
          child: Center(
            child: Transform.rotate(
              angle: s.rotation,
              child: Transform.scale(
                scale: s.scale,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: s.hasBackground
                        ? Colors.black.withValues(alpha: 0.56)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: widget.isSelected
                        ? Border.all(color: AppTheme.snapYellow, width: 1.5)
                        : null,
                  ),
                  child: Text(
                    s.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: s.color,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      shadows: const [
                        Shadow(color: Colors.black87, blurRadius: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewGlassButton extends StatelessWidget {
  const _PreviewGlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor = Colors.white,
    this.isHighlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color iconColor;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: isHighlighted ? AppTheme.snapYellow : AppTheme.glassDark,
            shape: CircleBorder(
              side: BorderSide(
                color:
                    isHighlighted ? AppTheme.snapYellow : AppTheme.glassBorder,
              ),
            ),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 46,
                height: 46,
                child: Icon(
                  icon,
                  color: isHighlighted ? Colors.black : iconColor,
                  size: 23,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
