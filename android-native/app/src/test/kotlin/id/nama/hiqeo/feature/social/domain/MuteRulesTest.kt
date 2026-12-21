package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.MuteDto
import java.time.Duration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Port `wave1_backend_cache_presence_test.dart` (mute sementara, selamanya 9999-12-31) dan
 * `notification_dedup_mute_self_anon_sos_test.dart` (siklus mute lalu unmute), ditambah aksi offline yang pending.
 */
class MuteRulesTest {
    private val now = Instant.parse("2026-12-01T08:00:00Z")

    @Test
    fun pilihanDanLabelMute() {
        assertEquals(MuteChoice.Off, muteChoice(null, now))
        assertEquals(MuteChoice.Off, muteChoice(now.minusSeconds(1), now))
        assertEquals(MuteChoice.OneDay, muteChoice(muteUntil(MuteChoice.OneDay, now), now))
        assertEquals(MuteChoice.OneWeek, muteChoice(muteUntil(MuteChoice.OneWeek, now), now))
        assertEquals(MuteChoice.Forever, muteChoice(MUTE_FOREVER, now))
        assertEquals("", muteStatusLabel(null, now))
        assertEquals("Selamanya", muteStatusLabel(MUTE_FOREVER, now))
        assertEquals("7 hari lagi", muteStatusLabel(now.plus(Duration.ofDays(7)), now))
        assertEquals("5 jam lagi", muteStatusLabel(now.plus(Duration.ofHours(5)), now))
        assertEquals("community:abc", muteKey(" Community ", "ABC"))
    }

    @Test
    fun barisServerNullBerartiSelamanyaDanKedaluwarsaDibuang() {
        val merged = mergeServerMutes(
            listOf(
                MuteDto("community", "c-1", isMuted = true, mutedUntil = null),
                MuteDto("community", "c-2", isMuted = true, mutedUntil = "2026-11-30T00:00:00.000Z"),
                MuteDto("community", "c-3", isMuted = true, mutedUntil = "2026-12-02T08:00:00.000Z"),
                MuteDto("community", "c-4", isMuted = false, mutedUntil = "2026-12-09T08:00:00.000Z"),
            ),
            emptyMap(),
            now,
        )
        assertEquals(setOf("community:c-1", "community:c-3"), merged.keys)
        assertTrue(isMutedForever(merged.getValue("community:c-1").until))
        assertEquals(MuteChoice.OneDay, muteChoice(merged.getValue("community:c-3").until, now))
    }

    @Test
    fun siklusMuteLaluUnmuteDenganAksiOfflinePending() {
        val server = listOf(MuteDto("community", "c-1", isMuted = true, mutedUntil = null))
        // Unmute offline belum sampai server: tetap tidak dibisukan dan tetap pending untuk dikirim ulang.
        val unmutedOffline = mergeServerMutes(server, mapOf("community:c-1" to MuteEntry(null, pending = true)), now)
        assertFalse(isMuted(unmutedOffline.getValue("community:c-1").until, now))
        assertTrue(unmutedOffline.getValue("community:c-1").pending)

        // Mute offline saat server belum punya baris: tetap dibisukan.
        val week = muteUntil(MuteChoice.OneWeek, now)
        val mutedOffline = mergeServerMutes(emptyList(), mapOf("community:c-2" to MuteEntry(week, pending = true)), now)
        assertTrue(isMuted(mutedOffline.getValue("community:c-2").until, now))

        // Setelah terkirim (tidak pending), server menjadi sumber kebenaran.
        assertEquals(emptyMap<String, MuteEntry>(), mergeServerMutes(emptyList(), mapOf("community:c-2" to MuteEntry(week)), now))
    }
}
