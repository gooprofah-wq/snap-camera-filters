package com.snapnadeen.snap_nadeen

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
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
    }
}
