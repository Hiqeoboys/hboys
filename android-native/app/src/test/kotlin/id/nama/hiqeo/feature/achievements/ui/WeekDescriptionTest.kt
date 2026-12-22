package id.nama.hiqeo.feature.achievements.ui

import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.feature.achievements.domain.WeeklyRhythmSlot
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Test

class WeekDescriptionTest {
    private fun slot(state: WeeklyHexState, shield: Boolean = false) =
        WeeklyRhythmSlot(LocalDate.of(2026, 7, 27), LocalDate.of(2026, 8, 2), state, 2, 1, 1, shield, false)

    @Test
    fun keteranganMingguSesuaiStatus() {
        assertEquals("27 Jul s.d. 2 Agu · 2 aktivitas sah", weekDescription(slot(WeeklyHexState.Active)))
        assertEquals("27 Jul s.d. 2 Agu · 2 aktivitas sah · Shield didapat", weekDescription(slot(WeeklyHexState.Active, shield = true)))
        assertEquals("27 Jul s.d. 2 Agu · Dilindungi Recovery Shield", weekDescription(slot(WeeklyHexState.Shielded)))
        assertEquals("27 Jul s.d. 2 Agu · Minggu berjalan", weekDescription(slot(WeeklyHexState.Pending)))
    }
}
