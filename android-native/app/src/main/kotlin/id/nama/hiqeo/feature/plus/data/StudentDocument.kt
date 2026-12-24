package id.nama.hiqeo.feature.plus.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import id.nama.hiqeo.core.media.compressChatPhotoWebp
import id.nama.hiqeo.feature.plus.domain.STUDENT_DOCUMENT_MAX_BYTES
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val PREVIEW_WIDTH = 900
private const val TOO_LARGE = "Berkas melebihi 5 MB. Pilih yang lebih kecil."

/** Kartu yang siap diunggah, hanya di memori. [preview] adalah gambar kecil untuk layar. */
class StudentDocument(val bytes: ByteArray, val contentType: String, val preview: Bitmap) {
    val isPdf: Boolean get() = contentType == PDF_MIME

    companion object {
        const val PDF_MIME = "application/pdf"
    }
}

/** Foto selalu di-encode ulang (sisi terpanjang 1920 px), jadi EXIF dan lokasi GPS tidak ikut terkirim. */
suspend fun readStudentPhoto(context: Context, uri: Uri): StudentDocument {
    val bytes = compressChatPhotoWebp(context, uri)
    if (bytes.size > STUDENT_DOCUMENT_MAX_BYTES) throw IOException(TOO_LARGE)
    val preview = withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = 2 }) }
        ?: throw IOException("Foto tidak bisa diproses.")
    return StudentDocument(bytes, "image/webp", preview)
}

/** PDF dikirim apa adanya. Halaman pertamanya digambar dulu, sekaligus memastikan berkasnya utuh dan tidak terkunci. */
suspend fun readStudentPdf(context: Context, uri: Uri): StudentDocument = withContext(Dispatchers.IO) {
    val stream = try {
        context.contentResolver.openInputStream(uri)
    } catch (_: SecurityException) {
        null
    } ?: throw IOException("Berkas tidak bisa dibuka.")
    val bytes = stream.use { readCapped(it, STUDENT_DOCUMENT_MAX_BYTES) } ?: throw IOException(TOO_LARGE)
    if (!isPdf(bytes)) throw IOException("Berkas ini bukan PDF.")
    StudentDocument(bytes, StudentDocument.PDF_MIME, renderFirstPage(context, bytes))
}

/** Null bila isinya lebih dari [max] byte; tidak pernah memuat lebih dari itu ke memori. */
internal fun readCapped(input: InputStream, max: Int): ByteArray? {
    val out = ByteArrayOutputStream()
    val buffer = ByteArray(64 * 1024)
    while (true) {
        val n = input.read(buffer)
        if (n < 0) return out.toByteArray()
        if (out.size() + n > max) return null
        out.write(buffer, 0, n)
    }
}

/** Sama dengan pemeriksaan server: `%PDF-` di awal berkas. */
internal fun isPdf(bytes: ByteArray): Boolean = bytes.size > 5 && bytes.decodeToString(0, 5) == "%PDF-"

private fun renderFirstPage(context: Context, bytes: ByteArray): Bitmap {
    // PdfRenderer butuh berkas yang bisa digeser posisinya; salinannya langsung dihapus.
    val copy = File.createTempFile("student", ".pdf", context.cacheDir)
    try {
        copy.writeBytes(bytes)
        return ParcelFileDescriptor.open(copy, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { pdf ->
                pdf.openPage(0).use { page ->
                    val height = (PREVIEW_WIDTH.toLong() * page.height / page.width).toInt().coerceIn(1, PREVIEW_WIDTH * 2)
                    Bitmap.createBitmap(PREVIEW_WIDTH, height, Bitmap.Config.ARGB_8888).also {
                        it.eraseColor(Color.WHITE)
                        page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    }
                }
            }
        }
    } catch (_: SecurityException) {
        throw IOException("PDF ini terkunci kata sandi. Simpan ulang tanpa kata sandi lalu coba lagi.")
    } catch (_: IOException) {
        throw IOException("PDF ini rusak atau tidak bisa dibaca.")
    } catch (_: IllegalStateException) {
        throw IOException("PDF ini tidak punya halaman yang bisa dibaca.")
    } finally {
        copy.delete()
    }
}
