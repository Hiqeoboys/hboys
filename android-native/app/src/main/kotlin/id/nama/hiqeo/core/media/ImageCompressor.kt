package id.nama.hiqeo.core.media

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

const val AVATAR_MAX_SIDE = 1080
const val AVATAR_QUALITY = 89
const val AVATAR_MAX_BYTES = 2 * 1024 * 1024

/** inSampleSize pangkat dua terbesar yang tetap menyisakan sisi pendek >= [target]. */
internal fun sampleSizeFor(shortSide: Int, target: Int): Int {
    var size = 1
    while (shortSide / (size * 2) >= target) size *= 2
    return size
}

/** Persegi tengah: (left, top, side). */
internal fun centerSquare(width: Int, height: Int): Triple<Int, Int, Int> {
    val side = minOf(width, height)
    return Triple((width - side) / 2, (height - side) / 2, side)
}

/** Matriks orientasi EXIF (rotasi + cermin) setelah skala [scale]. */
internal fun exifMatrix(orientation: Int, scale: Float): Matrix = Matrix().apply {
    setScale(scale, scale)
    when (orientation) {
        ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> postScale(-1f, 1f)
        ExifInterface.ORIENTATION_ROTATE_180 -> postRotate(180f)
        ExifInterface.ORIENTATION_FLIP_VERTICAL -> postScale(1f, -1f)
        ExifInterface.ORIENTATION_TRANSPOSE -> { postRotate(90f); postScale(-1f, 1f) }
        ExifInterface.ORIENTATION_ROTATE_90 -> postRotate(90f)
        ExifInterface.ORIENTATION_TRANSVERSE -> { postRotate(270f); postScale(-1f, 1f) }
        ExifInterface.ORIENTATION_ROTATE_270 -> postRotate(270f)
    }
}

const val CHAT_PHOTO_MAX_SIDE = 1920
const val CHAT_PHOTO_MAX_BYTES = 10 * 1024 * 1024

private val webp = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else @Suppress("DEPRECATION") Bitmap.CompressFormat.WEBP

private fun Bitmap.encode(quality: Int): ByteArray = ByteArrayOutputStream().use { out -> compress(webp, quality, out); out.toByteArray() }

/** Decode dengan inSampleSize dari sisi [sampleSide] (lebar, tinggi) lalu kembalikan bitmap + orientasi EXIF. */
private fun decodeOriented(context: Context, uri: Uri, sampleSide: (Int, Int) -> Int, target: Int): Pair<Bitmap, Int> {
    val resolver = context.contentResolver
    fun open() = resolver.openInputStream(uri) ?: throw IOException("Foto tidak bisa dibuka.")
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    open().use { BitmapFactory.decodeStream(it, null, bounds) }
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IOException("Berkas bukan gambar.")
    val options = BitmapFactory.Options().apply { inSampleSize = sampleSizeFor(sampleSide(bounds.outWidth, bounds.outHeight), target) }
    val decoded = open().use { BitmapFactory.decodeStream(it, null, options) } ?: throw IOException("Berkas bukan gambar.")
    val orientation = runCatching { open().use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) } }
        .getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    return decoded to orientation
}

/**
 * Port `AvatarImageProcessor.cropSquareAndCompressWebp`: potong 1:1 di tengah, maks 1080 px, WebP q89, ikut orientasi
 * EXIF. Metadata EXIF (termasuk GPS) tidak ikut karena gambar di-encode ulang.
 */
suspend fun compressAvatarWebp(context: Context, uri: Uri): ByteArray = withContext(Dispatchers.Default) {
    val (decoded, orientation) = decodeOriented(context, uri, ::minOf, AVATAR_MAX_SIDE)
    val (left, top, side) = centerSquare(decoded.width, decoded.height)
    val scale = minOf(1f, AVATAR_MAX_SIDE.toFloat() / side)
    val square = Bitmap.createBitmap(decoded, left, top, side, side, exifMatrix(orientation, scale), true)
    if (square !== decoded) decoded.recycle()
    val bytes = square.encode(AVATAR_QUALITY)
    square.recycle()
    if (bytes.isEmpty() || bytes.size > AVATAR_MAX_BYTES) throw IOException("Foto profil terlalu besar setelah dikompresi.")
    bytes
}

/** Foto chat (`community_media_tools.dart`): sisi terpanjang ≤ 1920, WebP q86 lalu q82 bila masih > 10 MiB, tanpa EXIF. */
suspend fun compressChatPhotoWebp(context: Context, uri: Uri): ByteArray = withContext(Dispatchers.Default) {
    val (decoded, orientation) = decodeOriented(context, uri, ::maxOf, CHAT_PHOTO_MAX_SIDE)
    val scale = minOf(1f, CHAT_PHOTO_MAX_SIDE.toFloat() / maxOf(decoded.width, decoded.height))
    val photo = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, exifMatrix(orientation, scale), true)
    if (photo !== decoded) decoded.recycle()
    val bytes = photo.encode(86).takeIf { it.size <= CHAT_PHOTO_MAX_BYTES } ?: photo.encode(82)
    photo.recycle()
    if (bytes.isEmpty() || bytes.size > CHAT_PHOTO_MAX_BYTES) throw IOException("Foto terlalu besar setelah dikompresi.")
    bytes
}
