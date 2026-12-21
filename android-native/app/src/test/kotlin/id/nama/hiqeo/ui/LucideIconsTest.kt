package id.nama.hiqeo.ui

import androidx.compose.ui.graphics.vector.PathParser
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Ikon hasil tools/sync-lucide-icons.mjs harus bisa di-parse PathParser Compose (dipakai painterResource). */
class LucideIconsTest {
    @Test
    fun semuaPathDataIkonLucideValid() {
        val files = File("src/main/res/drawable").listFiles { f -> f.name.startsWith("ic_lucide_") && f.extension == "xml" }.orEmpty()
        assertTrue("ikon Lucide hilang", files.size >= 130)
        files.forEach { file ->
            val xml = file.readText()
            val paths = Regex("android:pathData=\"([^\"]+)\"").findAll(xml).map { it.groupValues[1] }.toList()
            assertTrue(file.name, paths.isNotEmpty())
            paths.forEach { d -> assertTrue(file.name, PathParser().parsePathString(d).toNodes().isNotEmpty()) }
            assertEquals("${file.name}: stroke harus 1.8", paths.size, Regex("android:strokeWidth=\"1\\.8\"").findAll(xml).count())
        }
    }
}
