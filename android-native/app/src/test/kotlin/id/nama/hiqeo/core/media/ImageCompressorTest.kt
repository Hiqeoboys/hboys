package id.nama.hiqeo.core.media

import org.junit.Assert.assertEquals
import org.junit.Test

class ImageCompressorTest {
    @Test
    fun sampleSizeMenyisakanSisiPendekMinimal1080() {
        assertEquals(1, sampleSizeFor(1080, AVATAR_MAX_SIDE))
        assertEquals(1, sampleSizeFor(2159, AVATAR_MAX_SIDE))
        assertEquals(2, sampleSizeFor(2160, AVATAR_MAX_SIDE))
        assertEquals(2, sampleSizeFor(3024, AVATAR_MAX_SIDE)) // 12 MP 4032x3024: 1512 px, lalu diskala ke 1080.
        assertEquals(4, sampleSizeFor(4320, AVATAR_MAX_SIDE))
        assertEquals(1, sampleSizeFor(400, AVATAR_MAX_SIDE)) // Foto kecil tidak diperbesar.
    }

    @Test
    fun persegiTengah() {
        assertEquals(Triple(504, 0, 3024), centerSquare(4032, 3024))
        assertEquals(Triple(0, 504, 3024), centerSquare(3024, 4032))
        assertEquals(Triple(0, 0, 500), centerSquare(500, 500))
        assertEquals(Triple(0, 0, 999), centerSquare(999, 1000)) // Sisa ganjil dibulatkan ke bawah.
    }
}
