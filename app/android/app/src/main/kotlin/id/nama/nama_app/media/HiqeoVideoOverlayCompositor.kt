package id.nama.nama_app.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.GLUtils
import android.opengl.Matrix
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.max

/**
 * Kompositor video H.264/MP4 berbasis Android SDK murni (MediaExtractor + MediaCodec +
 * EGL14/GLES20 + MediaMuxer) untuk menggabungkan video latar (dengan cover-fit, zoom,
 * dan pan offset) bersama lapisan PNG overlay transparan kartu bagikan Hiqeo.
 */
object HiqeoVideoOverlayCompositor {
    private const val TIMEOUT_US = 10_000L
    private const val FRAME_WAIT_TIMEOUT_MS = 3_000L
    private const val DEFAULT_FRAME_RATE = 30
    private const val DEFAULT_BITRATE_BPS = 5_500_000
    private const val EGL_RECORDABLE_ANDROID = 0x3142

    fun composite(
        cacheDir: File,
        sourceVideoPath: String,
        overlayPngPath: String,
        outputPath: String,
        width: Int,
        height: Int,
        mediaScale: Double,
        mediaOffsetDx: Double,
        mediaOffsetDy: Double,
    ): String? {
        val srcFile = File(sourceVideoPath)
        val overlayFile = File(overlayPngPath)
        if (!srcFile.exists() || srcFile.length() <= 0L) return null
        if (!overlayFile.exists() || overlayFile.length() <= 0L) return null

        val outFile = File(outputPath)
        val cacheCanonical = try {
            cacheDir.canonicalPath
        } catch (_: Throwable) {
            return null
        }
        val outCanonical = try {
            outFile.canonicalPath
        } catch (_: Throwable) {
            return null
        }
        if (!outCanonical.startsWith(cacheCanonical + File.separator)) {
            return null
        }
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        val outWidth = makeEven(width.coerceIn(180, 1080))
        val outHeight = makeEven(height.coerceIn(320, 1920))

        val overlayBitmap = BitmapFactory.decodeFile(overlayPngPath) ?: return null
        val meta = readMetadata(sourceVideoPath)
        if (meta == null || meta.width <= 0 || meta.height <= 0) {
            overlayBitmap.recycle()
            return null
        }

        val inspectExtractor = MediaExtractor()
        var videoTrackIndex = -1
        var audioTrackIndex = -1
        var srcVideoFormat: MediaFormat? = null
        var srcAudioFormat: MediaFormat? = null
        try {
            inspectExtractor.setDataSource(sourceVideoPath)
            for (i in 0 until inspectExtractor.trackCount) {
                val fmt = inspectExtractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (videoTrackIndex < 0 && mime.startsWith("video/")) {
                    videoTrackIndex = i
                    srcVideoFormat = fmt
                } else if (audioTrackIndex < 0 && mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    srcAudioFormat = fmt
                }
            }
        } catch (_: Throwable) {
            overlayBitmap.recycle()
            return null
        } finally {
            try {
                inspectExtractor.release()
            } catch (_: Throwable) {
            }
        }

        val videoFormat = srcVideoFormat ?: run {
            overlayBitmap.recycle()
            return null
        }
        val videoMime = videoFormat.getString(MediaFormat.KEY_MIME) ?: run {
            overlayBitmap.recycle()
            return null
        }

        val rotation = when {
            meta.rotation != 0 -> meta.rotation
            videoFormat.containsKey(MediaFormat.KEY_ROTATION) ->
                videoFormat.getInteger(MediaFormat.KEY_ROTATION)
            else -> 0
        }
        val frameRate = if (videoFormat.containsKey(MediaFormat.KEY_FRAME_RATE)) {
            videoFormat.getInteger(MediaFormat.KEY_FRAME_RATE).coerceIn(15, 60)
        } else {
            DEFAULT_FRAME_RATE
        }

        val success = try {
            transcodeComposite(
                sourceVideoPath = sourceVideoPath,
                outFile = outFile,
                videoTrackIndex = videoTrackIndex,
                audioTrackIndex = audioTrackIndex,
                videoMime = videoMime,
                srcVideoFormat = videoFormat,
                srcAudioFormat = srcAudioFormat,
                srcWidth = meta.width,
                srcHeight = meta.height,
                rotationDegrees = rotation,
                outWidth = outWidth,
                outHeight = outHeight,
                frameRate = frameRate,
                overlayBitmap = overlayBitmap,
                mediaScale = mediaScale.coerceIn(1.0, 4.5).toFloat(),
                mediaOffsetDx = mediaOffsetDx.toFloat(),
                mediaOffsetDy = mediaOffsetDy.toFloat(),
            )
        } finally {
            if (!overlayBitmap.isRecycled) {
                overlayBitmap.recycle()
            }
        }

        if (!success || !outFile.exists() || outFile.length() <= 0L) {
            if (outFile.exists()) outFile.delete()
            return null
        }
        return outFile.absolutePath
    }

    private fun transcodeComposite(
        sourceVideoPath: String,
        outFile: File,
        videoTrackIndex: Int,
        audioTrackIndex: Int,
        videoMime: String,
        srcVideoFormat: MediaFormat,
        srcAudioFormat: MediaFormat?,
        srcWidth: Int,
        srcHeight: Int,
        rotationDegrees: Int,
        outWidth: Int,
        outHeight: Int,
        frameRate: Int,
        overlayBitmap: Bitmap,
        mediaScale: Float,
        mediaOffsetDx: Float,
        mediaOffsetDy: Float,
    ): Boolean {
        var videoExtractor: MediaExtractor? = null
        var audioExtractor: MediaExtractor? = null
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var eglSurface: EglInputSurface? = null
        var renderer: VideoOverlayRenderer? = null
        var surfaceTexture: SurfaceTexture? = null
        var decoderSurface: Surface? = null
        var callbackThread: HandlerThread? = null
        var muxerStarted = false

        try {
            val encFormat = MediaFormat.createVideoFormat(
                MediaFormat.MIMETYPE_VIDEO_AVC,
                outWidth,
                outHeight,
            ).apply {
                setInteger(
                    MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
                )
                setInteger(MediaFormat.KEY_BIT_RATE, DEFAULT_BITRATE_BPS)
                setInteger(MediaFormat.KEY_FRAME_RATE, frameRate)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            }

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            encoder.configure(encFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            val encoderInputSurface = encoder.createInputSurface()
            encoder.start()

            eglSurface = EglInputSurface(encoderInputSurface)
            eglSurface.makeCurrent()

            renderer = VideoOverlayRenderer(
                srcWidth = srcWidth,
                srcHeight = srcHeight,
                rotationDegrees = rotationDegrees,
                outWidth = outWidth,
                outHeight = outHeight,
                mediaScale = mediaScale,
                mediaOffsetDx = mediaOffsetDx,
                mediaOffsetDy = mediaOffsetDy,
                overlayBitmap = overlayBitmap,
            )

            callbackThread = HandlerThread("HiqeoOverlayFrameCb").apply { start() }
            val frameSync = FrameSync()
            surfaceTexture = SurfaceTexture(renderer.videoTextureId).apply {
                setOnFrameAvailableListener(
                    { frameSync.markAvailable() },
                    Handler(callbackThread.looper),
                )
            }
            decoderSurface = Surface(surfaceTexture)

            decoder = MediaCodec.createDecoderByType(videoMime)
            decoder.configure(srcVideoFormat, decoderSurface, null, 0)
            decoder.start()

            videoExtractor = MediaExtractor().apply {
                setDataSource(sourceVideoPath)
                selectTrack(videoTrackIndex)
            }

            muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val pendingAudioFormat = srcAudioFormat
            var muxerVideoTrack = -1
            var muxerAudioTrack = -1
            var videoInputDone = false
            var decoderDone = false
            var encoderDone = false
            var lastVideoPtsUs = -1L
            val decoderInfo = MediaCodec.BufferInfo()
            val encoderInfo = MediaCodec.BufferInfo()
            val stMatrix = FloatArray(16)

            while (!encoderDone) {
                if (!videoInputDone) {
                    val inIdx = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (inIdx >= 0) {
                        val inBuf = decoder.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = videoExtractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                decoder.queueInputBuffer(
                                    inIdx,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                videoInputDone = true
                            } else {
                                val ptsUs = videoExtractor.sampleTime.coerceAtLeast(0L)
                                decoder.queueInputBuffer(inIdx, 0, sampleSize, ptsUs, 0)
                                videoExtractor.advance()
                            }
                        }
                    }
                }

                if (!decoderDone) {
                    val decIdx = decoder.dequeueOutputBuffer(decoderInfo, TIMEOUT_US)
                    when {
                        decIdx >= 0 -> {
                            val doRender = decoderInfo.size > 0 &&
                                (decoderInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0
                            decoder.releaseOutputBuffer(decIdx, doRender)
                            if (doRender) {
                                if (frameSync.awaitNewImage(FRAME_WAIT_TIMEOUT_MS)) {
                                    surfaceTexture.updateTexImage()
                                    surfaceTexture.getTransformMatrix(stMatrix)
                                    renderer.drawFrame(stMatrix, outWidth, outHeight)
                                    eglSurface.setPresentationTime(decoderInfo.presentationTimeUs * 1000L)
                                    eglSurface.swapBuffers()
                                }
                            }
                            if ((decoderInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                decoderDone = true
                                encoder.signalEndOfInputStream()
                            }
                        }
                    }
                }

                var draining = true
                while (draining) {
                    val encIdx = encoder.dequeueOutputBuffer(encoderInfo, TIMEOUT_US)
                    when {
                        encIdx == MediaCodec.INFO_TRY_AGAIN_LATER -> draining = false
                        encIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            if (!muxerStarted) {
                                muxerVideoTrack = muxer.addTrack(encoder.outputFormat)
                                if (pendingAudioFormat != null && audioTrackIndex >= 0) {
                                    muxerAudioTrack = try {
                                        muxer.addTrack(pendingAudioFormat)
                                    } catch (_: Throwable) {
                                        -1
                                    }
                                }
                                muxer.start()
                                muxerStarted = true
                            }
                        }
                        encIdx >= 0 -> {
                            val encodedData = encoder.getOutputBuffer(encIdx)
                            val isConfig = (encoderInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                            if (encodedData != null && encoderInfo.size > 0 && !isConfig && muxerStarted && muxerVideoTrack >= 0) {
                                encodedData.position(encoderInfo.offset)
                                encodedData.limit(encoderInfo.offset + encoderInfo.size)
                                val safePts = if (lastVideoPtsUs >= 0L && encoderInfo.presentationTimeUs <= lastVideoPtsUs) {
                                    lastVideoPtsUs + 1L
                                } else {
                                    encoderInfo.presentationTimeUs.coerceAtLeast(0L)
                                }
                                encoderInfo.presentationTimeUs = safePts
                                lastVideoPtsUs = safePts
                                muxer.writeSampleData(muxerVideoTrack, encodedData, encoderInfo)
                            }
                            encoder.releaseOutputBuffer(encIdx, false)
                            if ((encoderInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                encoderDone = true
                                draining = false
                            }
                        }
                        else -> draining = false
                    }
                }
            }

            // Passthrough audio asli jika track audio tersedia.
            if (muxerStarted && muxerAudioTrack >= 0 && audioTrackIndex >= 0) {
                audioExtractor = MediaExtractor().apply {
                    setDataSource(sourceVideoPath)
                    selectTrack(audioTrackIndex)
                }
                val audioBuf = ByteBuffer.allocateDirect(512 * 1024)
                val audioInfo = MediaCodec.BufferInfo()
                var lastAudioPtsUs = -1L
                while (true) {
                    audioBuf.clear()
                    val size = audioExtractor.readSampleData(audioBuf, 0)
                    if (size < 0) break
                    val rawPts = audioExtractor.sampleTime.coerceAtLeast(0L)
                    val safePts = if (lastAudioPtsUs >= 0L && rawPts <= lastAudioPtsUs) {
                        lastAudioPtsUs + 1L
                    } else {
                        rawPts
                    }
                    lastAudioPtsUs = safePts
                    audioInfo.offset = 0
                    audioInfo.size = size
                    audioInfo.presentationTimeUs = safePts
                    audioInfo.flags = audioExtractor.sampleFlags
                    muxer.writeSampleData(muxerAudioTrack, audioBuf, audioInfo)
                    if (!audioExtractor.advance()) break
                }
            }

            return muxerStarted && lastVideoPtsUs >= 0L
        } catch (_: Throwable) {
            return false
        } finally {
            try {
                videoExtractor?.release()
            } catch (_: Throwable) {
            }
            try {
                audioExtractor?.release()
            } catch (_: Throwable) {
            }
            try {
                decoder?.stop()
            } catch (_: Throwable) {
            }
            try {
                decoder?.release()
            } catch (_: Throwable) {
            }
            try {
                encoder?.stop()
            } catch (_: Throwable) {
            }
            try {
                encoder?.release()
            } catch (_: Throwable) {
            }
            try {
                decoderSurface?.release()
            } catch (_: Throwable) {
            }
            try {
                surfaceTexture?.release()
            } catch (_: Throwable) {
            }
            try {
                renderer?.release()
            } catch (_: Throwable) {
            }
            try {
                eglSurface?.release()
            } catch (_: Throwable) {
            }
            try {
                callbackThread?.quitSafely()
            } catch (_: Throwable) {
            }
            try {
                if (muxerStarted) muxer?.stop()
            } catch (_: Throwable) {
            }
            try {
                muxer?.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun readMetadata(sourcePath: String): VideoMeta? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(sourcePath)
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            VideoMeta(width, height, rotation)
        } catch (_: Throwable) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun makeEven(value: Int): Int = (value / 2) * 2

    private data class VideoMeta(
        val width: Int,
        val height: Int,
        val rotation: Int,
    )

    private class FrameSync {
        private val lock = ReentrantLock()
        private val condition = lock.newCondition()
        private var available = false

        fun markAvailable() {
            lock.withLock {
                available = true
                condition.signalAll()
            }
        }

        fun awaitNewImage(timeoutMs: Long): Boolean {
            lock.withLock {
                val deadlineNs = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
                while (!available) {
                    val remainingNs = deadlineNs - System.nanoTime()
                    if (remainingNs <= 0L) return false
                    condition.awaitNanos(remainingNs)
                }
                available = false
                return true
            }
        }
    }

    private class EglInputSurface(private var surface: Surface?) {
        private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
        private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
        private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

        init {
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (eglDisplay === EGL14.EGL_NO_DISPLAY) {
                throw IllegalStateException("Unable to get EGL14 display")
            }
            val version = IntArray(2)
            if (!EGL14.eglInitialize(eglDisplay, version, 0, version, 1)) {
                throw IllegalStateException("Unable to initialize EGL14")
            }
            val attribList = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL_RECORDABLE_ANDROID, 1,
                EGL14.EGL_NONE,
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val numConfigs = IntArray(1)
            if (!EGL14.eglChooseConfig(eglDisplay, attribList, 0, configs, 0, 1, numConfigs, 0) ||
                numConfigs[0] <= 0 || configs[0] == null
            ) {
                throw IllegalStateException("Unable to choose recordable EGLConfig")
            }
            val ctxAttribs = intArrayOf(
                EGL14.EGL_CONTEXT_CLIENT_VERSION, 2,
                EGL14.EGL_NONE,
            )
            eglContext = EGL14.eglCreateContext(eglDisplay, configs[0], EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
            eglSurface = EGL14.eglCreateWindowSurface(
                eglDisplay,
                configs[0],
                surface,
                intArrayOf(EGL14.EGL_NONE),
                0,
            )
        }

        fun makeCurrent() {
            if (!EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)) {
                throw IllegalStateException("eglMakeCurrent failed")
            }
        }

        fun setPresentationTime(nsecs: Long) {
            EGLExt.eglPresentationTimeANDROID(eglDisplay, eglSurface, nsecs)
        }

        fun swapBuffers(): Boolean = EGL14.eglSwapBuffers(eglDisplay, eglSurface)

        fun release() {
            if (eglDisplay !== EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(
                    eglDisplay,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT,
                )
                if (eglSurface !== EGL14.EGL_NO_SURFACE) {
                    EGL14.eglDestroySurface(eglDisplay, eglSurface)
                }
                if (eglContext !== EGL14.EGL_NO_CONTEXT) {
                    EGL14.eglDestroyContext(eglDisplay, eglContext)
                }
                EGL14.eglReleaseThread()
                EGL14.eglTerminate(eglDisplay)
            }
            surface?.release()
            surface = null
            eglDisplay = EGL14.EGL_NO_DISPLAY
            eglContext = EGL14.EGL_NO_CONTEXT
            eglSurface = EGL14.EGL_NO_SURFACE
        }
    }

    /**
     * Renderer GLES20 2-pass:
     * Pass 1: Video eksternal OES (rotasi + cover-fit + zoom + clamped pan).
     * Pass 2: Overlay PNG transparan alpha-blended penuh di atas frame video.
     */
    private class VideoOverlayRenderer(
        srcWidth: Int,
        srcHeight: Int,
        rotationDegrees: Int,
        outWidth: Int,
        outHeight: Int,
        mediaScale: Float,
        mediaOffsetDx: Float,
        mediaOffsetDy: Float,
        overlayBitmap: Bitmap,
    ) {
        private val videoQuad = floatArrayOf(
            -1f, -1f, 0f, 0f,
             1f, -1f, 1f, 0f,
            -1f,  1f, 0f, 1f,
             1f,  1f, 1f, 1f,
        )
        // Flip sumbu Y untuk Bitmap overlay (origin kiri-atas -> GL kiri-bawah).
        private val overlayQuad = floatArrayOf(
            -1f, -1f, 0f, 1f,
             1f, -1f, 1f, 1f,
            -1f,  1f, 0f, 0f,
             1f,  1f, 1f, 0f,
        )

        private val videoVertices: FloatBuffer = ByteBuffer
            .allocateDirect(videoQuad.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(videoQuad)
                position(0)
            }

        private val overlayVertices: FloatBuffer = ByteBuffer
            .allocateDirect(overlayQuad.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(overlayQuad)
                position(0)
            }

        private val videoMvpMatrix = FloatArray(16)
        private var videoProgram = 0
        private var videoMvpHandle = 0
        private var videoStHandle = 0
        private var videoPosHandle = 0
        private var videoUvHandle = 0

        private var overlayProgram = 0
        private var overlayPosHandle = 0
        private var overlayUvHandle = 0
        private var overlaySamplerHandle = 0

        var videoTextureId = 0
            private set
        private var overlayTextureId = 0

        init {
            val normRot = ((rotationDegrees % 360) + 360) % 360
            val dispW = if (normRot == 90 || normRot == 270) srcHeight.toFloat() else srcWidth.toFloat()
            val dispH = if (normRot == 90 || normRot == 270) srcWidth.toFloat() else srcHeight.toFloat()
            val mediaRatio = (dispW / max(1f, dispH)).coerceIn(0.25f, 4.0f)
            val outRatio = outWidth.toFloat() / max(1f, outHeight.toFloat())

            val baseScaleX: Float
            val baseScaleY: Float
            if (mediaRatio > outRatio) {
                baseScaleX = mediaRatio / outRatio
                baseScaleY = 1.0f
            } else {
                baseScaleX = 1.0f
                baseScaleY = outRatio / mediaRatio
            }
            val scaleX = baseScaleX * mediaScale
            val scaleY = baseScaleY * mediaScale

            // Clamp pan offset sama persis dengan ShareCardMediaLayer Flutter (-1..1 NDC).
            val maxTxNdc = max(0f, scaleX - 1f)
            val maxTyNdc = max(0f, scaleY - 1f)
            val txNdc = (mediaOffsetDx * 2f).coerceIn(-maxTxNdc, maxTxNdc)
            val tyNdc = (-mediaOffsetDy * 2f).coerceIn(-maxTyNdc, maxTyNdc)

            Matrix.setIdentityM(videoMvpMatrix, 0)
            Matrix.translateM(videoMvpMatrix, 0, txNdc, tyNdc, 0f)
            Matrix.scaleM(videoMvpMatrix, 0, scaleX, scaleY, 1f)
            if (normRot != 0) {
                Matrix.rotateM(videoMvpMatrix, 0, -normRot.toFloat(), 0f, 0f, 1f)
            }

            videoProgram = createProgram(VIDEO_VERTEX_SHADER, VIDEO_FRAGMENT_SHADER)
            videoPosHandle = GLES20.glGetAttribLocation(videoProgram, "aPosition")
            videoUvHandle = GLES20.glGetAttribLocation(videoProgram, "aTextureCoord")
            videoMvpHandle = GLES20.glGetUniformLocation(videoProgram, "uMVPMatrix")
            videoStHandle = GLES20.glGetUniformLocation(videoProgram, "uSTMatrix")

            overlayProgram = createProgram(OVERLAY_VERTEX_SHADER, OVERLAY_FRAGMENT_SHADER)
            overlayPosHandle = GLES20.glGetAttribLocation(overlayProgram, "aPosition")
            overlayUvHandle = GLES20.glGetAttribLocation(overlayProgram, "aTexCoord")
            overlaySamplerHandle = GLES20.glGetUniformLocation(overlayProgram, "uTexture")

            val textures = IntArray(2)
            GLES20.glGenTextures(2, textures, 0)
            videoTextureId = textures[0]
            overlayTextureId = textures[1]

            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, videoTextureId)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)

            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, overlayTextureId)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, overlayBitmap, 0)
        }

        fun drawFrame(stMatrix: FloatArray, width: Int, height: Int) {
            GLES20.glViewport(0, 0, width, height)
            GLES20.glClearColor(0f, 0f, 0f, 1f)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)

            // Pass 1: Video backdrop
            GLES20.glDisable(GLES20.GL_BLEND)
            GLES20.glUseProgram(videoProgram)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, videoTextureId)

            videoVertices.position(0)
            GLES20.glVertexAttribPointer(videoPosHandle, 2, GLES20.GL_FLOAT, false, 16, videoVertices)
            GLES20.glEnableVertexAttribArray(videoPosHandle)

            videoVertices.position(2)
            GLES20.glVertexAttribPointer(videoUvHandle, 2, GLES20.GL_FLOAT, false, 16, videoVertices)
            GLES20.glEnableVertexAttribArray(videoUvHandle)

            GLES20.glUniformMatrix4fv(videoMvpHandle, 1, false, videoMvpMatrix, 0)
            GLES20.glUniformMatrix4fv(videoStHandle, 1, false, stMatrix, 0)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            GLES20.glDisableVertexAttribArray(videoPosHandle)
            GLES20.glDisableVertexAttribArray(videoUvHandle)

            // Pass 2: Transparent PNG overlay alpha blend
            GLES20.glEnable(GLES20.GL_BLEND)
            GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)
            GLES20.glUseProgram(overlayProgram)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, overlayTextureId)
            GLES20.glUniform1i(overlaySamplerHandle, 0)

            overlayVertices.position(0)
            GLES20.glVertexAttribPointer(overlayPosHandle, 2, GLES20.GL_FLOAT, false, 16, overlayVertices)
            GLES20.glEnableVertexAttribArray(overlayPosHandle)

            overlayVertices.position(2)
            GLES20.glVertexAttribPointer(overlayUvHandle, 2, GLES20.GL_FLOAT, false, 16, overlayVertices)
            GLES20.glEnableVertexAttribArray(overlayUvHandle)

            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            GLES20.glDisableVertexAttribArray(overlayPosHandle)
            GLES20.glDisableVertexAttribArray(overlayUvHandle)
            GLES20.glDisable(GLES20.GL_BLEND)
            GLES20.glFinish()
        }

        fun release() {
            if (videoProgram != 0) {
                GLES20.glDeleteProgram(videoProgram)
                videoProgram = 0
            }
            if (overlayProgram != 0) {
                GLES20.glDeleteProgram(overlayProgram)
                overlayProgram = 0
            }
            if (videoTextureId != 0 || overlayTextureId != 0) {
                GLES20.glDeleteTextures(2, intArrayOf(videoTextureId, overlayTextureId), 0)
                videoTextureId = 0
                overlayTextureId = 0
            }
        }

        private fun loadShader(type: Int, source: String): Int {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            val compiled = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, compiled, 0)
            if (compiled[0] == 0) {
                val info = GLES20.glGetShaderInfoLog(shader)
                GLES20.glDeleteShader(shader)
                throw IllegalStateException("Shader compile error: $info")
            }
            return shader
        }

        private fun createProgram(vsSource: String, fsSource: String): Int {
            val vs = loadShader(GLES20.GL_VERTEX_SHADER, vsSource)
            val fs = loadShader(GLES20.GL_FRAGMENT_SHADER, fsSource)
            val prog = GLES20.glCreateProgram()
            GLES20.glAttachShader(prog, vs)
            GLES20.glAttachShader(prog, fs)
            GLES20.glLinkProgram(prog)
            val status = IntArray(1)
            GLES20.glGetProgramiv(prog, GLES20.GL_LINK_STATUS, status, 0)
            if (status[0] != GLES20.GL_TRUE) {
                val info = GLES20.glGetProgramInfoLog(prog)
                GLES20.glDeleteProgram(prog)
                throw IllegalStateException("Program link error: $info")
            }
            GLES20.glDeleteShader(vs)
            GLES20.glDeleteShader(fs)
            return prog
        }

        companion object {
            private const val VIDEO_VERTEX_SHADER =
                """
                uniform mat4 uMVPMatrix;
                uniform mat4 uSTMatrix;
                attribute vec4 aPosition;
                attribute vec4 aTextureCoord;
                varying vec2 vTextureCoord;
                void main() {
                    gl_Position = uMVPMatrix * aPosition;
                    vTextureCoord = (uSTMatrix * aTextureCoord).xy;
                }
                """

            private const val VIDEO_FRAGMENT_SHADER =
                """
                #extension GL_OES_EGL_image_external : require
                precision mediump float;
                varying vec2 vTextureCoord;
                uniform samplerExternalOES sTexture;
                void main() {
                    gl_FragColor = texture2D(sTexture, vTextureCoord);
                }
                """

            private const val OVERLAY_VERTEX_SHADER =
                """
                attribute vec2 aPosition;
                attribute vec2 aTexCoord;
                varying vec2 vTexCoord;
                void main() {
                    gl_Position = vec4(aPosition, 0.0, 1.0);
                    vTexCoord = aTexCoord;
                }
                """

            private const val OVERLAY_FRAGMENT_SHADER =
                """
                precision mediump float;
                varying vec2 vTexCoord;
                uniform sampler2D uTexture;
                void main() {
                    gl_FragColor = texture2D(uTexture, vTexCoord);
                }
                """
        }
    }
}
