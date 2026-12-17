import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../models/camera_filter.dart';

/// Dart controller for the native Android Snap Camera Kit SDK.
///
/// Communicates with `SnapCameraKitPlatformView` over a dedicated [MethodChannel]
/// to fetch real AR lenses from the configured Snap Lens Group ID, apply/clear
/// lenses, flip camera, and capture photos/videos with lenses rendered in-frame.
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
  double _zoom = 0.0;
  String? _lastError;
  String _activeLensId = noLensId;
  final List<CameraFilter> _lenses = [_noLensFilter];

  String get lensGroupId => _lensGroupId;
  bool get isReady => _isReady;
  bool get isLoadingLenses => _isLoadingLenses;
  bool get facingFront => _facingFront;
  double get zoom => _zoom;
  String? get lastError => _lastError;
  String get activeLensId => _activeLensId;
  List<CameraFilter> get lenses => List.unmodifiable(_lenses);

  CameraFilter get activeLens =>
      _lenses.where((l) => l.id == _activeLensId).firstOrNull ?? _noLensFilter;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onReady':
        final args = call.arguments as Map<dynamic, dynamic>?;
        _isReady = true;
        _lastError = null;
        if (args?['facingFront'] is bool) {
          _facingFront = args!['facingFront'] as bool;
        }
        notifyListeners();
        return null;

      case 'onLensesLoaded':
        final rawList = call.arguments as List<dynamic>? ?? const [];
        _updateLensesFromNative(rawList);
        return null;

      case 'onError':
        final args = call.arguments as Map<dynamic, dynamic>?;
        _lastError = args?['message']?.toString() ?? 'خطأ في Snap Camera Kit';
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

  Future<String?> takePhoto() async {
    try {
      return await _channel.invokeMethod<String>('takePhoto');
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
