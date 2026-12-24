package id.nama.hiqeo.feature.weather.ui

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DayPickerTest {
    private val today = LocalDate.of(2026, 12, 25) // Jumat
    private fun days(from: Long, count: Int) = List(count) { today.plusDays(from + it) }

    @Test
    fun setiapHariPunyaLabelSendiri() {
        assertEquals(listOf("Hari ini", "Besok", "Minggu", "Senin", "Selasa", "Rabu", "Kamis"), days(0, 7).map { dayLabel(it, today) })
        val labels = days(0, 16).map { dayLabel(it, today) }
        assertTrue(labels.none { it.isBlank() })
        assertEquals("hari yang sama pekan depan dibedakan oleh tanggalnya", labels.size, labels.toSet().size)
        assertEquals("Jumat, 1 Jan", labels[7])
    }

    @Test
    fun prakiraanKemarinTidakDisebutHariIni() {
        // Cache dibuat kemarin: hari pertama sudah lewat, jadi pilihan dimulai dari hari ini.
        val stale = days(-1, 7)
        val options = dayOptions(stale, today)
        assertEquals((1..6).toList(), options)
        assertEquals("Hari ini", dayLabel(stale[options.first()], today))
    }

    @Test
    fun cacheYangSeluruhnyaLewatTetapPunyaPilihan() {
        val old = days(-9, 7)
        val options = dayOptions(old, today)
        assertEquals(old.indices.toList(), options)
        assertEquals("Rabu, 16 Des", dayLabel(old[options.first()], today))
    }
}
