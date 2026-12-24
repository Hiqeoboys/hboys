package id.nama.hiqeo.feature.recap.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.CanvasOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.kartu.ui.KartuSharer
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.render.POSTER_HEIGHT
import id.nama.hiqeo.feature.recap.render.POSTER_WIDTH
import id.nama.hiqeo.feature.recap.render.RecapVideoScene
import id.nama.hiqeo.feature.recap.render.captureRouteMap
import id.nama.hiqeo.feature.recap.render.recapRouteCamera
import id.nama.hiqeo.feature.recap.render.replayProgress
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import java.io.File
import java.io.IOException
import javax.inject.Inject
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** [mapMissing]: peta diminta tetapi tidak bisa dimuat, jadi videonya hanya berisi bentuk rute. */
data class RecapVideo(val file: File, val uri: Uri, val mapMissing: Boolean)

/** Video MP4 9:16 dari hari terberat: peta diam dari Mapbox, animasi di Canvas, dan encoder HP lewat Media3 Transformer. */
class RecapVideoExporter @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val tracking: TrackingRepository,
    private val sharer: KartuSharer,
) {
    /** [onProgress] (0..1) dipanggil dari thread encoder, dan baru mulai setelah peta selesai dimuat. */
    suspend fun export(recap: AnnualRecap, hideLocation: Boolean, satellite: Boolean, onProgress: (Float) -> Unit): RecapVideo {
        val day = recap.hardest ?: throw IOException("Tidak ada sesi terberat.")
        val session = tracking.findSession(day.sessionId) ?: throw IOException("Sesi terberat tidak ditemukan.")
        val replay = withContext(Dispatchers.Default) { RouteReplay(session, tracking.points(day.sessionId)) }
        if (!replay.isPlayable) throw IOException("Sesi terberat tidak punya rute.")
        val camera = recapRouteCamera(replay)
        val map = if (hideLocation) null else captureRouteMap(context, camera, satellite)
        val scene = withContext(Dispatchers.Default) { RecapVideoScene(context, recap, day, replay, camera, map, satellite, hideLocation) }
        try {
            val out = sharer.newFile("rekap_${recap.year}.mp4")
            out.file.writeOrDelete { encode(scene, it, onProgress) }
            return RecapVideo(out.file, out.uri, mapMissing = map == null && !hideLocation)
        } finally {
            scene.release()
            map?.recycle()
        }
    }

    // Transformer hanya boleh dipakai dari thread yang membuatnya, termasuk saat dibatalkan.
    @OptIn(UnstableApi::class)
    private suspend fun encode(scene: RecapVideoScene, target: File, onProgress: (Float) -> Unit) = withContext(Dispatchers.Main) {
        val seed = withContext(Dispatchers.IO) { seedImage() }
        val done = CompletableDeferred<Unit>()
        val listener = object : Transformer.Listener {
            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                done.complete(Unit)
            }

            override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                done.completeExceptionally(IOException("Encoder gagal: ${exportException.errorCodeName}", exportException))
            }
        }
        val transformer = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setEncoderFactory(DefaultEncoderFactory.Builder(context).setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(VIDEO_BITRATE).build()).build())
            .addListener(listener)
            .build()
        val overlay = object : CanvasOverlay(/* useInputFrameSize = */ true) {
            override fun onDraw(canvas: Canvas, presentationTimeUs: Long) {
                val t = videoFraction(presentationTimeUs)
                scene.draw(canvas, replayProgress(t))
                onProgress(t)
            }
        }
        val effects = listOf(Presentation.createForWidthAndHeight(POSTER_WIDTH, POSTER_HEIGHT, Presentation.LAYOUT_STRETCH_TO_FIT), OverlayEffect(listOf(overlay)))
        val item = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(seed)).setMimeType(MimeTypes.IMAGE_PNG).setImageDurationMs(VIDEO_MS).build())
            .setFrameRate(VIDEO_FPS)
            .setEffects(Effects(emptyList(), effects))
            .build()
        try {
            transformer.start(item, target.path)
            done.await()
        } finally {
            if (!done.isCompleted) transformer.cancel()
            seed.delete()
        }
    }

    /** Transformer butuh gambar masukan, tetapi setiap frame ditutup penuh oleh lapisan Canvas, jadi isinya tidak penting. */
    private fun seedImage(): File {
        val file = File.createTempFile("rekap", ".png", context.cacheDir)
        val bitmap = Bitmap.createBitmap(18, 32, Bitmap.Config.ARGB_8888)
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
        return file
    }
}

/** Berkas setengah jadi tidak tertinggal bila [write] gagal atau dibatalkan. */
internal suspend fun File.writeOrDelete(write: suspend (File) -> Unit) {
    var finished = false
    try {
        write(this)
        finished = true
    } finally {
        if (!finished) delete()
    }
}

/** 0 di frame pertama dan tepat 1 di frame terakhir. */
internal fun videoFraction(timeUs: Long): Float = (timeUs / (VIDEO_MS * 1000f - 1_000_000f / VIDEO_FPS)).coerceIn(0f, 1f)

internal const val VIDEO_MS = 6_000L
internal const val VIDEO_FPS = 30
private const val VIDEO_BITRATE = 10_000_000
