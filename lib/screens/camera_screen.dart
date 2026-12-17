import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:camerawesome/camerawesome_plugin.dart' show FlashMode;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import '../core/filter_presets.dart';
import '../models/ar_sticker_filter.dart';
import '../models/camera_filter.dart';
import '../models/captured_media.dart';
import '../services/ar_sticker_service.dart';
import '../services/device_control_service.dart';
import '../services/filter_engine.dart';
import '../services/media_storage_service.dart';
import '../services/memories_service.dart';
import '../services/music_service.dart';
import '../services/permission_service.dart';
import '../services/snap_camera_kit_engine.dart';
import '../services/sound_service.dart';
import '../widgets/ar_sticker_catalog_sheet.dart';
import '../widgets/capture_button.dart';
import '../widgets/filter_carousel.dart';
import '../widgets/filter_catalog_sheet.dart';
import '../widgets/permission_gate_view.dart';
import '../widgets/quick_settings_sheet.dart';
import '../widgets/top_controls_bar.dart';
import 'memories_screen.dart';
import 'preview_screen.dart';

/// Unified single-camera screen powered solely by Snap Camera Kit (`attachTo(viewStub)`).
///
/// - Never switches or closes camera hardware: toggling between **Snap AR Lenses**
///   and **200+ Color Filters** simply swaps the bottom carousel in 0ms and applies
///   color matrices live on the GPU over the same camera view (allowing AR Lenses
///   and Color Filters to even be layered together!).
class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    required this.filterEngine,
    required this.arStickerService,
    required this.snapCameraKitEngine,
    required this.soundService,
    required this.memoriesService,
    required this.musicService,
    required this.deviceControlService,
    required this.permissionService,
    required this.mediaStorageService,
  });

  final FilterEngine filterEngine;
  final ArStickerService arStickerService;
  final SnapCameraKitEngine snapCameraKitEngine;
  final SoundService soundService;
  final MemoriesService memoriesService;
  final MusicService musicService;
  final DeviceControlService deviceControlService;
  final PermissionService permissionService;
  final MediaStorageService mediaStorageService;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  bool _checkingPermissions = true;
  bool _hasPermissions = false;
  bool _isPermanentlyDenied = false;

  /// Controls which carousel is shown at bottom: Snap AR Lenses vs 200+ Color Filters.
  /// Both run seamlessly on the SAME single Snap Camera Kit camera!
  bool _showSnapArCarousel = true;

  /// Incremented only when user explicitly toggles Staging <-> Production token.
  int _snapViewInstanceKey = 0;
  bool _isReloadingToken = false;

  bool _flashEnabled = false;
  double _cameraFlipTurns = 0.0;
  double _currentZoom = 0.0;
  double _pinchBaseZoom = 0.0;
  bool _showZoomBadge = false;

  // Interactive placement for the active Animal / Accessory AR sticker.
  double _arStickerScale = 1.0;
  double _arStickerBaseScale = 1.0;
  double _arStickerOffsetX = 0.0;
  double _arStickerOffsetY = -0.04;

  bool _isCapturingPhoto = false;
  bool _showShutterFlash = false;
  bool _showFrontScreenFlash = false;
  bool _isRecordingVideo = false;
  bool _stoppingVideo = false;
  bool _preparingVideoAudio = false;

  Timer? _recordingTimer;
  Timer? _filterBannerTimer;
  Timer? _zoomBadgeTimer;
  Duration _recordingElapsed = Duration.zero;
  String? _activeFilterBanner;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.deviceControlService.setKeepScreenOn(true);
    _checkAndRequestPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    _filterBannerTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    widget.deviceControlService.setKeepScreenOn(false);
    widget.deviceControlService.restoreScreenBrightness();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.deviceControlService.setKeepScreenOn(true);
      if (!_hasPermissions) {
        _recheckPermissionsSilent();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      widget.deviceControlService.setKeepScreenOn(false);
    }
  }

  Future<void> _recheckPermissionsSilent() async {
    final granted = await widget.permissionService.hasCameraPermissions();
    if (mounted && granted) {
      setState(() {
        _hasPermissions = true;
        _isPermanentlyDenied = false;
        _checkingPermissions = false;
      });
    }
  }

  Future<void> _checkAndRequestPermissions() async {
    setState(() => _checkingPermissions = true);
    final result =
        await widget.permissionService.requestCameraAndMicPermissions();
    if (!mounted) return;
    setState(() {
      _hasPermissions = result.isGranted;
      _isPermanentlyDenied = result.isPermanentlyDenied;
      _checkingPermissions = false;
    });
  }

  /// Instant 0ms tab toggle between Snap AR Lenses & 200+ Color Filters
  /// without ever closing or reopening the camera!
  void _toggleCarouselTab() {
    if (_isRecordingVideo || _isCapturingPhoto) return;
    HapticFeedback.selectionClick();
    setState(() => _showSnapArCarousel = !_showSnapArCarousel);
    _showFilterNameBanner(
      _showSnapArCarousel ? 'عدسات سناب AR' : 'فلاتر الألوان (200+)',
    );
  }

  Future<void> _toggleSnapTokenEnvironment() async {
    if (_isRecordingVideo || _isCapturingPhoto || _isReloadingToken) return;
    HapticFeedback.selectionClick();
    setState(() => _isReloadingToken = true);
    widget.snapCameraKitEngine.toggleTokenEnvironment();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() {
      _snapViewInstanceKey++;
      _isReloadingToken = false;
    });
  }

  void _showFilterNameBanner(String name) {
    _filterBannerTimer?.cancel();
    setState(() => _activeFilterBanner = name);
    _filterBannerTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _activeFilterBanner = null);
      }
    });
  }

  void _triggerShutterFlash() {
    setState(() => _showShutterFlash = true);
    Future<void>.delayed(const Duration(milliseconds: 130), () {
      if (mounted) {
        setState(() => _showShutterFlash = false);
      }
    });
  }

  Future<T> _runWithFrontScreenFlash<T>(
    Future<T> Function() captureAction,
  ) async {
    await widget.deviceControlService.setMaxScreenBrightness();
    if (mounted) {
      setState(() => _showFrontScreenFlash = true);
    }
    await Future<void>.delayed(const Duration(milliseconds: 260));
    try {
      return await captureAction();
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (mounted) {
        setState(() => _showFrontScreenFlash = false);
      }
      await widget.deviceControlService.restoreScreenBrightness();
    }
  }

  void _showZoomIndicator(double linearZoom) {
    _zoomBadgeTimer?.cancel();
    setState(() {
      _currentZoom = linearZoom.clamp(0.0, 1.0);
      _showZoomBadge = true;
    });
    _zoomBadgeTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted && !_isRecordingVideo) {
        setState(() => _showZoomBadge = false);
      }
    });
  }

  void _applyZoom(double linearZoom) {
    final clamped = linearZoom.clamp(0.0, 1.0);
    _showZoomIndicator(clamped);
    widget.snapCameraKitEngine.setZoom(clamped);
  }

  void _startRecordingProgressTimer(VoidCallback onMaxDuration) {
    final startedAt = DateTime.now();
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      final elapsed = DateTime.now().difference(startedAt);
      setState(() => _recordingElapsed = elapsed);
      if (elapsed >= AppConstants.maxVideoDuration) {
        onMaxDuration();
      }
    });
  }

  void _resetRecordingState() {
    _recordingTimer?.cancel();
    _stoppingVideo = false;
    _preparingVideoAudio = false;
    if (mounted) {
      setState(() {
        _isRecordingVideo = false;
        _recordingElapsed = Duration.zero;
        _showZoomBadge = false;
      });
    }
  }

  Future<void> _handleFlipCamera() async {
    if (_isRecordingVideo) return;
    HapticFeedback.selectionClick();
    setState(() {
      _cameraFlipTurns += 0.5;
      _currentZoom = 0.0;
    });
    final nowFront = await widget.snapCameraKitEngine.switchCamera();
    if (!nowFront && _flashEnabled) {
      await widget.snapCameraKitEngine.setBackFlash(true);
    } else {
      await widget.snapCameraKitEngine.setBackFlash(false);
    }
  }

  Future<void> _handleToggleFlash() async {
    HapticFeedback.selectionClick();
    final next = !_flashEnabled;
    setState(() => _flashEnabled = next);
    if (!widget.snapCameraKitEngine.facingFront) {
      await widget.snapCameraKitEngine.setBackFlash(next);
    }
    _showFilterNameBanner(
      next
          ? (widget.snapCameraKitEngine.facingFront
              ? 'فلاش السيلفي مفعل'
              : 'الفلاش مفعل')
          : 'الفلاش مغلق',
    );
  }

  Future<void> _handleSnapLensSelected(CameraFilter lens) async {
    final ok = await widget.snapCameraKitEngine.selectLens(lens);
    if (!mounted) return;
    if (ok) {
      _showFilterNameBanner(lens.name);
    } else {
      _showToast('تعذر تطبيق العدسة حالياً، حاول مرة أخرى');
    }
  }

  Future<void> _handleColorFilterSelected(CameraFilter filter) async {
    final selected = await widget.filterEngine.selectFilter(filter.id);
    if (!mounted) return;

    if (selected == null) {
      final msg = widget.filterEngine.lastCloudMessage;
      if (msg != null) _showToast(msg);
      return;
    }

    final matrix = selected.id == FilterPresets.noneId ? null : selected.matrix;
    await widget.snapCameraKitEngine.setColorFilter(matrix);
    _showFilterNameBanner(selected.name);
  }

  Future<void> _handleArStickerSelected(ArStickerFilter item) async {
    final selected = await widget.arStickerService.selectSticker(item.id);
    if (!mounted) return;
    if (selected == null) {
      final msg = widget.arStickerService.lastMessage;
      if (msg != null) _showToast(msg);
      return;
    }

    setState(() {
      _arStickerScale = selected.defaultScale;
      _arStickerOffsetX = 0.0;
      _arStickerOffsetY = selected.offsetY;
    });

    if (widget.filterEngine.activeFilter.id == FilterPresets.noneId &&
        selected.beautyTint != null) {
      await widget.snapCameraKitEngine.setColorFilter(selected.beautyTint);
    }
    _showFilterNameBanner('${selected.emoji} ${selected.name}');
  }

  Future<void> _handleClearArSticker() async {
    widget.arStickerService.clearActiveSticker();
    if (widget.filterEngine.activeFilter.id == FilterPresets.noneId) {
      await widget.snapCameraKitEngine.setColorFilter(null);
    }
  }

  void _openArStickerCatalog() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ArStickerCatalogSheet(
        arStickerService: widget.arStickerService,
        onSelectSticker: _handleArStickerSelected,
        onClearSticker: _handleClearArSticker,
      ),
    );
  }

  Future<void> _handlePhotoCapture() async {
    if (_isCapturingPhoto || _isRecordingVideo || _preparingVideoAudio) return;
    setState(() => _isCapturingPhoto = true);

    final useSelfieFlash =
        _flashEnabled && widget.snapCameraKitEngine.facingFront;
    final activeSticker = widget.arStickerService.activeSticker;
    final stickerPath = (activeSticker != null &&
            activeSticker.isDownloaded &&
            activeSticker.localFilePath != null)
        ? activeSticker.localFilePath
        : null;

    try {
      String? path;
      if (useSelfieFlash) {
        path = await _runWithFrontScreenFlash(() async {
          unawaited(widget.soundService.playShutter());
          return widget.snapCameraKitEngine.takePhoto(
            stickerPath: stickerPath,
            stickerScale: _arStickerScale,
            stickerOffsetX: _arStickerOffsetX,
            stickerOffsetY: _arStickerOffsetY,
          );
        });
      } else {
        unawaited(widget.soundService.playShutter());
        _triggerShutterFlash();
        path = await widget.snapCameraKitEngine.takePhoto(
          stickerPath: stickerPath,
          stickerScale: _arStickerScale,
          stickerOffsetX: _arStickerOffsetX,
          stickerOffsetY: _arStickerOffsetY,
        );
      }

      if (!mounted) return;
      if (path != null && path.isNotEmpty) {
        await _openPreview(
          CapturedMedia(
            filePath: path,
            isVideo: false,
            capturedAt: DateTime.now(),
            filterName: activeSticker != null
                ? '${activeSticker.emoji} ${activeSticker.name}'
                : (_showSnapArCarousel
                    ? widget.snapCameraKitEngine.activeLens.name
                    : widget.filterEngine.activeFilter.name),
          ),
        );
      } else {
        _showToast('تعذر التقاط الصورة، تأكد من جاهزية الكاميرا');
      }
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  Future<void> _handleVideoStart() async {
    if (_isRecordingVideo || _isCapturingPhoto || _preparingVideoAudio) return;
    _preparingVideoAudio = true;

    await widget.soundService.playRecordStartAndWait();
    if (!mounted || !_preparingVideoAudio) return;
    _preparingVideoAudio = false;

    setState(() {
      _isRecordingVideo = true;
      _stoppingVideo = false;
      _recordingElapsed = Duration.zero;
    });

    final started = await widget.snapCameraKitEngine.startVideoRecording();
    if (!mounted) return;

    if (!started) {
      _resetRecordingState();
      _showToast('تعذر بدء تسجيل الفيديو');
      return;
    }

    _startRecordingProgressTimer(_handleVideoStop);
  }

  Future<void> _handleVideoStop() async {
    if (_preparingVideoAudio && !_isRecordingVideo) {
      _preparingVideoAudio = false;
      return;
    }
    if (!_isRecordingVideo || _stoppingVideo) return;
    _stoppingVideo = true;
    _recordingTimer?.cancel();

    final path = await widget.snapCameraKitEngine.stopVideoRecording();
    _resetRecordingState();
    unawaited(widget.soundService.playRecordStop());
    if (!mounted) return;

    if (path != null && path.isNotEmpty) {
      await _openPreview(
        CapturedMedia(
          filePath: path,
          isVideo: true,
          capturedAt: DateTime.now(),
          filterName: widget.snapCameraKitEngine.activeLens.name,
        ),
      );
    } else {
      _showToast('مدة الفيديو قصيرة جداً أو تعذر الحفظ');
    }
  }

  Future<void> _handleRefreshCurrentCatalog() async {
    if (_showSnapArCarousel) {
      await widget.snapCameraKitEngine.refreshLenses();
      if (!mounted) return;
      final count = widget.snapCameraKitEngine.lenses.length - 1;
      if (count > 0) {
        _showToast('تم تحميل $count عدسات من Snap Camera Kit');
      } else if (widget.snapCameraKitEngine.lastError != null) {
        _showToast(widget.snapCameraKitEngine.lastError!);
      } else {
        _showToast('جاري مزامنة عدسات سناب...');
      }
    } else {
      await widget.filterEngine.refreshCloudFilters();
      if (!mounted) return;
      final msg = widget.filterEngine.lastCloudMessage;
      if (msg != null) _showToast(msg);
    }
  }

  Future<void> _pickPhotoFromGallery() async {
    if (_isRecordingVideo || _isCapturingPhoto || _preparingVideoAudio) return;
    HapticFeedback.selectionClick();
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;

      await _openPreview(
        CapturedMedia(
          filePath: picked.path,
          isVideo: false,
          capturedAt: DateTime.now(),
          isTemporary: false,
        ),
      );
    } catch (_) {
      if (mounted) {
        _showToast('تعذر فتح معرض الصور');
      }
    }
  }

  Future<void> _openMemoriesAlbum() async {
    if (_isRecordingVideo || _isCapturingPhoto || _preparingVideoAudio) return;
    HapticFeedback.selectionClick();
    await widget.deviceControlService.setKeepScreenOn(false);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoriesScreen(
          memoriesService: widget.memoriesService,
          storageService: widget.mediaStorageService,
          filterEngine: widget.filterEngine,
          soundService: widget.soundService,
          musicService: widget.musicService,
        ),
      ),
    );
    if (mounted) {
      await widget.deviceControlService.setKeepScreenOn(true);
    }
  }

  Future<void> _openPreview(CapturedMedia media) async {
    await widget.deviceControlService.setKeepScreenOn(false);
    if (!mounted) return;
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => PreviewScreen(
          media: media,
          storageService: widget.mediaStorageService,
          filterEngine: widget.filterEngine,
          soundService: widget.soundService,
          memoriesService: widget.memoriesService,
          musicService: widget.musicService,
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );

    if (mounted) {
      await widget.deviceControlService.setKeepScreenOn(true);
    }
  }

  void _openFilterCatalog() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FilterCatalogSheet(
        filterEngine: widget.filterEngine,
        activeFilterId: widget.filterEngine.activeFilter.id,
        onSelectFilter: _handleColorFilterSelected,
      ),
    );
  }

  void _openQuickSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: QuickSettingsSheet(filterEngine: widget.filterEngine),
      ),
    );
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
    if (_checkingPermissions) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(color: AppTheme.snapYellow),
        ),
      );
    }

    if (!_hasPermissions) {
      return PermissionGateView(
        isPermanentlyDenied: _isPermanentlyDenied,
        onRequestPermissions: _checkAndRequestPermissions,
        onOpenSettings: () => widget.permissionService.openSettings(),
      );
    }

    final progress = AppConstants.maxVideoDuration.inMilliseconds > 0
        ? _recordingElapsed.inMilliseconds /
            AppConstants.maxVideoDuration.inMilliseconds
        : 0.0;

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedBuilder(
        animation: Listenable.merge([
          widget.snapCameraKitEngine,
          widget.filterEngine,
          widget.arStickerService,
          widget.soundService,
        ]),
        builder: (context, _) {
          final snapEngine = widget.snapCameraKitEngine;
          final activeSticker = widget.arStickerService.activeSticker;
          final screenSize = MediaQuery.of(context).size;

          return Stack(
            fit: StackFit.expand,
            children: [
              // Single unified Snap Camera Kit live camera (Hybrid Composition + official attachTo(viewStub))
              if (_isReloadingToken)
                const Center(
                  child: CircularProgressIndicator(color: AppTheme.snapYellow),
                )
              else
                SnapCameraKitView(
                  key: ValueKey('snap_unified_$_snapViewInstanceKey'),
                  lensGroupId: snapEngine.lensGroupId,
                  facingFront: snapEngine.facingFront,
                  useProductionToken: snapEngine.useProductionToken,
                ),

              // Double-tap to flip camera + Pinch-to-Zoom gesture surface
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: _handleFlipCamera,
                onScaleStart: (_) => _pinchBaseZoom = _currentZoom,
                onScaleUpdate: (details) {
                  if (details.pointerCount >= 2) {
                    final nextZoom =
                        _pinchBaseZoom + ((details.scale - 1.0) * 0.55);
                    _applyZoom(nextZoom);
                  }
                },
                child: const SizedBox.expand(),
              ),

              // Live interactive Animal / Accessory AR Sticker Overlay (drag & pinch to align on face)
              if (activeSticker != null &&
                  activeSticker.isDownloaded &&
                  activeSticker.localFilePath != null)
                Builder(
                  builder: (_) {
                    final drawSize =
                        screenSize.width * 0.78 * _arStickerScale.clamp(0.45, 2.2);
                    final cx = (screenSize.width * 0.5) +
                        (_arStickerOffsetX * screenSize.width);
                    final cy = (screenSize.height * 0.44) +
                        (_arStickerOffsetY * screenSize.height);
                    return Positioned(
                      left: cx - drawSize / 2,
                      top: cy - drawSize / 2,
                      width: drawSize,
                      height: drawSize,
                      child: GestureDetector(
                        onScaleStart: (_) =>
                            _arStickerBaseScale = _arStickerScale,
                        onScaleUpdate: (details) {
                          setState(() {
                            if (details.pointerCount >= 2) {
                              _arStickerScale =
                                  (_arStickerBaseScale * details.scale)
                                      .clamp(0.45, 2.2);
                            }
                            _arStickerOffsetX = (_arStickerOffsetX +
                                    details.focalPointDelta.dx /
                                        screenSize.width)
                                .clamp(-0.35, 0.35);
                            _arStickerOffsetY = (_arStickerOffsetY +
                                    details.focalPointDelta.dy /
                                        screenSize.height)
                                .clamp(-0.35, 0.35);
                          });
                        },
                        child: Image.file(
                          File(activeSticker.localFilePath!),
                          fit: BoxFit.contain,
                        ),
                      ),
                    );
                  },
                ),

              ..._buildVignettes(),

              // Top Controls Bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: TopControlsBar(
                  flashMode: _flashEnabled ? FlashMode.on : FlashMode.none,
                  isRecording: _isRecordingVideo,
                  recordingElapsed: _recordingElapsed,
                  isRefreshingCloud: _showSnapArCarousel
                      ? snapEngine.isLoadingLenses
                      : widget.filterEngine.isRefreshingCloud,
                  isSnapArMode: _showSnapArCarousel,
                  soundEnabled: widget.soundService.soundEnabled,
                  cameraFlipTurns: _cameraFlipTurns,
                  onToggleEngineMode: _toggleCarouselTab,
                  onToggleSound: widget.soundService.toggleSoundEnabled,
                  onSwitchCamera: _handleFlipCamera,
                  onCycleFlash: _handleToggleFlash,
                  onRefreshCloud: _handleRefreshCurrentCatalog,
                  onOpenSettings: _openQuickSettings,
                ),
              ),

              // Live Diagnostic HUD bar (Session state • Lenses count • Staging/Production toggle)
              if (!_isRecordingVideo)
                Positioned(
                  top: 96,
                  left: 14,
                  right: 14,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: snapEngine.lastError != null
                                ? Colors.amberAccent
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: snapEngine.lastError != null
                                    ? Colors.amberAccent
                                    : (snapEngine.isReady
                                        ? const Color(0xFF22C55E)
                                        : AppTheme.snapYellow),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${snapEngine.sessionState}  •  ${snapEngine.lensesState}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _toggleSnapTokenEnvironment,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: snapEngine.useProductionToken
                                      ? const Color(0xFF16A34A)
                                      : AppTheme.snapYellow,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  snapEngine.tokenMode,
                                  style: TextStyle(
                                    color: snapEngine.useProductionToken
                                        ? Colors.white
                                        : Colors.black,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (snapEngine.lastError != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.82),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.amberAccent.withValues(alpha: 0.8),
                            ),
                          ),
                          child: Text(
                            snapEngine.lastError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              _buildZoomBadge(),
              _buildCenterBanner(),

              // Bottom Carousels (Snap AR Lenses OR 200+ Color Filters) + Capture Row
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedOpacity(
                          opacity: _isRecordingVideo ? 0.0 : 1.0,
                          duration: const Duration(milliseconds: 180),
                          child: IgnorePointer(
                            ignoring: _isRecordingVideo,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      GestureDetector(
                                        onTap: _openArStickerCatalog,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 13,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: activeSticker != null
                                                ? AppTheme.snapYellow
                                                    .withValues(alpha: 0.92)
                                                : Colors.black
                                                    .withValues(alpha: 0.58),
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            border: Border.all(
                                              color: activeSticker != null
                                                  ? AppTheme.snapYellow
                                                  : Colors.white24,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                activeSticker?.emoji ?? '🦊',
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                ),
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                activeSticker != null
                                                    ? activeSticker.name
                                                    : 'الحيوانات (${widget.arStickerService.stickers.length})',
                                                style: TextStyle(
                                                  color: activeSticker != null
                                                      ? Colors.black
                                                      : Colors.white,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              if (activeSticker != null) ...[
                                                const SizedBox(width: 5),
                                                GestureDetector(
                                                  onTap: _handleClearArSticker,
                                                  child: const Icon(
                                                    Icons.close_rounded,
                                                    size: 14,
                                                    color: Colors.black87,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!_showSnapArCarousel) ...[
                                        const SizedBox(width: 8),
                                        GestureDetector(
                                          onTap: _openFilterCatalog,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.black
                                                  .withValues(alpha: 0.58),
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              border: Border.all(
                                                color: Colors.white24,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.grid_view_rounded,
                                                  color: AppTheme.snapYellow,
                                                  size: 14,
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  'كل الفلاتر (${widget.filterEngine.filters.length})',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                FilterCarousel(
                                  filters: _showSnapArCarousel
                                      ? snapEngine.lenses
                                      : widget.filterEngine.filters,
                                  activeFilterId: _showSnapArCarousel
                                      ? snapEngine.activeLensId
                                      : widget.filterEngine.activeFilter.id,
                                  onSelectFilter: _showSnapArCarousel
                                      ? _handleSnapLensSelected
                                      : _handleColorFilterSelected,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildCaptureControlsRow(
                          progress: progress,
                          onPhotoTap: _handlePhotoCapture,
                          onVideoStart: _handleVideoStart,
                          onVideoStop: _handleVideoStop,
                          onZoomDragUpdate: _applyZoom,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              _buildShutterFlash(),
              _buildFrontScreenFlashOverlay(),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCaptureControlsRow({
    required double progress,
    required VoidCallback onPhotoTap,
    required VoidCallback onVideoStart,
    required VoidCallback onVideoStop,
    required ValueChanged<double> onZoomDragUpdate,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          AnimatedOpacity(
            opacity: _isRecordingVideo ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: IgnorePointer(
              ignoring: _isRecordingVideo,
              child: Tooltip(
                message: 'تعديل صورة من المعرض',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Material(
                      color: AppTheme.glassDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(
                          color: AppTheme.glassBorder,
                          width: 1.2,
                        ),
                      ),
                      child: InkWell(
                        onTap: _pickPhotoFromGallery,
                        borderRadius: BorderRadius.circular(16),
                        child: const SizedBox(
                          width: 50,
                          height: 50,
                          child: Icon(
                            Icons.photo_library_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          CaptureButton(
            isRecording: _isRecordingVideo,
            recordingProgress: progress,
            isBusy: _isCapturingPhoto,
            onPhotoTap: onPhotoTap,
            onVideoStart: onVideoStart,
            onVideoStop: onVideoStop,
            onZoomDragUpdate: onZoomDragUpdate,
          ),
          AnimatedOpacity(
            opacity: _isRecordingVideo ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: IgnorePointer(
              ignoring: _isRecordingVideo,
              child: Tooltip(
                message: 'ذكرياتي المحفوظة',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Material(
                      color: AppTheme.glassDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(
                          color: AppTheme.glassBorder,
                          width: 1.2,
                        ),
                      ),
                      child: InkWell(
                        onTap: _openMemoriesAlbum,
                        borderRadius: BorderRadius.circular(16),
                        child: const SizedBox(
                          width: 50,
                          height: 50,
                          child: Icon(
                            Icons.collections_bookmark_rounded,
                            color: AppTheme.snapYellow,
                            size: 23,
                          ),
                        ),
                      ),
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

  List<Widget> _buildVignettes() {
    return [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: 115,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.48),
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
        height: 245,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.68),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ),
    ];
  }

  Widget _buildZoomBadge() {
    final zoomDisplay = (1.0 + (_currentZoom * 4.0)).toStringAsFixed(1);
    return Positioned(
      bottom: 222,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: AnimatedOpacity(
            opacity: _showZoomBadge ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppTheme.snapYellow.withValues(alpha: 0.65),
                ),
              ),
              child: Text(
                '${zoomDisplay}x',
                style: const TextStyle(
                  color: AppTheme.snapYellow,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenterBanner() {
    return Center(
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _activeFilterBanner != null ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white24),
            ),
            child: Text(
              _activeFilterBanner ?? '',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShutterFlash() {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _showShutterFlash ? 0.45 : 0.0,
        duration: const Duration(milliseconds: 120),
        child: const ColoredBox(color: Colors.white),
      ),
    );
  }

  Widget _buildFrontScreenFlashOverlay() {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _showFrontScreenFlash ? 0.96 : 0.0,
        duration: const Duration(milliseconds: 90),
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 1.15,
              colors: [
                Color(0xFFFFFFFF),
                Color(0xFFFFFBF2),
              ],
            ),
          ),
          child: SizedBox.expand(),
        ),
      ),
    );
  }
}
