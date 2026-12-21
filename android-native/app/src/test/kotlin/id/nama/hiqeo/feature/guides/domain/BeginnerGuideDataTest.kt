package id.nama.hiqeo.feature.guides.domain

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kasus dari `guides_and_mute_fix_test.dart` + penjaga aset Panduan (Fase 7). */
class BeginnerGuideDataTest {
    @Test
    fun tigaBabSembilanTopikTanpaEmDash() {
        assertEquals(3, BEGINNER_CHAPTERS.size)
        assertEquals(9, BEGINNER_GUIDE_TOPICS.size)
        val chapterIds = BEGINNER_CHAPTERS.map { it.id }.toSet()
        BEGINNER_CHAPTERS.forEach { assertFalse(it.title + it.subtitle, "—" in it.title + it.subtitle) }
        BEGINNER_GUIDE_TOPICS.forEach { topic ->
            assertTrue(topic.id, topic.chapterId in chapterIds)
            assertFalse(topic.id, "—" in topic.title + topic.summary)
            if (!topic.isInteractiveTent) {
                assertTrue(topic.id, topic.steps.size in 3..5)
                topic.steps.forEach { s -> assertFalse(s.title, "—" in s.title + s.instruction + s.tip.orEmpty() + s.warning.orEmpty()) }
            }
        }
        assertEquals(listOf("pitch_tent"), BEGINNER_GUIDE_TOPICS.filter { it.isInteractiveTent }.map { it.id })
    }

    @Test
    fun ukuranMemakaiUlangSketsaJenisMenggantiKonstruksi() {
        val domeSolo = buildTentPitchingSteps(TentType.DomeCross, TentSizeCategory.SoloDuo1to2)
        val domeSmall = buildTentPitchingSteps(TentType.DomeCross, TentSizeCategory.SmallGroup3to4)
        val domeFamily = buildTentPitchingSteps(TentType.DomeCross, TentSizeCategory.Family4to6)

        assertEquals(domeSolo.map { it.sketchId }, domeSmall.map { it.sketchId })
        assertEquals(domeSolo.map { it.sketchId }, domeFamily.map { it.sketchId })

        assertEquals("1 orang", domeSolo[2].overlay?.personBadge)
        assertEquals("2 orang saat tegakkan frame", domeSmall[2].overlay?.personBadge)
        assertEquals("2-3 orang saat tegakkan frame", domeFamily[2].overlay?.personBadge)
        assertEquals(false, domeSolo[1].overlay?.showVestibuleRidgePole)
        assertEquals(true, domeSmall[1].overlay?.showVestibuleRidgePole)
        assertEquals(true, domeFamily[3].overlay?.showExtraStormGuys)

        val tunnel = buildTentPitchingSteps(TentType.Tunnel, TentSizeCategory.SmallGroup3to4)
        val trekkingPole = buildTentPitchingSteps(TentType.TrekkingPole, TentSizeCategory.SoloDuo1to2)
        val domeHub = buildTentPitchingSteps(TentType.DomeHub, TentSizeCategory.SoloDuo1to2)
        assertEquals(FieldSketchId.TunnelStep1RearStake, tunnel.first().sketchId)
        assertEquals(FieldSketchId.TrekkingPoleStep1FourCorners, trekkingPole.first().sketchId)
        assertEquals(FieldSketchId.DomeHubStep1HubAssemble, domeHub.first().sketchId)

        // Semua 12 kombinasi: 4-5 langkah, diakhiri close-up pasak 45°, teks tanpa sisa interpolasi.
        TentType.entries.forEach { type ->
            TentSizeCategory.entries.forEach { size ->
                val steps = buildTentPitchingSteps(type, size)
                assertTrue("$type $size", steps.size in 4..5)
                assertEquals(FieldSketchId.TentStake45Vs90, steps.last().sketchId)
                steps.forEach { assertFalse(it.instruction, "$" in it.instruction || "null" in it.instruction) }
            }
        }
    }

    @Test
    fun ringkasanTendaMengikutiUkuran() {
        val tunnelSolo = tentSetupSummary(TentType.Tunnel, TentSizeCategory.SoloDuo1to2)
        assertEquals("6-8 pasak", tunnelSolo.stakesLabel)
        assertEquals("Min. 6-8 pasak", tunnelSolo.overlay.stakesBadge)
        assertEquals(null, tunnelSolo.ridgePoleNote)
        assertEquals("4-6 pasak", tentSetupSummary(TentType.DomeCross, TentSizeCategory.SoloDuo1to2).stakesLabel)
        assertEquals("4-6P", tentSetupSummary(TentType.DomeHub, TentSizeCategory.Family4to6).overlay.sizeTag)
    }

    /** Setiap sketsa dibundel, tidak ada aset yatim, dan tidak ada berkas mentah 1440 px yang lolos (> 150 KB). */
    @Test
    fun asetPanduanLengkapTanpaYatimDanSudahDikompres() {
        val dir = File("src/main/assets/guides")
        val webp = dir.listFiles { f -> f.extension == "webp" }.orEmpty().associateBy { it.nameWithoutExtension }
        FieldSketchId.entries.forEach { assertTrue(it.assetSlug, it.assetSlug in webp) }
        val firstAid = Regex("\"((?:p3k|surv)_[a-z0-9_]+)\"").findAll(File(dir, "first_aid.json").readText()).map { it.groupValues[1] }.toSet()
        val referenced = FieldSketchId.entries.map { it.assetSlug }.toSet() + firstAid
        assertEquals(emptySet<String>(), webp.keys - referenced)
        webp.values.forEach { assertTrue("${it.name} ${it.length()} B", it.length() < 150_000) }
    }
}
