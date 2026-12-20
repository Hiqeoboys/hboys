package id.nama.hiqeo.feature.safety.domain

import java.time.Duration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Vektor uji dari app/test/unit/safety_test.dart dan strict_5km_sos_radius_test.dart. */
class SosDomainTest {
    private val t0 = Instant.parse("2027-06-01T08:00:00Z")
    private fun at(seconds: Long) = t0.plusSeconds(seconds)

    @Test
    fun tahan3DetikLaluHitungMundur5DetikLaluTerpicu() {
        val c = SosTriggerController().apply { holdStarted(t0) }
        assertEquals(SosTriggerState.Holding, c.tick(at(2)))
        assertEquals(SosTriggerState.Countdown, c.tick(at(3)))
        assertEquals(SosTriggerState.Countdown, c.tick(at(7)))
        assertEquals(SosTriggerState.Triggered, c.tick(at(8)))
    }

    @Test
    fun melepasSebelum3DetikMembatalkanTahan() {
        val c = SosTriggerController().apply { holdStarted(t0) }
        c.tick(at(1))
        c.holdReleased()
        assertEquals(SosTriggerState.Idle, c.state)
    }

    @Test
    fun melepasJariSaatHitungMundurTidakMembatalkan() {
        val c = SosTriggerController().apply { holdStarted(t0) }
        c.tick(at(3))
        c.holdReleased()
        assertEquals(SosTriggerState.Countdown, c.state)
    }

    @Test
    fun batalSaatHitungMundur() {
        val c = SosTriggerController().apply { holdStarted(t0) }
        c.tick(at(3))
        c.cancel()
        assertEquals(SosTriggerState.Cancelled, c.state)
        assertEquals(SosTriggerState.Cancelled, c.tick(at(30)))
    }

    @Test
    fun sisaHitungMundur() {
        val c = SosTriggerController().apply { holdStarted(t0) }
        c.tick(at(3))
        assertEquals(Duration.ofSeconds(3), c.countdownRemaining(at(5)))
    }

    @Test
    fun awalnyaTidakBolehMengklaimSampaiKeKontakDarurat() {
        val s = SosStatusTracker().mark(SosDeliveryStage.SavedLocally)
        assertFalse(s.mayClaimDeliveredToContact)
        assertFalse(s.leftTheGroup)
        assertEquals(SosDeliveryStage.SavedLocally, s.highest)
    }

    @Test
    fun diteruskanKeServerBelumBerartiSampaiKeKontak() {
        val s = SosStatusTracker().mark(SosDeliveryStage.SavedLocally).mark(SosDeliveryStage.ForwardedToServer)
        assertTrue(s.leftTheGroup)
        assertFalse(s.mayClaimDeliveredToContact)
    }

    @Test
    fun klaimHanyaSetelahKontakBenarBenarMenerima() {
        val s = SosStatusTracker().mark(SosDeliveryStage.SentToPeers, peers = 2).mark(SosDeliveryStage.DeliveredToEmergencyContact)
        assertTrue(s.mayClaimDeliveredToContact)
        assertEquals(2, s.peerCount)
    }

    @Test
    fun kategoriTakDikenalMenjadiOther() {
        assertEquals(SosCategory.Other, SosCategory.fromCode(77))
        assertEquals(SosCategory.Injury, SosCategory.fromCode(1))
    }

    // 1 derajat lintang ±111.195 m.
    private val lat0 = -7.454
    private val lon0 = 110.44
    private val degPerMeter = 1.0 / 111195.0

    @Test
    fun radiusMengizinkan4Koma9KmDanTepat5Km() {
        val near49 = evaluateSosNearbyRadius(4900.0, lat0, lon0, lat0 + 4900 * degPerMeter, lon0)
        assertTrue(near49.isAllowed)
        assertEquals(SosNearbyRadiusVerdict.Allowed, near49.verdict)
        assertTrue(evaluateSosNearbyRadius(5000.0, lat0, lon0, lat0 + 4990 * degPerMeter, lon0).isAllowed)
    }

    @Test
    fun radiusMenolakKeras5Koma1KmDan17Km() {
        val out51 = evaluateSosNearbyRadius(5100.0, lat0, lon0, lat0 + 5100 * degPerMeter, lon0)
        assertFalse(out51.isAllowed)
        assertEquals(SosNearbyRadiusVerdict.RejectedPayloadTooFar, out51.verdict)

        // Server memakai lokasi lama (800 m), padahal HP sebenarnya 17 km jauhnya.
        val stale = evaluateSosNearbyRadius(800.0, lat0, lon0, lat0 + 17000 * degPerMeter, lon0)
        assertEquals(SosNearbyRadiusVerdict.RejectedDeviceTooFar, stale.verdict)
        assertTrue(stale.computedDistanceM!! > 16900)
    }

    @Test
    fun radiusTanpaLokasiPerangkatMemakaiJarakServerAtauDitolak() {
        assertTrue(evaluateSosNearbyRadius(800.0, lat0, lon0, null, null).isAllowed)
        assertEquals(SosNearbyRadiusVerdict.RejectedUnverifiable, evaluateSosNearbyRadius(null, lat0, lon0, null, null).verdict)
        // Null Island bukan koordinat valid.
        assertFalse(isValidGeoCoord(0.00001, 0.00002))
        assertFalse(isValidGeoCoord(Double.NaN, 1.0))
    }
}
