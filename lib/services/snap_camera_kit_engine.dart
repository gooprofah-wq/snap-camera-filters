import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../models/camera_filter.dart';

/// Hybrid Composition Android PlatformView for Snap Camera Kit.
///
/// Uses [PlatformViewLink] + [AndroidViewSurface] +
/// [PlatformViewsService.initExpensiveAndroidView] so OpenGL ES / [SurfaceView]
/// frames from Snap Camera Kit render cleanly instead of appearing as a black screen.
class SnapCameraKitView extends StatelessWidget {
  const SnapCameraKitView({
    super.key,
    required this.lensGroupId,
    required this.facingFront,
    required this.useProductionToken,
  });

  final String lensGroupId;
  final bool facingFront;
  final bool useProductionToken;

  @override
  Widget build(BuildContext context) {
    final creationParams = <String, dynamic>{
      'lensGroupId': lensGroupId,
      'facingFront': facingFront,
      'useProductionToken': useProductionToken,
    };

    return PlatformViewLink(
      viewType: AppConstants.snapCameraKitViewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: AppConstants.snapCameraKitViewType,
          layoutDirection: TextDirection.ltr,
          creationParams: creationParams,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}

/// Dart controller for the native Android Snap Camera Kit SDK.
///
/// Communicates with `SnapCameraKitPlatformView` over a dedicated [MethodChannel]
/// to fetch real AR lenses from the configured Snap Lens Group ID, apply/clear
/// lenses, flip camera, zoom, surface clear diagnostics, and capture photos/videos.
class SnapCameraKitEngine extends ChangeNotifier {
  SnapCameraKitEngine({
    String? lensGroupId,
  }) : _lensGroupId = lensGroupId ?? AppConstants.snapDemoLensGroupId {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String noLensId = 'snap_lens_none';

  static const CameraFilter _noLensFilter = CameraFilter(
    id: noLensId,
    name: 'طبيعي',
    source: FilterSource.local,
    engineType: FilterEngineType.arLens,
    previewColors: [Color(0xFF3A3A44), Color(0xFF1F1F26)],
    iconName: 'none',
  );

  final MethodChannel _channel = const MethodChannel(
    AppConstants.snapCameraKitChannel,
  );

  String _lensGroupId;
  bool _isReady = false;
  bool _isLoadingLenses = true;
  bool _facingFront = true;
  bool _useProductionToken = false;
  double _zoom = 0.0;
  String _sessionState = 'Initializing...';
  String _lensesState = 'Loading lenses...';
  String _tokenMode = 'Staging';
  String? _statusMessage;
  String? _lastError;
  String _activeLensId = noLensId;
  final List<CameraFilter> _lenses = [_noLensFilter];

  String get lensGroupId => _lensGroupId;
  bool get isReady => _isReady;
  bool get isLoadingLenses => _isLoadingLenses;
  bool get facingFront => _facingFront;
  bool get useProductionToken => _useProductionToken;
  double get zoom => _zoom;
  String get sessionState => _sessionState;
  String get lensesState => _lensesState;
  String get tokenMode => _tokenMode;
  String? get statusMessage => _statusMessage;
  String? get lastError => _lastError;
  String get activeLensId => _activeLensId;
  List<CameraFilter> get lenses => List.unmodifiable(_lenses);

  CameraFilter get activeLens =>
      _lenses.where((l) => l.id == _activeLensId).firstOrNull ?? _noLensFilter;

  void resetBeforeMount() {
    _isReady = false;
    _isLoadingLenses = true;
    _lastError = null;
    _sessionState = 'Initializing...';
    _lensesState = 'Loading lenses...';
    _tokenMode = _useProductionToken ? 'Production' : 'Staging';
    _statusMessage = 'جاري تشغيل كاميرا Snap AR...';
    _zoom = 0.0;
    notifyListeners();
  }

  void toggleTokenEnvironment() {
    _useProductionToken = !_useProductionToken;
    resetBeforeMount();
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onDiagnostics':
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args?['sessionState'] != null) {
          _sessionState = args!['sessionState'].toString();
        }
        if (args?['lensesState'] != null) {
          _lensesState = args!['lensesState'].toString();
        }
        if (args?['tokenMode'] != null) {
          _tokenMode = args!['tokenMode'].toString();
        }
        final err = args?['error']?.toString().trim();
        if (err != null && err.isNotEmpty) {
          _lastError = err;
          _isLoadingLenses = false;
        }
        _statusMessage = null;
        notifyListeners();
        return null;

      case 'onReady':
        final args = call.arguments as Map<dynamic, dynamic>?;
        _isReady = true;
        _lastError = null;
        if (args?['facingFront'] is bool) {
          _facingFront = args!['facingFront'] as bool;
        }
        if (args?['tokenMode'] != null) {
          _tokenMode = args!['tokenMode'].toString();
        }
        notifyListeners();
        return null;

      case 'onStatus':
        final args = call.arguments as Map<dynamic, dynamic>?;
        final msg = args?['message']?.toString().trim();
        _statusMessage = (msg == null || msg.isEmpty) ? null : msg;
        notifyListeners();
        return null;

      case 'onLensesLoaded':
        final rawList = call.arguments as List<dynamic>? ?? const [];
        _updateLensesFromNative(rawList);
        return null;

      case 'onError':
        final args = call.arguments as Map<dynamic, dynamic>?;
        _lastError = args?['message']?.toString() ?? 'خطأ في Snap Camera Kit';
        _statusMessage = null;
        _isLoadingLenses = false;
        notifyListeners();
        return null;

      default:
        return null;
    }
  }

  void _updateLensesFromNative(List<dynamic> rawList) {
    final parsed = <CameraFilter>[_noLensFilter];
    for (var i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is! Map) continue;
      final id = item['id']?.toString();
      if (id == null || id.isEmpty) continue;

      final name = item['name']?.toString().trim();
      final groupId = item['groupId']?.toString() ?? _lensGroupId;
      final iconUrl = item['iconUrl']?.toString();

      parsed.add(
        CameraFilter(
          id: id,
          name: (name != null && name.isNotEmpty) ? name : 'عدسة ${i + 1}',
          category: 'سناب AR',
          source: FilterSource.cloud,
          engineType: FilterEngineType.arLens,
          previewColors: _lensSwatchForIndex(i),
          iconName: 'sparkles',
          iconUrl: iconUrl,
          lensId: id,
          lensGroupId: groupId,
          downloadStatus: FilterDownloadStatus.ready,
          downloadProgress: 1.0,
        ),
      );
    }

    _lenses
      ..clear()
      ..addAll(parsed);
    _isLoadingLenses = false;
    _lastError = null;
    notifyListeners();
  }

  Future<void> refreshLenses({String? lensGroupId}) async {
    if (lensGroupId != null && lensGroupId.trim().isNotEmpty) {
      _lensGroupId = lensGroupId.trim();
    }
    _isLoadingLenses = true;
    _lastError = null;
    notifyListeners();

    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getLenses',
        {'lensGroupId': _lensGroupId},
      );
      if (raw != null && raw.isNotEmpty) {
        _updateLensesFromNative(raw);
      } else {
        _isLoadingLenses = false;
        notifyListeners();
      }
    } catch (e) {
      _lastError = e.toString();
      _isLoadingLenses = false;
      notifyListeners();
    }
  }

  Future<bool> selectLens(CameraFilter filter) async {
    if (filter.id == noLensId) {
      try {
        await _channel.invokeMethod<bool>('clearLens');
      } catch (_) {}
      _activeLensId = noLensId;
      notifyListeners();
      return true;
    }

    try {
      final applied = await _channel.invokeMethod<bool>(
        'applyLens',
        {
          'lensId': filter.lensId ?? filter.id,
          'lensGroupId': filter.lensGroupId ?? _lensGroupId,
        },
      );
      if (applied == true) {
        _activeLensId = filter.id;
        notifyListeners();
        return true;
      }
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
    return false;
  }

  Future<void> setColorFilter(List<double>? matrix) async {
    try {
      await _channel.invokeMethod<bool>(
        'setColorFilter',
        {'matrix': matrix},
      );
    } catch (_) {
      // Ignore if native view is reinitializing.
    }
  }

  Future<void> setBackFlash(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>(
        'setBackFlash',
        {'enabled': enabled},
      );
    } catch (_) {}
  }

  Future<bool> switchCamera() async {
    try {
      final nowFront = await _channel.invokeMethod<bool>('switchCamera');
      if (nowFront != null) {
        _facingFront = nowFront;
        _zoom = 0.0;
        notifyListeners();
      }
      return _facingFront;
    } catch (_) {
      return _facingFront;
    }
  }

  Future<void> setZoom(double linearZoom) async {
    final clamped = linearZoom.clamp(0.0, 1.0);
    if ((clamped - _zoom).abs() < 0.005) return;
    _zoom = clamped;
    notifyListeners();
    try {
      await _channel.invokeMethod<double>('setZoom', {'zoom': clamped});
    } catch (_) {
      // Ignore if native view is reinitializing.
    }
  }

  Future<String?> takePhoto({
    String? stickerPath,
    double stickerScale = 1.0,
    double stickerOffsetX = 0.0,
    double stickerOffsetY = -0.04,
  }) async {
    try {
      return await _channel.invokeMethod<String>(
        'takePhoto',
        <String, dynamic>{
          'stickerPath': ?stickerPath,
          'stickerScale': stickerScale,
          'stickerOffsetX': stickerOffsetX,
          'stickerOffsetY': stickerOffsetY,
        },
      );
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<bool> startVideoRecording() async {
    try {
      final started =
          await _channel.invokeMethod<bool>('startVideoRecording');
      return started ?? false;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<String?> stopVideoRecording() async {
    try {
      return await _channel.invokeMethod<String>('stopVideoRecording');
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  List<Color> _lensSwatchForIndex(int index) {
    const palettes = [
      [Color(0xFFFFFC00), Color(0xFFFF6B35)],
      [Color(0xFF00E5FF), Color(0xFF6C63FF)],
      [Color(0xFFFF2E63), Color(0xFFFFB347)],
      [Color(0xFF11998E), Color(0xFF38EF7D)],
      [Color(0xFFF953C6), Color(0xFF00D2FF)],
    ];
    return palettes[index % palettes.length];
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
