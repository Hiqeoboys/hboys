package id.nama.hiqeo.feature.analytics.ui

import id.nama.hiqeo.feature.analytics.domain.AnalyticsActivity
import org.junit.Assert.assertEquals
import org.junit.Test

class AnalyticsModuleTest {
    /** Catatan di bawah kartu selalu menerangkan modul yang memang tampil untuk aktivitas itu. */
    @Test
    fun modulTerpilihPindahSaatTidakAdaUntukAktivitasnya() {
        for (activity in AnalyticsActivity.entries) for (module in AnalyticsModule.entries) {
            val shown = module.shownIn(activity)
            assertEquals("$module di $activity", shown, shown.shownIn(activity))
        }
        assertEquals(AnalyticsModule.Cadence, AnalyticsModule.Vam.shownIn(AnalyticsActivity.Jogging))
        assertEquals(AnalyticsModule.Load, AnalyticsModule.PaceZones.shownIn(AnalyticsActivity.Hiking))
        assertEquals(AnalyticsModule.Slope, AnalyticsModule.Slope.shownIn(AnalyticsActivity.Hiking))
    }
}
