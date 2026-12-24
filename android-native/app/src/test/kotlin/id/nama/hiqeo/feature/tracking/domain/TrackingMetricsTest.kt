package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.evaluateMonotone
import id.nama.hiqeo.feature.trails.domain.monotoneTangents
import java.time.Duration
import java.time.Instant
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor uji dari app/test/unit/gps_filter_test.dart dan tracking_metrics_test.dart.

private val T0: Instant = Instant.parse("2027-06-01T08:00:00Z")
private const val M_PER_DEG_LAT = 111195.0

private fun fix(lat: Double, lon: Double, seconds: Long, acc: Double = 5.0, isMocked: Boolean = false) =
    TrackPoint(lat = lat, lon = lon, timestampUtc = T0.plusSeconds(seconds), accuracyM = acc, isMocked = isMocked)

private fun pt(metersNorth: Double, sec: Long, accuracyM: Double = 5.0, speedMps: Double? = null, altitudeM: Double? = null) =
    TrackPoint(
        lat = -6.9 + metersNorth / M_PER_DEG_LAT,
        lon = 107.6,
        timestampUtc = T0.plusSeconds(sec),
        accuracyM = accuracyM,
        speedMps = speedMps,
        altitudeM = altitudeM,
    )

class GpsFilterTest {
    @Test
    fun menolakAkurasiBuruk() {
        val f = GpsFilter()
        assertNull(f.accept(fix(-6.9, 107.6, 0, acc = 60.0)))
        assertNotNull(f.accept(fix(-6.9, 107.6, 1, acc = 10.0)))
    }

    @Test
    fun menolakLompatanTidakWajar() {
        val f = GpsFilter().apply { accept(fix(-6.9, 107.6, 0)) }
        assertNull(f.accept(fix(-6.8, 107.7, 5)))
    }

    @Test
    fun menerimaPergerakanWajar() {
        val f = GpsFilter().apply { accept(fix(-6.9, 107.6, 0)) }
        assertNotNull(f.accept(fix(-6.89995, 107.6, 5)))
    }

    @Test
    fun titikAcuanDiresetSetelahPenolakanBeruntun() {
        val f = GpsFilter().apply { accept(fix(-6.9, 107.6, 0)) }
        for (i in 1..5) assertNull(f.accept(fix(-6.8, 107.7, i * 5L)))
        assertNotNull(f.accept(fix(-6.8, 107.7, 30)))
    }

    @Test
    fun menolakTimestampMundurAtauSama() {
        val f = GpsFilter().apply { accept(fix(-6.9, 107.6, 10)) }
        assertNull(f.accept(fix(-6.9, 107.6, 10)))
        assertNull(f.accept(fix(-6.9, 107.6, 5)))
    }

    @Test
    fun menolakLokasiPalsu() {
        assertEquals(FixRejectReason.Mocked, GpsFilter(rejectMocked = true).evaluate(fix(-6.9, 107.6, 0, isMocked = true)))
        assertNull(GpsFilter(rejectMocked = false).evaluate(fix(-6.9, 107.6, 0, isMocked = true)))
    }

    @Test
    fun akurasiWarmup25LaluBatas20() {
        val f = GpsFilter()
        assertNull(f.evaluate(pt(0.0, 0, accuracyM = 24.0)))
        assertNull(f.evaluate(pt(15.0, 15, accuracyM = 24.0, speedMps = 1.0)))
        assertEquals(FixRejectReason.Accuracy, f.evaluate(pt(30.0, 25, accuracyM = 23.0, speedMps = 1.2)))
        assertNull(f.evaluate(pt(30.0, 26, accuracyM = 18.0, speedMps = 1.3)))
    }

    @Test
    fun timestampDuplikatDanLoncatan() {
        val f = GpsFilter()
        assertNull(f.evaluate(pt(0.0, 10)))
        assertEquals(FixRejectReason.DuplicateTime, f.evaluate(pt(5.0, 10)))
        assertEquals(FixRejectReason.DuplicateTime, f.evaluate(pt(10.0, 8)))
        val g = GpsFilter()
        assertNull(g.evaluate(pt(0.0, 0)))
        assertEquals(FixRejectReason.Jump, g.evaluate(pt(50.0, 2)))
    }

    @Test
    fun jitterDiabaikan() {
        val f = GpsFilter()
        assertNull(f.evaluate(pt(0.0, 0)))
        assertEquals(FixRejectReason.Jitter, f.evaluate(pt(1.2, 2, speedMps = 0.2)))
        assertEquals(FixRejectReason.Jitter, f.evaluate(pt(1.2, 3, speedMps = 1.1)))
        assertNull(f.evaluate(pt(3.0, 4, speedMps = 1.0)))
    }
}

class TrackingMetricsTest {
    @Test
    fun haversineDanDistanceCalculator() {
        assertEquals(500.0, distanceMeters(LatLng(-6.9, 107.6), LatLng(-6.9 + 500 / M_PER_DEG_LAT, 107.6)), 0.5)
        val jitter = DistanceCalculator()
        for (i in 0 until 20) jitter.add(pt(if (i % 2 == 0) 0.0 else 1.5, i.toLong()))
        assertEquals(0.0, jitter.totalMeters, 0.0)
        val real = DistanceCalculator()
        for (i in 0..10) real.add(pt(i * 10.0, i.toLong()))
        assertEquals(100.0, real.totalMeters, 1.0)
    }

    @Test
    fun paceEstimator() {
        PaceEstimator().apply {
            add(T0, 0.0)
            add(T0.plusSeconds(5), 15.0)
            assertNull(paceSecPerKm)
        }
        PaceEstimator().apply {
            add(T0, 0.0)
            add(T0.plusSeconds(15), 8.0)
            assertNull(paceSecPerKm)
        }
        PaceEstimator().apply {
            add(T0, 0.0)
            add(T0.plusSeconds(15), 5.0)
            assertNull(paceSecPerKm)
        }
        val p = PaceEstimator()
        for (s in 0..15 step 3) p.add(T0.plusSeconds(s.toLong()), s * 1.25, instantSpeedMps = 1.25)
        assertEquals(800.0, p.paceSecPerKm!!, 1.0)
        assertEquals("13:20", formatPaceValue(p.paceSecPerKm))
        assertEquals("--:--", formatPaceValue(120.0))
        assertEquals("--:--", formatPaceValue(3700.0))
        assertNull(PaceEstimator.computeAveragePaceSecPerKm(distanceM = 25.0, movingSeconds = 20))
        assertEquals(600.0, PaceEstimator.computeAveragePaceSecPerKm(distanceM = 1000.0, movingSeconds = 600)!!, 0.1)
    }

    @Test
    fun histeresisElevasi() {
        val gps = ElevationProcessor()
        listOf(100.0, 106.2, 100.2, 107.4, 99.5, 105.8, 100.0).forEach { gps.add(it) }
        assertEquals(0.0, gps.gainMeters, 0.0)
        assertEquals(0.0, gps.lossMeters, 0.0)
        val baro = ElevationProcessor(useBarometer = true)
        listOf(100.0, 102.5, 100.1, 102.8, 100.0).forEach { baro.add(it) }
        assertEquals(0.0, baro.gainMeters, 0.0)
        val e = ElevationProcessor()
        var a = 100.0
        while (a <= 116) {
            e.add(a)
            a += 1
        }
        assertEquals(16.0, e.gainMeters, 0.001)
        e.add(106.0)
        assertEquals(10.0, e.lossMeters, 0.001)
    }

    @Test
    fun goyangHpDiTempatTanpaTanjakan() {
        val engine = TrackingEngine()
        var latest: TrackingSnapshot? = null
        for (s in 0..60 step 2) {
            engine.onFix(
                TrackPoint(
                    lat = -6.9 + if (s % 2 == 0) 0.0 else 0.000003,
                    lon = 107.6,
                    timestampUtc = T0.plusSeconds(s.toLong()),
                    accuracyM = 6.0,
                    speedMps = 0.05,
                    altitudeM = 1000.0 + if (s % 2 == 0) 8.0 else -8.0,
                    altitudeAccuracyM = if (s % 6 == 0) 25.0 else 4.0,
                ),
            )
            latest = engine.latestSnapshot
        }
        assertNotNull(latest)
        assertEquals(0.0, latest!!.gainM, 0.0)
        assertEquals(0.0, latest.lossM, 0.0)
        assertEquals(0.0, latest.verticalSpeedMph!!, 0.0)
    }

    @Test
    fun altitudeSmoother() {
        val s = AltitudeSmoother()
        s.addIfValid(1000.0, accuracyM = 4.0, horizontalAccuracyM = 6.0)
        assertEquals(1000.0, s.addIfValid(1200.0, accuracyM = 26.0, horizontalAccuracyM = 6.0)!!, 0.01)
        assertEquals(1000.0, s.addIfValid(1300.0, accuracyM = 4.0, horizontalAccuracyM = 28.0)!!, 0.01)
        val spike = AltitudeSmoother()
        repeat(4) { spike.add(1000.0) }
        assertEquals(1000.0, spike.add(1050.0), 0.5)
    }

    @Test
    fun kecepatanVertikal() {
        val v = VerticalSpeedEstimator()
        v.add(T0, 1000.0)
        v.add(T0.plusSeconds(30), 1001.2)
        assertNull(v.metersPerHour)
        v.add(T0.plusSeconds(50), 1002.4)
        assertEquals(0.0, v.metersPerHour!!, 0.0)
        val up = VerticalSpeedEstimator()
        up.add(T0, 1000.0)
        up.add(T0.plusSeconds(60), 1010.0)
        assertEquals(600.0, up.metersPerHour!!, 0.1)
        val extreme = VerticalSpeedEstimator()
        extreme.add(T0, 1000.0)
        extreme.add(T0.plusSeconds(60), 1080.0)
        assertEquals(3000.0, extreme.metersPerHour!!, 0.0)
    }

    @Test
    fun kaloriAcsmDanMet() {
        assertEquals(0.0, acsmKcalPerKg(speedMps = 0.25, grade = 0.0, seconds = 60.0), 0.0)
        assertEquals(3.575, acsmKcalPerKg(speedMps = 1.25, grade = 0.0, seconds = 60.0) * 65, 0.01)
        assertEquals(7.9625, acsmKcalPerKg(speedMps = 1.25, grade = 0.10, seconds = 60.0) * 65, 0.01)
        assertEquals(315.0, estimateKcal(weightKg = 70.0, movingTime = Duration.ofHours(1)), 0.01)
    }

    @Test
    fun langkahDanKubikMonoton() {
        assertEquals(1205, estimateStepsFromDistance(distanceM = 850.0, heightCm = 170.0))
        val y = listOf(1000.0, 1000.0, 1020.0, 1020.0, 1015.0, 1040.0, 1040.0)
        val h = 10.0
        val m = monotoneTangents(y, h)
        for (k in 0 until y.size - 1) {
            for (step in 0..20) {
                val v = evaluateMonotone(y, m, h, (k + step / 20.0) * h)
                assertTrue(v >= min(y[k], y[k + 1]) - 1e-6 && v <= max(y[k], y[k + 1]) + 1e-6)
            }
        }
    }

    @Test
    fun autoPauseBerhentiSetelahMelambat() {
        val d = AutoPauseDetector()
        for (s in 0..30) d.update(T0.plusSeconds(s.toLong()), 1.2)
        for (s in 31..60) d.update(T0.plusSeconds(s.toLong()), 0.0)
        assertFalse(d.isMoving)
        assertTrue(d.movingTime.seconds in 33..36)
    }

    @Test
    fun simulasiJalanDatar500m() {
        val engine = TrackingEngine()
        var last: TrackingSnapshot? = null
        for (s in 0..400 step 2) {
            last = engine.onFix(pt(s * 1.25, s.toLong(), accuracyM = 6.0, speedMps = 1.25, altitudeM = 500.0 + sin(s * 0.3) * 0.6))
        }
        assertEquals(500.0, last!!.distanceM, 1.5)
        assertEquals("13:20", formatPaceValue(last.paceSecPerKm))
        assertEquals(0.0, last.gainM, 0.0)
        assertEquals(0.0, last.verticalSpeedMph!!, 0.0)
        assertEquals(23.5, last.kcalPerKg * 65.0, 2.0)
    }

    @Test
    fun simulasiTanjakan200m() {
        val engine = TrackingEngine()
        var last: TrackingSnapshot? = null
        for (s in 0..200 step 2) {
            last = engine.onFix(pt(s * 1.0, s.toLong(), accuracyM = 5.0, speedMps = 1.0, altitudeM = 1200.0 + s * 0.12))
        }
        assertEquals(200.0, last!!.distanceM, 1.0)
        assertEquals("16:40", formatPaceValue(last.paceSecPerKm))
        assertTrue(last.gainM > 15.0)
        assertEquals(432.0, last.verticalSpeedMph!!, 25.0)
        assertEquals(23.0, last.kcalPerKg * 65.0, 3.0)
    }
}
