package id.nama.hiqeo.feature.home.domain

import org.junit.Assert.assertEquals
import org.junit.Test

/** Port app/test/unit/beranda_data_test.dart. */
class GreetingTest {
    @Test
    fun sapaanMengikutiJamLokal() {
        mapOf(
            0 to "Selamat malam", 2 to "Selamat malam", 3 to "Selamat pagi", 10 to "Selamat pagi",
            11 to "Selamat siang", 14 to "Selamat siang", 15 to "Selamat sore", 17 to "Selamat sore",
            18 to "Selamat malam", 23 to "Selamat malam",
        ).forEach { (hour, expected) -> assertEquals("jam $hour", expected, greetingForHour(hour)) }
    }
}
