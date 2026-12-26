package id.nama.hiqeo.core.network

import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.long

/**
 * Cache GET terakhir yang berhasil, dipakai hanya saat server tak terjangkau (status 0, 504, ≥ 500).
 * Galat 4xx tetap diteruskan karena itu jawaban server yang sah.
 *
 * Tanpa `userId` berkas disimpan di namespace publik (katalog di bawah `/v1/catalog`) yang bertahan saat logout.
 * Dengan `userId` berkas masuk `users/<userId>/`, yang dihapus [clearPrivate] saat akun keluar atau berganti.
 */
class OfflineGetCache(private val dir: File, private val json: Json, private val now: () -> Long = System::currentTimeMillis) {
    class Entry(val payload: JsonElement, val savedAtMillis: Long, val fromCache: Boolean)

    fun isFresh(savedAtMillis: Long, ttlMillis: Long): Boolean = now() - savedAtMillis in 0 until ttlMillis

    suspend fun get(
        key: String,
        userId: String? = null,
        ttlMillis: Long = 0L,
        fetch: suspend () -> JsonElement,
    ): Entry {
        require(KEY.matches(key)) { "Kunci cache tidak valid: $key" }
        require(userId == null || USER.matches(userId)) { "userId cache tidak valid" }
        val file = File(if (userId == null) dir else File(dir, "$PRIVATE_DIR/$userId"), "$key.json")
        if (ttlMillis > 0L) {
            val cached = withContext(Dispatchers.IO) { read(file) }
            if (cached != null && isFresh(cached.savedAtMillis, ttlMillis)) return cached
        }
        return try {
            val payload = fetch()
            val savedAt = now()
            try {
                withContext(Dispatchers.IO) { write(file, JsonObject(mapOf("ts" to JsonPrimitive(savedAt), "payload" to payload))) }
            } catch (_: IOException) {
                // Disk penuh atau tak bisa ditulis: data dari server tetap dipakai, cache saja yang gagal.
            }
            Entry(payload, savedAt, fromCache = false)
        } catch (e: ApiException) {
            if (e.statusCode != 0 && e.statusCode != 504 && e.statusCode < 500) throw e
            withContext(Dispatchers.IO) { read(file) } ?: throw e
        }
    }

    /** Hapus semua cache milik akun; namespace publik tetap. */
    suspend fun clearPrivate() {
        withContext(Dispatchers.IO) { File(dir, PRIVATE_DIR).deleteRecursively() }
    }

    private fun read(file: File): Entry? = try {
        val root = json.parseToJsonElement(file.readText()).jsonObject
        Entry(root.getValue("payload"), (root.getValue("ts") as JsonPrimitive).long, fromCache = true)
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null // berkas rusak atau terpotong: anggap tidak ada cache.
    } catch (_: NoSuchElementException) {
        null
    }

    private fun write(file: File, value: JsonElement) {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.writeText(json.encodeToString(JsonElement.serializer(), value))
        if (!tmp.renameTo(file)) {
            file.delete()
            if (!tmp.renameTo(file)) throw IOException("Gagal menyimpan cache ${file.name}")
        }
    }

    private companion object {
        val KEY = Regex("^[a-z0-9_]+$")
        val USER = Regex("^[A-Za-z0-9-]{1,64}$")
        const val PRIVATE_DIR = "users"
    }
}
