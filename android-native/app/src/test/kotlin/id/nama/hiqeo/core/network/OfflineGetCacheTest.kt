package id.nama.hiqeo.core.network

import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OfflineGetCacheTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private fun cache(dir: File = tmp.root) = OfflineGetCache(dir, hiqeoJson, now = { 1234L })

    @Test
    fun offlineMemakaiCacheTerakhir() = runBlocking {
        val c = cache()
        val online = c.get("trail_guides_all") { JsonPrimitive("v1") }
        assertFalse(online.fromCache)
        for (status in listOf(0, 504, 503)) {
            val offline = c.get("trail_guides_all") { throw ApiException(status, "X", "x") }
            assertTrue(offline.fromCache)
            assertEquals(JsonPrimitive("v1"), offline.payload)
            assertEquals(1234L, offline.savedAtMillis)
        }
    }

    @Test
    fun galat4xxTidakDitutupiCache() {
        val c = cache()
        runBlocking { c.get("k") { JsonPrimitive("v1") } }
        assertThrows(ApiException::class.java) { runBlocking { c.get("k") { throw ApiException(404, "NOT_FOUND", "x") } } }
    }

    @Test
    fun tanpaCacheGalatAsliDiteruskanDanBerkasRusakDiabaikan() {
        File(tmp.root, "k.json").writeText("{rusak")
        val e = assertThrows(ApiException::class.java) { runBlocking { cache().get("k") { throw ApiException(0, "NETWORK_UNREACHABLE", "x") } } }
        assertEquals("NETWORK_UNREACHABLE", e.code)
    }

    @Test
    fun gagalMenulisCacheTidakMenggagalkanRespons() = runBlocking {
        // dir berupa berkas biasa: mkdirs/tulis gagal seperti saat disk penuh.
        val notADir = tmp.newFile("bukan_folder")
        val entry = cache(notADir).get("k") { JsonPrimitive("v1") }
        assertFalse(entry.fromCache)
        assertEquals(JsonPrimitive("v1"), entry.payload)
    }

    @Test
    fun kunciDibatasi() {
        assertThrows(IllegalArgumentException::class.java) { runBlocking { cache().get("../x") { JsonPrimitive(1) } } }
    }

    @Test
    fun cachePrivatDipisahPerAkunDanDihapusTanpaMenyentuhKatalog() = runBlocking {
        val c = cache()
        val offline: suspend () -> Nothing = { throw ApiException(0, "NETWORK_UNREACHABLE", "x") }
        c.get("trail_guides_all") { JsonPrimitive("katalog") }
        c.get("friends", userId = "user-a") { JsonPrimitive("teman-a") }
        assertEquals(JsonPrimitive("teman-a"), c.get("friends", userId = "user-a", fetch = offline).payload)
        assertThrows(ApiException::class.java) { runBlocking { c.get("friends", userId = "user-b", fetch = offline) } }
        assertThrows(ApiException::class.java) { runBlocking { c.get("friends", fetch = offline) } }

        c.clearPrivate()
        assertThrows(ApiException::class.java) { runBlocking { c.get("friends", userId = "user-a", fetch = offline) } }
        assertEquals(JsonPrimitive("katalog"), c.get("trail_guides_all", fetch = offline).payload)
    }

    @Test
    fun userIdBerisiPathDitolak() {
        assertThrows(IllegalArgumentException::class.java) { runBlocking { cache().get("k", userId = "../x") { JsonPrimitive(1) } } }
    }
}
