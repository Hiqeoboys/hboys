package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Test

class ChatTimelineTest {
    private val wib = ZoneId.of("Asia/Jakarta")

    private fun message(id: String, sender: String, at: String) = CommunityMessageDto(id = id, communityId = "c", senderId = sender, createdAt = at)

    @Test
    fun `komunitas urut pesan terbaru lalu yang baru dibuat`() {
        val rows = listOf(
            CommunityDto("lama", "a", lastMessageAt = "2026-12-12T10:00:00Z"),
            CommunityDto("sepi-lama", "b", createdAt = "2026-01-01T00:00:00Z"),
            CommunityDto("baru", "c", lastMessageAt = "2026-12-19T10:00:00Z"),
            CommunityDto("sepi-baru", "d", createdAt = "2026-06-01T00:00:00Z"),
        )
        assertEquals(listOf("baru", "lama", "sepi-baru", "sepi-lama"), rows.sortedWith(COMMUNITY_ACTIVITY_ORDER).map { it.id })
    }

    @Test
    fun `waktu dan tanggal mengikuti zona perangkat`() {
        val now = Instant.parse("2026-12-19T18:00:00Z") // 01:00 WIB tanggal 20
        assertEquals("00:23", socialTimeShort(Instant.parse("2026-12-19T17:23:00Z"), now, wib))
        assertEquals("19/12", socialTimeShort(Instant.parse("2026-12-19T02:19:00Z"), now, wib))
        val today = LocalDate.of(2026, 12, 20)
        assertEquals("Hari ini", chatDayLabel(today, today))
        assertEquals("Kemarin", chatDayLabel(today.minusDays(1), today))
        assertEquals("14 Des 2026", chatDayLabel(LocalDate.of(2026, 12, 14), today))
        assertEquals("28 November 2026", chatFullDate(Instant.parse("2026-11-28T03:00:00Z"), wib))
    }

    @Test
    fun `klaster putus di pengirim, hari, dan pesan belum dibaca`() {
        val slots = chatSlots(
            listOf(
                message("1", "a", "2026-12-14T03:00:00Z"),
                message("2", "a", "2026-12-14T03:01:00Z"),
                message("3", "b", "2026-12-14T03:02:00Z"),
                message("4", "b", "2026-12-14T17:30:00Z"), // sudah tanggal 15 WIB
                message("5", "b", "2026-12-14T17:31:00Z"),
            ),
            firstUnreadId = "5",
            zone = wib,
        )
        assertEquals(listOf(true, false, true, true, true), slots.map { it.first })
        assertEquals(listOf(false, true, true, true, true), slots.map { it.last })
        assertEquals(listOf(LocalDate.of(2026, 12, 14), null, null, LocalDate.of(2026, 12, 15), null), slots.map { it.dayHeader })
    }

    @Test
    fun `warna pengirim stabil dan di dalam palet`() {
        // FNV-1a 32 bit "a" = 0xE40C292C; 31 bit terbawahnya habis dibagi 8 sisa 4.
        assertEquals(4, senderHueIndex("a", 8))
    }

    @Test
    fun `lencana durasi menghitung mundur saat diputar`() {
        assertEquals("7 dtk", videoDuration(7))
        assertEquals("1:05", videoDuration(65))
        assertEquals(60, videoRemainingSeconds(totalMs = 59_400, positionMs = 0, playing = false, fallbackSec = null))
        assertEquals(12, videoRemainingSeconds(totalMs = 20_000, positionMs = 8_100, playing = true, fallbackSec = null))
        assertEquals(9, videoRemainingSeconds(totalMs = 0, positionMs = 0, playing = false, fallbackSec = 9))
    }

    @Test
    fun `sebutan ganda dibuang tanpa mengganggu token yang sedang diketik`() {
        assertEquals("@kai halo " to 10, dropDuplicateMentions("@kai halo @kai ", 15))
        assertEquals("@kai halo @kai" to 14, dropDuplicateMentions("@kai halo @kai", 14))
        assertEquals("@kai halo" to 0, dropDuplicateMentions("@kai @KAI halo", 0))
        assertEquals("tanpa sebutan" to 5, dropDuplicateMentions("tanpa sebutan", 5))
        assertEquals(setOf("kai"), mentionedUsernames("@kai @tacenda", excludeStart = 5))
    }

    @Test
    fun mediaBoxKeepsRatioWithinHeightLimits() {
        assertEquals(240f to 240f, mediaBoxSize(1f, 240f, fillWidth = false))
        // Potret dipersempit agar tingginya berhenti di 280 dp, lanskap ekstrem dibatasi 1,78.
        assertEquals(0.72f * 280f to 280f, mediaBoxSize(0.4f, 245f, fillWidth = false))
        assertEquals(245f to 148f, mediaBoxSize(3f, 245f, fillWidth = false))
        assertEquals(245f to 245f * 0.72f, mediaBoxSize(null, 245f, fillWidth = false))
        assertEquals(237f to 237f / 1.25f, mediaBoxSize(null, 237f, fillWidth = true))
        assertEquals(237f to 280f, mediaBoxSize(0.5f, 237f, fillWidth = true))
    }
}
