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

    private data class Msg(val id: String, val sender: String, val at: Instant)

    private fun marker(messages: List<Msg>, cursor: ReadMark?) =
        computeUnreadMarker(messages, cursor, "u-me", idOf = { it.id }, senderIdOf = { it.sender }, createdAtOf = { it.at })

    /** Port kasus `computeUnreadMarker` di `wave2_chat_profile_cache_test.dart` dan `chat_camera_preview_scroll_fix_test.dart`. */
    @Test
    fun penandaUnreadDariKursorBaca() {
        val t3 = Instant.parse("2026-11-20T10:10:00Z")
        val messages = listOf(Msg("m-1", "u-other", t1), Msg("m-2", "u-other", t2), Msg("m-3", "u-other", t3))
        assertEquals(UnreadMarker("m-2", 2), marker(messages, ReadMark(t1.toEpochMilli(), "m-1")))
        // Kunjungan perdana tanpa kursor: tanpa pemisah.
        assertNull(marker(messages.take(1), null))
        // Id kursor usang diabaikan bila waktu kursor sudah lebih baru.
        assertNull(marker(messages, ReadMark(t3.toEpochMilli(), "m-1")))
        // Pesan sendiri tidak dihitung; hanya id tanpa waktu berarti semua sesudah id itu.
        assertEquals(UnreadMarker("m-3", 1), marker(listOf(messages[0], Msg("m-2", "u-me", t2), messages[2]), ReadMark(t1.toEpochMilli(), null)))
        assertEquals(UnreadMarker("m-3", 1), marker(messages, ReadMark(0, "m-2")))
        assertNull(marker(messages, ReadMark(0, "m-hilang")))
    }

    @Test
    fun penandaBacaDisimpanDanDipulihkan() {
        val marks = mapOf("c-1" to ReadMark(t1.toEpochMilli(), "m-1"), "c-2" to ReadMark(t2.toEpochMilli(), null))
        assertEquals(marks, decodeReadMarks(encodeReadMarks(marks)))
        assertEquals(emptyMap<String, ReadMark>(), decodeReadMarks(null))
        assertEquals(emptyMap<String, ReadMark>(), decodeReadMarks("bukan json"))
        assertEquals(mapOf("c-1" to ReadMark(5, null)), decodeReadMarks("""{"c-1":{"at":5},"c-2":{"id":"tanpa-waktu"}}"""))

        val tracker = UnreadTracker()
        tracker.restore(marks)
        assertEquals(marks, tracker.snapshot())
        assertTrue(tracker.retain(setOf("c-1")))
        assertFalse(tracker.retain(setOf("c-1")))
        assertEquals(setOf("c-1"), tracker.snapshot().keys)
        assertEquals(ReadMark(t2.toEpochMilli(), "m-9"), latestReadMark(tracker.mark("c-1"), ReadMark(t2.toEpochMilli(), "m-9")))
        assertEquals(ReadMark(t1.toEpochMilli(), "m-1"), latestReadMark(tracker.mark("c-1"), null))
    }
}
