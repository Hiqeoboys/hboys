package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShareCardTierTest {
    @Test
    fun resolveShareCardAccountTierMemetakanLimaTier() {
        assertEquals(ShareCardAccountTier.Anon, resolveShareCardAccountTier(null, isAuthenticated = false))
        assertEquals(ShareCardAccountTier.Free, resolveShareCardAccountTier(null, isAuthenticated = true))
        assertEquals(ShareCardAccountTier.Free, resolveShareCardAccountTier(PlusAccess.FREE))
        assertEquals(
            ShareCardAccountTier.Free,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Expired, planId = "annual")),
        )
        assertEquals(
            ShareCardAccountTier.Free,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "free")),
        )
        assertEquals(
            ShareCardAccountTier.Starter,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "trip_pass_3d")),
        )
        assertEquals(
            ShareCardAccountTier.Starter,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "starter")),
        )
        assertEquals(
            ShareCardAccountTier.Student,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "student_annual")),
        )
        assertEquals(
            ShareCardAccountTier.Student,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "student_alam")),
        )
        assertEquals(
            ShareCardAccountTier.Annual,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "annual")),
        )
        assertEquals(
            ShareCardAccountTier.Annual,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Grace, planId = "annual")),
        )
        assertEquals(
            ShareCardAccountTier.Annual,
            resolveShareCardAccountTier(PlusAccess(PlusAccessState.Active, planId = "ultima", lifetime = true)),
        )
    }

    @Test
    fun presetSesiMencakupSemuaKebijakanBranding() {
        assertEquals(KartuPreset.entries.size - 2, HIKE_PRESETS.size)
        val policies = HIKE_PRESETS.map { it.brandingPolicy }.toSet()
        assertEquals(PresetBrandingPolicy.entries.toSet(), policies)
    }

    @Test
    fun shouldShowHiqeoBrandingKonsistenDiSemuaTier() {
        fun countShown(tier: ShareCardAccountTier): Int =
            KartuPreset.entries.count { shouldShowHiqeoBranding(it, tier) }
        fun countOf(vararg policies: PresetBrandingPolicy) = KartuPreset.entries.count { it.brandingPolicy in policies }

        val anon = countShown(ShareCardAccountTier.Anon)
        val free = countShown(ShareCardAccountTier.Free)
        val starter = countShown(ShareCardAccountTier.Starter)
        val student = countShown(ShareCardAccountTier.Student)
        val annual = countShown(ShareCardAccountTier.Annual)

        assertEquals(KartuPreset.entries.size - countOf(PresetBrandingPolicy.None), anon)
        assertEquals(anon, free)
        assertEquals(countOf(PresetBrandingPolicy.SignatureAlways, PresetBrandingPolicy.StarterAndFree), starter)
        assertEquals(countOf(PresetBrandingPolicy.SignatureAlways), student)
        assertEquals(student, annual)

        for (preset in KartuPreset.entries) {
            when (preset.brandingPolicy) {
                PresetBrandingPolicy.SignatureAlways -> {
                    for (tier in ShareCardAccountTier.entries) {
                        assertTrue(shouldShowHiqeoBranding(preset, tier))
                    }
                }
                PresetBrandingPolicy.StarterAndFree -> {
                    assertTrue(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Anon))
                    assertTrue(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Free))
                    assertTrue(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Starter))
                    assertFalse(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Student))
                    assertFalse(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Annual))
                }
                PresetBrandingPolicy.FreeOnly -> {
                    assertTrue(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Anon))
                    assertTrue(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Free))
                    assertFalse(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Starter))
                    assertFalse(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Student))
                    assertFalse(shouldShowHiqeoBranding(preset, ShareCardAccountTier.Annual))
                }
                PresetBrandingPolicy.None -> {
                    for (tier in ShareCardAccountTier.entries) {
                        assertFalse(shouldShowHiqeoBranding(preset, tier))
                    }
                }
            }
        }
    }

    @Test
    fun kartuDataMerangkumSesiDanMenanganiTitikKosong() {
        val started = Instant.parse("2026-12-19T01:30:00Z")
        val session = TrackingSession(
            id = "sess-1",
            startedAtUtc = started,
            distanceM = 12_400.0,
            movingSeconds = 8_280,
            elevationGainM = 680.0,
            maxElevationM = null,
            mountainName = "Gunung Merbabu",
            status = TrackingSessionStatus.Completed,
        )

        val empty = KartuData.fromSession(session, emptyList())
        assertFalse(empty.hasRoute)
        assertEquals("Gunung Merbabu", empty.mountainTitle)
        assertEquals("12,4 km", empty.distanceLabel)
        assertEquals("02:18", empty.timeLabel)
        assertEquals("+680 m", empty.gainLabel)
        assertEquals("–", empty.maxElevationLabel)
        assertEquals("19 DES 2026", empty.dateLabel(ZoneOffset.UTC))

        val points = listOf(
            TrackPoint(-7.455, 110.440, started, accuracyM = 5.0, altitudeM = 1800.0),
            TrackPoint(-7.451, 110.445, started.plusSeconds(3600), accuracyM = 5.0, altitudeM = 2480.0),
        )
        val withRoute = KartuData.fromSession(session, points)
        assertTrue(withRoute.hasRoute)
        assertEquals(2, withRoute.route.size)
        assertEquals("2.480 mdpl", withRoute.maxElevationLabel)
        assertTrue(withRoute.route.all { it.x in 0f..1f && it.y in 0f..1f })
    }
}
