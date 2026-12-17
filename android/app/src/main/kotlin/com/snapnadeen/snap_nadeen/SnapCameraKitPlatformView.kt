package com.snapnadeen.snap_nadeen

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.ViewStub
import android.widget.FrameLayout
import androidx.lifecycle.LifecycleOwner
import com.snap.camerakit.Session
import com.snap.camerakit.configureLenses
import com.snap.camerakit.invoke
import com.snap.camerakit.lenses.LensesComponent
import com.snap.camerakit.lenses.apply
import com.snap.camerakit.lenses.clear
import com.snap.camerakit.lenses.get
import com.snap.camerakit.lenses.observe
import com.snap.camerakit.lenses.whenHasSome
import com.snap.camerakit.support.camerax.CameraXImageProcessorSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class SnapCameraKitViewFactory(
    private val activity: Activity,
    private val lifecycleOwner: LifecycleOwner,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val creationParams = args as? Map<String, Any?>
        return SnapCameraKitPlatformView(
            activity = activity,
            lifecycleOwner = lifecycleOwner,
            messenger = messenger,
            creationParams = creationParams
        )
    }
}

/**
 * Unified single-camera PlatformView powered by Snap Camera Kit (`attachTo(viewStub)`).
 *
 * - Uses Snap's official `attachTo(viewStub, withSafeRenderArea = false)` which inflates
 *   Snap's internal `TextureView`, EGL OpenGL context, orientation scaler, and AR touch layer.
 * - Disables Snap's default carousel (`configureCarousel { enabled = false }`) so our
 *   Arabic Flutter UI drives both Snap AR Lenses and the 200+ Color Filters seamlessly.
 * - Applies any 20-value 4x5 RGBA color matrix directly on the GPU via
 *   `rootContainer.setLayerType(LAYER_TYPE_HARDWARE, Paint)` AND bakes it into captured
 *   photos — without ever closing or switching cameras!
 */
class SnapCameraKitPlatformView(
    private val activity: Activity,
    private val lifecycleOwner: LifecycleOwner,
    messenger: BinaryMessenger,
    creationParams: Map<String, Any?>?
) : PlatformView, MethodChannel.MethodCallHandler {

    companion object {
        private const val TAG = "SnapCameraKitView"
        const val VIEW_TYPE = "com.snapnadeen.snap_nadeen/snap_camera_kit_view"
        const val CHANNEL_NAME = "com.snapnadeen.snap_nadeen/snap_camera_kit"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val methodChannel = MethodChannel(messenger, CHANNEL_NAME)

    private val rootContainer: FrameLayout = FrameLayout(activity).apply {
        setBackgroundColor(Color.BLACK)
        layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        )
    }

    private val cameraKitViewStub: ViewStub = ViewStub(activity).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        )
    }

    private var imageProcessorSource: CameraXImageProcessorSource? = null
    private var cameraKitSession: Session? = null
    private var lensesSubscription: Closeable? = null
    private var videoRecordingCloseable: Closeable? = null
    private var flashCloseable: Closeable? = null

    private var pendingStopVideoResult: MethodChannel.Result? = null
    private var isRecording = false
    private var isDisposed = false
    private var lastZoomRatio = 1.0f

    @Volatile
    private var activeColorMatrix: FloatArray? = null

    private var facingFront = (creationParams?.get("facingFront") as? Boolean) ?: true
    private var useProductionToken = (creationParams?.get("useProductionToken") as? Boolean) ?: false
    private var lensGroupId: String = resolveMetaOrParam(
        creationParams,
        paramKey = "lensGroupId",
        metaKey = "com.snap.camerakit.lens.group.id"
    )

    private var diagSessionState = "Initializing..."
    private var diagLensesState = "Loading lenses..."

    @Volatile
    private var loadedLenses: List<LensesComponent.Lens> = emptyList()

    init {
        rootContainer.addView(cameraKitViewStub)
        methodChannel.setMethodCallHandler(this)
        // Post initialization slightly after ViewStub is attached to the parent window.
        mainHandler.post { initializeSession() }
    }

    private fun tokenModeLabel(): String = if (useProductionToken) "Production" else "Staging"

    private fun pushDiagnostics(errorMessage: String? = null) {
        notifyFlutter(
            "onDiagnostics",
            mapOf(
                "sessionState" to diagSessionState,
                "lensesState" to diagLensesState,
                "tokenMode" to tokenModeLabel(),
                "error" to errorMessage
            )
        )
    }

    private fun resolveMetaOrParam(
        params: Map<String, Any?>?,
        paramKey: String?,
        metaKey: String
    ): String {
        val fromParams = paramKey?.let { (params?.get(it) as? String)?.trim() }
        if (!fromParams.isNullOrEmpty()) return fromParams

        return try {
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.packageManager.getApplicationInfo(
                    activity.packageName,
                    PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                activity.packageManager.getApplicationInfo(
                    activity.packageName,
                    PackageManager.GET_META_DATA
                )
            }
            appInfo.metaData?.getString(metaKey)?.trim().orEmpty()
        } catch (_: Exception) {
            ""
        }
    }

    private fun initializeSession() {
        if (isDisposed || cameraKitSession != null) return

        val tokenMetaKey = if (useProductionToken) {
            "com.snap.camerakit.api.token.production"
        } else {
            "com.snap.camerakit.api.token.staging"
        }
        val apiToken = resolveMetaOrParam(null, null, tokenMetaKey)
            .ifEmpty { resolveMetaOrParam(null, null, "com.snap.camerakit.api.token") }
        val appId = resolveMetaOrParam(null, null, "com.snap.camerakit.app.id")

        if (apiToken.isEmpty()) {
            diagSessionState = "Error: Missing Token"
            pushDiagnostics("مفتاح Snap Camera Kit ($tokenMetaKey) غير موجود في local.properties")
            return
        }

        try {
            val source = CameraXImageProcessorSource(
                context = activity,
                lifecycleOwner = lifecycleOwner
            )
            imageProcessorSource = source

            val session = Session(context = activity) {
                apiToken(apiToken)
                if (appId.isNotEmpty()) {
                    applicationId(appId)
                }
                imageProcessorSource(source)
                attachTo(cameraKitViewStub, false)
                configureLenses {
                    configureCarousel { config ->
                        config.enabled = false
                    }
                }
                handleErrorsWith { error ->
                    val errText = error.localizedMessage ?: error.message ?: error.javaClass.simpleName
                    Log.e(TAG, "Snap Camera Kit Session error: $errText", error)
                    diagSessionState = "Session Error"
                    diagLensesState = "Error: $errText"
                    pushDiagnostics("Snap Error: $errText")
                }
            }
            cameraKitSession = session
            diagSessionState = "Session Ready"
            pushDiagnostics()

            source.startPreview(facingFront) { started ->
                if (isDisposed) return@startPreview
                if (started) {
                    diagSessionState = "Session Ready (Live)"
                    pushDiagnostics()
                } else {
                    diagSessionState = "Preview Failed"
                    pushDiagnostics("startPreview() returned false — تحقق من صلاحية الكاميرا")
                }
            }

            if (lensGroupId.isNotEmpty()) {
                observeLenses(session, lensGroupId)
            } else {
                diagLensesState = "Error: Empty Group ID"
                pushDiagnostics("معرّف مجموعة العدسات (Lens Group ID) فارغ")
            }

            notifyFlutter(
                "onReady",
                mapOf(
                    "facingFront" to facingFront,
                    "lensGroupId" to lensGroupId,
                    "tokenMode" to tokenModeLabel()
                )
            )
        } catch (e: Throwable) {
            val msg = e.localizedMessage ?: e.message ?: "Failed to initialize Session"
            Log.e(TAG, "Failed to initialize Snap Camera Kit: $msg", e)
            diagSessionState = "Init Error"
            pushDiagnostics("Session Init Error: $msg")
        }
    }

    private fun observeLenses(session: Session, groupId: String) {
        diagLensesState = "Loading lenses..."
        pushDiagnostics()

        lensesSubscription?.close()
        lensesSubscription = session.lenses.repository.observe(
            LensesComponent.Repository.QueryCriteria.Available(groupId)
        ) { result ->
            var gotSome = false
            result.whenHasSome { lenses ->
                gotSome = true
                loadedLenses = lenses
                diagLensesState = "Loaded ${lenses.size} lenses"
                pushDiagnostics()

                val serialized = lenses.map { lens ->
                    val pngIcon = lens.icons
                        .find { it is LensesComponent.Lens.Media.Image.Png }
                        ?.uri
                    val fallbackIcon = lens.icons.firstOrNull()?.uri
                    mapOf(
                        "id" to lens.id,
                        "groupId" to lens.groupId,
                        "name" to (lens.name ?: lens.id),
                        "iconUrl" to (pngIcon ?: fallbackIcon)
                    )
                }
                notifyFlutter("onLensesLoaded", serialized)
            }
            if (!gotSome && loadedLenses.isEmpty()) {
                diagLensesState = "0 lenses (Check Token/AppId)"
                pushDiagnostics(
                    "0 عدسات في المجموعة. تأكد من تفعيل ${activity.packageName} و ${tokenModeLabel()} في بوابة Snap."
                )
            }
        }
    }

    private fun applyColorMatrixToView(matrixValues: FloatArray?) {
        activeColorMatrix = matrixValues
        mainHandler.post {
            if (matrixValues == null || matrixValues.size != 20) {
                rootContainer.setLayerType(View.LAYER_TYPE_NONE, null)
            } else {
                val paint = Paint().apply {
                    colorFilter = ColorMatrixColorFilter(ColorMatrix(matrixValues))
                }
                rootContainer.setLayerType(View.LAYER_TYPE_HARDWARE, paint)
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getLenses" -> {
                val requestedGroup = (call.argument<String>("lensGroupId"))?.trim()
                val session = cameraKitSession
                if (!requestedGroup.isNullOrEmpty() && session != null) {
                    lensGroupId = requestedGroup
                    observeLenses(session, lensGroupId)
                }
                val serialized = loadedLenses.map { lens ->
                    val pngIcon = lens.icons
                        .find { it is LensesComponent.Lens.Media.Image.Png }
                        ?.uri
                    val fallbackIcon = lens.icons.firstOrNull()?.uri
                    mapOf(
                        "id" to lens.id,
                        "groupId" to lens.groupId,
                        "name" to (lens.name ?: lens.id),
                        "iconUrl" to (pngIcon ?: fallbackIcon)
                    )
                }
                result.success(serialized)
            }

            "applyLens" -> {
                val lensId = call.argument<String>("lensId")
                val groupId = call.argument<String>("lensGroupId") ?: lensGroupId
                val session = cameraKitSession
                if (lensId.isNullOrEmpty() || session == null) {
                    result.success(false)
                    return
                }

                val match = loadedLenses.firstOrNull { it.id == lensId }
                if (match != null) {
                    session.lenses.processor.apply(match) { applied ->
                        mainHandler.post { result.success(applied) }
                    }
                } else {
                    session.lenses.repository.get(
                        LensesComponent.Repository.QueryCriteria.ById(lensId, groupId)
                    ) { queryResult ->
                        var handled = false
                        queryResult.whenHasSome { found ->
                            val first = found.firstOrNull()
                            if (first != null) {
                                handled = true
                                session.lenses.processor.apply(first) { applied ->
                                    mainHandler.post { result.success(applied) }
                                }
                            }
                        }
                        if (!handled) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }
            }

            "clearLens" -> {
                val session = cameraKitSession
                if (session == null) {
                    result.success(true)
                    return
                }
                session.lenses.processor.clear { cleared ->
                    mainHandler.post { result.success(cleared) }
                }
            }

            "setColorFilter" -> {
                val raw = call.argument<List<Double>>("matrix")
                if (raw == null || raw.size != 20) {
                    applyColorMatrixToView(null)
                } else {
                    applyColorMatrixToView(raw.map { it.toFloat() }.toFloatArray())
                }
                result.success(true)
            }

            "setBackFlash" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                try {
                    flashCloseable?.close()
                    flashCloseable = null
                    if (enabled && !facingFront) {
                        flashCloseable = imageProcessorSource?.enableCameraFlash()
                    }
                } catch (_: Throwable) {
                }
                result.success(true)
            }

            "switchCamera" -> {
                val source = imageProcessorSource
                if (source == null) {
                    result.error("NO_CAMERA", "Camera source is not initialized", null)
                    return
                }
                try {
                    flashCloseable?.close()
                    flashCloseable = null
                } catch (_: Throwable) {
                }
                facingFront = !facingFront
                lastZoomRatio = 1.0f
                source.startPreview(facingFront) { started ->
                    if (!started && !isDisposed) {
                        diagSessionState = "Switch Camera Failed"
                        pushDiagnostics("تعذر تبديل الكاميرا")
                    }
                }
                result.success(facingFront)
            }

            "setZoom" -> {
                val source = imageProcessorSource
                val linear = (call.argument<Double>("zoom") ?: 0.0).toFloat().coerceIn(0.0f, 1.0f)
                val targetRatio = 1.0f + (linear * 4.0f)
                if (source != null && lastZoomRatio > 0f) {
                    val factor = targetRatio / lastZoomRatio
                    try {
                        source.zoomBy(factor)
                        lastZoomRatio = targetRatio
                    } catch (_: Throwable) {
                    }
                }
                result.success(linear.toDouble())
            }

            "takePhoto" -> {
                val stickerPath = call.argument<String>("stickerPath")
                val stickerScale = (call.argument<Double>("stickerScale") ?: 1.0).toFloat()
                val stickerOffsetX = (call.argument<Double>("stickerOffsetX") ?: 0.0).toFloat()
                val stickerOffsetY = (call.argument<Double>("stickerOffsetY") ?: -0.04).toFloat()
                capturePhoto(result, stickerPath, stickerScale, stickerOffsetX, stickerOffsetY)
            }

            "startVideoRecording" -> {
                startVideoRecording(result)
            }

            "stopVideoRecording" -> {
                stopVideoRecording(result)
            }

            else -> result.notImplemented()
        }
    }

    private fun capturePhoto(
        result: MethodChannel.Result,
        stickerPath: String? = null,
        stickerScale: Float = 1.0f,
        stickerOffsetX: Float = 0.0f,
        stickerOffsetY: Float = -0.04f
    ) {
        val source = imageProcessorSource
        if (source == null) {
            result.error("NO_CAMERA", "Camera Kit source is not ready", null)
            return
        }

        val matrixSnapshot = activeColorMatrix?.copyOf()

        try {
            source.takePhoto { rawBitmap: Bitmap ->
                ioExecutor.execute {
                    var finalBitmap: Bitmap = rawBitmap
                    try {
                        val hasMatrix = matrixSnapshot != null && matrixSnapshot.size == 20
                        val hasSticker = !stickerPath.isNullOrEmpty() && File(stickerPath).exists()

                        if (hasMatrix || hasSticker) {
                            val composed = Bitmap.createBitmap(
                                rawBitmap.width,
                                rawBitmap.height,
                                Bitmap.Config.ARGB_8888
                            )
                            val canvas = Canvas(composed)
                            val basePaint = if (hasMatrix) {
                                Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                                    colorFilter = ColorMatrixColorFilter(ColorMatrix(matrixSnapshot!!))
                                }
                            } else {
                                Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                            }
                            canvas.drawBitmap(rawBitmap, 0f, 0f, basePaint)

                            if (hasSticker) {
                                val stickerBmp = BitmapFactory.decodeFile(stickerPath)
                                if (stickerBmp != null) {
                                    val drawSize = rawBitmap.width * 0.78f * stickerScale.coerceIn(0.45f, 2.2f)
                                    val cx = (rawBitmap.width * 0.5f) + (stickerOffsetX * rawBitmap.width)
                                    val cy = (rawBitmap.height * 0.44f) + (stickerOffsetY * rawBitmap.height)
                                    val dst = RectF(
                                        cx - drawSize / 2f,
                                        cy - drawSize / 2f,
                                        cx + drawSize / 2f,
                                        cy + drawSize / 2f
                                    )
                                    val stickerPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                                    canvas.drawBitmap(stickerBmp, null, dst, stickerPaint)
                                    stickerBmp.recycle()
                                }
                            }

                            finalBitmap = composed
                        }

                        val outFile = createCaptureFile(isVideo = false)
                        FileOutputStream(outFile).use { stream ->
                            finalBitmap.compress(Bitmap.CompressFormat.JPEG, 95, stream)
                            stream.flush()
                        }
                        if (finalBitmap !== rawBitmap && !finalBitmap.isRecycled) {
                            finalBitmap.recycle()
                        }
                        if (!rawBitmap.isRecycled) {
                            rawBitmap.recycle()
                        }
                        mainHandler.post { result.success(outFile.absolutePath) }
                    } catch (e: Throwable) {
                        if (finalBitmap !== rawBitmap && !finalBitmap.isRecycled) {
                            finalBitmap.recycle()
                        }
                        if (!rawBitmap.isRecycled) {
                            rawBitmap.recycle()
                        }
                        mainHandler.post {
                            result.error("CAPTURE_ERROR", e.message ?: "Failed to save photo", null)
                        }
                    }
                }
            }
        } catch (e: Throwable) {
            result.error("CAPTURE_ERROR", e.message ?: "Failed to capture photo", null)
        }
    }

    private fun startVideoRecording(result: MethodChannel.Result) {
        if (isRecording) {
            result.success(true)
            return
        }

        val source = imageProcessorSource
        if (source == null) {
            result.error("NO_CAMERA", "Camera Kit source is not active", null)
            return
        }

        try {
            isRecording = true
            videoRecordingCloseable = source.takeVideo { videoFile: File ->
                isRecording = false
                val pending = pendingStopVideoResult
                pendingStopVideoResult = null
                mainHandler.post {
                    if (videoFile.exists() && videoFile.length() > 0) {
                        pending?.success(videoFile.absolutePath)
                    } else {
                        pending?.success(null)
                    }
                }
            }
            result.success(true)
        } catch (e: Throwable) {
            isRecording = false
            videoRecordingCloseable = null
            result.error("RECORD_START_ERROR", e.message ?: "Failed to start video", null)
        }
    }

    private fun stopVideoRecording(result: MethodChannel.Result) {
        if (!isRecording && videoRecordingCloseable == null) {
            result.success(null)
            return
        }

        pendingStopVideoResult = result
        try {
            videoRecordingCloseable?.close()
            videoRecordingCloseable = null
        } catch (e: Throwable) {
            isRecording = false
            pendingStopVideoResult = null
            result.error("RECORD_STOP_ERROR", e.message ?: "Failed to stop video", null)
        }
    }

    private fun createCaptureFile(isVideo: Boolean): File {
        val dir = File(activity.cacheDir, "snap_nadeen_captures")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        val ts = System.currentTimeMillis()
        val name = if (isVideo) "SNAP_VID_$ts.mp4" else "SNAP_IMG_$ts.jpg"
        return File(dir, name)
    }

    private fun notifyFlutter(method: String, arguments: Any?) {
        mainHandler.post {
            if (!isDisposed) {
                methodChannel.invokeMethod(method, arguments)
            }
        }
    }

    override fun getView(): View = rootContainer

    override fun dispose() {
        isDisposed = true
        methodChannel.setMethodCallHandler(null)
        try {
            flashCloseable?.close()
        } catch (_: Throwable) {
        }
        flashCloseable = null
        try {
            videoRecordingCloseable?.close()
        } catch (_: Throwable) {
        }
        videoRecordingCloseable = null
        try {
            lensesSubscription?.close()
        } catch (_: Throwable) {
        }
        lensesSubscription = null
        try {
            imageProcessorSource?.stopPreview()
        } catch (_: Throwable) {
        }
        imageProcessorSource = null
        try {
            cameraKitSession?.close()
        } catch (_: Throwable) {
        }
        cameraKitSession = null
        ioExecutor.shutdown()
    }
}
