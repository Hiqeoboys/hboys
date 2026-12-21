package id.nama.hiqeo.feature.strava.data

import id.nama.hiqeo.core.network.dto.StravaImportRequest
import id.nama.hiqeo.core.network.dto.StravaImportRoutePointDto
import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.PaceEstimator
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.encodeSimplifiedRoutePolyline
import id.nama.hiqeo.feature.tracking.domain.estimateKcal
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.tracking.domain.isValidSessionDistance
import id.nama.hiqeo.feature.tracking.domain.minimumDistanceRequirementText
import id.nama.hiqeo.feature.trails.domain.GpxFormatException
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.parseGpxXmlString
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.security.MessageDigest
import java.time.Duration
import java.time.Instant
import kotlin.math.roundToInt

class StravaGpxException(message: String) : IllegalArgumentException(message)

const val MAX_STRAVA_GPX_BYTES = 20 * 1024 * 1024
const val MAX_STRAVA_POINTS = 10_000
private const val MAX_IMPORT_ROUTE_POINTS = 1_200

/**
 * Membaca stream dengan batas keras [maxBytes] sambil membaca potongan 16 KB,
 * supaya berkas besar tidak pernah dimuat penuh ke memori (cegah OOM).
 */
fun readBoundedBytes(input: InputStream, maxBytes: Int = MAX_STRAVA_GPX_BYTES): ByteArray {
    val out = ByteArrayOutputStream()
    val buf = ByteArray(16 * 1024)
    var total = 0
    while (true) {
        val n = input.read(buf)
        if (n < 0) break
        total += n
        if (total > maxBytes) {
            throw StravaGpxException("Ukuran berkas GPX melebihi batas maksimal 20 MB.")
        }
        out.write(buf, 0, n)
    }
    return out.toByteArray()
}

fun parseStravaGpxStream(
    fileName: String,
    input: InputStream,
    nowUtc: Instant = Instant.now(),
): StravaImportRequest = parseStravaGpxBytes(fileName, readBoundedBytes(input), nowUtc)

/**
 * Parser impor berkas GPX Strava (K6: GPX saja, TCX/FIT ditunda).
 * Memakai ulang [parseGpxXmlString] (SAX JDK, menolak DOCTYPE/ENTITY), batas 20 MB, maks 10.000 titik,
 * dan `external_key` dari SHA-256 isi berkas.
 */
fun parseStravaGpxBytes(
    fileName: String,
    bytes: ByteArray,
    nowUtc: Instant = Instant.now(),
): StravaImportRequest {
    if (bytes.isEmpty()) throw StravaGpxException("Berkas GPX kosong.")
    if (bytes.size > MAX_STRAVA_GPX_BYTES) {
        throw StravaGpxException("Ukuran berkas GPX melebihi batas maksimal 20 MB.")
    }
    val lowerName = fileName.trim().lowercase()
    if (lowerName.endsWith(".tcx") || lowerName.endsWith(".fit")) {
        throw StravaGpxException("Impor berkas saat ini hanya mendukung format .gpx (TCX dan FIT belum didukung).")
    }

    val xmlText = bytes.toString(Charsets.UTF_8).trim()
    if (!xmlText.contains("<gpx", ignoreCase = true) && !lowerName.endsWith(".gpx")) {
        throw StravaGpxException("Berkas tidak dikenali sebagai GPX. Pilih berkas .gpx dari Strava.")
    }

    val route = try {
        parseGpxXmlString(
            xmlString = xmlText,
            id = "strava_gpx",
            defaultName = titleFromFileName(fileName),
            simplifyToleranceM = 0.0,
            elevationThresholdM = 2.5,
        )
    } catch (e: GpxFormatException) {
        throw StravaGpxException(e.message ?: "Berkas GPX tidak valid.")
    }

    if (route.points.size > MAX_STRAVA_POINTS) {
        throw StravaGpxException("Jumlah titik GPX (${route.points.size}) melebihi batas maksimal $MAX_STRAVA_POINTS titik.")
    }

    val points = mutableListOf<TrackPoint>()
    for (pt in route.points) {
        if (!isUsableCoordinate(pt.lat, pt.lon)) continue
        val ts = pt.time ?: if (points.isEmpty()) nowUtc else points.last().timestampUtc.plusSeconds(1)
        points += TrackPoint(
            lat = pt.lat,
            lon = pt.lon,
            timestampUtc = ts,
            accuracyM = 5.0,
            altitudeM = pt.ele?.takeIf { it.isFinite() },
        )
    }
    if (points.size < 2) {
        throw StravaGpxException("Berkas GPX tidak memiliki cukup titik koordinat rute.")
    }

    val startedAt = points.first().timestampUtc
    var movingSec = 0L
    for (i in 1 until points.size) {
        val dt = Duration.between(points[i - 1].timestampUtc, points[i].timestampUtc).seconds
        if (dt in 1..120) movingSec += dt
    }
    val rawSpan = Duration.between(startedAt, points.last().timestampUtc).seconds
    val finalMovingSec = (if (movingSec > 0) movingSec else rawSpan).coerceAtLeast(1L).coerceAtMost(604_800L).toInt()
    val endedAt = if (points.last().timestampUtc.isAfter(startedAt)) {
        points.last().timestampUtc
    } else {
        startedAt.plusSeconds(finalMovingSec.toLong())
    }

    val distanceM = route.totalDistanceM
    val gainM = route.totalElevationGainM
    val lossM = route.totalElevationLossM
    val maxEle = route.maxElevationM?.takeIf { it.isFinite() && it > 0 } ?: 0.0
    val title = route.name.trim().take(120).ifEmpty { titleFromFileName(fileName) }
    val activityType = inferActivityType(title, distanceM, finalMovingSec, gainM)

    if (!isValidSessionDistance(activityType, distanceM)) {
        throw StravaGpxException("Jarak aktivitas terlalu pendek. ${minimumDistanceRequirementText(activityType)}.")
    }

    val avgPace = PaceEstimator.computeAveragePaceSecPerKm(distanceM, finalMovingSec)
    val avgGrade = if (distanceM > 0) (gainM / distanceM) * 100.0 else 0.0
    val kcal = (estimateKcal(DEFAULT_WEIGHT_KG, Duration.ofSeconds(finalMovingSec.toLong()), avgGrade) * 10.0).roundToInt() / 10.0

    val contentHash = sha256Hex(bytes).take(32)
    val externalKey = "strava_gpx_$contentHash"
    val sampled = downsamplePoints(points, MAX_IMPORT_ROUTE_POINTS)

    return StravaImportRequest(
        localUuid = externalKey,
        externalKey = externalKey,
        sourceFormat = "gpx",
        activityType = activityType,
        trailName = title,
        distanceM = distanceM,
        movingSeconds = finalMovingSec,
        elevationGainM = gainM,
        elevationLossM = lossM,
        maxElevationM = maxEle,
        calories = kcal,
        avgPaceSecPerKm = avgPace,
        routePoints = sampled.map {
            StravaImportRoutePointDto(
                lat = it.lat,
                lon = it.lon,
                altitudeM = it.altitudeM,
                timestampUtc = it.timestampUtc.toString(),
            )
        },
        routePolylineB64 = encodeSimplifiedRoutePolyline(points),
        startedAt = startedAt.toString(),
        endedAt = endedAt.toString(),
    )
}

private fun inferActivityType(title: String, distanceM: Double, movingSeconds: Int, gainM: Double): String {
    val lower = title.lowercase()
    if ("run" in lower || "jog" in lower || "lari" in lower) return TrackingSession.ACTIVITY_JOGGING
    if ("hik" in lower || "mount" in lower || "trail" in lower || "gunung" in lower || "daki" in lower || gainM >= 350.0) {
        return TrackingSession.ACTIVITY_HIKING
    }
    val avgPace = PaceEstimator.computeAveragePaceSecPerKm(distanceM, movingSeconds)
    if (avgPace != null && avgPace <= 540.0) return TrackingSession.ACTIVITY_JOGGING
    return TrackingSession.ACTIVITY_HIKING
}

private fun titleFromFileName(fileName: String): String {
    val base = fileName.substringAfterLast('/').substringAfterLast('\\')
    val stem = base.replace(Regex("\\.gpx$", RegexOption.IGNORE_CASE), "").replace('_', ' ').trim()
    return stem.take(120).ifEmpty { "Aktivitas Strava" }
}

private fun downsamplePoints(raw: List<TrackPoint>, maxPoints: Int): List<TrackPoint> {
    if (raw.size <= maxPoints) return raw
    val step = (raw.size - 1).toDouble() / (maxPoints - 1)
    return (0 until maxPoints).map { i -> raw[(i * step).roundToInt().coerceIn(0, raw.lastIndex)] }
}

private fun sha256Hex(bytes: ByteArray): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
