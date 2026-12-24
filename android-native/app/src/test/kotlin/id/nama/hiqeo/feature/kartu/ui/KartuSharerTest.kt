package id.nama.hiqeo.feature.kartu.ui

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.R
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.xmlpull.v1.XmlPullParser

@RunWith(RobolectricTestRunner::class)
class KartuSharerTest {
    private fun createSharer(context: Context): KartuSharer {
        // androidx.core FileProvider.SimplePathStrategy.belongsToRoot memeriksa `rootPath + '/'` terhadap
        // File.getCanonicalPath() sehingga selalu gagal di Robolectric Windows (pemisah '\'). Di POSIX/Linux
        // pakai FileProvider asli; di Windows cocokkan konfigurasi cache-path dari R.xml.file_paths.
        if (File.separatorChar == '/') return KartuSharer(context)
        val shareRoot = File(context.cacheDir, KartuSharer.SHARE_DIR_NAME).canonicalFile
        return KartuSharer(context) { _, authority, file ->
            val canonical = file.canonicalFile
            require(canonical.parentFile == shareRoot) { "File di luar cacheDir/share/: $canonical" }
            Uri.Builder().scheme("content").authority(authority).appendPath("share").appendPath(canonical.name).build()
        }
    }

    @Test
    fun fileProviderManifestDanFilePathsMemuatCameraDanShare() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val authority = "${context.packageName}.fileprovider"
        @Suppress("DEPRECATION")
        val provider = context.packageManager.resolveContentProvider(authority, PackageManager.GET_META_DATA)
        assertNotNull("FileProvider harus terdaftar untuk $authority", provider)
        assertEquals(FileProvider::class.java.name, provider!!.name)
        assertEquals(R.xml.file_paths, provider.metaData.getInt("android.support.FILE_PROVIDER_PATHS"))

        val cachePaths = mutableMapOf<String, String>()
        context.resources.getXml(R.xml.file_paths).use { parser ->
            while (parser.next() != XmlPullParser.END_DOCUMENT) {
                if (parser.eventType == XmlPullParser.START_TAG && parser.name == "cache-path") {
                    val name = parser.getAttributeValue(null, "name")
                    val path = parser.getAttributeValue(null, "path")
                    if (name != null && path != null) cachePaths[name] = path
                }
            }
        }
        assertEquals("camera/", cachePaths["camera"])
        assertEquals("share/", cachePaths["share"])
    }

    @Test
    fun exportPngMenulisKeCacheShareMembersihkanBerkasLamaDanMengembalikanUriFileProvider() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val sharer = createSharer(context)
        val shareDir = File(context.cacheDir, KartuSharer.SHARE_DIR_NAME).apply { mkdirs() }
        val stale = File(shareDir, "kartu_lama.png").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        assertTrue(stale.exists())

        val bitmap = Bitmap.createBitmap(32, 40, Bitmap.Config.ARGB_8888)
        try {
            val exported = sharer.exportPng(bitmap, "sess-42")
            assertFalse("Berkas lama di folder share/ harus dibersihkan", stale.exists())
            assertTrue(exported.file.exists())
            assertEquals(shareDir.canonicalPath, exported.file.parentFile?.canonicalPath)
            assertEquals("kartu_sess-42.png", exported.file.name)

            // Pastikan header PNG valid.
            val header = exported.file.inputStream().use { it.readNBytes(4) }
            assertArrayEquals(byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47), header)

            // Pastikan URI menggunakan content:// dan authority FileProvider proyek.
            assertEquals("content", exported.uri.scheme)
            assertEquals("${context.packageName}.fileprovider", exported.uri.authority)
            assertTrue(exported.uri.path.orEmpty().contains("share/kartu_sess-42.png"))
        } finally {
            bitmap.recycle()
        }
    }

    @Test
    fun sessionIdDenganTraversalTetapAmanDiDalamFolderShare() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val sharer = createSharer(context)
        val bitmap = Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888)
        try {
            val exported = sharer.exportPng(bitmap, "../evil/id")
            assertEquals(File(context.cacheDir, KartuSharer.SHARE_DIR_NAME).canonicalPath, exported.file.parentFile?.canonicalPath)
            assertFalse(exported.file.name.contains(".."))
            assertFalse(exported.file.name.contains("/"))
        } finally {
            bitmap.recycle()
        }
    }

    @Test
    fun createShareIntentMembungkusActionSendDenganReadPermission() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val sharer = createSharer(context)
        val uri = Uri.parse("content://${context.packageName}.fileprovider/share/kartu_abc.png")

        val chooser = sharer.createShareIntent(uri)
        assertEquals(Intent.ACTION_CHOOSER, chooser.action)
        assertTrue((chooser.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0)

        @Suppress("DEPRECATION")
        val inner = chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
        assertNotNull(inner)
        assertEquals(Intent.ACTION_SEND, inner!!.action)
        assertEquals("image/png", inner.type)
        assertTrue((inner.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0)
        @Suppress("DEPRECATION")
        assertEquals(uri, inner.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
    }

    @Test
    fun videoMemakaiFolderDanIntentYangSama() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val sharer = createSharer(context)
        val stale = File(context.cacheDir, KartuSharer.SHARE_DIR_NAME).apply { mkdirs() }.resolve("rekap_2025.mp4").apply { writeText("lama") }

        val video = sharer.newFile("rekap_2026.mp4")
        assertFalse(stale.exists())
        assertEquals("rekap_2026.mp4", video.file.name)

        @Suppress("DEPRECATION")
        val inner = sharer.createShareIntent(video.uri, "Bagikan video Rekap", KartuSharer.MIME_MP4).getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!
        assertEquals("video/mp4", inner.type)
    }
}
