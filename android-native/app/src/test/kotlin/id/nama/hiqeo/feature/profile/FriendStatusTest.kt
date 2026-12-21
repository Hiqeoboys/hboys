package id.nama.hiqeo.feature.profile

import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.feature.profile.ui.friendStatusLabel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FriendStatusTest {
    private fun f(status: String, requester: String, addressee: String, other: String? = null) =
        FriendshipDto(id = "f", requesterId = requester, addresseeId = addressee, status = status, otherId = other)

    @Test
    fun statusPertemananDariDaftarTeman() {
        assertEquals("Sudah berteman", friendStatusLabel(listOf(f("accepted", "me", "x", "x")), "me", "x"))
        assertEquals("Permintaan pertemanan terkirim", friendStatusLabel(listOf(f("pending", "me", "x")), "me", "x"))
        assertEquals("Menunggu jawabanmu di Teman", friendStatusLabel(listOf(f("pending", "x", "me")), "me", "x"))
        assertNull(friendStatusLabel(listOf(f("accepted", "me", "y", "y")), "me", "x"))
        assertNull(friendStatusLabel(emptyList(), "me", "x"))
    }
}
