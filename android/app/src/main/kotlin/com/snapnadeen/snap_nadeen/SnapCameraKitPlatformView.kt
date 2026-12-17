package com.snapnadeen.snap_nadeen

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.SurfaceTexture
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.snap.camerakit.ImageProcessor
import com.snap.camerakit.Session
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

class SnapCameraKitPlatformView(
    private val activity: Activity,
    private val lifecycleOwner: LifecycleOwner,
    messenger: BinaryMessenger,
    creationParams: Map<String, Any?>?
) : PlatformView, MethodChannel.MethodCallHandler {

    companion object {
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

    private val textureView: TextureView = TextureView(activity).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT
        )
    }

    private var imageProcessorSource: CameraXImageProcessorSource? = null
    private var cameraKitSession: Session? = null
    private var previewConnection: Closeable? = null
    private var lensesSubscription: Closeable? = null

    private var recordingConnection: Closeable? = null
    private var mediaRecorder: MediaRecorder? = null
    private var activeVideoFile: File? = null
    private var isRecording = false

    private var facingFront = (creationParams?.get("facingFront") as? Boolean) ?: true
    private var lensGroupId: String = resolveLensGroupId(creationParams)
    private var currentLinearZoom: Float = 0.0f

    @Volatile
    private var loadedLenses: List<LensesComponent.Lens> = emptyList()

    init {
        rootContainer.addView(textureView)
        methodChannel.setMethodCallHandler(this)
        initializeCameraKit()
    }

    private fun resolveLensGroupId(params: Map<String, Any?>?): String {
        val fromParams = (params?.get("lensGroupId") as? String)?.trim()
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
            appInfo.metaData?.getString("com.snap.camerakit.lens.group.id")?.trim().orEmpty()
        } catch (_: Exception) {
            ""
        }
    }

    private fun initializeCameraKit() {
        try {
            val source = CameraXImageProcessorSource(
                context = activity,
                lifecycleOwner = lifecycleOwner
            )
            imageProcessorSource = source

            val session = Session(context = activity) {
                imageProcessorSource(source)
            }
            cameraKitSession = session

            attachTexturePreview(session)
            source.startPreview(facingFront)

            if (lensGroupId.isNotEmpty()) {
                observeLenses(session, lensGroupId)
            }

            notifyFlutter("onReady", mapOf("facingFront" to facingFront, "lensGroupId" to lensGroupId))
        } catch (e: Throwable) {
            notifyFlutter(
                "onError",
                mapOf("message" to (e.message ?: "Failed to initialize Snap Camera Kit"))
            )
        }
    }

    private fun attachTexturePreview(session: Session) {
        fun connect(surfaceTexture: SurfaceTexture) {
            previewConnection?.close()
            val output = ImageProcessor.Output(
                surfaceTexture = surfaceTexture,
                purpose = ImageProcessor.Output.Purpose.PREVIEW
            )
            previewConnection = session.processor.connectOutput(output)
        }

        if (textureView.isAvailable) {
            textureView.surfaceTexture?.let { connect(it) }
        }

        textureView.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(
                surface: SurfaceTexture,
                width: Int,
                height: Int
            ) {
                connect(surface)
            }

            override fun onSurfaceTextureSizeChanged(
                surface: SurfaceTexture,
                width: Int,
                height: Int
            ) = Unit

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
                previewConnection?.close()
                previewConnection = null
                return true
            }

            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit
        }
    }

    private fun observeLenses(session: Session, groupId: String) {
        lensesSubscription?.close()
        lensesSubscription = session.lenses.repository.observe(
            LensesComponent.Repository.QueryCriteria.Available(groupId)
        ) { result ->
            result.whenHasSome { lenses ->
                loadedLenses = lenses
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
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getLenses" -> {
                val requestedGroup = (call.argument<String>("lensGroupId"))?.trim()
                val session = cameraKitSession
                if (!requestedGroup.isNullOrEmpty() && requestedGroup != lensGroupId && session != null) {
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

            "switchCamera" -> {
                val source = imageProcessorSource
                if (source == null) {
                    result.error("NO_CAMERA", "Camera source is not initialized", null)
                    return
                }
                facingFront = !facingFront
                applyZoomInternal(0.0f)
                source.startPreview(facingFront)
                result.success(facingFront)
            }

            "setZoom" -> {
                val linear = (call.argument<Double>("zoom") ?: 0.0).toFloat().coerceIn(0.0f, 1.0f)
                applyZoomInternal(linear)
                result.success(linear.toDouble())
            }

            "takePhoto" -> {
                capturePhotoFromTextureView(result)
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

    private fun applyZoomInternal(linearZoom: Float) {
        currentLinearZoom = linearZoom.coerceIn(0.0f, 1.0f)
        val scale = 1.0f + (currentLinearZoom * 4.0f)
        mainHandler.post {
            textureView.scaleX = scale
            textureView.scaleY = scale
        }
    }

    private fun capturePhotoFromTextureView(result: MethodChannel.Result) {
        val rawBitmap: Bitmap? = textureView.bitmap
        if (rawBitmap == null) {
            result.error("CAPTURE_FAILED", "Camera preview frame is not ready yet", null)
            return
        }

        val scale = 1.0f + (currentLinearZoom * 4.0f)

        ioExecutor.execute {
            var outputBitmap: Bitmap = rawBitmap
            try {
                if (scale > 1.01f) {
                    val cropW = (rawBitmap.width / scale).toInt().coerceAtLeast(1)
                    val cropH = (rawBitmap.height / scale).toInt().coerceAtLeast(1)
                    val startX = ((rawBitmap.width - cropW) / 2).coerceAtLeast(0)
                    val startY = ((rawBitmap.height - cropH) / 2).coerceAtLeast(0)
                    outputBitmap = Bitmap.createBitmap(rawBitmap, startX, startY, cropW, cropH)
                }

                val outFile = createCaptureFile(isVideo = false)
                FileOutputStream(outFile).use { stream ->
                    outputBitmap.compress(Bitmap.CompressFormat.JPEG, 95, stream)
                    stream.flush()
                }
                if (outputBitmap !== rawBitmap) {
                    outputBitmap.recycle()
                }
                rawBitmap.recycle()
                mainHandler.post { result.success(outFile.absolutePath) }
            } catch (e: Throwable) {
                if (outputBitmap !== rawBitmap) {
                    outputBitmap.recycle()
                }
                rawBitmap.recycle()
                mainHandler.post {
                    result.error("CAPTURE_ERROR", e.message ?: "Failed to save photo", null)
                }
            }
        }
    }

    private fun startVideoRecording(result: MethodChannel.Result) {
        if (isRecording) {
            result.success(true)
            return
        }

        val session = cameraKitSession
        if (session == null) {
            result.error("NO_SESSION", "Camera Kit session is not active", null)
            return
        }

        ioExecutor.execute {
            try {
                val videoFile = createCaptureFile(isVideo = true)
                val hasAudioPermission = ContextCompat.checkSelfPermission(
                    activity,
                    Manifest.permission.RECORD_AUDIO
                ) == PackageManager.PERMISSION_GRANTED

                val width = 720
                val height = 1280

                val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    MediaRecorder(activity)
                } else {
                    @Suppress("DEPRECATION")
                    MediaRecorder()
                }

                if (hasAudioPermission) {
                    recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
                }
                recorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
                recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                recorder.setOutputFile(videoFile.absolutePath)
                recorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
                if (hasAudioPermission) {
                    recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                    recorder.setAudioEncodingBitRate(128000)
                    recorder.setAudioSamplingRate(44100)
                }
                recorder.setVideoEncodingBitRate(5_000_000)
                recorder.setVideoFrameRate(30)
                recorder.setVideoSize(width, height)
                recorder.prepare()

                val output = ImageProcessor.Output(
                    surface = recorder.surface,
                    purpose = ImageProcessor.Output.Purpose.RECORDING
                )
                val connection = session.processor.connectOutput(output)

                recorder.start()

                mediaRecorder = recorder
                recordingConnection = connection
                activeVideoFile = videoFile
                isRecording = true

                mainHandler.post { result.success(true) }
            } catch (e: Throwable) {
                cleanupRecorderOnError()
                mainHandler.post {
                    result.error("RECORD_START_ERROR", e.message ?: "Failed to start recording", null)
                }
            }
        }
    }

    private fun stopVideoRecording(result: MethodChannel.Result) {
        if (!isRecording) {
            result.success(null)
            return
        }

        ioExecutor.execute {
            val savedPath = activeVideoFile?.absolutePath
            try {
                recordingConnection?.close()
                recordingConnection = null

                mediaRecorder?.apply {
                    try {
                        stop()
                    } catch (_: Throwable) {
                        // Stop can fail if recording duration was < 300ms.
                    }
                    reset()
                    release()
                }
                mediaRecorder = null
                isRecording = false

                val validFile = savedPath?.let { File(it) }
                if (validFile != null && validFile.exists() && validFile.length() > 0) {
                    mainHandler.post { result.success(validFile.absolutePath) }
                } else {
                    validFile?.delete()
                    mainHandler.post { result.success(null) }
                }
            } catch (e: Throwable) {
                cleanupRecorderOnError()
                mainHandler.post {
                    result.error("RECORD_STOP_ERROR", e.message ?: "Failed to stop recording", null)
                }
            } finally {
                activeVideoFile = null
            }
        }
    }

    private fun cleanupRecorderOnError() {
        try {
            recordingConnection?.close()
        } catch (_: Throwable) {
        }
        recordingConnection = null

        try {
            mediaRecorder?.reset()
            mediaRecorder?.release()
        } catch (_: Throwable) {
        }
        mediaRecorder = null
        isRecording = false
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
            methodChannel.invokeMethod(method, arguments)
        }
    }

    override fun getView(): View = rootContainer

    override fun dispose() {
        methodChannel.setMethodCallHandler(null)
        cleanupRecorderOnError()
        try {
            lensesSubscription?.close()
        } catch (_: Throwable) {
        }
        try {
            previewConnection?.close()
        } catch (_: Throwable) {
        }
        try {
            cameraKitSession?.close()
        } catch (_: Throwable) {
        }
        ioExecutor.shutdown()
    }
}
