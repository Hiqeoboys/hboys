package id.nama.hiqeo.feature.safety.domain

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Aset dari `tools/sync-first-aid.mjs`: 16 topik first_aid_data.dart, setiap gambar yang dirujuk benar-benar dibundel. */
class FirstAidDataTest {
    private val assets = File("src/main/assets")
    private val guide = FirstAidGuide.parse(File(assets, FirstAidGuide.ASSET).readText())

    @Test
    fun semuaTopikDanKategoriDariFlutter() {
        assertEquals(16, guide.topics.size)
        assertEquals(10, guide.topics.count { !it.isSurvivalChapter })
        assertEquals("Semua", guide.categories.first())
        assertTrue(guide.topics.all { it.category in guide.categories && it.firstAidSteps.isNotEmpty() && it.dangerSigns.isNotEmpty() })
        assertEquals(guide.topics, guide.topicsIn("Semua"))
        assertEquals(6, guide.topicsIn("Survival & Tersesat").size)
    }

    @Test
    fun gambarLangkahAdaDiAset() {
        val images = guide.topics.flatMap { t ->
            assertEquals(t.id, t.firstAidSteps.size, t.stepImages.size)
            t.stepImages.filterNotNull()
        }
        // 37 sketsa P3K + 24 sketsa Survival (Fase 7): setiap langkah kini bergambar.
        assertEquals(61, images.size)
        assertTrue(guide.topics.all { t -> t.stepImages.all { it != null } })
        images.forEach { assertTrue(it, File(assets, "guides/$it.webp").isFile) }
    }
}
