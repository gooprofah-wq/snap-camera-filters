import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../core/app_theme.dart';
import '../models/camera_filter.dart';
import '../models/captured_media.dart';
import '../models/editor_overlays.dart';
import '../models/music_track.dart';
import '../services/filter_engine.dart';
import '../services/media_mixer_service.dart';
import '../services/media_storage_service.dart';
import '../services/memories_service.dart';
import '../services/music_service.dart';
import '../services/sound_service.dart';
import '../widgets/audio_mix_sheet.dart';
import '../widgets/filter_catalog_sheet.dart';
import '../widgets/music_picker_sheet.dart';
import '../widgets/photo_crop_sheet.dart';
import '../widgets/photo_editor_toolbar.dart';
import '../widgets/sticker_picker_sheet.dart';

/// Full-screen Snapchat-like Preview & Creative Editor Screen.
/// - Photos: right vertical toolbar (3-style Text, Doodle Pen + Eraser + Undo,
///   Stickers + Time/Date + Photo-in-Photo, Crop & 90° Rotate), swipe left/right
///   to apply any of the 35+ cloud & local color filters post-capture, drag any
///   overlay to the bottom trash zone to delete, and high-res export
///   (`pixelRatio: 3.0` via [RepaintBoundary]) saved directly to Gallery via `gal`.
/// - Videos: auto-looping playback with tap play/pause and mute/unmute toggle.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({
    super.key,
    required this.media,
    required this.storageService,
    this.filterEngine,
    this.soundService,
    this.memoriesService,
    this.musicService,
    this.mediaMixerService = const MediaMixerService(),
  });

  final CapturedMedia media;
  final MediaStorageService storageService;
  final FilterEngine? filterEngine;
  final SoundService? soundService;
  final MemoriesService? memoriesService;
  final MusicService? musicService;
  final MediaMixerService mediaMixerService;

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
    Color(0xFFFF8C00),
    Colors.black,
  ];

  final GlobalKey _photoBoundaryKey = GlobalKey();
  final List<String> _generatedTempFiles = [];

  late String _activePhotoPath;
  bool _isCropped = false;

  // Video state
  VideoPlayerController? _videoController;
  bool _isVideoReady = false;
  bool _isMuted = false;

  // Save / Share state
  bool _isSaving = false;
  bool _isSaved = false;
  bool _isSharing = false;

  // Creative Editor state (photos only)
  bool _isDrawingMode = false;
  bool _isEraserMode = false;
  Color _selectedBrushColor = AppTheme.snapYellow;
  double _brushWidth = 6.0;
  final List<DrawStroke> _strokes = [];
  DrawStroke? _activeStroke;

  final List<TextOverlayItem> _textItems = [];
  final List<StickerOverlayItem> _stickerItems = [];
  String? _selectedOverlayId;

  // Drag-to-trash state
  bool _isDraggingOverlay = false;
  bool _isOverTrashZone = false;

  // Post-capture filters state (swipe left/right)
  int _postFilterIndex = 0;
  List<double>? _activeColorMatrix;
  String? _filterToastText;
  Timer? _filterToastTimer;
  bool _isLoadingPostFilter = false;

  // Attached Music & Live Sync Preview state (both Videos and Photos!)
  AudioPlayer? _musicPreviewPlayer;
  AttachedAudioConfig? _attachedAudio;
  bool _isMuxingAudio = false;

  bool get _hasPhotoEdits =>
      _isCropped ||
      _strokes.isNotEmpty ||
      _textItems.isNotEmpty ||
      _stickerItems.isNotEmpty ||
      _activeColorMatrix != null;

  List<CameraFilter> get _availableFilters =>
      widget.filterEngine?.filters ?? const [];

  @override
  void initState() {
    super.initState();
    _activePhotoPath = widget.media.filePath;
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
    _filterToastTimer?.cancel();
    _musicPreviewPlayer?.dispose();
    _videoController?.dispose();
    // Only delete camera-captured temp files; NEVER delete user Gallery imports!
    if (widget.media.isTemporary) {
      widget.storageService.deleteTempFile(widget.media.filePath);
    }
    for (final path in _generatedTempFiles) {
      widget.storageService.deleteTempFile(path);
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Music Picker, Live Preview Sync, & Media3 Audio/Video Muxing
  // ---------------------------------------------------------------------------

  Future<void> _openMusicPicker() async {
    final musicService = widget.musicService;
    if (musicService == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isDrawingMode = false;
      _selectedOverlayId = null;
    });

    // Pause current music preview while browsing tracks.
    await _musicPreviewPlayer?.pause();
    if (!mounted) return;

    final picked = await showModalBottomSheet<AttachedAudioConfig>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicPickerSheet(musicService: musicService),
    );

    if (!mounted) return;
    if (picked == null) {
      // Resume existing track if user dismissed picker without changing.
      if (_attachedAudio != null) {
        await _musicPreviewPlayer?.resume();
      }
      return;
    }

    setState(() {
      _attachedAudio = picked;
      _isSaved = false;
    });
    await _startSyncedMusicPreview(picked);
  }

  Future<void> _openAudioMixSheet() async {
    final current = _attachedAudio;
    if (current == null) {
      await _openMusicPicker();
      return;
    }
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AudioMixSheet(
        config: current,
        isVideo: widget.media.isVideo,
        onChanged: (updated) {
          final startChanged =
              (updated.startSeconds - (_attachedAudio?.startSeconds ?? 0))
                  .abs() >=
              0.4;
          setState(() {
            _attachedAudio = updated;
            _isSaved = false;
          });
          _applyLiveAudioVolumes(updated);
          if (startChanged) {
            _seekSyncedMusic(updated.startSeconds);
          }
        },
        onChangeTrack: _openMusicPicker,
        onRemoveTrack: _removeAttachedMusic,
      ),
    );
  }

  Future<void> _startSyncedMusicPreview(AttachedAudioConfig config) async {
    _musicPreviewPlayer ??= AudioPlayer();
    try {
      await _musicPreviewPlayer!.stop();
      await _musicPreviewPlayer!.setReleaseMode(ReleaseMode.loop);
      await _musicPreviewPlayer!.setSource(
        DeviceFileSource(config.localFilePath),
      );
      await _musicPreviewPlayer!.setVolume(config.musicVolume);
      await _musicPreviewPlayer!.seek(
        Duration(milliseconds: (config.startSeconds * 1000).round()),
      );
      await _musicPreviewPlayer!.resume();

      if (widget.media.isVideo && _isVideoReady && _videoController != null) {
        await _videoController!.seekTo(Duration.zero);
        await _videoController!.setVolume(
          _isMuted ? 0.0 : config.originalVideoVolume,
        );
        await _videoController!.play();
      }
    } catch (_) {
      // Non-fatal if preview playback fails on an unusual codec.
    }
  }

  void _applyLiveAudioVolumes(AttachedAudioConfig config) {
    _musicPreviewPlayer?.setVolume(config.musicVolume);
    if (widget.media.isVideo && _isVideoReady) {
      _videoController?.setVolume(_isMuted ? 0.0 : config.originalVideoVolume);
    }
  }

  void _seekSyncedMusic(double startSeconds) {
    _musicPreviewPlayer?.seek(
      Duration(milliseconds: (startSeconds * 1000).round()),
    );
    if (widget.media.isVideo && _isVideoReady) {
      _videoController?.seekTo(Duration.zero);
    }
  }

  Future<void> _removeAttachedMusic() async {
    HapticFeedback.selectionClick();
    await _musicPreviewPlayer?.stop();
    if (widget.media.isVideo && _isVideoReady) {
      await _videoController?.setVolume(_isMuted ? 0.0 : 1.0);
    }
    if (mounted) {
      setState(() {
        _attachedAudio = null;
        _isSaved = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Post-Capture Filter Swiping (all 35+ cloud & local filters)
  // ---------------------------------------------------------------------------

  Future<void> _stepPostCaptureFilter(int delta) async {
    final filters = _availableFilters;
    if (filters.isEmpty || _isLoadingPostFilter) return;

    HapticFeedback.selectionClick();
    final nextIndex = (_postFilterIndex + delta) % filters.length;
    final wrappedIndex = nextIndex < 0 ? filters.length - 1 : nextIndex;
    final target = filters[wrappedIndex];

    setState(() {
      _postFilterIndex = wrappedIndex;
      _isSaved = false;
    });

    if (wrappedIndex == 0) {
      setState(() => _activeColorMatrix = null);
      _showFilterBadge('بدون فلتر • 1/${filters.length}');
      return;
    }

    if (target.matrix != null && target.matrix!.length == 20) {
      setState(() => _activeColorMatrix = target.matrix);
      _showFilterBadge('${target.name} • ${wrappedIndex + 1}/${filters.length}');
      return;
    }

    // Download uncached cloud filter on the fly so post-capture swipe works seamlessly!
    final engine = widget.filterEngine;
    if (engine != null) {
      setState(() => _isLoadingPostFilter = true);
      _showFilterBadge('جاري تحميل "${target.name}"...');
      final downloaded = await engine.selectFilter(target.id);
      if (!mounted) return;
      setState(() {
        _isLoadingPostFilter = false;
        _activeColorMatrix =
            downloaded?.matrix ?? downloaded?.fallbackMatrix;
      });
      if (_activeColorMatrix != null) {
        _showFilterBadge(
          '${target.name} • ${wrappedIndex + 1}/${filters.length}',
        );
      } else {
        _showToast('تعذر تحميل فلتر "${target.name}"');
      }
    }
  }

  Future<void> _openPostFilterCatalog() async {
    final engine = widget.filterEngine;
    if (engine == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isDrawingMode = false;
      _selectedOverlayId = null;
    });
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FilterCatalogSheet(
        filterEngine: engine,
        activeFilterId: engine.activeFilter.id,
        onSelectFilter: (filter) async {
          final idx = engine.filters.indexWhere((f) => f.id == filter.id);
          if (idx == 0) {
            setState(() {
              _postFilterIndex = 0;
              _activeColorMatrix = null;
              _isSaved = false;
            });
            _showFilterBadge('بدون فلتر');
            return;
          }
          final selected = await engine.selectFilter(filter.id);
          if (!mounted) return;
          final matrix = selected?.matrix ?? selected?.fallbackMatrix;
          if (matrix != null && matrix.length == 20) {
            setState(() {
              _postFilterIndex = idx >= 0 ? idx : _postFilterIndex;
              _activeColorMatrix = matrix;
              _isSaved = false;
            });
            _showFilterBadge(filter.name);
          }
        },
      ),
    );
  }

  void _showFilterBadge(String text) {
    _filterToastTimer?.cancel();
    setState(() => _filterToastText = text);
    _filterToastTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _filterToastText = null);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // High-Res Export (`pixelRatio: 3.0` via RepaintBoundary) & Save (`gal`)
  // ---------------------------------------------------------------------------

  Future<CapturedMedia> _resolveExportMedia() async {
    final attachedAudio = _attachedAudio;

    // 1. Video export (with optional Media3 audio mixing!)
    if (widget.media.isVideo) {
      if (attachedAudio == null) {
        return widget.media;
      }
      if (mounted) setState(() => _isMuxingAudio = true);
      try {
        final mixedPath = await widget.mediaMixerService.mixAudioWithVideo(
          videoPath: widget.media.filePath,
          audioPath: attachedAudio.localFilePath,
          startMs: (attachedAudio.startSeconds * 1000).round(),
          videoVolume: _isMuted ? 0.0 : attachedAudio.originalVideoVolume,
          musicVolume: attachedAudio.musicVolume,
        );
        _generatedTempFiles.add(mixedPath);
        return CapturedMedia(
          filePath: mixedPath,
          isVideo: true,
          capturedAt: widget.media.capturedAt,
          filterName: widget.media.filterName,
        );
      } finally {
        if (mounted) setState(() => _isMuxingAudio = false);
      }
    }

    // 2. Flatten edited photo via RepaintBoundary (`pixelRatio: 3.0`)
    String resolvedPhotoPath = _activePhotoPath;
    if (_hasPhotoEdits) {
      if (_selectedOverlayId != null) {
        setState(() => _selectedOverlayId = null);
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      if (!mounted) return widget.media;

      final boundary = _photoBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();

        if (byteData != null) {
          final tempDir = await getTemporaryDirectory();
          final outPath =
              '${tempDir.path}${Platform.pathSeparator}SNAP_EDIT_${DateTime.now().millisecondsSinceEpoch}.png';
          await File(outPath).writeAsBytes(
            byteData.buffer.asUint8List(),
            flush: true,
          );
          _generatedTempFiles.add(outPath);
          resolvedPhotoPath = outPath;
        }
      }
    }

    // 3. If user attached music to a Photo, export it as an MP4 music video via Media3!
    if (attachedAudio != null) {
      if (mounted) setState(() => _isMuxingAudio = true);
      try {
        final clipSeconds =
            attachedAudio.track.durationSeconds.clamp(5, 12);
        final mp4Path =
            await widget.mediaMixerService.createVideoFromPhotoAndAudio(
          imagePath: resolvedPhotoPath,
          audioPath: attachedAudio.localFilePath,
          startMs: (attachedAudio.startSeconds * 1000).round(),
          musicVolume: attachedAudio.musicVolume,
          durationMs: clipSeconds * 1000,
        );
        _generatedTempFiles.add(mp4Path);
        return CapturedMedia(
          filePath: mp4Path,
          isVideo: true,
          capturedAt: widget.media.capturedAt,
          filterName: widget.media.filterName,
        );
      } finally {
        if (mounted) setState(() => _isMuxingAudio = false);
      }
    }

    return CapturedMedia(
      filePath: resolvedPhotoPath,
      isVideo: false,
      capturedAt: widget.media.capturedAt,
      filterName: widget.media.filterName,
      isTemporary: resolvedPhotoPath != widget.media.filePath
          ? true
          : widget.media.isTemporary,
    );
  }

  Future<void> _handleSave() async {
    if (_isSaving || _isSaved) return;
    setState(() {
      _isSaving = true;
      _isDrawingMode = false;
    });

    try {
      final exportMedia = await _resolveExportMedia();
      await widget.storageService.saveToGallery(exportMedia);
      // Save an organized local copy into `app_docs/memories/` for the in-app album.
      await widget.memoriesService?.saveMemory(exportMedia);
      if (mounted) {
        setState(() => _isSaved = true);
        if (widget.soundService != null) {
          unawaited(widget.soundService!.playShutter());
        } else {
          HapticFeedback.lightImpact();
        }
        _showToast(
          exportMedia.isVideo
              ? 'تم حفظ الفيديو بالصوت في الاستوديو وذكرياتي'
              : 'تم حفظ الصورة المعدّلة بدقة عالية في الاستوديو',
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

  // ---------------------------------------------------------------------------
  // Creative Editor Tools (Text, Doodle, Stickers, Photo-in-Photo, Crop/Rotate)
  // ---------------------------------------------------------------------------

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
      if (!_isDrawingMode) _isEraserMode = false;
      _selectedOverlayId = null;
    });
  }

  void _toggleEraserMode() {
    HapticFeedback.selectionClick();
    setState(() => _isEraserMode = !_isEraserMode);
  }

  void _undoStroke() {
    if (_strokes.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _strokes.removeLast();
      _isSaved = false;
    });
  }

  Future<void> _openCropAndRotate() async {
    HapticFeedback.selectionClick();
    setState(() {
      _isDrawingMode = false;
      _selectedOverlayId = null;
    });

    final croppedPath = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PhotoCropScreen(imagePath: _activePhotoPath),
      ),
    );

    if (croppedPath != null && mounted) {
      _generatedTempFiles.add(croppedPath);
      setState(() {
        _activePhotoPath = croppedPath;
        _isCropped = true;
        _isSaved = false;
      });
    }
  }

  Future<void> _openStickerPicker() async {
    HapticFeedback.selectionClick();
    setState(() {
      _isDrawingMode = false;
      _selectedOverlayId = null;
    });

    final result = await showModalBottomSheet<StickerSelectionResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const StickerPickerSheet(),
    );

    if (result == null || !mounted) return;

    final size = MediaQuery.of(context).size;
    final id = 'stk_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _stickerItems.add(
        StickerOverlayItem(
          id: id,
          kind: result.kind,
          content: result.content,
          isCircularPhoto: result.isCircularPhoto,
          offset: Offset(size.width * 0.5, size.height * 0.44),
        ),
      );
      _selectedOverlayId = id;
      _isSaved = false;
    });
  }

  Future<void> _openTextEditor({TextOverlayItem? existing}) async {
    HapticFeedback.selectionClick();
    setState(() => _isDrawingMode = false);

    final controller = TextEditingController(text: existing?.text ?? '');
    Color chosenColor = existing?.color ?? Colors.white;
    SnapTextStyleMode styleMode =
        existing?.styleMode ?? SnapTextStyleMode.classicBar;
    TextAlign align = existing?.textAlign ?? TextAlign.center;
    double fontSize = existing?.fontSize ?? 24.0;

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
                padding: EdgeInsets.fromLTRB(18, 16, 18, 18 + inset),
                decoration: const BoxDecoration(
                  color: Color(0xF5141418),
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
                          'أداة الكتابة',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        // Alignment buttons
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _MiniIconToggle(
                              icon: Icons.format_align_right_rounded,
                              selected: align == TextAlign.right,
                              onTap: () =>
                                  setSheetState(() => align = TextAlign.right),
                            ),
                            _MiniIconToggle(
                              icon: Icons.format_align_center_rounded,
                              selected: align == TextAlign.center,
                              onTap: () =>
                                  setSheetState(() => align = TextAlign.center),
                            ),
                            _MiniIconToggle(
                              icon: Icons.format_align_left_rounded,
                              selected: align == TextAlign.left,
                              onTap: () =>
                                  setSheetState(() => align = TextAlign.left),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 3 Snapchat text style mode chips
                    Wrap(
                      spacing: 8,
                      children: [
                        _StyleModeChip(
                          label: 'نص بظل',
                          selected: styleMode == SnapTextStyleMode.shadow,
                          onTap: () => setSheetState(
                            () => styleMode = SnapTextStyleMode.shadow,
                          ),
                        ),
                        _StyleModeChip(
                          label: 'شريط سناب',
                          selected: styleMode == SnapTextStyleMode.classicBar,
                          onTap: () => setSheetState(
                            () => styleMode = SnapTextStyleMode.classicBar,
                          ),
                        ),
                        _StyleModeChip(
                          label: 'كبسولة ملونة',
                          selected: styleMode == SnapTextStyleMode.roundedPill,
                          onTap: () => setSheetState(
                            () => styleMode = SnapTextStyleMode.roundedPill,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Text input
                    TextField(
                      controller: controller,
                      autofocus: true,
                      maxLines: 3,
                      minLines: 1,
                      textAlign: align,
                      style: TextStyle(
                        color: styleMode == SnapTextStyleMode.roundedPill &&
                                chosenColor == Colors.white
                            ? Colors.white
                            : chosenColor,
                        fontSize: fontSize.clamp(18.0, 30.0),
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
                    const SizedBox(height: 10),

                    // Font size slider
                    Row(
                      children: [
                        const Text(
                          'الحجم',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        Expanded(
                          child: Slider(
                            value: fontSize,
                            min: 18,
                            max: 42,
                            activeColor: AppTheme.snapYellow,
                            onChanged: (v) =>
                                setSheetState(() => fontSize = v),
                          ),
                        ),
                        Text(
                          fontSize.round().toString(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),

                    // Color palette strip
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
                    const SizedBox(height: 14),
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
        final idx = _textItems.indexWhere((t) => t.id == existing.id);
        if (idx != -1) {
          _textItems[idx] = _textItems[idx].copyWith(
            text: text,
            color: chosenColor,
            styleMode: styleMode,
            textAlign: align,
            fontSize: fontSize,
          );
        }
      } else {
        final id = 'txt_${DateTime.now().microsecondsSinceEpoch}';
        _textItems.add(
          TextOverlayItem(
            id: id,
            text: text,
            styleMode: styleMode,
            color: chosenColor,
            textAlign: align,
            fontSize: fontSize,
            offset: Offset(
              screenSize.width * 0.5,
              screenSize.height * (0.36 + (_textItems.length % 3) * 0.08),
            ),
          ),
        );
        _selectedOverlayId = id;
      }
      _isSaved = false;
    });
  }

  // ---------------------------------------------------------------------------
  // Drag-to-Trash Helpers
  // ---------------------------------------------------------------------------

  bool _isPointInTrashZone(Offset globalPosition) {
    final size = MediaQuery.of(context).size;
    final trashCenter = Offset(size.width / 2, size.height - 108);
    return (globalPosition - trashCenter).distance <= 64;
  }

  void _onOverlayDragUpdate(Offset globalPos) {
    final overTrash = _isPointInTrashZone(globalPos);
    if (overTrash != _isOverTrashZone) {
      if (overTrash) HapticFeedback.mediumImpact();
      setState(() => _isOverTrashZone = overTrash);
    }
  }

  void _onOverlayDragStart() {
    if (!_isDraggingOverlay) {
      setState(() {
        _isDraggingOverlay = true;
        _isOverTrashZone = false;
      });
    }
  }

  void _onOverlayDragEnd({required VoidCallback onDelete}) {
    final shouldDelete = _isOverTrashZone;
    setState(() {
      _isDraggingOverlay = false;
      _isOverTrashZone = false;
    });
    if (shouldDelete) {
      HapticFeedback.heavyImpact();
      onDelete();
    }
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
          // Main preview (Auto-looping Video OR Full Creative Photo Editor)
          if (widget.media.isVideo)
            _buildVideoPreview()
          else
            _buildEditablePhotoPreview(),

          // Top & bottom subtle vignettes
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 110,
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
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 180,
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

          // Top Close button & Video Mute button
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
                    if (widget.media.isVideo && _isVideoReady)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.musicService != null) ...[
                            _PreviewGlassButton(
                              icon: Icons.music_note_rounded,
                              tooltip: 'إضافة صوت أو موسيقى للفيديو',
                              iconColor: _attachedAudio != null
                                  ? AppTheme.snapYellow
                                  : Colors.white,
                              onTap: _attachedAudio != null
                                  ? _openAudioMixSheet
                                  : _openMusicPicker,
                            ),
                            const SizedBox(width: 10),
                          ],
                          _PreviewGlassButton(
                            icon: _isMuted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            tooltip: _isMuted
                                ? 'تشغيل صوت الفيديو'
                                : 'كتم صوت الفيديو',
                            iconColor:
                                _isMuted ? Colors.white60 : AppTheme.snapYellow,
                            onTap: _toggleMute,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Snapchat-style Vertical Right Toolbar (Photos only)
          if (!widget.media.isVideo && !_isDraggingOverlay)
            Positioned(
              top: 78,
              right: 14,
              child: SafeArea(
                bottom: false,
                child: PhotoEditorToolbar(
                  isDrawingMode: _isDrawingMode,
                  isEraserMode: _isEraserMode,
                  hasStrokes: _strokes.isNotEmpty,
                  hasActiveFilter: _activeColorMatrix != null,
                  hasAttachedMusic: _attachedAudio != null,
                  onAddText: () => _openTextEditor(),
                  onToggleDrawing: _toggleDrawingMode,
                  onToggleEraser: _toggleEraserMode,
                  onUndoStroke: _undoStroke,
                  onOpenStickers: _openStickerPicker,
                  onOpenCropRotate: _openCropAndRotate,
                  onCycleFilter: _openPostFilterCatalog,
                  onOpenMusic: _attachedAudio != null
                      ? _openAudioMixSheet
                      : _openMusicPicker,
                ),
              ),
            ),

          // Post-capture filter swipe badge in center
          Center(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _filterToastText != null ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppTheme.snapYellow.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isLoadingPostFilter) ...[
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.snapYellow,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        _filterToastText ?? '',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Doodle Color & Thickness Bar when drawing on photo
          if (!widget.media.isVideo && _isDrawingMode && !_isDraggingOverlay)
            Positioned(
              left: 16,
              right: 16,
              bottom: 100,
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
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 32,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _paletteColors.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 10),
                              itemBuilder: (_, idx) {
                                final color = _paletteColors[idx];
                                final isSelected =
                                    !_isEraserMode && color == _selectedBrushColor;
                                return GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _isEraserMode = false;
                                      _selectedBrushColor = color;
                                    });
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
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
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(
                                Icons.line_weight_rounded,
                                color: Colors.white70,
                                size: 18,
                              ),
                              Expanded(
                                child: Slider(
                                  value: _brushWidth,
                                  min: 2.5,
                                  max: 22.0,
                                  activeColor: _isEraserMode
                                      ? Colors.white
                                      : _selectedBrushColor,
                                  onChanged: (v) =>
                                      setState(() => _brushWidth = v),
                                ),
                              ),
                              Text(
                                _isEraserMode ? 'ممحاة' : '${_brushWidth.round()}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Drag-to-Trash Zone (appears at bottom center while dragging any overlay)
          if (!widget.media.isVideo && _isDraggingOverlay)
            Positioned(
              left: 0,
              right: 0,
              bottom: 76,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: _isOverTrashZone ? 78 : 62,
                  height: _isOverTrashZone ? 78 : 62,
                  decoration: BoxDecoration(
                    color: _isOverTrashZone
                        ? AppTheme.recordRed
                        : Colors.black.withValues(alpha: 0.72),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _isOverTrashZone ? Colors.white : AppTheme.recordRed,
                      width: 2.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.recordRed.withValues(
                          alpha: _isOverTrashZone ? 0.6 : 0.25,
                        ),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.delete_forever_rounded,
                    color: Colors.white,
                    size: _isOverTrashZone ? 36 : 28,
                  ),
                ),
              ),
            ),

          // Attached Music Pill above Save/Share dock (tap to adjust start second & volumes)
          if (_attachedAudio != null && !_isDrawingMode && !_isDraggingOverlay)
            Positioned(
              left: 20,
              right: 20,
              bottom: 94,
              child: SafeArea(
                top: false,
                child: GestureDetector(
                  onTap: _openAudioMixSheet,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xB81C122B),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: AppTheme.snapYellow.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.music_note_rounded,
                              color: AppTheme.snapYellow,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _attachedAudio!.track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'البداية: ${_attachedAudio!.startSeconds.round()}ث • موسيقى ${(_attachedAudio!.musicVolume * 100).round()}%',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.tune_rounded,
                              color: AppTheme.snapYellow,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _removeAttachedMusic,
                              child: const Icon(
                                Icons.close_rounded,
                                color: Colors.white70,
                                size: 19,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Bottom Save & Quick Share dock (fades out while dragging to trash)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: _isDraggingOverlay,
              child: AnimatedOpacity(
                opacity: _isDraggingOverlay ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 150),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
                    child: Row(
                      children: [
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
                                _isMuxingAudio
                                    ? 'جاري دمج الصوت...'
                                    : (_isSaved ? 'تم الحفظ' : 'حفظ في الاستوديو'),
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditablePhotoPreview() {
    Widget photoWidget = Image.file(
      File(_activePhotoPath),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );

    if (_activeColorMatrix != null && _activeColorMatrix!.length == 20) {
      photoWidget = ColorFiltered(
        colorFilter: ColorFilter.matrix(_activeColorMatrix!),
        child: photoWidget,
      );
    }

    return RepaintBoundary(
      key: _photoBoundaryKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Base photo + horizontal swipe for Post-Capture Filters
          GestureDetector(
            onTap: () {
              if (_selectedOverlayId != null) {
                setState(() => _selectedOverlayId = null);
              }
            },
            onHorizontalDragEnd: (details) {
              if (_isDrawingMode || _isDraggingOverlay) return;
              final vx = details.primaryVelocity ?? 0;
              if (vx.abs() > 260) {
                _stepPostCaptureFilter(vx < 0 ? 1 : -1);
              }
            },
            child: photoWidget,
          ),

          // Freehand Doodle & Eraser layer (isolated saveLayer so eraser only clears ink!)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_isDrawingMode,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) {
                  final stroke = DrawStroke(
                    color: _selectedBrushColor,
                    strokeWidth: _isEraserMode ? _brushWidth * 1.8 : _brushWidth,
                    isEraser: _isEraserMode,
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

          // Interactive Stickers & Photo-in-Photo Overlays
          ..._stickerItems.map((sticker) {
            return _InteractiveStickerWidget(
              key: ValueKey(sticker.id),
              sticker: sticker,
              isSelected: sticker.id == _selectedOverlayId,
              interactive: !_isDrawingMode,
              onSelect: () => setState(() => _selectedOverlayId = sticker.id),
              onTapToggleShape: sticker.kind == StickerKind.photoOverlay
                  ? () {
                      HapticFeedback.selectionClick();
                      final idx =
                          _stickerItems.indexWhere((s) => s.id == sticker.id);
                      if (idx != -1) {
                        setState(() {
                          _stickerItems[idx] = sticker.copyWith(
                            isCircularPhoto: !sticker.isCircularPhoto,
                          );
                          _isSaved = false;
                        });
                      }
                    }
                  : null,
              onDragStart: _onOverlayDragStart,
              onDragGlobalUpdate: _onOverlayDragUpdate,
              onDragEnd: () => _onOverlayDragEnd(
                onDelete: () {
                  setState(() {
                    _stickerItems.removeWhere((s) => s.id == sticker.id);
                    _isSaved = false;
                  });
                },
              ),
              onTransform: (updated) {
                final idx = _stickerItems.indexWhere((s) => s.id == sticker.id);
                if (idx != -1) {
                  setState(() {
                    _stickerItems[idx] = updated;
                    _isSaved = false;
                  });
                }
              },
            );
          }),

          // Interactive Multi-Style Snapchat Text Overlays
          ..._textItems.map((item) {
            return _InteractiveTextWidget(
              key: ValueKey(item.id),
              item: item,
              isSelected: item.id == _selectedOverlayId,
              interactive: !_isDrawingMode,
              onSelect: () => setState(() => _selectedOverlayId = item.id),
              onDoubleTapEdit: () => _openTextEditor(existing: item),
              onDragStart: _onOverlayDragStart,
              onDragGlobalUpdate: _onOverlayDragUpdate,
              onDragEnd: () => _onOverlayDragEnd(
                onDelete: () {
                  setState(() {
                    _textItems.removeWhere((t) => t.id == item.id);
                    _isSaved = false;
                  });
                },
              ),
              onTransform: (updated) {
                final idx = _textItems.indexWhere((t) => t.id == item.id);
                if (idx != -1) {
                  setState(() {
                    _textItems[idx] = updated;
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

class _DrawingCanvasPainter extends CustomPainter {
  const _DrawingCanvasPainter({required this.strokes});

  final List<DrawStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty) return;

    // Use saveLayer so BlendMode.clear erases ONLY doodle ink and never the photo!
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.isEraser ? Colors.transparent : stroke.color
        ..blendMode = stroke.isEraser ? BlendMode.clear : BlendMode.srcOver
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
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DrawingCanvasPainter oldDelegate) => true;
}

class _InteractiveTextWidget extends StatefulWidget {
  const _InteractiveTextWidget({
    super.key,
    required this.item,
    required this.isSelected,
    required this.interactive,
    required this.onSelect,
    required this.onDoubleTapEdit,
    required this.onDragStart,
    required this.onDragGlobalUpdate,
    required this.onDragEnd,
    required this.onTransform,
  });

  final TextOverlayItem item;
  final bool isSelected;
  final bool interactive;
  final VoidCallback onSelect;
  final VoidCallback onDoubleTapEdit;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragGlobalUpdate;
  final VoidCallback onDragEnd;
  final ValueChanged<TextOverlayItem> onTransform;

  @override
  State<_InteractiveTextWidget> createState() => _InteractiveTextWidgetState();
}

class _InteractiveTextWidgetState extends State<_InteractiveTextWidget> {
  late Offset _startOffset;
  late Offset _startFocalPoint;
  late double _startScale;
  late double _startRotation;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final screenW = MediaQuery.of(context).size.width;
    final isClassicBar = item.styleMode == SnapTextStyleMode.classicBar;
    final boxWidth = isClassicBar ? screenW : 290.0;

    final Widget textContent = switch (item.styleMode) {
      SnapTextStyleMode.classicBar => Container(
          width: screenW,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          color: Colors.black.withValues(alpha: 0.62),
          child: Text(
            item.text,
            textAlign: item.textAlign,
            style: TextStyle(
              color: item.color,
              fontSize: item.fontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      SnapTextStyleMode.roundedPill => Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(
            color: item.color == Colors.white
                ? const Color(0xFF5C169B)
                : item.color,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(color: Colors.black38, blurRadius: 10),
            ],
          ),
          child: Text(
            item.text,
            textAlign: item.textAlign,
            style: TextStyle(
              color: item.color == AppTheme.snapYellow ||
                      item.color == const Color(0xFF00E5FF)
                  ? Colors.black
                  : Colors.white,
              fontSize: item.fontSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      SnapTextStyleMode.shadow => Text(
          item.text,
          textAlign: item.textAlign,
          style: TextStyle(
            color: item.color,
            fontSize: item.fontSize,
            fontWeight: FontWeight.w800,
            shadows: const [
              Shadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 2)),
              Shadow(color: Colors.black87, blurRadius: 4),
            ],
          ),
        ),
    };

    return Positioned(
      left: isClassicBar ? 0 : item.offset.dx - (boxWidth / 2),
      top: item.offset.dy - 36,
      width: boxWidth,
      child: IgnorePointer(
        ignoring: !widget.interactive,
        child: GestureDetector(
          onTap: widget.onSelect,
          onDoubleTap: widget.onDoubleTapEdit,
          onScaleStart: (details) {
            widget.onSelect();
            widget.onDragStart();
            _startOffset = item.offset;
            _startFocalPoint = details.focalPoint;
            _startScale = item.scale;
            _startRotation = item.rotation;
          },
          onScaleUpdate: (details) {
            final delta = details.focalPoint - _startFocalPoint;
            widget.onDragGlobalUpdate(details.focalPoint);
            widget.onTransform(
              item.copyWith(
                offset: _startOffset + delta,
                scale: (_startScale * details.scale).clamp(0.5, 3.2),
                rotation: _startRotation + details.rotation,
              ),
            );
          },
          onScaleEnd: (_) => widget.onDragEnd(),
          child: Center(
            child: Transform.rotate(
              angle: isClassicBar ? 0.0 : item.rotation,
              child: Transform.scale(
                scale: isClassicBar ? 1.0 : item.scale,
                child: Container(
                  decoration: widget.isSelected
                      ? BoxDecoration(
                          border: Border.all(
                            color: AppTheme.snapYellow.withValues(alpha: 0.75),
                            width: 1.4,
                          ),
                          borderRadius: BorderRadius.circular(14),
                        )
                      : null,
                  child: textContent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InteractiveStickerWidget extends StatefulWidget {
  const _InteractiveStickerWidget({
    super.key,
    required this.sticker,
    required this.isSelected,
    required this.interactive,
    required this.onSelect,
    required this.onDragStart,
    required this.onDragGlobalUpdate,
    required this.onDragEnd,
    required this.onTransform,
    this.onTapToggleShape,
  });

  final StickerOverlayItem sticker;
  final bool isSelected;
  final bool interactive;
  final VoidCallback onSelect;
  final VoidCallback? onTapToggleShape;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragGlobalUpdate;
  final VoidCallback onDragEnd;
  final ValueChanged<StickerOverlayItem> onTransform;

  @override
  State<_InteractiveStickerWidget> createState() =>
      _InteractiveStickerWidgetState();
}

class _InteractiveStickerWidgetState extends State<_InteractiveStickerWidget> {
  late Offset _startOffset;
  late Offset _startFocalPoint;
  late double _startScale;
  late double _startRotation;

  @override
  Widget build(BuildContext context) {
    final s = widget.sticker;
    final boxSize = s.kind == StickerKind.photoOverlay ? 160.0 : 180.0;

    final Widget visual = switch (s.kind) {
      StickerKind.emoji => Text(
          s.content,
          style: const TextStyle(fontSize: 58),
        ),
      StickerKind.timeBadge => Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xE65C169B), Color(0xE68B3DFF)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white30),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.schedule_rounded,
                color: AppTheme.snapYellow,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(
                s.content,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      StickerKind.dateBadge => Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.snapYellow.withValues(alpha: 0.7)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.calendar_today_rounded,
                color: AppTheme.snapYellow,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                s.content,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      StickerKind.photoOverlay => Container(
          width: 144,
          height: 144,
          decoration: BoxDecoration(
            shape: s.isCircularPhoto ? BoxShape.circle : BoxShape.rectangle,
            borderRadius:
                s.isCircularPhoto ? null : BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14)],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(s.isCircularPhoto ? 90 : 17),
            child: Image.file(
              File(s.content),
              fit: BoxFit.cover,
            ),
          ),
        ),
    };

    return Positioned(
      left: s.offset.dx - (boxSize / 2),
      top: s.offset.dy - (boxSize / 2),
      width: boxSize,
      height: boxSize,
      child: IgnorePointer(
        ignoring: !widget.interactive,
        child: GestureDetector(
          onTap: () {
            widget.onSelect();
            widget.onTapToggleShape?.call();
          },
          onScaleStart: (details) {
            widget.onSelect();
            widget.onDragStart();
            _startOffset = s.offset;
            _startFocalPoint = details.focalPoint;
            _startScale = s.scale;
            _startRotation = s.rotation;
          },
          onScaleUpdate: (details) {
            final delta = details.focalPoint - _startFocalPoint;
            widget.onDragGlobalUpdate(details.focalPoint);
            widget.onTransform(
              s.copyWith(
                offset: _startOffset + delta,
                scale: (_startScale * details.scale).clamp(0.45, 3.2),
                rotation: _startRotation + details.rotation,
              ),
            );
          },
          onScaleEnd: (_) => widget.onDragEnd(),
          child: Center(
            child: Transform.rotate(
              angle: s.rotation,
              child: Transform.scale(
                scale: s.scale,
                child: visual,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleModeChip extends StatelessWidget {
  const _StyleModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.black : Colors.white70,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      selected: selected,
      selectedColor: AppTheme.snapYellow,
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      onSelected: (_) => onTap(),
    );
  }
}

class _MiniIconToggle extends StatelessWidget {
  const _MiniIconToggle({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      iconSize: 20,
      visualDensity: VisualDensity.compact,
      color: selected ? AppTheme.snapYellow : Colors.white54,
      icon: Icon(icon),
    );
  }
}

class _PreviewGlassButton extends StatelessWidget {
  const _PreviewGlassButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: AppTheme.glassDark,
            shape: const CircleBorder(
              side: BorderSide(color: AppTheme.glassBorder),
            ),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 46,
                height: 46,
                child: Icon(icon, color: iconColor, size: 23),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
