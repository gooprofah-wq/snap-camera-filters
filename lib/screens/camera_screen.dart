import 'dart:async';
import 'dart:ui';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import '../models/camera_filter.dart';
import '../models/captured_media.dart';
import '../services/device_control_service.dart';
import '../services/filter_engine.dart';
import '../services/media_storage_service.dart';
import '../services/memories_service.dart';
import '../services/music_service.dart';
import '../services/permission_service.dart';
import '../services/snap_camera_kit_engine.dart';
import '../services/sound_service.dart';
import '../widgets/capture_button.dart';
import '../widgets/filter_carousel.dart';
import '../widgets/filter_catalog_sheet.dart';
import '../widgets/permission_gate_view.dart';
import '../widgets/quick_settings_sheet.dart';
import '../widgets/top_controls_bar.dart';
import 'memories_screen.dart';
import 'preview_screen.dart';

/// Full-screen Snapchat-like Android camera supporting:
/// 1. Native Snap Camera Kit AR Lenses via `AndroidView` + `MethodChannel` (default).
/// 2. Hybrid offline + cloud color filters via `camerawesome` (one-tap mode toggle).
///
/// Includes zero-conflict sound effects, tactile haptics, double-tap camera flip
/// with rotation animation, pinch & drag-to-zoom, and Front Screen Flash.
class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    required this.filterEngine,
    required this.snapCameraKitEngine,
    required this.soundService,
    required this.memoriesService,
    required this.musicService,
    required this.deviceControlService,
    required this.permissionService,
    required this.mediaStorageService,
  });

  final FilterEngine filterEngine;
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

  /// Defaults to real Snap Camera Kit AR Lenses mode.
  bool _useSnapCameraKit = true;

  /// True during the 350ms hardware release handoff between CameraAwesome and Snap Camera Kit.
  bool _isSwitchingCameraEngine = false;

  /// Flash state for Snap Camera Kit mode (powers Front Screen Flash).
  bool _snapFlashEnabled = false;

  /// Accumulated turns for smooth 180° flip icon rotation.
  double _cameraFlipTurns = 0.0;

  /// Active normalized linear zoom (`0.0` .. `1.0`) and pinch base.
  double _currentZoom = 0.0;
  double _pinchBaseZoom = 0.0;
  bool _showZoomBadge = false;

  CameraState? _latestCameraState;
  String? _lastAppliedFilterId;

  bool _isCapturingPhoto = false;
  bool _showShutterFlash = false;
  bool _showFrontScreenFlash = false;
  bool _pendingVideoStart = false;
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

  /// Counter incremented to force recreating SnapCameraKitView when toggling Staging <-> Production.
  int _snapViewInstanceKey = 0;

  Future<void> _toggleSnapTokenEnvironment() async {
    if (_isRecordingVideo || _isCapturingPhoto || _isSwitchingCameraEngine) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _isSwitchingCameraEngine = true);
    widget.snapCameraKitEngine.toggleTokenEnvironment();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() {
      _snapViewInstanceKey++;
      _isSwitchingCameraEngine = false;
    });
  }

  Future<void> _toggleEngineMode() async {
    if (_isRecordingVideo ||
        _isCapturingPhoto ||
        _preparingVideoAudio ||
        _isSwitchingCameraEngine) {
      return;
    }
    HapticFeedback.selectionClick();
    final targetSnapMode = !_useSnapCameraKit;

    // 1. Unmount active camera widget completely and stop CameraAwesome if active.
    setState(() {
      _isSwitchingCameraEngine = true;
      _latestCameraState = null;
      _lastAppliedFilterId = null;
      _currentZoom = 0.0;
      _showZoomBadge = false;
    });

    if (targetSnapMode) {
      try {
        await CamerawesomePlugin.stop();
      } catch (_) {}
      widget.snapCameraKitEngine.resetBeforeMount();
    }

    // 2. Wait 350ms so Android CameraX hardware sensor is 100% released before mounting the next engine.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    setState(() {
      _useSnapCameraKit = targetSnapMode;
      _isSwitchingCameraEngine = false;
    });
    _showFilterNameBanner(
      _useSnapCameraKit ? 'عدسات سناب AR' : 'فلاتر الألوان',
    );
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

  /// Temporarily boosts window brightness and lights a luminous white screen
  /// overlay for Front Screen Flash (Selfie Flash), executes [captureAction],
  /// then restores the user's normal screen brightness immediately.
  Future<T> _runWithFrontScreenFlash<T>(Future<T> Function() captureAction) async {
    await widget.deviceControlService.setMaxScreenBrightness();
    if (mounted) {
      setState(() => _showFrontScreenFlash = true);
    }
    // Brief pause so the bright white screen genuinely illuminates the face.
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

  void _applyZoom(double linearZoom, {CameraState? colorCameraState}) {
    final clamped = linearZoom.clamp(0.0, 1.0);
    _showZoomIndicator(clamped);
    if (_useSnapCameraKit) {
      widget.snapCameraKitEngine.setZoom(clamped);
    } else {
      colorCameraState?.sensorConfig.setZoom(clamped);
    }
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
    _pendingVideoStart = false;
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

  // ---------------------------------------------------------------------------
  // Snap Camera Kit AR Mode Actions
  // ---------------------------------------------------------------------------

  Future<void> _handleSnapFlipCamera() async {
    if (_isRecordingVideo) return;
    HapticFeedback.selectionClick();
    setState(() {
      _cameraFlipTurns += 0.5;
      _currentZoom = 0.0;
    });
    await widget.snapCameraKitEngine.switchCamera();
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

  Future<void> _handleSnapPhotoCapture() async {
    if (_isCapturingPhoto || _isRecordingVideo || _preparingVideoAudio) return;
    setState(() => _isCapturingPhoto = true);

    final useSelfieFlash =
        _snapFlashEnabled && widget.snapCameraKitEngine.facingFront;

    try {
      String? path;
      if (useSelfieFlash) {
        path = await _runWithFrontScreenFlash(() async {
          unawaited(widget.soundService.playShutter());
          return widget.snapCameraKitEngine.takePhoto();
        });
      } else {
        unawaited(widget.soundService.playShutter());
        _triggerShutterFlash();
        path = await widget.snapCameraKitEngine.takePhoto();
      }

      if (!mounted) return;
      if (path != null && path.isNotEmpty) {
        await _openPreview(
          CapturedMedia(
            filePath: path,
            isVideo: false,
            capturedAt: DateTime.now(),
            filterName: widget.snapCameraKitEngine.activeLens.name,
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

  Future<void> _handleSnapVideoStart() async {
    if (_isRecordingVideo || _isCapturingPhoto || _preparingVideoAudio) return;
    _preparingVideoAudio = true;

    // Play start chime and wait 150ms BEFORE opening microphone so chime
    // never enters the recorded video audio track.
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

    _startRecordingProgressTimer(_handleSnapVideoStop);
  }

  Future<void> _handleSnapVideoStop() async {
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

  Future<void> _handleSnapRefreshLenses() async {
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
  }

  // ---------------------------------------------------------------------------
  // Color Filters Mode (CameraAwesome) Actions
  // ---------------------------------------------------------------------------

  bool _isFrontSensor(CameraState state) {
    final sensors = state.sensorConfig.sensors;
    return sensors.isNotEmpty &&
        sensors.first.position == SensorPosition.front;
  }

  Future<void> _handleColorFlipCamera(CameraState state) async {
    if (_isRecordingVideo) return;
    HapticFeedback.selectionClick();
    setState(() {
      _cameraFlipTurns += 0.5;
      _currentZoom = 0.0;
    });
    await state.switchCameraSensor(aspectRatio: CameraAspectRatios.ratio_16_9);
  }

  void _syncActiveFilter(CameraState state) {
    if (state is PreparingCameraState ||
        state is VideoRecordingCameraState ||
        state is VideoCameraState) {
      return;
    }

    final active = widget.filterEngine.activeFilter;
    if (_lastAppliedFilterId == active.id) return;

    _lastAppliedFilterId = active.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      state.setFilter(widget.filterEngine.activeAwesomeFilter);
    });
  }

  Future<void> _handleColorFilterSelected(
    CameraState state,
    CameraFilter filter,
  ) async {
    final selected = await widget.filterEngine.selectFilter(filter.id);
    if (!mounted) return;

    if (selected == null) {
      final msg = widget.filterEngine.lastCloudMessage;
      if (msg != null) _showToast(msg);
      return;
    }

    _lastAppliedFilterId = selected.id;
    await state.setFilter(widget.filterEngine.activeAwesomeFilter);
    _showFilterNameBanner(selected.name);
  }

  Future<void> _handleColorPhotoCapture(CameraState state) async {
    if (_isCapturingPhoto || _isRecordingVideo || _preparingVideoAudio) return;

    if (state is! PhotoCameraState) {
      state.setState(CaptureMode.photo);
      return;
    }

    setState(() => _isCapturingPhoto = true);

    final useSelfieFlash = _isFrontSensor(state) &&
        state.sensorConfig.flashMode != FlashMode.none;

    Future<void> executeTakePhoto() async {
      await state.takePhoto(
        onPhoto: (request) {
          final path = _extractFilePath(request);
          if (path != null && mounted) {
            _openPreview(
              CapturedMedia(
                filePath: path,
                isVideo: false,
                capturedAt: DateTime.now(),
                filterName: widget.filterEngine.activeFilter.name,
              ),
            );
          }
        },
        onPhotoFailed: (_) {
          if (mounted) _showToast('تعذر التقاط الصورة، حاول مرة أخرى');
        },
      );
    }

    try {
      if (useSelfieFlash) {
        await _runWithFrontScreenFlash(() async {
          unawaited(widget.soundService.playShutter());
          await executeTakePhoto();
        });
      } else {
        unawaited(widget.soundService.playShutter());
        _triggerShutterFlash();
        await executeTakePhoto();
      }
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  Future<void> _handleColorVideoStartRequest(CameraState state) async {
    if (_isRecordingVideo || _isCapturingPhoto || _preparingVideoAudio) return;
    _preparingVideoAudio = true;

    // Play start chime and wait 150ms BEFORE starting mic recording.
    await widget.soundService.playRecordStartAndWait();
    if (!mounted || !_preparingVideoAudio) return;
    _preparingVideoAudio = false;

    final current = _latestCameraState ?? state;
    if (current is VideoCameraState) {
      await _beginColorVideoRecording(current);
    } else if (current is PhotoCameraState) {
      _pendingVideoStart = true;
      current.setState(CaptureMode.video);
    }
  }

  Future<void> _beginColorVideoRecording(VideoCameraState state) async {
    if (_isRecordingVideo) return;
    _pendingVideoStart = false;

    setState(() {
      _isRecordingVideo = true;
      _stoppingVideo = false;
      _recordingElapsed = Duration.zero;
    });

    _startRecordingProgressTimer(
      () => _handleColorVideoStopRequest(_latestCameraState),
    );

    try {
      await state.startRecording();
    } catch (_) {
      _resetRecordingState();
      if (mounted) {
        _showToast('تعذر بدء تسجيل الفيديو');
      }
    }
  }

  Future<void> _handleColorVideoStopRequest(CameraState? state) async {
    if (_preparingVideoAudio && !_isRecordingVideo) {
      _preparingVideoAudio = false;
      return;
    }
    if (_pendingVideoStart && !_isRecordingVideo) {
      _pendingVideoStart = false;
      if (state is VideoCameraState) {
        state.setState(CaptureMode.photo);
      }
      return;
    }

    if (!_isRecordingVideo || _stoppingVideo) return;
    _stoppingVideo = true;
    _recordingTimer?.cancel();

    final current = state ?? _latestCameraState;
    if (current is VideoRecordingCameraState) {
      try {
        await current.stopRecording(
          onVideo: (request) {
            final path = _extractFilePath(request);
            _resetRecordingState();
            unawaited(widget.soundService.playRecordStop());
            if (path != null && mounted) {
              _openPreview(
                CapturedMedia(
                  filePath: path,
                  isVideo: true,
                  capturedAt: DateTime.now(),
                  filterName: widget.filterEngine.activeFilter.name,
                ),
              );
            }
          },
          onVideoFailed: (_) {
            _resetRecordingState();
            if (mounted) _showToast('تعذر حفظ الفيديو المسجل');
          },
        );
      } catch (_) {
        _resetRecordingState();
      }
    } else {
      _resetRecordingState();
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

    if (!mounted) return;
    await widget.deviceControlService.setKeepScreenOn(true);
    if (!_useSnapCameraKit) {
      final current = _latestCameraState;
      if (current is VideoCameraState) {
        current.setState(CaptureMode.photo);
      }
      _lastAppliedFilterId = null;
    }
  }

  String? _extractFilePath(CaptureRequest request) {
    return request.when(
      single: (single) => single.file?.path,
      multiple: (multiple) => multiple.fileBySensor.values.first?.path,
    );
  }

  Future<void> _handleRefreshCloud() async {
    await widget.filterEngine.refreshCloudFilters();
    if (!mounted) return;
    final msg = widget.filterEngine.lastCloudMessage;
    if (msg != null) _showToast(msg);
  }

  void _openFilterCatalog(CameraState cameraState) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FilterCatalogSheet(
        filterEngine: widget.filterEngine,
        activeFilterId: widget.filterEngine.activeFilter.id,
        onSelectFilter: (filter) =>
            _handleColorFilterSelected(cameraState, filter),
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

    return Scaffold(
      backgroundColor: Colors.black,
      body: _isSwitchingCameraEngine
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppTheme.snapYellow),
                  SizedBox(height: 14),
                  Text(
                    'جاري تبديل محرك الكاميرا...',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                ],
              ),
            )
          : _useSnapCameraKit
              ? _buildSnapCameraKitView()
              : _buildColorFiltersCameraView(),
    );
  }

  Widget _buildSnapCameraKitView() {
    final progress = AppConstants.maxVideoDuration.inMilliseconds > 0
        ? _recordingElapsed.inMilliseconds /
            AppConstants.maxVideoDuration.inMilliseconds
        : 0.0;

    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.snapCameraKitEngine,
        widget.soundService,
      ]),
      builder: (context, _) {
        final engine = widget.snapCameraKitEngine;

        return Stack(
          fit: StackFit.expand,
          children: [
            // Native Snap Camera Kit live AR preview (Hybrid Composition + TextureView)
            SnapCameraKitView(
              key: ValueKey('snap_ck_$_snapViewInstanceKey'),
              lensGroupId: engine.lensGroupId,
              facingFront: engine.facingFront,
              useProductionToken: engine.useProductionToken,
            ),

            // Double-tap to flip camera + Pinch-to-Zoom gesture surface
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: _handleSnapFlipCamera,
              onScaleStart: (_) => _pinchBaseZoom = _currentZoom,
              onScaleUpdate: (details) {
                if (details.pointerCount >= 2) {
                  final nextZoom = _pinchBaseZoom + ((details.scale - 1.0) * 0.55);
                  _applyZoom(nextZoom);
                }
              },
              child: const SizedBox.expand(),
            ),

            ..._buildVignettes(),

            // Floating Top Controls Bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: TopControlsBar(
                flashMode: _snapFlashEnabled ? FlashMode.on : FlashMode.none,
                isRecording: _isRecordingVideo,
                recordingElapsed: _recordingElapsed,
                isRefreshingCloud: engine.isLoadingLenses,
                isSnapArMode: true,
                soundEnabled: widget.soundService.soundEnabled,
                cameraFlipTurns: _cameraFlipTurns,
                onToggleEngineMode: _toggleEngineMode,
                onToggleSound: widget.soundService.toggleSoundEnabled,
                onSwitchCamera: _handleSnapFlipCamera,
                onCycleFlash: () {
                  HapticFeedback.selectionClick();
                  setState(() => _snapFlashEnabled = !_snapFlashEnabled);
                  _showFilterNameBanner(
                    _snapFlashEnabled ? 'فلاش السيلفي مفعل' : 'الفلاش مغلق',
                  );
                },
                onRefreshCloud: _handleSnapRefreshLenses,
                onOpenSettings: _openQuickSettings,
              ),
            ),

            // Live transparent Snap Camera Kit Diagnostic HUD (Session / Lenses / Token Mode)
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
                          color: engine.lastError != null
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
                              color: engine.lastError != null
                                  ? Colors.amberAccent
                                  : (engine.isReady
                                      ? const Color(0xFF22C55E)
                                      : AppTheme.snapYellow),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${engine.sessionState}  •  ${engine.lensesState}',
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
                                color: engine.useProductionToken
                                    ? const Color(0xFF16A34A)
                                    : AppTheme.snapYellow,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                engine.tokenMode,
                                style: TextStyle(
                                  color: engine.useProductionToken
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
                    if (engine.lastError != null) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.amberAccent.withValues(alpha: 0.8),
                          ),
                        ),
                        child: Text(
                          engine.lastError!,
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

            // Bottom Snap Lenses Carousel + Capture Button (supports drag-to-zoom)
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
                          child: FilterCarousel(
                            filters: engine.lenses,
                            activeFilterId: engine.activeLensId,
                            onSelectFilter: _handleSnapLensSelected,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildCaptureControlsRow(
                        progress: progress,
                        onPhotoTap: _handleSnapPhotoCapture,
                        onVideoStart: _handleSnapVideoStart,
                        onVideoStop: _handleSnapVideoStop,
                        onZoomDragUpdate: (z) => _applyZoom(z),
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
    );
  }

  Widget _buildColorFiltersCameraView() {
    return CameraAwesomeBuilder.custom(
      previewFit: CameraPreviewFit.cover,
      sensorConfig: SensorConfig.single(
        sensor: Sensor.position(SensorPosition.back),
        flashMode: FlashMode.none,
        aspectRatio: CameraAspectRatios.ratio_16_9,
      ),
      saveConfig: SaveConfig.photoAndVideo(
        initialCaptureMode: CaptureMode.photo,
        mirrorFrontCamera: true,
        photoPathBuilder: (sensors) =>
            widget.mediaStorageService.buildTempCaptureRequest(
              sensors: sensors,
              isVideo: false,
            ),
        videoPathBuilder: (sensors) =>
            widget.mediaStorageService.buildTempCaptureRequest(
              sensors: sensors,
              isVideo: true,
            ),
      ),
      filter: widget.filterEngine.activeAwesomeFilter,
      progressIndicator: const Center(
        child: CircularProgressIndicator(color: AppTheme.snapYellow),
      ),
      builder: (cameraState, preview) {
        _latestCameraState = cameraState;

        if (_pendingVideoStart && cameraState is VideoCameraState) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pendingVideoStart) {
              _beginColorVideoRecording(cameraState);
            }
          });
        }

        _syncActiveFilter(cameraState);

        return _buildColorCameraOverlay(cameraState);
      },
    );
  }

  Widget _buildColorCameraOverlay(CameraState cameraState) {
    final progress = AppConstants.maxVideoDuration.inMilliseconds > 0
        ? _recordingElapsed.inMilliseconds /
            AppConstants.maxVideoDuration.inMilliseconds
        : 0.0;

    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.filterEngine,
        widget.soundService,
      ]),
      builder: (context, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            // Double-tap to flip camera + Pinch-to-Zoom
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: () => _handleColorFlipCamera(cameraState),
              onScaleStart: (_) => _pinchBaseZoom = _currentZoom,
              onScaleUpdate: (details) {
                if (details.pointerCount >= 2) {
                  final nextZoom = _pinchBaseZoom + ((details.scale - 1.0) * 0.55);
                  _applyZoom(nextZoom, colorCameraState: cameraState);
                }
              },
              child: const SizedBox.expand(),
            ),

            ..._buildVignettes(),

            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: StreamBuilder<SensorConfig>(
                stream: cameraState.sensorConfig$,
                initialData: cameraState.sensorConfig,
                builder: (context, sensorSnap) {
                  final sensorConfig =
                      sensorSnap.data ?? cameraState.sensorConfig;
                  return StreamBuilder<FlashMode>(
                    stream: sensorConfig.flashMode$,
                    initialData: sensorConfig.flashMode,
                    builder: (context, flashSnap) {
                      return TopControlsBar(
                        flashMode: flashSnap.data ?? FlashMode.none,
                        isRecording: _isRecordingVideo,
                        recordingElapsed: _recordingElapsed,
                        isRefreshingCloud:
                            widget.filterEngine.isRefreshingCloud,
                        isSnapArMode: false,
                        soundEnabled: widget.soundService.soundEnabled,
                        cameraFlipTurns: _cameraFlipTurns,
                        onToggleEngineMode: _toggleEngineMode,
                        onToggleSound: widget.soundService.toggleSoundEnabled,
                        onSwitchCamera: () =>
                            _handleColorFlipCamera(cameraState),
                        onCycleFlash: () {
                          HapticFeedback.selectionClick();
                          sensorConfig.switchCameraFlash();
                        },
                        onRefreshCloud: _handleRefreshCloud,
                        onOpenSettings: _openQuickSettings,
                      );
                    },
                  );
                },
              ),
            ),

            _buildZoomBadge(),
            _buildCenterBanner(),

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
                              GestureDetector(
                                onTap: () => _openFilterCatalog(cameraState),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(18),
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
                                      const SizedBox(width: 6),
                                      Text(
                                        'تصفح وبحث الفلاتر (${widget.filterEngine.filters.length})',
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
                              FilterCarousel(
                                filters: widget.filterEngine.filters,
                                activeFilterId:
                                    widget.filterEngine.activeFilter.id,
                                onSelectFilter: (filter) =>
                                    _handleColorFilterSelected(
                                  cameraState,
                                  filter,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildCaptureControlsRow(
                        progress: progress,
                        onPhotoTap: () => _handleColorPhotoCapture(cameraState),
                        onVideoStart: () =>
                            _handleColorVideoStartRequest(cameraState),
                        onVideoStop: () =>
                            _handleColorVideoStopRequest(cameraState),
                        onZoomDragUpdate: (z) =>
                            _applyZoom(z, colorCameraState: cameraState),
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
          // Gallery Editor import button beside CaptureButton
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

          // Central Snapchat-style shutter & video capture button
          CaptureButton(
            isRecording: _isRecordingVideo,
            recordingProgress: progress,
            isBusy: _isCapturingPhoto,
            onPhotoTap: onPhotoTap,
            onVideoStart: onVideoStart,
            onVideoStop: onVideoStop,
            onZoomDragUpdate: onZoomDragUpdate,
          ),

          // Local Memories Album button (`app_docs/memories/`)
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

  /// Luminous pure-white screen flash overlay for Front Camera Selfies.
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
