package id.nama.hiqeo.feature.social.domain

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port `social_unread_store_test.dart` + aturan kursor server (K7). */
class UnreadRulesTest {
    private val t1 = Instant.parse("2026-11-20T10:00:00Z")
    private val t2 = Instant.parse("2026-11-20T10:05:00Z")

    private fun row(room: String, id: String, type: String, sender: String?, at: Instant, content: String = "", senderId: String = "user-other") =
        UnreadRow(room, id, senderId, sender, type, content, isDeleted = false, createdAt = at)

    @Test
    fun pesanKomunitasBelumDibacaLaluBersihSaatDibuka() {
        val tracker = UnreadTracker()
        var rows = listOf(row("c-img", "cm-1", "image", "Rani", t1), row("c-vid", "cm-2", "video", "", t1))
        var previews = tracker.previews(rows, "user-me")
        assertTrue(previews.getValue("c-img").hasUnread)
        assertEquals("Rani: Foto", previews.getValue("c-img").snippet)
        assertEquals("Video", previews.getValue("c-vid").snippet)
        assertTrue(previews.values.any { it.hasUnread })

        tracker.markRead("c-img", t1.toEpochMilli(), null)
        tracker.markRead("c-vid", t1.toEpochMilli(), null)
        previews = tracker.previews(rows, "user-me")
        assertFalse(previews.getValue("c-img").hasUnread)
        assertFalse(previews.values.any { it.hasUnread })

        // Refresh dengan pesan yang sama tetap dianggap sudah dibaca.
        assertFalse(tracker.previews(rows, "user-me").getValue("c-img").hasUnread)

        // Pesan lebih baru memicu titik belum dibaca lagi.
        rows = listOf(row("c-img", "cm-3", "text", "Budi", t2, content = "Siap mendaki besok!"))
        previews = tracker.previews(rows, "user-me")
        assertTrue(previews.getValue("c-img").hasUnread)
        assertEquals("Budi: Siap mendaki besok!", previews.getValue("c-img").snippet)
    }

    @Test
    fun kursorServerBatasGabungDanPesanSendiri() {
        val base = row("c-1", "cm-1", "text", "Rani", t2, content = "Halo")
        assertTrue(hasUnread(base, "user-me", null))
        assertFalse(hasUnread(base.copy(senderId = "user-me"), "user-me", null))
        assertFalse(hasUnread(base.copy(serverReadMessageId = "cm-1"), "user-me", null))
        assertFalse(hasUnread(base.copy(serverReadAt = t2), "user-me", null))
        // Pesan sebelum bergabung atau sebelum kunjungan pertama tidak pernah dihitung.
        assertFalse(hasUnread(base.copy(floors = listOf(null, t2.plusSeconds(1))), "user-me", null))
        assertFalse(hasUnread(base, "user-me", ReadMark(0, "cm-1")))
        assertFalse(hasUnread(base.copy(createdAt = null), "user-me", null))
    }

    @Test
    fun waktuTeksPostgresDanIsoDibaca() {
        assertEquals(Instant.parse("2026-11-20T10:00:00.123Z"), parseServerInstant("2026-11-20 10:00:00.123+00"))
        assertEquals(Instant.parse("2026-11-20T03:00:00Z"), parseServerInstant("2026-11-20 10:00:00+07"))
        assertEquals(t1, parseServerInstant("2026-11-20T10:00:00.000Z"))
        assertNull(parseServerInstant("kemarin"))
        assertNull(parseServerInstant(" "))
    }

    @Test
    fun cuplikanPesanDihapusDanKosong() {
        assertEquals("Rani: Pesan telah dihapus", communitySnippet("Rani", "text", "rahasia", isDeleted = true))
        assertEquals("Pesan baru", communitySnippet(null, "text", "  ", isDeleted = false))
    }
}
