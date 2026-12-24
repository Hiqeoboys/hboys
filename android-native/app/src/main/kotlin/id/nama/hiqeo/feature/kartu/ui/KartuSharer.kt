package id.nama.hiqeo.feature.kartu.ui

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.media.saveToGallery
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

data class ExportedKartu(val file: File, val uri: Uri)

/**
 * Menulis PNG Kartu ke `cacheDir/share/kartu_<sessionId>.png`, membersihkan ekspor lama,
 * lalu membangun `Intent.ACTION_SEND` via FileProvider (`${applicationId}.fileprovider`).
 */
@Singleton
class KartuSharer internal constructor(
    private val context: Context,
    private val uriForFile: (Context, String, File) -> Uri,
) {
    @Inject
    constructor(@ApplicationContext context: Context) : this(context, FileProvider::getUriForFile)

    val shareDir: File get() = File(context.cacheDir, SHARE_DIR_NAME)

    suspend fun exportPng(bitmap: Bitmap, sessionId: String): ExportedKartu = withContext(Dispatchers.IO) {
        newFile("kartu_${sanitizeSessionId(sessionId)}.png").also { out -> FileOutputStream(out.file).use { bitmap.writePng(it) } }
    }

    /** Tempat berkas [name] di folder berbagi, setelah ekspor lama dibersihkan. Berkasnya sendiri ditulis pemanggil. */
    internal suspend fun newFile(name: String): ExportedKartu = withContext(Dispatchers.IO) {
        val dir = shareDir
        if (!dir.exists() && !dir.mkdirs()) {
            throw IOException("Folder berbagi sementara tidak bisa dibuat.")
        }
        // Bersihkan berkas lama setiap kali ekspor agar cache tidak menumpuk.
        dir.listFiles()?.forEach { child ->
            if (child.isFile) child.delete()
        }
        val outFile = File(dir, name)
        val uri = uriForFile(context, "${context.packageName}.fileprovider", outFile)
        ExportedKartu(outFile, uri)
    }

    /** Ke `Pictures/Hiqeo`, tanpa izin penyimpanan. */
    @RequiresApi(Build.VERSION_CODES.Q)
    suspend fun saveToGallery(bitmap: Bitmap, name: String) = saveToGallery(context, name, "image/png") { bitmap.writePng(it) }

    /** Ke `Movies/Hiqeo`, tanpa izin penyimpanan. */
    @RequiresApi(Build.VERSION_CODES.Q)
    suspend fun saveToGallery(video: File, name: String) = saveToGallery(context, name, MIME_MP4) { out -> video.inputStream().use { it.copyTo(out) } }

    /** API 26-28: ke berkas yang dipilih pengguna lewat pemilih dokumen sistem, jadi tetap tanpa izin penyimpanan. */
    suspend fun saveToDocument(bitmap: Bitmap, target: Uri) = writeDocument(target) { bitmap.writePng(it) }

    suspend fun saveToDocument(video: File, target: Uri) = writeDocument(target) { out -> video.inputStream().use { it.copyTo(out) } }

    private suspend fun writeDocument(target: Uri, write: (OutputStream) -> Unit) = withContext(Dispatchers.IO) {
        val out = context.contentResolver.openOutputStream(target) ?: throw IOException("Berkas tujuan tidak bisa ditulis.")
        out.use(write)
    }

    private fun Bitmap.writePng(out: OutputStream) {
        if (!compress(Bitmap.CompressFormat.PNG, 100, out)) throw IOException("Gagal menulis PNG kartu.")
    }

    fun createShareIntent(uri: Uri, chooserTitle: String = "Bagikan Kartu Pendakian", mime: String = "image/png"): Intent {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri("Kartu Pendakian", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return Intent.createChooser(send, chooserTitle).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    companion object {
        const val SHARE_DIR_NAME = "share"
        const val MIME_MP4 = "video/mp4"

        internal fun sanitizeSessionId(sessionId: String): String =
            sessionId.trim().replace(Regex("[^A-Za-z0-9_-]"), "_").ifBlank { "session" }
    }
}
