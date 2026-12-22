package id.nama.hiqeo.feature.history.ui

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class HistoryTextTest {
    private val hike = TrackingSession("s", Instant.EPOCH, distanceM = 8200.0, movingSeconds = 14_400, elevationGainM = 950.0)
    private val run = hike.copy(activityType = TrackingSession.ACTIVITY_JOGGING, distanceM = 5000.0, movingSeconds = 1800)

    @Test
    fun titlePrefersRealNames() {
        assertEquals("Pendakian", historyTitle(hike.copy(mountainName = " ")))
        assertEquals("Gunung Gede", historyTitle(hike.copy(mountainName = "Gunung Gede", trailName = "Cibodas")))
        assertEquals("Jogging", historyTitle(run))
        assertEquals("Lari pagi", historyTitle(run.copy(source = TrackingSession.SOURCE_STRAVA, trailName = "Lari pagi")))
        assertEquals("Jogging Strava", historyTitle(run.copy(source = TrackingSession.SOURCE_STRAVA)))
        assertEquals("Aktivitas Strava", historyTitle(hike.copy(source = TrackingSession.SOURCE_STRAVA)))
    }

    @Test
    fun metricsSkipMissingValues() {
        assertEquals(listOf("8,2 km", "+950 m", "04:00:00"), historyMetrics(hike))
        assertEquals(listOf("8,2 km", "2.958 mdpl", "04:00:00"), historyMetrics(hike.copy(maxElevationM = 2958.0)))
        assertEquals(listOf("5,0 km", "6:00 /km", "00:30:00"), historyMetrics(run))
        assertEquals(2, historyMetrics(run.copy(distanceM = 10.0)).size)
        assertEquals(2, historyMetrics(hike.copy(elevationGainM = 0.0)).size)
    }
}
