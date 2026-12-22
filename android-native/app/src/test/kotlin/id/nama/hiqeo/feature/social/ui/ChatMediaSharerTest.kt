package id.nama.hiqeo.feature.social.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class ChatMediaSharerTest {
    @Test
    fun fileTypeFollowsUrlOnlyWhenItMatchesTheMessage() {
        assertEquals("jpg" to "image/jpeg", mediaFileType("https://m.hiqeo.id/a/b.JPG?x=1.mp4", isVideo = false))
        assertEquals("mp4" to "video/mp4", mediaFileType("https://m.hiqeo.id/a/b.mp4#t", isVideo = true))
        // Ekstensi tak dikenal, tidak ada, atau tidak cocok dengan jenis pesan memakai bawaan.
        assertEquals("webp" to "image/webp", mediaFileType("https://m.hiqeo.id/a.b/c", isVideo = false))
        assertEquals("webp" to "image/webp", mediaFileType("https://m.hiqeo.id/a.mp4", isVideo = false))
        assertEquals("mp4" to "video/mp4", mediaFileType("https://m.hiqeo.id/a.exe", isVideo = true))
    }
}
