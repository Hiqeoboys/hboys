package id.nama.hiqeo.feature.trails.data

import id.nama.hiqeo.core.network.CatalogApi
import id.nama.hiqeo.feature.trails.domain.GpxFormatException
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.parseGpxXmlString
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.Optional
import java.util.concurrent.ConcurrentHashMap
import java.util.zip.GZIPInputStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Port cache GPX remote dari gpx_loader.dart: `<dir>/<trailId>.gpx` + `.etag`, `If-None-Match`,
 * 304 memakai cache, dan cache dipakai saat server gagal. GPX baru di-parse dulu sebelum
 * menimpa cache, jadi data rusak tidak pernah mengganti cache yang baik.
 */
class GpxRepository(private val api: CatalogApi, private val dir: File) {
    /** Hasil baca [dir], supaya layar yang dibuka lagi tidak menunggu disk dan parse. Kosong = berkasnya belum ada. */
    private val memory = ConcurrentHashMap<String, Optional<TrackRoute>>()

    suspend fun load(trailId: String): TrackRoute = fetch(trailId).also { memory[trailId] = Optional.of(it) }

    private suspend fun fetch(trailId: String): TrackRoute = withContext(Dispatchers.IO) {
        // trailId dipakai sebagai nama berkas: cegah path traversal dan cocokkan regex backend.
        require(TRAIL_ID.matches(trailId)) { "trailId tidak valid: $trailId" }
        val gpxFile = File(dir, "$trailId.gpx")
        val etagFile = File(dir, "$trailId.etag")
        val cachedEtag = if (gpxFile.exists()) etagFile.takeIf { it.exists() }?.readText()?.trim()?.ifEmpty { null } else null

        val fresh: Pair<String, String?>? = try {
            val response = api.gpx(trailId, cachedEtag)
            when {
                response.code() == 304 -> null
                response.isSuccessful -> {
                    val body = response.body() ?: throw IOException("Body GPX kosong")
                    val text = body.byteStream().use { readCapped(it) }
                    text to response.headers()["ETag"]
                }
                else -> throw IOException("HTTP ${response.code()}")
            }.also { response.errorBody()?.close() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!gpxFile.exists()) throw IOException("Data GPX $trailId belum tersedia di cache maupun server.", e)
            null
        }

        if (fresh != null) {
            val route = try {
                parse(fresh.first, trailId)
            } catch (e: GpxFormatException) {
                if (!gpxFile.exists()) throw e
                return@withContext parse(gpxFile.readText(), trailId)
            }
            writeAtomic(gpxFile, fresh.first)
            fresh.second?.let { writeAtomic(etagFile, it) } ?: etagFile.delete()
            return@withContext route
        }
        parse(gpxFile.readText(), trailId)
    }

    /** Membaca rute tanpa panggilan jaringan: dari memori (tanpa jeda), lalu disk; null bila belum ada atau rusak. */
    suspend fun loadCached(trailId: String): TrackRoute? {
        if (!TRAIL_ID.matches(trailId)) return null
        memory[trailId]?.let { return it.orElse(null) }
        val stored = withContext(Dispatchers.IO) {
            val gpxFile = File(dir, "$trailId.gpx")
            if (gpxFile.exists()) runCatching { parse(gpxFile.readText(), trailId) }.getOrNull() else null
        }
        // [load] yang selesai lebih dulu tidak ditimpa hasil baca yang lebih tua.
        return (memory.putIfAbsent(trailId, Optional.ofNullable(stored)) ?: Optional.ofNullable(stored)).orElse(null)
    }

    private fun parse(xml: String, trailId: String) =
        parseGpxXmlString(xml, id = trailId, simplifyToleranceM = 5.0, elevationThresholdM = 2.5)

    private fun readCapped(input: InputStream): String {
        val raw = input.readUpTo(MAX_DECODED_BYTES + 1)
        val decoded = if (raw.size >= 2 && raw[0] == 0x1f.toByte() && raw[1] == 0x8b.toByte()) {
            GZIPInputStream(ByteArrayInputStream(raw)).use { it.readUpTo(MAX_DECODED_BYTES + 1) }
        } else raw
        if (decoded.size > MAX_DECODED_BYTES) throw GpxFormatException("GPX melebihi 5 MiB")
        return decoded.toString(Charsets.UTF_8)
    }

    // InputStream.readNBytes baru ada di API 33.
    private fun InputStream.readUpTo(limit: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buf = ByteArray(16 * 1024)
        while (out.size() < limit) {
            val n = read(buf, 0, minOf(buf.size, limit - out.size()))
            if (n < 0) break
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    private fun writeAtomic(file: File, text: String) {
        dir.mkdirs()
        val tmp = File(dir, "${file.name}.tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(file)) {
            file.delete()
            if (!tmp.renameTo(file)) throw IOException("Gagal menyimpan ${file.name}")
        }
    }

    companion object {
        const val MAX_DECODED_BYTES = 5 * 1024 * 1024
        private val TRAIL_ID = Regex("^[a-z0-9_]+$")
    }
}
