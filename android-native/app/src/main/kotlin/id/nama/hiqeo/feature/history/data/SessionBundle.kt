package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.tracking.domain.simplifyTrackPoints
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.util.Base64
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject

// Port dari app/lib/features/plus/domain/cloud_backup_bundle.dart (encodeSessionBundle, decodeSessionBundle).

const val MAX_BACKUP_BUNDLE_BYTES = 65_536
const val MAX_BACKUP_BASE64_CHARS = 90_000
private const val MAX_DECODED_BUNDLE_BYTES = 5 * 1024 * 1024

data class EncodedSessionBundle(
    val gzipBase64: String,
    val byteLength: Int,
    val pointCount: Int,
) {
    val fitsServerLimits: Boolean
        get() = byteLength in 1..MAX_BACKUP_BUNDLE_BYTES && gzipBase64.length in 4..MAX_BACKUP_BASE64_CHARS
}

data class DecodedSessionBundle(
    val session: TrackingSession,
    val points: List<TrackPoint>,
    val activityType: String = TrackingSession.ACTIVITY_HIKING,
)

private fun round5(v: Double) = Math.round(v * 100000).toDouble() / 100000
private fun round1(v: Double) = Math.round(v * 10).toDouble() / 10

/**
 * Mengemas sesi dan jejak titik tersederhanakan (RDP ε 8 m, maks 350 titik) ke JSON terkompresi gzip+base64.
 */
fun encodeSessionBundle(
    session: TrackingSession,
    points: List<TrackPoint>,
    activityType: String? = null,
    epsilonMeters: Double = 8.0,
    maxPoints: Int = 350,
): EncodedSessionBundle {
    val resolvedActivity = TrackingSession.normalizeActivityType(activityType ?: session.activityType)
    val simplified = if (maxPoints <= 0) emptyList() else simplifyTrackPoints(points, epsilonMeters = epsilonMeters, maxPoints = maxPoints)
    val startUtc = session.startedAtUtc
    val packedPoints = JsonArray(
        simplified.map { pt ->
            val dtSec = Duration.between(startUtc, pt.timestampUtc).seconds
            JsonArray(
                listOf(
                    JsonPrimitive(round5(pt.lat)),
                    JsonPrimitive(round5(pt.lon)),
                    pt.altitudeM?.takeIf { it.isFinite() }?.let { JsonPrimitive(round1(it)) } ?: JsonNull,
                    JsonPrimitive(dtSec),
                ),
            )
        },
    )

    val map = LinkedHashMap<String, JsonElement>().apply {
        put("v", JsonPrimitive(1))
        put("id", JsonPrimitive(session.id))
        put("st", JsonPrimitive(startUtc.toString()))
        put("et", session.endedAtUtc?.let { JsonPrimitive(it.toString()) } ?: JsonNull)
        put("gid", session.groupId?.let(::JsonPrimitive) ?: JsonNull)
        put("tid", session.trailId?.let(::JsonPrimitive) ?: JsonNull)
        put("dm", JsonPrimitive(round1(session.distanceM)))
        put("ms", JsonPrimitive(session.movingSeconds))
        put("eg", JsonPrimitive(round1(session.elevationGainM)))
        put("el", JsonPrimitive(round1(session.elevationLossM)))
        put("rs", JsonPrimitive(session.reachedSummit))
        put("mn", session.mountainName?.let(::JsonPrimitive) ?: JsonNull)
        put("tn", session.trailName?.let(::JsonPrimitive) ?: JsonNull)
        put("at", JsonPrimitive(resolvedActivity))
        session.localUuid?.trim()?.takeIf { it.isNotEmpty() }?.let { put("lid", JsonPrimitive(it)) }
        session.mountainId?.trim()?.takeIf { it.isNotEmpty() }?.let { put("mid", JsonPrimitive(it)) }
        session.maxElevationM?.takeIf { it.isFinite() }?.let { put("mel", JsonPrimitive(round1(it))) }
        put("pts", packedPoints)
    }

    val compressed = ByteArrayOutputStream().also { out ->
        GZIPOutputStream(out).use { it.write(JsonObject(map).toString().encodeToByteArray()) }
    }.toByteArray()
    val b64 = Base64.getEncoder().encodeToString(compressed)
    return EncodedSessionBundle(gzipBase64 = b64, byteLength = compressed.size, pointCount = simplified.size)
}

/**
 * Mengemas bundel sesuai batas server (≤ 65.536 byte dan base64 ≤ 90.000 karakter).
 * Bila melebihi batas, naikkan ε RDP bertahap; kembalikan `null` bila tetap melebihi batas.
 */
fun encodeSessionBundleWithinLimits(
    session: TrackingSession,
    points: List<TrackPoint>,
    activityType: String? = null,
): EncodedSessionBundle? {
    val attempts = listOf(
        8.0 to 350,
        16.0 to 220,
        32.0 to 140,
        64.0 to 80,
        128.0 to 40,
        256.0 to 0,
    )
    for ((epsilon, maxPts) in attempts) {
        val candidate = encodeSessionBundle(session, points, activityType, epsilonMeters = epsilon, maxPoints = maxPts)
        if (candidate.fitsServerLimits) return candidate
    }
    return null
}

/** Membongkar bundel JSON gzip+base64 dari `cloud_session_backups`; `null` bila rusak atau versi tak dikenal. */
fun decodeSessionBundle(gzipBase64: String): DecodedSessionBundle? {
    val trimmed = gzipBase64.trim()
    if (trimmed.isEmpty()) return null
    return try {
        val gzBytes = Base64.getDecoder().decode(trimmed)
        val out = ByteArrayOutputStream()
        GZIPInputStream(gzBytes.inputStream()).use { input ->
            val buf = ByteArray(8192)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                out.write(buf, 0, n)
                if (out.size() > MAX_DECODED_BUNDLE_BYTES) return null
            }
        }
        val obj = Json.parseToJsonElement(out.toString(Charsets.UTF_8.name())).jsonObject
        val version = (obj["v"] as? JsonPrimitive)?.intOrNull
        if (version != null && version != 1) return null

        val id = obj.str("id")?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val startedAt = obj.instant("st") ?: return null
        val endedAt = obj.instant("et")
        val activity = TrackingSession.normalizeActivityType(obj.str("at"))

        val session = TrackingSession(
            id = id,
            startedAtUtc = startedAt,
            endedAtUtc = endedAt,
            groupId = obj.str("gid"),
            trailId = obj.str("tid"),
            distanceM = obj.dbl("dm") ?: 0.0,
            movingSeconds = obj.int("ms") ?: 0,
            elevationGainM = obj.dbl("eg") ?: 0.0,
            elevationLossM = obj.dbl("el") ?: 0.0,
            status = TrackingSessionStatus.Completed,
            reachedSummit = activity == TrackingSession.ACTIVITY_HIKING && obj.bool("rs") == true,
            mountainName = obj.str("mn"),
            trailName = obj.str("tn"),
            activityType = activity,
            localUuid = obj.str("lid") ?: id,
            mountainId = obj.str("mid"),
            maxElevationM = obj.dbl("mel")?.takeIf { it.isFinite() },
            syncStatus = TrackingSession.SYNC_SYNCED,
        )

        val points = mutableListOf<TrackPoint>()
        val rawPts = obj["pts"] as? JsonArray
        if (rawPts != null) {
            for (item in rawPts) {
                val arr = item as? JsonArray ?: continue
                if (arr.size < 4) continue
                val lat = (arr[0] as? JsonPrimitive)?.doubleOrNull ?: continue
                val lon = (arr[1] as? JsonPrimitive)?.doubleOrNull ?: continue
                if (!isUsableCoordinate(lat, lon)) continue
                val alt = (arr[2] as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }
                val dtSec = (arr[3] as? JsonPrimitive)?.intOrNull?.toLong()
                    ?: (arr[3] as? JsonPrimitive)?.doubleOrNull?.toLong()
                    ?: continue
                points += TrackPoint(
                    lat = lat,
                    lon = lon,
                    altitudeM = alt,
                    accuracyM = 10.0,
                    timestampUtc = startedAt.plusSeconds(dtSec),
                )
            }
        }

        DecodedSessionBundle(session = session, points = points, activityType = activity)
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }
}

private fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
private fun JsonObject.dbl(key: String): Double? = (this[key] as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }
private fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull ?: dbl(key)?.toInt()
private fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull
private fun JsonObject.instant(key: String): Instant? =
    str(key)?.let { runCatching { Instant.parse(it) }.getOrNull() ?: runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() }
