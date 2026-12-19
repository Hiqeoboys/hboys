package id.nama.nama_app.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.opengl.GLUtils
import android.view.Surface
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * Encoder video H.264/MP4 ringan berbasis Android SDK murni (MediaCodec + EGL14/GLES20 + MediaMuxer)
 * untuk mengubah urutan frame PNG/JPEG (mis. replay rute 9:16) menjadi berkas MP4 standar.
 */
object HiqeoFramesToVideoEncoder {
    private const val TIMEOUT_US = 10_000L
    private const val EGL_RECORDABLE_ANDROID = 0x3142

    fun encode(
        cacheDir: File,
        framePaths: List<String>,
        outputPath: String,
        width: Int,
        height: Int,
        fps: Int,
        bitrateBps: Int,
    ): String? {
        if (framePaths.isEmpty()) return null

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
        // Pastikan berkas keluaran tetap berada di dalam cacheDir aplikasi.
        if (!outCanonical.startsWith(cacheCanonical + File.separator)) {
            return null
        }
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        val outWidth = makeEven(width.coerceIn(180, 1080))
        val outHeight = makeEven(height.coerceIn(320, 1920))
        val safeFps = fps.coerceIn(12, 60)
        val safeBitrate = bitrateBps.coerceIn(1_000_000, 10_000_000)

        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var eglState: EglSurfaceContext? = null
        var renderer: BitmapQuadRenderer? = null
        var muxerStarted = false

        try {
            val format = MediaFormat.createVideoFormat(
                MediaFormat.MIMETYPE_VIDEO_AVC,
                outWidth,
                outHeight,
            ).apply {
                setInteger(
                    MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
                )
                setInteger(MediaFormat.KEY_BIT_RATE, safeBitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, safeFps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            }

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            val inputSurface = encoder.createInputSurface()
            eglState = EglSurfaceContext(inputSurface)
            eglState.makeCurrent()
            encoder.start()

            renderer = BitmapQuadRenderer()
            muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val bufferInfo = MediaCodec.BufferInfo()
            val muxerTrackRef = intArrayOf(-1)
            val muxerStartedRef = booleanArrayOf(false)
            val lastPtsUsRef = longArrayOf(-1L)
            val frameDurationNs = 1_000_000_000L / safeFps.toLong()
            var writtenFrames = 0

            for (path in framePaths) {
                val frameFile = File(path)
                if (!frameFile.exists() || frameFile.length() <= 0L) continue
                val bitmap = BitmapFactory.decodeFile(path) ?: continue
                try {
                    renderer.draw(bitmap, outWidth, outHeight)
                    eglState.setPresentationTime(writtenFrames.toLong() * frameDurationNs)
                    eglState.swapBuffers()
                    writtenFrames++
                } finally {
                    if (!bitmap.isRecycled) {
                        bitmap.recycle()
                    }
                }
                drainEncoder(
                    encoder = encoder,
                    muxer = muxer,
                    bufferInfo = bufferInfo,
                    muxerTrackRef = muxerTrackRef,
                    muxerStartedRef = muxerStartedRef,
                    lastPtsUsRef = lastPtsUsRef,
                    endOfStream = false,
                )
            }

            if (writtenFrames == 0) return null

            encoder.signalEndOfInputStream()
            drainEncoder(
                encoder = encoder,
                muxer = muxer,
                bufferInfo = bufferInfo,
                muxerTrackRef = muxerTrackRef,
                muxerStartedRef = muxerStartedRef,
                lastPtsUsRef = lastPtsUsRef,
                endOfStream = true,
            )
            muxerStarted = muxerStartedRef[0]
            if (!muxerStarted) return null
        } catch (_: Throwable) {
            if (outFile.exists()) outFile.delete()
            return null
        } finally {
            try {
                renderer?.release()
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
                eglState?.release()
            } catch (_: Throwable) {
            }
            if (muxerStarted) {
                try {
                    muxer?.stop()
                } catch (_: Throwable) {
                }
            }
            try {
                muxer?.release()
            } catch (_: Throwable) {
            }
        }

        if (!outFile.exists() || outFile.length() <= 0L) {
            if (outFile.exists()) outFile.delete()
            return null
        }
        return outFile.absolutePath
    }

    private fun drainEncoder(
        encoder: MediaCodec,
        muxer: MediaMuxer,
        bufferInfo: MediaCodec.BufferInfo,
        muxerTrackRef: IntArray,
        muxerStartedRef: BooleanArray,
        lastPtsUsRef: LongArray,
        endOfStream: Boolean,
    ) {
        var emptySpins = 0
        while (true) {
            val timeout = if (endOfStream) TIMEOUT_US else 0L
            val outIdx = encoder.dequeueOutputBuffer(bufferInfo, timeout)
            when {
                outIdx == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream) return
                    emptySpins++
                    if (emptySpins > 250) return
                }
                outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    if (!muxerStartedRef[0]) {
                        muxerTrackRef[0] = muxer.addTrack(encoder.outputFormat)
                        muxer.start()
                        muxerStartedRef[0] = true
                    }
                }
                outIdx >= 0 -> {
                    emptySpins = 0
                    val encodedData = encoder.getOutputBuffer(outIdx)
                    val isConfig = (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                    if (encodedData != null && bufferInfo.size > 0 && !isConfig && muxerStartedRef[0]) {
                        encodedData.position(bufferInfo.offset)
                        encodedData.limit(bufferInfo.offset + bufferInfo.size)
                        val safePts = if (bufferInfo.presentationTimeUs <= lastPtsUsRef[0]) {
                            lastPtsUsRef[0] + 1L
                        } else {
                            bufferInfo.presentationTimeUs
                        }
                        bufferInfo.presentationTimeUs = safePts
                        lastPtsUsRef[0] = safePts
                        muxer.writeSampleData(muxerTrackRef[0], encodedData, bufferInfo)
                    }
                    encoder.releaseOutputBuffer(outIdx, false)
                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        return
                    }
                }
            }
        }
    }

    private fun makeEven(value: Int): Int = (value / 2) * 2

    private class EglSurfaceContext(private var surface: Surface?) {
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
            val attribs = intArrayOf(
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
            if (!EGL14.eglChooseConfig(eglDisplay, attribs, 0, configs, 0, 1, numConfigs, 0) ||
                numConfigs[0] <= 0 || configs[0] == null
            ) {
                throw IllegalStateException("Unable to select recordable EGLConfig")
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

    private class BitmapQuadRenderer {
        // Flip sumbu Y koordinat tekstur karena Bitmap berorigin kiri-atas sedangkan OpenGL kiri-bawah.
        private val quadData = floatArrayOf(
            -1.0f, -1.0f, 0.0f, 1.0f,
             1.0f, -1.0f, 1.0f, 1.0f,
            -1.0f,  1.0f, 0.0f, 0.0f,
             1.0f,  1.0f, 1.0f, 0.0f,
        )
        private val vertexBuffer: FloatBuffer = ByteBuffer
            .allocateDirect(quadData.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply {
                put(quadData)
                position(0)
            }

        private val program: Int
        private val textureId: Int
        private val posLoc: Int
        private val uvLoc: Int
        private val samplerLoc: Int

        init {
            val vs = compileShader(
                GLES20.GL_VERTEX_SHADER,
                """
                attribute vec2 aPosition;
                attribute vec2 aTexCoord;
                varying vec2 vTexCoord;
                void main() {
                    gl_Position = vec4(aPosition, 0.0, 1.0);
                    vTexCoord = aTexCoord;
                }
                """.trimIndent(),
            )
            val fs = compileShader(
                GLES20.GL_FRAGMENT_SHADER,
                """
                precision mediump float;
                varying vec2 vTexCoord;
                uniform sampler2D uTexture;
                void main() {
                    gl_FragColor = texture2D(uTexture, vTexCoord);
                }
                """.trimIndent(),
            )
            program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program, vs)
            GLES20.glAttachShader(program, fs)
            GLES20.glLinkProgram(program)
            GLES20.glDeleteShader(vs)
            GLES20.glDeleteShader(fs)

            posLoc = GLES20.glGetAttribLocation(program, "aPosition")
            uvLoc = GLES20.glGetAttribLocation(program, "aTexCoord")
            samplerLoc = GLES20.glGetUniformLocation(program, "uTexture")

            val textures = IntArray(1)
            GLES20.glGenTextures(1, textures, 0)
            textureId = textures[0]
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        }

        fun draw(bitmap: Bitmap, outWidth: Int, outHeight: Int) {
            GLES20.glViewport(0, 0, outWidth, outHeight)
            GLES20.glClearColor(0.03f, 0.04f, 0.07f, 1.0f)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)

            GLES20.glUseProgram(program)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bitmap, 0)
            GLES20.glUniform1i(samplerLoc, 0)

            vertexBuffer.position(0)
            GLES20.glEnableVertexAttribArray(posLoc)
            GLES20.glVertexAttribPointer(posLoc, 2, GLES20.GL_FLOAT, false, 16, vertexBuffer)

            vertexBuffer.position(2)
            GLES20.glEnableVertexAttribArray(uvLoc)
            GLES20.glVertexAttribPointer(uvLoc, 2, GLES20.GL_FLOAT, false, 16, vertexBuffer)

            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            GLES20.glDisableVertexAttribArray(posLoc)
            GLES20.glDisableVertexAttribArray(uvLoc)
        }

        fun release() {
            if (textureId != 0) {
                GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
            }
            if (program != 0) {
                GLES20.glDeleteProgram(program)
            }
        }

        private fun compileShader(type: Int, source: String): Int {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            val status = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, status, 0)
            if (status[0] == 0) {
                GLES20.glDeleteShader(shader)
                throw IllegalStateException("Shader compile failed")
            }
            return shader
        }
    }
}
