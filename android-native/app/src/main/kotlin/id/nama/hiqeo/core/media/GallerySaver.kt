package id.nama.hiqeo.core.media

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.ChecksSdkIntAtLeast
import androidx.annotation.RequiresApi
import java.io.IOException
import java.io.OutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Simpan ke galeri tanpa izin penyimpanan hanya tersedia mulai API 29. */
@get:ChecksSdkIntAtLeast(api = Build.VERSION_CODES.Q)
internal val canSaveToGallery: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

/** Menulis media milik aplikasi ke `Pictures/Hiqeo` atau `Movies/Hiqeo`. Entri dihapus lagi bila [write] gagal. */
@RequiresApi(Build.VERSION_CODES.Q)
internal suspend fun saveToGallery(context: Context, name: String, mime: String, write: (OutputStream) -> Unit) = withContext(Dispatchers.IO) {
    val video = mime.startsWith("video/")
    val collection = if (video) {
        MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    } else {
        MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    }
    val values = ContentValues().apply {
        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
        put(MediaStore.MediaColumns.MIME_TYPE, mime)
        put(MediaStore.MediaColumns.RELATIVE_PATH, "${if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES}/Hiqeo")
        put(MediaStore.MediaColumns.IS_PENDING, 1)
    }
    val resolver = context.contentResolver
    val uri = resolver.insert(collection, values) ?: throw IOException("Galeri menolak berkas baru.")
    var saved = false
    try {
        val out = resolver.openOutputStream(uri) ?: throw IOException("Galeri tidak bisa ditulis.")
        out.use(write)
        resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        saved = true
    } finally {
        // Tanpa ini entri setengah jadi tertinggal di galeri.
        if (!saved) resolver.delete(uri, null, null)
    }
}
