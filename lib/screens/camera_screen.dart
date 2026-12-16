import 'dart:async';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';
import '../models/camera_filter.dart';
import '../models/captured_media.dart';
import '../services/filter_engine.dart';
import '../services/media_storage_service.dart';
import '../services/permission_service.dart';
import '../widgets/capture_button.dart';
import '../widgets/filter_carousel.dart';
import '../widgets/permission_gate_view.dart';
import '../widgets/quick_settings_sheet.dart';
import '../widgets/top_controls_bar.dart';
import 'preview_screen.dart';

/// Full-screen Snapchat-like Android camera experience with hybrid offline/cloud
/// filters, tap-to-photo, long-press-to-video, and instant preview handoff.
class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    required this.filterEngine,
    required this.permissionService,
    required this.mediaStorageService,
  });

  final FilterEngine filterEngine;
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

  CameraState? _latestCameraState;
  String? _lastAppliedFilterId;

  bool _isCapturingPhoto = false;
  bool _showShutterFlash = false;
  bool _pendingVideoStart = false;
  bool _isRecordingVideo = false;
  bool _stoppingVideo = false;

  Timer? _recordingTimer;
  Timer? _filterBannerTimer;
  Duration _recordingElapsed = Duration.zero;
  String? _activeFilterBanner;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAndRequestPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    _filterBannerTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_hasPermissions) {
      _recheckPermissionsSilent();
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

  Future<void> _handleFilterSelected(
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

  void _showFilterNameBanner(String name) {
    _filterBannerTimer?.cancel();
    setState(() => _activeFilterBanner = name);
    _filterBannerTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _activeFilterBanner = null);
      }
    });
  }

  Future<void> _handlePhotoCapture(CameraState state) async {
    if (_isCapturingPhoto || _isRecordingVideo) return;

    if (state is! PhotoCameraState) {
      state.setState(CaptureMode.photo);
      return;
    }

    setState(() {
      _isCapturingPhoto = true;
      _showShutterFlash = true;
    });

    Future<void>.delayed(const Duration(milliseconds: 130), () {
      if (mounted) {
        setState(() => _showShutterFlash = false);
      }
    });

    try {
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
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  void _handleVideoStartRequest(CameraState state) {
    if (_isRecordingVideo || _isCapturingPhoto) return;

    if (state is VideoCameraState) {
      _beginVideoRecording(state);
    } else if (state is PhotoCameraState) {
      _pendingVideoStart = true;
      state.setState(CaptureMode.video);
    }
  }

  Future<void> _beginVideoRecording(VideoCameraState state) async {
    if (_isRecordingVideo) return;
    _pendingVideoStart = false;

    setState(() {
      _isRecordingVideo = true;
      _stoppingVideo = false;
      _recordingElapsed = Duration.zero;
    });

    final startedAt = DateTime.now();
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      final elapsed = DateTime.now().difference(startedAt);
      setState(() => _recordingElapsed = elapsed);

      if (elapsed >= AppConstants.maxVideoDuration) {
        _handleVideoStopRequest(_latestCameraState);
      }
    });

    try {
      await state.startRecording();
    } catch (_) {
      _resetRecordingState();
      if (mounted) {
        _showToast('تعذر بدء تسجيل الفيديو');
      }
    }
  }

  Future<void> _handleVideoStopRequest(CameraState? state) async {
    // User released finger before camera finished switching into VideoCameraState.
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

  void _resetRecordingState() {
    _recordingTimer?.cancel();
    _pendingVideoStart = false;
    _stoppingVideo = false;
    if (mounted) {
      setState(() {
        _isRecordingVideo = false;
        _recordingElapsed = Duration.zero;
      });
    }
  }

  Future<void> _openPreview(CapturedMedia media) async {
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => PreviewScreen(
          media: media,
          storageService: widget.mediaStorageService,
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );

    if (!mounted) return;
    // Restore photo mode & re-apply the active filter when returning from Preview.
    final current = _latestCameraState;
    if (current is VideoCameraState) {
      current.setState(CaptureMode.photo);
    }
    _lastAppliedFilterId = null;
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
      body: CameraAwesomeBuilder.custom(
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

          // Complete deferred video start right after switching into VideoCameraState.
          if (_pendingVideoStart && cameraState is VideoCameraState) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _pendingVideoStart) {
                _beginVideoRecording(cameraState);
              }
            });
          }

          _syncActiveFilter(cameraState);

          return _buildCameraOverlay(cameraState);
        },
      ),
    );
  }

  Widget _buildCameraOverlay(CameraState cameraState) {
    final progress = AppConstants.maxVideoDuration.inMilliseconds > 0
        ? _recordingElapsed.inMilliseconds /
            AppConstants.maxVideoDuration.inMilliseconds
        : 0.0;

    return AnimatedBuilder(
      animation: widget.filterEngine,
      builder: (context, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            // Double-tap anywhere on preview to flip front/back camera
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: () {
                if (!_isRecordingVideo) {
                  cameraState.switchCameraSensor(
                    aspectRatio: CameraAspectRatios.ratio_16_9,
                  );
                }
              },
              child: const SizedBox.expand(),
            ),

            // Top & bottom soft dark vignettes for floating controls readability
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

            // Floating Top Controls Bar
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
                        onSwitchCamera: () {
                          cameraState.switchCameraSensor(
                            aspectRatio: CameraAspectRatios.ratio_16_9,
                          );
                        },
                        onCycleFlash: sensorConfig.switchCameraFlash,
                        onRefreshCloud: _handleRefreshCloud,
                        onOpenSettings: _openQuickSettings,
                      );
                    },
                  );
                },
              ),
            ),

            // Brief active filter toast pill when switching filters
            Center(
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
            ),

            // Bottom Carousel + Capture Button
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
                      // Hide carousel smoothly while actively recording video
                      AnimatedOpacity(
                        opacity: _isRecordingVideo ? 0.0 : 1.0,
                        duration: const Duration(milliseconds: 180),
                        child: IgnorePointer(
                          ignoring: _isRecordingVideo,
                          child: FilterCarousel(
                            filters: widget.filterEngine.filters,
                            activeFilterId:
                                widget.filterEngine.activeFilter.id,
                            onSelectFilter: (filter) =>
                                _handleFilterSelected(cameraState, filter),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      CaptureButton(
                        isRecording: _isRecordingVideo,
                        recordingProgress: progress,
                        isBusy: _isCapturingPhoto,
                        onPhotoTap: () => _handlePhotoCapture(cameraState),
                        onVideoStart: () =>
                            _handleVideoStartRequest(cameraState),
                        onVideoStop: () =>
                            _handleVideoStopRequest(cameraState),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Subtle white flash feedback when snapping a photo
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _showShutterFlash ? 0.45 : 0.0,
                duration: const Duration(milliseconds: 120),
                child: const ColoredBox(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }
}
