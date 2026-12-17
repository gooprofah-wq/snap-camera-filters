package com.snapnadeen.snap_nadeen

import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val DEVICE_CONTROLS_CHANNEL = "com.snapnadeen.snap_nadeen/device_controls"
        private const val MEDIA_MIXER_CHANNEL = "com.snapnadeen.snap_nadeen/media_mixer"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val audioVideoMixer = AudioVideoMixer(applicationContext)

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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_MIXER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "mixAudioWithVideo" -> {
                        val videoPath = call.argument<String>("videoPath") ?: ""
                        val audioPath = call.argument<String>("audioPath") ?: ""
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val videoVolume = (call.argument<Number>("videoVolume") ?: 1.0).toFloat()
                        val musicVolume = (call.argument<Number>("musicVolume") ?: 0.8).toFloat()
                        audioVideoMixer.mixAudioWithVideo(
                            videoPath = videoPath,
                            audioPath = audioPath,
                            startMs = startMs,
                            videoVolume = videoVolume,
                            musicVolume = musicVolume,
                            result = result
                        )
                    }
                    "createVideoFromPhotoAndAudio" -> {
                        val imagePath = call.argument<String>("imagePath") ?: ""
                        val audioPath = call.argument<String>("audioPath") ?: ""
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val musicVolume = (call.argument<Number>("musicVolume") ?: 0.85).toFloat()
                        val durationMs = (call.argument<Number>("durationMs") ?: 10000).toLong()
                        audioVideoMixer.createVideoFromPhotoAndAudio(
                            imagePath = imagePath,
                            audioPath = audioPath,
                            startMs = startMs,
                            musicVolume = musicVolume,
                            durationMs = durationMs,
                            result = result
                        )
                    }
                    else -> result.notImplemented()
                }
            }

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
