package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor uji dari app/test/unit/finish_arrival_guard_test.dart.
class FinishArrivalGuardTest {
    private val summit = LatLng(-7.454, 110.440)
    private val inside9m = LatLng(-7.45392, 110.440)
    private val boundary10m = LatLng(-7.4539101, 110.440)
    private val outside11m = LatLng(-7.453900, 110.440)
    private val jitter15m = LatLng(-7.453860, 110.440)
    private val basecamp35m = LatLng(-7.454315, 110.440)
    private val t0 = Instant.parse("2026-12-01T08:00:00Z")

    private fun at(seconds: Double) = t0.plusMillis((seconds * 1000).toLong())

    private fun makeFix(pos: LatLng, ts: Instant, accuracyM: Double = 5.0, isMocked: Boolean = false, receivedAtUtc: Instant? = null) =
        TrackPoint(lat = pos.lat, lon = pos.lon, timestampUtc = ts, accuracyM = accuracyM, isMocked = isMocked, receivedAtUtc = receivedAtUtc ?: ts)

    @Test
    fun ambang10mButuhDuaFixKonsekutif() {
        assertEquals(10.0, HIKE_FINISH_AUTO_COMPLETE_RADIUS_M, 0.0)
        val guard = FinishArrivalGuard()
        val outside = guard.evaluate(makeFix(outside11m, t0), summit, t0, traveledDistanceM = 120.0)
        assertFalse(outside.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.OutsideRadius, outside.reason)

        val firstHit = guard.evaluate(makeFix(boundary10m, at(2.0)), summit, at(2.0), traveledDistanceM = 130.0)
        assertFalse(firstHit.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.AwaitingConfirmation, firstHit.reason)
        assertEquals(1, firstHit.consecutiveHits)

        val tooFast = guard.evaluate(makeFix(boundary10m, at(2.5)), summit, at(2.5), traveledDistanceM = 130.0)
        assertFalse(tooFast.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.IntervalTooShort, tooFast.reason)
        assertEquals(1, tooFast.consecutiveHits)

        val confirmed = guard.evaluate(makeFix(boundary10m, at(4.0)), summit, at(4.0), traveledDistanceM = 131.0)
        assertTrue(confirmed.shouldComplete)
        assertEquals(2, confirmed.consecutiveHits)
        assertTrue(guard.isCompleted)

        val repeat = guard.evaluate(makeFix(summit, at(6.0)), summit, at(6.0), traveledDistanceM = 135.0)
        assertFalse(repeat.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.AlreadyCompleted, repeat.reason)
        guard.reset()
        assertFalse(guard.isCompleted)
        assertEquals(0, guard.consecutiveHits)
    }

    @Test
    fun jitterTunggalMeresetHit() {
        val guard = FinishArrivalGuard()
        assertEquals(1, guard.evaluate(makeFix(inside9m, t0), summit, t0, traveledDistanceM = 200.0).consecutiveHits)
        val bounced = guard.evaluate(makeFix(jitter15m, at(2.0)), summit, at(2.0), traveledDistanceM = 205.0)
        assertFalse(bounced.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.OutsideRadius, bounced.reason)
        assertEquals(0, bounced.consecutiveHits)
        val again = guard.evaluate(makeFix(inside9m, at(4.0)), summit, at(4.0), traveledDistanceM = 210.0)
        assertFalse(again.shouldComplete)
        assertEquals(1, again.consecutiveHits)
    }

    @Test
    fun menolakJedaMockAkurasiBasiDanNol() {
        val guard = FinishArrivalGuard()
        assertEquals(FinishArrivalRejectionReason.Paused, guard.evaluate(makeFix(summit, t0), summit, t0, isPaused = true, traveledDistanceM = 100.0).reason)
        assertEquals(FinishArrivalRejectionReason.Mocked, guard.evaluate(makeFix(summit, t0, isMocked = true), summit, t0, traveledDistanceM = 100.0).reason)
        assertEquals(
            FinishArrivalRejectionReason.AwaitingConfirmation,
            FinishArrivalGuard().evaluate(makeFix(summit, t0, isMocked = true), summit, t0, allowMocked = true, traveledDistanceM = 100.0).reason,
        )
        assertEquals(FinishArrivalRejectionReason.PoorAccuracy, guard.evaluate(makeFix(summit, t0, accuracyM = 25.0), summit, t0, traveledDistanceM = 100.0).reason)
        assertEquals(FinishArrivalRejectionReason.StaleFix, guard.evaluate(makeFix(summit, t0, receivedAtUtc = t0), summit, at(20.0), traveledDistanceM = 100.0).reason)
        assertEquals(FinishArrivalRejectionReason.InvalidCoordinate, guard.evaluate(makeFix(LatLng(0.0, 0.0), t0), summit, t0, traveledDistanceM = 100.0).reason)
    }

    @Test
    fun jalurLoopDanModeTurun() {
        val atStart = FinishArrivalGuard().evaluate(makeFix(summit, t0), summit, t0, traveledDistanceM = 0.0)
        assertFalse(atStart.shouldComplete)
        assertEquals(FinishArrivalRejectionReason.InsufficientTravel, atStart.reason)

        val descent = FinishArrivalGuard()
        assertEquals(FinishArrivalRejectionReason.OutsideRadius, descent.evaluate(makeFix(basecamp35m, t0), summit, t0).reason)
        assertEquals(FinishArrivalRejectionReason.AwaitingConfirmation, descent.evaluate(makeFix(inside9m, at(10.0)), summit, at(10.0)).reason)
        assertTrue(descent.evaluate(makeFix(summit, at(12.0)), summit, at(12.0)).shouldComplete)
    }
}
