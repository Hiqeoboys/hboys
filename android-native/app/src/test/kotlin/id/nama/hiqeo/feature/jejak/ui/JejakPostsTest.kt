package id.nama.hiqeo.feature.jejak.ui

import id.nama.hiqeo.core.network.dto.JejakMediaDto
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.network.dto.JejakSessionDto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class JejakPostsTest {
    @Test
    fun hanyaAngkaYangAdaDatanya() {
        assertEquals(emptyList<Pair<String, String>>(), jejakMetrics(JejakSessionDto(activityType = "hiking")))
        val hike = jejakMetrics(JejakSessionDto(activityType = "hiking", distanceM = 8240.0, movingSeconds = 14_400, elevationGainM = 700.0, maxElevationM = 2590.0))
        assertEquals(listOf("Jarak", "Waktu", "Elevasi maks"), hike.map { it.first })
        val run = jejakMetrics(JejakSessionDto(activityType = "jogging", distanceM = 5000.0, movingSeconds = 1800, elevationGainM = 30.0))
        assertEquals(listOf("Jarak", "Waktu", "Pace"), run.map { it.first })
    }

    @Test
    fun tempatTidakDiulang() {
        val post = JejakPostDto(id = "p", authorId = "a", mountainName = "Gunung Prau", trailName = "Patak Banteng")
        assertEquals("Gunung Prau via Patak Banteng", jejakPlace(post))
        assertEquals("Gunung Prau", jejakPlace(post.copy(trailName = "Gunung Prau")))
        assertEquals("Patak Banteng", jejakPlace(post.copy(mountainName = " ")))
        assertNull(jejakPlace(post.copy(mountainName = null, trailName = null)))
    }

    @Test
    fun rasioFotoDibatasi() {
        val photo = JejakMediaDto(id = "m", publicUrl = "https://x", mediaType = "image", width = 1000, height = 1000)
        assertEquals(1f, jejakPhotoRatio(photo), 0f)
        assertEquals(0.8f, jejakPhotoRatio(photo.copy(height = 4000)), 0f)
        assertEquals(1.91f, jejakPhotoRatio(photo.copy(width = 9000)), 0f)
        assertEquals(1f, jejakPhotoRatio(photo.copy(width = null)), 0f)
    }
}
