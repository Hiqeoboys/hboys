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
 * shortcut: cache tidak dipisah per akun; aman untuk katalog publik, pisahkan per user sebelum dipakai untuk data pribadi.
 */
class OfflineGetCache(private val dir: File, private val json: Json, private val now: () -> Long = System::currentTimeMillis) {
    class Entry(val payload: JsonElement, val savedAtMillis: Long, val fromCache: Boolean)

    suspend fun get(key: String, fetch: suspend () -> JsonElement): Entry {
        require(KEY.matches(key)) { "Kunci cache tidak valid: $key" }
        val file = File(dir, "$key.json")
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
        dir.mkdirs()
        val tmp = File(dir, "${file.name}.tmp")
        tmp.writeText(json.encodeToString(JsonElement.serializer(), value))
        if (!tmp.renameTo(file)) {
            file.delete()
            if (!tmp.renameTo(file)) throw IOException("Gagal menyimpan cache ${file.name}")
        }
    }

    private companion object {
        val KEY = Regex("^[a-z0-9_]+$")
    }
}
