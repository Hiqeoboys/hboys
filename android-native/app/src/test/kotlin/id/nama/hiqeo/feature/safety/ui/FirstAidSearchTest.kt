package id.nama.hiqeo.feature.safety.ui

import id.nama.hiqeo.feature.safety.domain.FirstAidGuide
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FirstAidSearchTest {
    private val guide = FirstAidGuide.parse(File("src/main/assets/${FirstAidGuide.ASSET}").readText())

    @Test
    fun cariMengabaikanHurufBesarDanMencakupIsiTopik() {
        assertEquals(guide.topics, guide.search(null, "  "))
        assertTrue(guide.search(null, "HIPOTERMIA").isNotEmpty())
        val step = guide.topics.last().firstAidSteps.first()
        assertTrue(guide.topics.last() in guide.search(null, step))
        assertTrue(guide.search(null, "zzz tidak ada").isEmpty())
    }

    @Test
    fun kategoriMembatasiHasilDanSemuaLangkahPunyaSketsa() {
        val category = guide.categories[1]
        assertTrue(guide.search(category, "").all { it.category == category })
        guide.topics.forEach { assertEquals(it.id, it.firstAidSteps.size, it.stepImages.filterNotNull().size) }
    }
}
