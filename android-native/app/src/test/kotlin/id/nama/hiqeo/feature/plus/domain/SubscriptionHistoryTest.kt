package id.nama.hiqeo.feature.plus.domain

import id.nama.hiqeo.core.network.dto.SubscriptionHistoryDto
import id.nama.hiqeo.core.network.dto.SubscriptionHistoryEnvelope
import id.nama.hiqeo.core.network.hiqeoJson
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SubscriptionHistoryTest {
    private val now = Instant.parse("2026-12-24T10:00:00Z")

    private fun item(expiresAt: String?, status: String = "active", planId: String = "annual", startedAt: String? = "2026-01-01T00:00:00.000Z") =
        SubscriptionHistoryDto("id", planId, null, status, startedAt, expiresAt)

    private fun statusOf(item: SubscriptionHistoryDto) = subscriptionEntries(listOf(item), now).single().status

    @Test
    fun statusDihitungDariTanggalBukanKolomStatus() {
        assertEquals(SubscriptionStatus.Active, statusOf(item("2026-12-24T10:00:01Z")))
        // "active" yang sudah basi.
        assertEquals(SubscriptionStatus.Grace, statusOf(item("2026-12-24T10:00:00Z")))
        assertEquals(SubscriptionStatus.Grace, statusOf(item("2026-12-21T10:00:01Z")))
        assertEquals(SubscriptionStatus.Expired, statusOf(item("2026-12-21T10:00:00Z")))
        assertEquals(SubscriptionStatus.Active, statusOf(item(null)))
    }

    @Test
    fun dibatalkanDicabutDanSeumurHidup() {
        assertEquals(SubscriptionStatus.Cancelled, statusOf(item("2027-01-01T00:00:00Z", "Cancelled")))
        assertEquals(SubscriptionStatus.Expired, statusOf(item("2027-01-01T00:00:00Z", "expired")))
        assertEquals(SubscriptionStatus.Lifetime, statusOf(item(null, planId = "founding")))
        assertEquals(SubscriptionStatus.Lifetime, statusOf(item("2020-01-01T00:00:00Z", planId = "ultima")))
    }

    @Test
    fun tenggangHanyaUntukLanggananTerbaruDanBarisRusakDilewati() {
        val entries = subscriptionEntries(
            listOf(
                item("2026-12-23T00:00:00Z", startedAt = "2026-11-23T00:00:00Z"),
                item("2027-12-23T00:00:00Z", startedAt = "2026-12-23T00:00:00Z"),
                item(null, startedAt = null),
                item(null, startedAt = "kemarin"),
            ),
            now,
        )
        assertEquals(listOf(SubscriptionStatus.Active, SubscriptionStatus.Expired), entries.map { it.status })
    }

    @Test
    fun responsServerDibacaDanJudulKosongMenjadiNull() {
        val body = """{"items":[{"id":"a","user_id":"u","plan_id":"annual","plan_title":" ","status":"active",
            "started_at":"2026-12-01T00:00:00.000Z","expires_at":null,"created_at":"2026-12-01T00:00:00.000Z"}]}"""
        val entry = subscriptionEntries(hiqeoJson.decodeFromString<SubscriptionHistoryEnvelope>(body).items, now).single()
        assertNull(entry.title)
        assertNull(entry.expiresAt)
        assertEquals("annual", entry.planId)
    }

    @Test
    fun sisaHariDibulatkanKeAtas() {
        assertEquals(1, daysLeft(now.plusSeconds(1), now))
        assertEquals(1, daysLeft(now.plusSeconds(86_400), now))
        assertEquals(2, daysLeft(now.plusSeconds(86_401), now))
        assertEquals(0, daysLeft(now, now))
        assertEquals(0, daysLeft(now.minusSeconds(500_000), now))
    }
}
