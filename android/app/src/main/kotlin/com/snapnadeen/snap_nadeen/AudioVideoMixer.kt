package com.snapnadeen.snap_nadeen

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.max
import kotlin.math.min

/**
 * Native AndroidX Media3 Transformer audio/video mixer.
 *
 * Supports:
 * 1. Mixing background music (trimmed to [startMs]) with a video while independently
 *    balancing original video audio volume and music volume.
 * 2. Converting an edited static photo + trimmed music clip into an MP4 video.
 */
@OptIn(UnstableApi::class)
class AudioVideoMixer(private val context: Context) {

    private val mainHandler = Handler(Looper.getMainLooper())

    fun mixAudioWithVideo(
        videoPath: String,
        audioPath: String,
        startMs: Long,
        videoVolume: Float,
        musicVolume: Float,
        result: MethodChannel.Result
    ) {
        try {
            val videoFile = File(videoPath)
            val audioFile = File(audioPath)
            if (!videoFile.exists() || !audioFile.exists()) {
                result.error("FILE_NOT_FOUND", "Video or audio source file not found", null)
                return
            }

            val videoDurationMs = readDurationMs(videoPath).coerceAtLeast(1000L)
            val audioDurationMs = readDurationMs(audioPath).coerceAtLeast(1000L)
            val videoHasAudio = hasAudioTrack(videoPath)

            val safeStartMs = startMs.coerceIn(0L, max(0L, audioDurationMs - 500L))
            val safeEndMs = min(audioDurationMs, safeStartMs + videoDurationMs)

            val videoItemBuilder = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(videoFile)))
            if (!videoHasAudio || videoVolume <= 0.02f) {
                videoItemBuilder.setRemoveAudio(true)
            } else {
                videoItemBuilder.setEffects(
                    Effects(listOf(buildVolumeProcessor(videoVolume)), emptyList())
                )
            }
            val editedVideo = videoItemBuilder.build()

            val musicMediaItem = MediaItem.Builder()
                .setUri(Uri.fromFile(audioFile))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(safeStartMs)
                        .setEndPositionMs(safeEndMs)
                        .build()
                )
                .build()

            val editedMusic = EditedMediaItem.Builder(musicMediaItem)
                .setRemoveVideo(true)
                .setEffects(
                    Effects(listOf(buildVolumeProcessor(musicVolume)), emptyList())
                )
                .build()

            val videoSeq = EditedMediaItemSequence.Builder(listOf(editedVideo)).build()
            val musicSeq = EditedMediaItemSequence.Builder(listOf(editedMusic)).build()

            val composition = Composition.Builder(listOf(videoSeq, musicSeq)).build()
            val outFile = createOutputFile("MIX_VID")

            runTransformer(composition, outFile, result)
        } catch (e: Throwable) {
            result.error("MIX_ERROR", e.message ?: "Failed to mix audio with video", null)
        }
    }

    fun createVideoFromPhotoAndAudio(
        imagePath: String,
        audioPath: String,
        startMs: Long,
        musicVolume: Float,
        durationMs: Long,
        result: MethodChannel.Result
    ) {
        try {
            val imageFile = File(imagePath)
            val audioFile = File(audioPath)
            if (!imageFile.exists() || !audioFile.exists()) {
                result.error("FILE_NOT_FOUND", "Image or audio source file not found", null)
                return
            }

            val audioDurationMs = readDurationMs(audioPath).coerceAtLeast(1000L)
            val safeStartMs = startMs.coerceIn(0L, max(0L, audioDurationMs - 500L))
            val requestedMs = durationMs.coerceIn(2000L, 15000L)
            val safeEndMs = min(audioDurationMs, safeStartMs + requestedMs)
            val finalDurationMs = max(1000L, safeEndMs - safeStartMs)

            val editedImage = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(imageFile)))
                .setDurationUs(finalDurationMs * 1000L)
                .setFrameRate(30)
                .build()

            val musicMediaItem = MediaItem.Builder()
                .setUri(Uri.fromFile(audioFile))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(safeStartMs)
                        .setEndPositionMs(safeEndMs)
                        .build()
                )
                .build()

            val editedMusic = EditedMediaItem.Builder(musicMediaItem)
                .setRemoveVideo(true)
                .setEffects(
                    Effects(listOf(buildVolumeProcessor(musicVolume)), emptyList())
                )
                .build()

            val imageSeq = EditedMediaItemSequence.Builder(listOf(editedImage)).build()
            val musicSeq = EditedMediaItemSequence.Builder(listOf(editedMusic)).build()
            val composition = Composition.Builder(listOf(imageSeq, musicSeq)).build()

            val outFile = createOutputFile("SNAP_MUSIC")
            runTransformer(composition, outFile, result)
        } catch (e: Throwable) {
            result.error("PHOTO_VIDEO_ERROR", e.message ?: "Failed to create music video", null)
        }
    }

    private fun runTransformer(
        composition: Composition,
        outFile: File,
        result: MethodChannel.Result
    ) {
        mainHandler.post {
            var completed = false
            val transformer = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        if (completed) return
                        completed = true
                        result.success(outFile.absolutePath)
                    }

                    override fun onError(
                        composition: Composition,
                        exportResult: ExportResult,
                        exportException: ExportException
                    ) {
                        if (completed) return
                        completed = true
                        outFile.delete()
                        result.error(
                            "TRANSFORMER_ERROR",
                            exportException.message ?: "Export failed",
                            null
                        )
                    }
                })
                .build()

            transformer.start(composition, outFile.absolutePath)
        }
    }

    private fun buildVolumeProcessor(volume: Float): ChannelMixingAudioProcessor {
        val gain = volume.coerceIn(0.0f, 1.5f)
        return ChannelMixingAudioProcessor().apply {
            // Register BOTH mono->stereo and stereo->stereo so mono & stereo MP3s never fail!
            putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(1, 2).scaleBy(gain))
            putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(2, 2).scaleBy(gain))
        }
    }

    private fun readDurationMs(path: String): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                ?: 10000L
        } catch (_: Throwable) {
            10000L
        } finally {
            try {
                retriever.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun hasAudioTrack(path: String): Boolean {
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(path)
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) return true
            }
            false
        } catch (_: Throwable) {
            false
        } finally {
            try {
                extractor.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun createOutputFile(prefix: String): File {
        val dir = File(context.cacheDir, "snap_nadeen_captures")
        if (!dir.exists()) dir.mkdirs()
        return File(dir, "${prefix}_${System.currentTimeMillis()}.mp4")
    }
}
