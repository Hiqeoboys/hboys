package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.simplifyTrackPoints
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Port dari app/test/unit/cloud_backup_bundle_test.dart + batas 65.536 byte / 90.000 karakter base64.
class SessionBundleTest {
    @Test
    fun menyederhanakanRibuanTitikMenjadiBundelKompakDanPulihUtuh() {
        val start = Instant.parse("2026-08-17T01:00:00Z")
        val rawPoints = (0 until 1200).map { i ->
            TrackPoint(
                lat = -6.894 + i * 0.00004 + sin(i / 15.0) * 0.00025,
                lon = 108.407 + i * 0.00003 + cos(i / 20.0) * 0.00025,
                timestampUtc = start.plusSeconds(i * 10L),
                accuracyM = 6.0,
                altitudeM = 1200.0 + i * 1.4,
            )
        }
        val session = TrackingSession(
            id = "sess-ciremai-1",
            startedAtUtc = start,
            endedAtUtc = start.plusSeconds(3 * 3600 + 20 * 60),
            trailId = "ciremai-apuy",
            distanceM = 9420.5,
            movingSeconds = 11200,
            elevationGainM = 1680.2,
            elevationLossM = 120.4,
            status = TrackingSessionStatus.Completed,
            reachedSummit = true,
            mountainName = "Gunung Ciremai",
            trailName = "Via Apuy",
        )

        val simplified = simplifyTrackPoints(rawPoints)
        assertTrue(simplified.size <= 350)
        assertEquals(rawPoints.first().lat, simplified.first().lat, 0.0)
        assertEquals(rawPoints.last().lat, simplified.last().lat, 0.0)

        val encoded = encodeSessionBundle(session, rawPoints, activityType = "hiking")
        assertTrue(encoded.pointCount <= 350)
        assertTrue(encoded.byteLength < 15 * 1024)
        assertTrue(encoded.fitsServerLimits)

        val decoded = decodeSessionBundle(encoded.gzipBase64)
        assertNotNull(decoded)
        assertEquals(session.id, decoded!!.session.id)
        assertEquals("Gunung Ciremai", decoded.session.mountainName)
        assertEquals("Via Apuy", decoded.session.trailName)
        assertTrue(decoded.session.reachedSummit)
        assertEquals(11200, decoded.session.movingSeconds)
        assertEquals(9420.5, decoded.session.distanceM, 0.2)
        assertEquals("hiking", decoded.activityType)
        assertEquals(encoded.pointCount, decoded.points.size)
    }

    @Test
    fun decodeMengembalikanNullBilaPayloadRusak() {
        assertNull(decodeSessionBundle("bukan-base64-valid!!!"))
        assertNull(decodeSessionBundle(""))
    }

    @Test
    fun bundelYangMelebihiBatasServerDilewati() {
        val rnd = java.util.Random(42)
        // Nama acak tinggi entropi supaya gzip tetap > 65.536 byte walau titik 0.
        val giantIncompressible = buildString(110_000) {
            val alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
            repeat(110_000) { append(alphabet[rnd.nextInt(alphabet.length)]) }
        }
        val oversized = TrackingSession(
            id = "oversized",
            startedAtUtc = Instant.parse("2026-08-17T01:00:00Z"),
            endedAtUtc = Instant.parse("2026-08-17T02:00:00Z"),
            mountainName = giantIncompressible,
            distanceM = 2000.0,
            movingSeconds = 3600,
            status = TrackingSessionStatus.Completed,
        )
        assertNull(encodeSessionBundleWithinLimits(oversized, emptyList()))
    }
}
