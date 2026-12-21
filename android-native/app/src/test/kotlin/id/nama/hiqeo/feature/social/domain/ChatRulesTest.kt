package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Sebutan `@username` (port `batch1_mentions_test.dart`) dan nama pengirim komunitas. */
class ChatRulesTest {
    private val members = listOf(
        CommunityMemberDto("u-me", username = "aku"),
        CommunityMemberDto("u-rani", username = "rani.w", fullName = "Rani Wulandari"),
        CommunityMemberDto("u-budi", username = "@Budi_99"),
        CommunityMemberDto("u-anon", username = null, fullName = "Tanpa Username"),
    )

    @Test
    fun kueriSebutanHanyaSetelahSpasiAtauAwalTeks() {
        assertEquals(MentionQuery(0, 3, "ra"), activeMentionQuery("@ra", 3))
        assertEquals(MentionQuery(5, 9, "bud"), activeMentionQuery("halo @Bud", 9))
        assertNull(activeMentionQuery("email@rani", 10))
        assertNull(activeMentionQuery("@rani sudah", 11))
        assertNull(activeMentionQuery("", 0))
    }

    @Test
    fun kandidatTanpaDiriSendiriDanIdYangDisebut() {
        assertEquals(listOf("u-rani", "u-budi"), mentionCandidates(members, "", "u-me").map { it.userId })
        assertEquals(listOf("u-rani"), mentionCandidates(members, "wulan", "u-me").map { it.userId })
        assertEquals(listOf("u-budi", "u-rani"), resolveMentionedUserIds("@budi_99 dan @RANI.W, juga @budi_99 lagi", members))
        assertEquals(emptyList<String>(), resolveMentionedUserIds("kirim ke email@rani.w", members))
    }

    @Test
    fun namaPengirimMengikutiUrutanFlutter() {
        assertEquals("Rani", resolveCommunitySenderName(displayName = " Rani ", fullName = "Rani W"))
        assertEquals("Rani W", resolveCommunitySenderName(fullName = "Rani W", username = "rani"))
        assertEquals("rani", resolveCommunitySenderName(username = "rani", email = "r@x.id"))
    }

    /** Port `buildHighlightedMentionSpans menyorot token @username` + alamat email bukan sebutan. */
    @Test
    fun rentangSorotanSebutan() {
        val text = "Halo @raka_hiker ayo berangkat"
        assertEquals(listOf("@raka_hiker"), mentionRanges(text).map { text.substring(it) })
        val many = "@rani.w dan @budi_99, email test@rak, @x terlalu pendek"
        assertEquals(listOf("@rani.w", "@budi_99"), mentionRanges(many).map { many.substring(it) })
        assertEquals(emptyList<IntRange>(), mentionRanges("tanpa sebutan"))
    }
}
