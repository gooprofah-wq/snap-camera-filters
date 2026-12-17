import 'package:flutter/services.dart';

import '../core/app_constants.dart';

/// Controls native Android device helpers such as temporary window screen
/// brightness boosts for the Front Screen Flash (Selfie Flash).
class DeviceControlService {
  const DeviceControlService();

  static const MethodChannel _channel = MethodChannel(
    AppConstants.deviceControlsChannel,
  );

  /// Raises window brightness temporarily (0.0 .. 1.0) during a selfie flash.
  Future<void> setMaxScreenBrightness() async {
    try {
      await _channel.invokeMethod<bool>(
        'setScreenBrightness',
        {'brightness': 1.0},
      );
    } catch (_) {
      // Non-fatal fallback if platform channel is unavailable in tests.
    }
  }

  /// Restores the system default automatic/user screen brightness.
  Future<void> restoreScreenBrightness() async {
    try {
      await _channel.invokeMethod<bool>(
        'setScreenBrightness',
        {'brightness': -1.0},
      );
    } catch (_) {
      // Non-fatal fallback.
    }
  }

  /// Keeps the Android display awake while the camera viewfinder is active
  /// using native `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`.
  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>(
        'setKeepScreenOn',
        {'enabled': enabled},
      );
    } catch (_) {
      // Non-fatal fallback in headless/test environments.
    }
  }
}
