package id.nama.hiqeo.feature.kartu.ui

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.content.FileProvider
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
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
        val dir = shareDir
        if (!dir.exists() && !dir.mkdirs()) {
            throw IOException("Folder berbagi sementara tidak bisa dibuat.")
        }
        // Bersihkan berkas lama setiap kali ekspor agar cache tidak menumpuk.
        dir.listFiles()?.forEach { child ->
            if (child.isFile) child.delete()
        }
        val outFile = File(dir, "kartu_${sanitizeSessionId(sessionId)}.png")
        FileOutputStream(outFile).use { out ->
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                throw IOException("Gagal menulis PNG kartu.")
            }
        }
        val uri = uriForFile(context, "${context.packageName}.fileprovider", outFile)
        ExportedKartu(outFile, uri)
    }

    fun createShareIntent(uri: Uri, chooserTitle: String = "Bagikan Kartu Pendakian"): Intent {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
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

        internal fun sanitizeSessionId(sessionId: String): String =
            sessionId.trim().replace(Regex("[^A-Za-z0-9_-]"), "_").ifBlank { "session" }
    }
}
