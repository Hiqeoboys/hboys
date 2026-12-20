package id.nama.hiqeo.core.push

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Vektor uji `shouldDeliverNearbySos` dari strict_5km_sos_radius_test.dart + format payload data-only backend. */
class PushHandlingTest {
    private val lat0 = -7.454
    private val lon0 = 110.44
    private val degPerMeter = 1.0 / 111195.0
    private val far = { (lat0 + 17000 * degPerMeter) to lon0 }
    private val near = { (lat0 + 4900 * degPerMeter) to lon0 }

    private val nearbyData = mapOf(
        "type" to "sos_nearby", "sosId" to "sos-1", "sender_id" to "u-other", "lat" to "$lat0", "lon" to "$lon0", "distance_m" to "850",
        "title" to "DARURAT SOS TERDEKAT", "body" to "Seseorang butuh bantuan", "battery_pct" to "18", "sos_time_hhmm" to "19:22",
    )

    @Test
    fun sosNearbyLebihDari5KmDisaringTetapiKontakDaruratLolos() {
        assertEquals(PushAction.Ignore, decidePush(nearbyData, "u-me", far))
        val allowed = decidePush(nearbyData, "u-me", near) as PushAction.Sos
        assertEquals("sos-1", allowed.alert.sosId)
        assertEquals(18, allowed.alert.batteryPct)
        assertEquals("19:22", allowed.alert.timeHhmm)

        // Kontak darurat pribadi (type=sos) tetap diterima walau 17 km.
        val personal = mapOf("type" to "sos", "sos_id" to "sos-2", "sender_name" to "Budi", "lat" to "$lat0", "lon" to "$lon0")
        val action = decidePush(personal, "u-me", far) as PushAction.Sos
        assertEquals(TYPE_SOS, action.alert.type)
        assertEquals("Budi", action.alert.senderName)
        assertEquals("DARURAT SOS HIQEO", action.alert.title)
    }

    @Test
    fun sosMilikSendiriTanpaIdAtauTipeLainDiabaikan() {
        assertEquals(PushAction.Ignore, decidePush(nearbyData + ("sender_id" to "u-me"), "u-me", near))
        assertEquals(PushAction.Ignore, decidePush(nearbyData - "sosId", "u-me", near))
        assertEquals(PushAction.Ignore, decidePush(mapOf("type" to "community_chat", "title" to "x"), "u-me", near))
        // Tanpa lokasi perangkat, jarak server ≤ 5 km yang menjadi acuan.
        assertTrue(decidePush(nearbyData, null) { null } is PushAction.Sos)
        assertEquals(PushAction.Ignore, decidePush(nearbyData + ("distance_m" to "5100"), null) { null })
    }

    @Test
    fun permintaanKontakDaruratMenjadiNotifikasi() {
        val action = decidePush(mapOf("type" to "emergency_contact_request", "contactId" to "c-1"), "u-me", near)
        assertEquals(PushAction.ContactRequest("Permintaan Kontak Darurat", "Seseorang ingin menjadikanmu kontak darurat."), action)
    }

    @Test
    fun satuSosHanyaDiperingatkanSekali() {
        val alerts = SafetyAlerts()
        assertTrue(alerts.firstTime("sos-1"))
        assertFalse(alerts.firstTime("sos-1"))
        repeat(60) { alerts.firstTime("lain-$it") }
        // Riwayat dibatasi 50 entri, jadi id paling lama boleh diperingatkan lagi.
        assertTrue(alerts.firstTime("sos-1"))
    }
}
