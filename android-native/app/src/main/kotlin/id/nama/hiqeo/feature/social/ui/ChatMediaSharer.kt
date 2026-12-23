package id.nama.hiqeo.feature.social.ui

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.media.saveToGallery
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.feature.kartu.ui.KartuSharer
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request

/** Berkas media chat yang sudah diunduh ke `cacheDir/share/`. */
data class DownloadedMedia(val file: File, val mime: String) {
    val isVideo: Boolean get() = mime.startsWith("video/")
}

private val MEDIA_TYPES = mapOf(
    "webp" to "image/webp", "jpg" to "image/jpeg", "jpeg" to "image/jpeg", "png" to "image/png", "gif" to "image/gif",
    "mp4" to "video/mp4", "mov" to "video/quicktime", "webm" to "video/webm",
)

/** Ekstensi dan MIME dari URL; akhiran yang tidak dikenal atau tidak cocok dengan jenis pesan jatuh ke webp/mp4. */
internal fun mediaFileType(url: String, isVideo: Boolean): Pair<String, String> {
    val ext = url.substringBefore('?').substringBefore('#').substringAfterLast('/').substringAfterLast('.', "").lowercase()
    val mime = MEDIA_TYPES[ext]?.takeIf { it.startsWith("video/") == isVideo }
    return if (mime != null) ext to mime else if (isVideo) "mp4" to "video/mp4" else "webp" to "image/webp"
}

/** Mengunduh media chat (tanpa token Hiqeo), menyimpannya ke galeri, atau membagikannya lewat FileProvider. */
@Singleton
class ChatMediaSharer @Inject constructor(
    @param:ApplicationContext private val context: Context,
    @BareHttpClient client: OkHttpClient,
) {
    private val http = client.newBuilder().callTimeout(DOWNLOAD_TIMEOUT_S, TimeUnit.SECONDS).build()

    suspend fun download(message: CommunityMessageDto): DownloadedMedia = withContext(Dispatchers.IO) {
        val url = safeMediaUrl(message.mediaUrl) ?: throw IOException("Media tidak punya URL https.")
        val (ext, mime) = mediaFileType(url, message.messageType == "video")
        val dir = File(context.cacheDir, KartuSharer.SHARE_DIR_NAME)
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException("Folder berbagi sementara tidak bisa dibuat.")
        // Berkas lama dibersihkan setiap kali, sama seperti ekspor Kartu.
        dir.listFiles()?.forEach { if (it.isFile) it.delete() }
        val file = File(dir, "hiqeo_${KartuSharer.sanitizeSessionId(message.id)}.$ext")
        http.newCall(Request.Builder().url(url).build()).execute().use { response ->
            if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
            file.outputStream().use { response.body.byteStream().copyTo(it) }
        }
        DownloadedMedia(file, mime)
    }

    /** MediaStore API 29+ menulis milik aplikasi sendiri tanpa izin penyimpanan. */
    @RequiresApi(Build.VERSION_CODES.Q)
    suspend fun saveToGallery(media: DownloadedMedia) = saveToGallery(context, media.file.name.replaceFirst("hiqeo", "Hiqeo"), media.mime) { out ->
        media.file.inputStream().use { it.copyTo(out) }
    }

    fun shareIntent(media: DownloadedMedia): Intent {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", media.file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = media.mime
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri("Media Hiqeo", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Intent.createChooser(send, "Bagikan media").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    private companion object {
        const val DOWNLOAD_TIMEOUT_S = 25L
    }
}
