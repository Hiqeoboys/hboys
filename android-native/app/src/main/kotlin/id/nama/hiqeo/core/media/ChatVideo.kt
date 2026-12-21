package id.nama.hiqeo.core.media

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import androidx.core.graphics.scale
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Konstanta `HiqeoMediaCompressionConfig` Flutter untuk video chat. */
const val CHAT_VIDEO_MAX_SECONDS = 60
const val CHAT_VIDEO_MAX_BYTES = 25 * 1024 * 1024
private const val SAFE_TARGET_VIDEO_BYTES = 23 * 1024 * 1024
private const val VIDEO_MIN_BITRATE = 2_500_000
private const val VIDEO_720P_BITRATE = 3_000_000
private const val VIDEO_1080P_BITRATE = 3_800_000
private const val VIDEO_MAX_BITRATE = 4_000_000
private const val VIDEO_AUDIO_BITRATE = 128_000
private const val THUMBNAIL_MAX_WIDTH = 960

data class VideoCompressionProfile(val targetShortSidePx: Int, val targetVideoBitrateBps: Int, val maxBytes: Int)

/** Port 1:1 `computeVideoCompressionProfile`: 1080p hanya untuk sumber HD yang anggarannya cukup, selain itu 720p. */
fun computeVideoCompressionProfile(durationSec: Int, sourceWidth: Int? = null, sourceHeight: Int? = null): VideoCompressionProfile {
    val safeDuration = durationSec.coerceIn(1, CHAT_VIDEO_MAX_SECONDS)
    val maxTotalBps = (SAFE_TARGET_VIDEO_BYTES.toLong() * 8 / safeDuration).toInt()
    val budgetVideoBps = maxTotalBps - VIDEO_AUDIO_BITRATE
    val shortSide = if (sourceWidth != null && sourceHeight != null && sourceWidth > 0 && sourceHeight > 0) minOf(sourceWidth, sourceHeight) else 720
    val hd = shortSide >= 1080 && budgetVideoBps >= VIDEO_1080P_BITRATE
    val ideal = if (hd) VIDEO_1080P_BITRATE else VIDEO_720P_BITRATE
    return VideoCompressionProfile(
        targetShortSidePx = if (hd) 1080 else 720,
        targetVideoBitrateBps = budgetVideoBps.coerceIn(VIDEO_MIN_BITRATE, minOf(VIDEO_MAX_BITRATE, ideal)),
        maxBytes = CHAT_VIDEO_MAX_BYTES,
    )
}

/** Video siap unggah: MP4 H.264 tanpa metadata lokasi, durasi 1–60 detik, dan thumbnail WebP opsional. */
class PreparedVideo(val file: File, val durationSec: Int, val thumbnailWebp: ByteArray?) {
    val mime: String get() = "video/mp4"
}

/**
 * Alur `R2MediaService.uploadCommunityVideo` + `extractVideoThumbnail`: salin ke cache, tolak > 60 detik, ambil frame
 * pertama (lebar ≤ 960, WebP q85), lalu kompres dengan [HiqeoVideoCompressor]. Fail-closed: berkas mentah (bisa
 * membawa atom GPS) tidak pernah diunggah. Berkas sementara dihapus; pemanggil menghapus [PreparedVideo.file].
 */
suspend fun prepareChatVideo(context: Context, uri: Uri): PreparedVideo = withContext(Dispatchers.IO) {
    val dir = File(context.cacheDir, "chat_video").apply { mkdirs() }
    // Fast-path remux kompresor hanya untuk nama berakhiran .mp4.
    val extension = if (context.contentResolver.getType(uri) == "video/mp4") "mp4" else "bin"
    val input = File(dir, "in_${UUID.randomUUID()}.$extension")
    try {
        (context.contentResolver.openInputStream(uri) ?: throw IOException("Video tidak bisa dibuka.")).use { source ->
            input.outputStream().use { source.copyTo(it) }
        }
        val (durationMs, width, height, thumbnail) = probe(input)
        if (durationMs / 1000 > CHAT_VIDEO_MAX_SECONDS) throw IOException("Durasi video maksimal $CHAT_VIDEO_MAX_SECONDS detik.")
        val durationSec = (durationMs / 1000).toInt()
        val profile = computeVideoCompressionProfile(if (durationSec > 0) durationSec else 15, width, height)
        val compressed = try {
            HiqeoVideoCompressor.compressVideo(dir, input.absolutePath, profile.targetShortSidePx, profile.targetVideoBitrateBps, profile.maxBytes)
        } catch (_: RuntimeException) {
            null // Codec perangkat menolak format sumber.
        }
        val output = compressed?.let(::File)?.takeIf { it.isFile && it.length() in 1..CHAT_VIDEO_MAX_BYTES }
            ?: throw IOException("Gagal memproses video secara aman. Coba pilih video lain.")
        PreparedVideo(output, durationSec.coerceIn(1, CHAT_VIDEO_MAX_SECONDS), thumbnail)
    } finally {
        input.delete()
    }
}

private data class Probe(val durationMs: Long, val width: Int?, val height: Int?, val thumbnail: ByteArray?)

private fun probe(file: File): Probe {
    val retriever = MediaMetadataRetriever()
    try {
        retriever.setDataSource(file.absolutePath)
        fun int(key: Int) = retriever.extractMetadata(key)?.toLongOrNull()
        val duration = int(MediaMetadataRetriever.METADATA_KEY_DURATION) ?: throw IOException("Berkas bukan video.")
        val frame = retriever.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: retriever.getFrameAtTime(-1L)
        return Probe(
            durationMs = duration,
            width = int(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toInt(),
            height = int(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toInt(),
            thumbnail = frame?.let(::thumbnailWebp),
        )
    } catch (e: RuntimeException) {
        throw IOException("Berkas bukan video yang didukung.", e)
    } finally {
        retriever.release()
    }
}

private fun thumbnailWebp(frame: Bitmap): ByteArray {
    val scaled = if (frame.width > THUMBNAIL_MAX_WIDTH) {
        frame.scale(THUMBNAIL_MAX_WIDTH, (frame.height * THUMBNAIL_MAX_WIDTH / frame.width).coerceAtLeast(1))
    } else {
        frame
    }
    val format = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else @Suppress("DEPRECATION") Bitmap.CompressFormat.WEBP
    val bytes = ByteArrayOutputStream().use { out -> scaled.compress(format, 85, out); out.toByteArray() }
    if (scaled !== frame) scaled.recycle()
    frame.recycle()
    return bytes
}
