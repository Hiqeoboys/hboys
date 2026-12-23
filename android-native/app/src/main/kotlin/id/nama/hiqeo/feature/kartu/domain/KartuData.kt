package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import java.time.ZoneId
import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Port ringkas kartu_data.dart untuk render Canvas tunggal (K15).

/** Titik rute ternormalisasi pada ruang 0..1 (sumbu y ke bawah seperti Canvas). */
data class NormalizedPoint(val x: Float, val y: Float)

data class KartuProfilePoint(val fraction: Double, val altitudeM: Double)

data class KartuData(
    val sessionId: String,
    val startedAtUtc: Instant,
    val mountainName: String?,
    val trailName: String?,
    val distanceM: Double,
    val movingSeconds: Int,
    val elevationGainM: Double,
    val elevationLossM: Double = 0.0,
    val maxElevationM: Double? = null,
    val activityType: String = TrackingSession.ACTIVITY_HIKING,
    val route: List<NormalizedPoint> = emptyList(),
    val profile: List<KartuProfilePoint> = emptyList(),
    val steps: Int? = null,
    val caloriesKcal: Double? = null,
) {
    val isJogging: Boolean get() = activityType == TrackingSession.ACTIVITY_JOGGING
    val hasRoute: Boolean get() = route.size >= 2

    val mountainTitle: String
        get() = mountainName?.trim()?.takeIf { it.isNotEmpty() }
            ?: trailName?.trim()?.takeIf { it.isNotEmpty() }
            ?: if (isJogging) "Lintasan" else "Pendakian"

    val distanceKmDigits: String
        get() = decimal((distanceM.takeIf { it.isFinite() && it > 0 } ?: 0.0) / 1000.0)

    val distanceLabel: String get() = "$distanceKmDigits km"

    val timeLabel: String
        get() {
            val total = movingSeconds.coerceAtLeast(0)
            val hours = total / 3600
            val minutes = (total % 3600) / 60
            val seconds = total % 60
            return if (isJogging && hours == 0) {
                String.format(Locale.ROOT, "%02d:%02d", minutes, seconds)
            } else {
                String.format(Locale.ROOT, "%02d:%02d", hours, minutes)
            }
        }

    val gainLabel: String
        get() {
            val meters = (elevationGainM.takeIf { it.isFinite() } ?: 0.0).roundToInt()
            val sign = when {
                meters > 0 -> "+"
                meters < 0 -> "−"
                else -> ""
            }
            return "$sign${groupThousands(abs(meters))} m"
        }

    val maxElevationLabel: String
        get() {
            val ele = maxElevationM
            if (ele == null || !ele.isFinite() || ele <= 0) return "–"
            return "${groupThousands(ele.roundToInt())} mdpl"
        }

    val maxElevationShortLabel: String get() = maxElevationM?.takeIf { it.isFinite() && it > 0 }?.let { "${groupThousands(it.roundToInt())} m" } ?: "–"

    val minElevationLabel: String
        get() = profile.filter { it.altitudeM > 0 }.minOfOrNull { it.altitudeM }?.let { "${groupThousands(it.roundToInt())} m" } ?: "–"

    /** Null bila sesi tidak mencatat langkah. */
    val stepsLabel: String? get() = steps?.takeIf { it > 0 }?.let(::groupThousands)

    /** Null bila sesi tidak mencatat kalori. */
    val caloriesLabel: String? get() = caloriesKcal?.takeIf { it.isFinite() && it >= 1 }?.let { "${groupThousands(it.roundToInt())} kkal" }

    /** Intensitas 1..5 dari jarak dan tanjakan (ambang Flutter `effortScore1To5`). */
    val effortScore: Int
        get() {
            val score = (distanceM / 1000.0).coerceIn(0.0, 200.0) / 4.0 + elevationGainM.coerceIn(0.0, 5000.0) / 350.0
            return when {
                score >= 5.5 -> 5
                score >= 4.0 -> 4
                score >= 2.5 -> 3
                score >= 1.2 -> 2
                else -> 1
            }
        }

    /** Profil ketinggian [count] titik setinggi 0,14..1. Kosong bila tidak ada data; Flutter mengarang profil, di sini tidak. */
    fun elevationBuckets(count: Int): List<Float> {
        if (profile.size < 2) return emptyList()
        val raw = List(count) { i -> profile.minBy { abs(it.fraction - i.toDouble() / (count - 1)) }.altitudeM }
        val low = raw.min()
        val span = raw.max() - low
        return raw.map { if (span < 1.0) 0.4f else (0.14 + (it - low) / span * 0.86).toFloat() }
    }

    val averagePaceLabel: String
        get() {
            if (!distanceM.isFinite() || distanceM < 10.0 || movingSeconds <= 0) return "-"
            val secPerKm = movingSeconds / (distanceM / 1000.0)
            if (!secPerKm.isFinite() || secPerKm < 180.0 || secPerKm > 3600.0) return "-"
            val rounded = secPerKm.roundToInt()
            return String.format(Locale.ROOT, "%d:%02d /km", rounded / 60, rounded % 60)
        }

    fun dateLabel(zone: ZoneId = ZoneId.systemDefault()): String {
        val local = startedAtUtc.atZone(zone)
        return String.format(Locale.ROOT, "%02d %s %d", local.dayOfMonth, MONTHS_UPPER[local.monthValue - 1], local.year)
    }

    fun dateText(zone: ZoneId = ZoneId.systemDefault()): String {
        val local = startedAtUtc.atZone(zone)
        return "${local.dayOfMonth} ${MONTHS_TEXT[local.monthValue - 1]} ${local.year}"
    }

    companion object {
        private const val MAX_CANVAS_POINTS = 600
        private val MONTHS_UPPER = arrayOf("JAN", "FEB", "MAR", "APR", "MEI", "JUN", "JUL", "AGU", "SEP", "OKT", "NOV", "DES")
        private val MONTHS_TEXT = arrayOf("Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des")

        fun fromSession(session: TrackingSession, points: List<TrackPoint>): KartuData {
            val usable = points.filter { isUsableCoordinate(it.lat, it.lon) }
            val sampled = downsample(usable, MAX_CANVAS_POINTS)
            val route = normalizeRoute(sampled)
            val profile = buildProfile(usable)

            var maxEle = session.maxElevationM?.takeIf { it.isFinite() && it > 0 }
            for (p in usable) {
                val alt = p.altitudeM
                if (alt != null && alt.isFinite() && alt > 0 && (maxEle == null || alt > maxEle)) {
                    maxEle = alt
                }
            }

            val title = session.mountainName?.trim()?.takeIf { it.isNotEmpty() }
                ?: session.trailName?.trim()?.takeIf { it.isNotEmpty() }

            return KartuData(
                sessionId = session.id,
                startedAtUtc = session.startedAtUtc,
                mountainName = title,
                trailName = session.trailName?.trim()?.takeIf { it.isNotEmpty() },
                distanceM = session.distanceM.takeIf { it.isFinite() && it >= 0 } ?: 0.0,
                movingSeconds = session.movingSeconds.coerceAtLeast(0),
                elevationGainM = session.elevationGainM.takeIf { it.isFinite() && it >= 0 } ?: 0.0,
                elevationLossM = session.elevationLossM.takeIf { it.isFinite() && it >= 0 } ?: 0.0,
                maxElevationM = maxEle,
                activityType = session.activityType,
                route = route,
                profile = profile,
                steps = session.steps,
                caloriesKcal = session.caloriesKcal,
            )
        }

        internal fun normalizeRoute(points: List<TrackPoint>): List<NormalizedPoint> {
            if (points.size < 2) return emptyList()
            val midLat = points.sumOf { it.lat } / points.size
            val cosLat = abs(cos(midLat * PI / 180.0)).coerceAtLeast(1e-4)
            val xs = DoubleArray(points.size) { points[it].lon * cosLat }
            val ys = DoubleArray(points.size) { points[it].lat }
            val minX = xs.min()
            val maxX = xs.max()
            val minY = ys.min()
            val maxY = ys.max()
            val spanX = maxX - minX
            val spanY = maxY - minY
            if (spanX <= 0.0 && spanY <= 0.0) return emptyList()
            val span = max(spanX, spanY)
            val centerX = (minX + maxX) / 2.0
            val centerY = (minY + maxY) / 2.0
            return List(points.size) { i ->
                NormalizedPoint(
                    x = (0.5 + (xs[i] - centerX) / span).toFloat(),
                    y = (0.5 - (ys[i] - centerY) / span).toFloat(),
                )
            }
        }

        /** Memetakan rute ternormalisasi secara proporsional ke persegi panjang target. */
        fun fitRouteToRect(
            route: List<NormalizedPoint>,
            left: Float,
            top: Float,
            width: Float,
            height: Float,
            padding: Float = 0f,
        ): List<NormalizedPoint> {
            if (route.size < 2 || width <= 0f || height <= 0f) return emptyList()
            var minX = route[0].x
            var maxX = route[0].x
            var minY = route[0].y
            var maxY = route[0].y
            for (i in 1 until route.size) {
                val p = route[i]
                if (p.x < minX) minX = p.x
                if (p.x > maxX) maxX = p.x
                if (p.y < minY) minY = p.y
                if (p.y > maxY) maxY = p.y
            }
            val availW = max(1f, width - padding * 2f)
            val availH = max(1f, height - padding * 2f)
            val spanX = max(1e-4f, maxX - minX)
            val spanY = max(1e-4f, maxY - minY)
            val scale = min(availW / spanX, availH / spanY)
            val drawnW = spanX * scale
            val drawnH = spanY * scale
            val originX = left + (width - drawnW) / 2f
            val originY = top + (height - drawnH) / 2f
            return route.map { p ->
                NormalizedPoint(
                    x = originX + (p.x - minX) * scale,
                    y = originY + (p.y - minY) * scale,
                )
            }
        }

        private fun buildProfile(points: List<TrackPoint>): List<KartuProfilePoint> {
            if (points.size < 2) return emptyList()
            val cumulative = DoubleArray(points.size)
            var total = 0.0
            for (i in 1 until points.size) {
                total += distanceMeters(points[i - 1].position, points[i].position)
                cumulative[i] = total
            }
            val out = ArrayList<KartuProfilePoint>(points.size)
            for (i in points.indices) {
                val alt = points[i].altitudeM ?: continue
                if (!alt.isFinite()) continue
                val fraction = if (total > 0.0) cumulative[i] / total else i.toDouble() / (points.size - 1)
                out.add(KartuProfilePoint(fraction, alt))
            }
            return if (out.size >= 2) out else emptyList()
        }

        private fun downsample(points: List<TrackPoint>, maxCount: Int): List<TrackPoint> {
            if (points.size <= maxCount) return points
            val step = (points.size - 1).toDouble() / (maxCount - 1)
            return List(maxCount - 1) { points[(it * step).roundToInt()] } + points.last()
        }

        private fun decimal(value: Double): String =
            String.format(Locale.ROOT, "%.1f", value.coerceIn(0.0, 9999.9)).replace('.', ',')

        private fun groupThousands(value: Int): String {
            val digits = abs(value).toString()
            val sb = StringBuilder(digits.length + digits.length / 3)
            for (i in digits.indices) {
                if (i > 0 && (digits.length - i) % 3 == 0) sb.append('.')
                sb.append(digits[i])
            }
            return sb.toString()
        }
    }
}
