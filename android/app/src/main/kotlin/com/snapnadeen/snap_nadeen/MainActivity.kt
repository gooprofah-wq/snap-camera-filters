package com.snapnadeen.snap_nadeen

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DEVICE_CONTROLS_CHANNEL = "com.snapnadeen.snap_nadeen/device_controls"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                SnapCameraKitPlatformView.VIEW_TYPE,
                SnapCameraKitViewFactory(
                    activity = this,
                    lifecycleOwner = this,
                    messenger = flutterEngine.dartExecutor.binaryMessenger
                )
            )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CONTROLS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setScreenBrightness" -> {
                        val brightness = call.argument<Double>("brightness")
                        runOnUiThread {
                            val params = window.attributes
                            params.screenBrightness = if (brightness == null || brightness < 0.0) {
                                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            } else {
                                brightness.toFloat().coerceIn(0.05f, 1.0f)
                            }
                            window.attributes = params
                            result.success(true)
                        }
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
