package id.nama.hiqeo.feature.preparation.domain

import id.nama.hiqeo.core.format.formatClock
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.achievements.domain.IndonesiaRegionResolver
import id.nama.hiqeo.feature.achievements.domain.IndonesiaTimeZone
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.temporal.ChronoUnit
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.sin

// Port 1:1 `HikingPlanEstimate` dari app/lib/features/plus/domain/route_estimate.dart dan `_estimateSolarTimes` dari
// hike_analytics.dart. `RouteEstimate` (mode lama tanpa data katalog) tidak di-port: layar native selalu dibuka dengan
// gunung dan jalur dari katalog.

enum class HikingPace(val label: String, val speedFactor: Double) { Santai("Santai", 0.78), Normal("Normal", 1.0), Cepat("Cepat", 1.25) }

enum class CarrierLoad(val label: String, val speed: Double, val water: Double, val calories: Double) {
    Ringan("Ringan", 1.0, 1.0, 1.0),
    Sedang("Sedang", 0.88, 1.08, 1.18),
    Berat("Berat", 0.76, 1.16, 1.38),
}

/** Perkiraan waktu tiba di satu pos. */
data class PostEta(
    val name: String,
    val distanceFromStartM: Double,
    val etaLocal: LocalDateTime,
    val elevationM: Double,
    val isSummit: Boolean = false,
    val isReturn: Boolean = false,
    val isCampPoint: Boolean = false,
    val departLocal: LocalDateTime? = null,
    val note: String? = null,
)

/** Angka jalur yang dipakai kalkulator; dari katalog, lalu diperbarui dari GPX bila tersedia. */
data class RouteMetrics(
    val distanceM: Double,
    val elevationGainM: Double,
    val basecampElevationM: Double,
    val summitElevationM: Double,
    val center: LatLng? = null,
    val waypoints: List<TrackWaypoint> = emptyList(),
)

data class SolarTimes(val sunrise: LocalDateTime, val sunset: LocalDateTime)

/** Rumus NOAA sederhana (akurasi beberapa menit); null bila matahari tidak terbit atau terbenam hari itu (kutub). */
fun estimateSolarTimes(date: LocalDate, latitude: Double, longitude: Double, utcOffsetHours: Int): SolarTimes? {
    val day = date.dayOfYear
    val latitudeRad = latitude * PI / 180
    val declination = -23.44 * cos(2 * PI * (day + 10) / 365) * PI / 180
    val cosHourAngle = (sin(-0.833 * PI / 180) - sin(latitudeRad) * sin(declination)) / (cos(latitudeRad) * cos(declination))
    if (cosHourAngle < -1 || cosHourAngle > 1) return null
    val hourAngle = acos(cosHourAngle) * 180 / PI
    val b = 2 * PI * (day - 81) / 364
    val equationOfTimeMinutes = 9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)
    val noon = 12 - equationOfTimeMinutes / 60 - (longitude - 15.0 * utcOffsetHours) / 15
    fun at(hours: Double) = date.atStartOfDay().plusMinutes((hours * 60).roundToLong())
    return SolarTimes(at(noon - hourAngle / 15), at(noon + hourAngle / 15))
}

/**
 * Estimasi waktu dan logistik pendakian: segmen Naismith/Tobler, kelelahan elevasi, jeda 20 menit tiap pos, dan deteksi
 * tektok atau camp (summit attack menjelang matahari terbit).
 */
data class HikingPlanEstimate(
    val routeName: String,
    val distanceM: Double,
    val elevationGainM: Double,
    val summitElevationM: Double,
    val pace: HikingPace,
    val load: CarrierLoad,
    val startLocal: LocalDateTime,
    val ascentMoving: Duration,
    val ascentBreaks: Duration,
    val ascentTotal: Duration,
    val summitRest: Duration,
    val descentMoving: Duration,
    val descentBreaks: Duration,
    val totalRoundTrip: Duration,
    val summitArrivalLocal: LocalDateTime,
    val returnBasecampLocal: LocalDateTime,
    val sunriseLocal: LocalDateTime?,
    val sunsetLocal: LocalDateTime?,
    val fitsBeforeSunset: Boolean?,
    val waterLiters: Double,
    val caloriesKcal: Int,
    val postEtas: List<PostEta>,
    val gear: List<String>,
    val isCampMountain: Boolean,
    val campRest: Duration,
    val summitAttackDepartLocal: LocalDateTime?,
    val timeZoneLabel: String,
    val intermediatePostCount: Int,
) {
    val descent: Duration get() = descentMoving + descentBreaks
    val hasCamp: Boolean get() = campRest > Duration.ZERO

    /** Teks "Bagikan itinerary". */
    val summaryText: String
        get() = buildString {
            val tz = timeZoneLabel
            appendLine("Itinerary $routeName (Hiqeo)")
            appendLine("Jarak naik: ${formatKm(distanceM)} · Tanjakan: +${groupDigits(elevationGainM.roundToInt())} m")
            appendLine("Mode: ${if (hasCamp) "Camp / Sunrise" else if (isCampMountain) "Tektok / Lintas Gunung" else "Tektok"} · Zona: $tz")
            appendLine("Kecepatan: ${pace.label} · Beban: ${load.label}")
            appendLine("Mulai: ${formatClock(startLocal)} $tz")
            appendLine("Naik total: ${ascentTotal.text} (jalan ${ascentMoving.text}, istirahat pos ${ascentBreaks.text})")
            if (hasCamp && summitAttackDepartLocal != null) {
                appendLine("Istirahat camp/tidur: ${campRest.text} (berangkat summit attack ${formatClock(summitAttackDepartLocal)} $tz)")
            }
            appendLine("Tiba puncak: ${formatClock(summitArrivalLocal)} $tz · Istirahat puncak: ${summitRest.text}")
            appendLine("Turun: ${descent.text} (jalan ${descentMoving.text}, istirahat pos ${descentBreaks.text})")
            appendLine("Total pulang-pergi: ${totalRoundTrip.text} (kembali ${formatClock(returnBasecampLocal)} $tz)")
            appendLine("\nEstimasi waktu per pos:")
            postEtas.forEach { p ->
                appendLine("- ${p.name} (${groupDigits(p.elevationM.roundToInt())} mdpl): ${formatClock(p.etaLocal)} $tz${p.note?.let { " · $it" }.orEmpty()}")
            }
            appendLine("\nKebutuhan air: ${formatDecimal(waterLiters)} liter")
            appendLine("Kebutuhan kalori: ${groupDigits(caloriesKcal)} kkal")
            appendLine("\nRekomendasi perlengkapan:")
            gear.forEach { appendLine("- $it") }
            if (sunsetLocal != null) appendLine("\nPerkiraan matahari terbenam: ${formatClock(sunsetLocal)} $tz")
        }.trimEnd()

    companion object {
        private val POST_REST = Duration.ofMinutes(20)
        private val SUMMIT_REST = Duration.ofMinutes(45)

        fun calculate(routeName: String, metrics: RouteMetrics, startLocal: LocalDateTime, pace: HikingPace, load: CarrierLoad): HikingPlanEstimate {
            val distance = metrics.distanceM.coerceAtLeast(100.0)
            val basecamp = metrics.basecampElevationM
            val gain = if (metrics.elevationGainM > 0) metrics.elevationGainM else max(100.0, metrics.summitElevationM - basecamp)
            val summit = max(metrics.summitElevationM, basecamp + gain)
            val start = startLocal.truncatedTo(ChronoUnit.MINUTES)
            val center = metrics.center
            val zone = center?.let { IndonesiaRegionResolver.timeZoneAt(it.lat, it.lon) } ?: IndonesiaTimeZone.Wib
            fun solar(at: LocalDateTime) = center?.let { estimateSolarTimes(at.toLocalDate(), it.lat, it.lon, zone.offsetHours) }

            val nodes = ascentNodes(distance, basecamp, summit, metrics.waypoints)
            val climbs = nodes.zipWithNext { a, b -> ascentDuration(a, b, pace.speedFactor * load.speed) }
            val ascentMoving = climbs.fold(Duration.ZERO, Duration::plus)
            val postCount = nodes.count { it.isPost }
            val isCampMountain = (summit >= 2700 && distance >= 4500) || (distance >= 7000 && gain >= 1000) ||
                ascentMoving + POST_REST.multipliedBy(postCount.toLong()) >= Duration.ofMinutes(330)

            val camp = if (isCampMountain && postCount >= 1) planCamp(nodes, climbs, start, ::solar) else null

            // Jadwal final: 20 menit per pos, atau istirahat camp di pos camp.
            val posts = mutableListOf<PostEta>()
            var cursor = start
            var ascentBreaks = Duration.ZERO
            nodes.forEachIndexed { i, node ->
                if (i > 0) cursor += climbs[i - 1]
                val eta = cursor
                var depart: LocalDateTime? = null
                var note: String? = null
                if (i == camp?.nodeIndex) {
                    cursor += camp.rest
                    depart = cursor
                    note = "Camp · Summit attack ${formatClock(cursor)} ${zone.label}"
                } else if (node.isPost) {
                    ascentBreaks += POST_REST
                    cursor += POST_REST
                    depart = cursor
                    note = "Istirahat ${POST_REST.toMinutes()} mnt"
                }
                posts += PostEta(node.name, node.distanceM, eta, node.elevationM, isSummit = node.isSummit, isCampPoint = i == camp?.nodeIndex, departLocal = depart, note = note)
            }
            val summitArrival = cursor
            val campRest = camp?.rest ?: Duration.ZERO
            val ascentTotal = ascentMoving + ascentBreaks + campRest

            val descentMoving = nodes.zipWithNext { lower, upper -> descentDuration(upper, lower, pace, load) }.fold(Duration.ZERO, Duration::plus)
            val restPerPost = if (postCount == 0) 0 else if (descentMoving.seconds.toDouble() / postCount > 5400) 15 else 10
            val descentBreaks = Duration.ofMinutes((restPerPost * postCount).coerceIn(0, 90).toLong())
            val total = ascentTotal + SUMMIT_REST + descentMoving + descentBreaks
            val returned = start + total
            posts += PostEta("Kembali ke Basecamp", distance * 2, returned, basecamp, isReturn = true, note = "Total PP ${total.text}")

            val sunset = solar(returned)?.sunset
            val fits = sunset?.let { !returned.isAfter(it.plusMinutes(15)) }

            val hours = (ascentMoving.toMinutes() + descentMoving.toMinutes()) / 60.0
            val hasCamp = campRest > Duration.ZERO
            val litres = hours * 0.55 * load.water + gain / 1000 * 0.30 + if (hasCamp) 1.5 else 0.0
            val water = (ceil(litres * 2) / 2).coerceIn(1.5, 14.0)
            val kcal = (hours * 340 + gain * 0.42) * load.calories + if (hasCamp) 700 else 0
            val calories = ((kcal / 50).roundToInt() * 50).coerceIn(300, 14_000)

            return HikingPlanEstimate(
                routeName = routeName,
                distanceM = distance,
                elevationGainM = gain,
                summitElevationM = summit,
                pace = pace,
                load = load,
                startLocal = start,
                ascentMoving = ascentMoving,
                ascentBreaks = ascentBreaks,
                ascentTotal = ascentTotal,
                summitRest = SUMMIT_REST,
                descentMoving = descentMoving,
                descentBreaks = descentBreaks,
                totalRoundTrip = total,
                summitArrivalLocal = summitArrival,
                returnBasecampLocal = returned,
                sunriseLocal = camp?.sunrise ?: solar(summitArrival)?.sunrise,
                sunsetLocal = sunset,
                fitsBeforeSunset = fits,
                waterLiters = water,
                caloriesKcal = calories,
                postEtas = posts,
                gear = buildList {
                    add("Air minum min. ${formatDecimal(water)} liter & elektrolit")
                    add("Bekal logistik ±${groupDigits(calories)} kkal")
                    add("Headlamp + baterai cadangan")
                    if (hasCamp || isCampMountain) {
                        add("Tenda gunung, sleeping bag & matras")
                        add("Kompor portable & logistik camp malam/sarapan")
                        add("Jaket tebal / insulasi untuk suhu dini hari puncak")
                    } else {
                        add("Jaket insulasi & jas hujan")
                    }
                    add("P3K pribadi & peluit darurat")
                    if (distance >= 7000) add("Trekking pole untuk kurangi beban lutut saat turun")
                    if (fits == false) add("Senter cadangan (perkiraan turun mendekati gelap)")
                },
                isCampMountain = isCampMountain,
                campRest = campRest,
                summitAttackDepartLocal = camp?.depart,
                timeZoneLabel = zone.label,
                intermediatePostCount = postCount,
            )
        }

        /**
         * Port `_computeRecommendedEarlierStart`: jam mulai paling siang (kelipatan 15 menit) yang membuat rencana kembali
         * sebelum terbenam, atau null bila rencana sudah muat atau tidak ada slot hari itu.
         */
        fun recommendedEarlierStart(plan: HikingPlanEstimate, at: (LocalDateTime) -> HikingPlanEstimate): LocalDateTime? {
            val sunset = plan.sunsetLocal
            if (sunset == null || plan.fitsBeforeSunset != false) return null
            val midnight = plan.startLocal.toLocalDate().atStartOfDay()
            val target = Duration.between(midnight, sunset.minusMinutes(15) - plan.totalRoundTrip).toMinutes().toInt() / 15 * 15
            val startMinutes = Duration.between(midnight, plan.startLocal).toMinutes().toInt()
            return generateSequence(min(startMinutes - 15, target + 30)) { it - 15 }
                .takeWhile { it >= 0 }
                .map { midnight.plusMinutes(it.toLong()) }
                .firstOrNull { at(it).fitsBeforeSunset == true }
        }

        private class CampPlan(val nodeIndex: Int, val rest: Duration, val depart: LocalDateTime, val sunrise: LocalDateTime)

        /** Camp hanya bila tiba di pos camp sore atau malam dan jeda menuju summit attack 1,5 sampai 15 jam. */
        private fun planCamp(nodes: List<RouteNode>, climbs: List<Duration>, start: LocalDateTime, solar: (LocalDateTime) -> SolarTimes?): CampPlan? {
            val arrivals = mutableListOf(start)
            var cursor = start
            for (i in 1 until nodes.size) {
                cursor += climbs[i - 1]
                arrivals += cursor
                if (nodes[i].isPost) cursor += POST_REST
            }
            val lastPost = nodes.size - 2
            val index = (lastPost downTo 1).firstOrNull { nodes[it].isCampCandidate } ?: lastPost
            val campArrival = arrivals[index]
            val summitArrival = arrivals.last()
            val attack = (index + 1 until nodes.size).fold(Duration.ZERO) { sum, i -> sum + climbs[i - 1] + if (nodes[i].isPost) POST_REST else Duration.ZERO }

            val late = campArrival.hour >= 15 || campArrival.hour < 3 || ((summitArrival.hour >= 20 || summitArrival.hour < 4) && campArrival.hour >= 13)
            if (!late) return null
            val morning = campArrival.toLocalDate().plusDays(if (campArrival.hour >= 12) 1 else 0).atStartOfDay()
            val computed = solar(morning)?.sunrise
            val sunrise = computed ?: morning.withHour(5).withMinute(30)
            val depart = (computed?.minusMinutes(5) ?: sunrise) - attack
            val rest = Duration.between(campArrival, depart)
            // sunrise tetap dilaporkan Flutter walau camp batal; di sini nilainya sama dengan perhitungan umum.
            return if (rest >= Duration.ofMinutes(90) && rest <= Duration.ofHours(15)) CampPlan(index, rest, depart, sunrise) else null
        }

        private class RouteNode(val name: String, val distanceM: Double, val elevationM: Double, val isPost: Boolean = false, val isSummit: Boolean = false, val isCampCandidate: Boolean = false)

        private val BASECAMP_WORDS = listOf("basecamp", "base camp", "registrasi", "loket", "gerbang", "pintu masuk", "start")
        private val SUMMIT_WORDS = listOf("puncak", "summit", "top", "kawah")
        private val CAMP_WORDS = listOf(
            "camp", "kemah", "tenda", "shelter", "sabana", "plawangan", "pelawangan", "alun", "kali mati", "kalimati", "rakum", "ranukumbolo", "pos terakhir",
        )

        private fun String.hasAny(words: List<String>) = lowercase().let { text -> words.any { it in text } }

        private fun ascentNodes(distance: Double, basecamp: Double, summit: Double, waypoints: List<TrackWaypoint>): List<RouteNode> {
            val sorted = waypoints.sortedBy { it.distanceFromStartM }
            val posts = mutableListOf<RouteNode>()
            var previousDistance = 0.0
            var previousElevation = basecamp
            var summitName = "Puncak"
            sorted.forEachIndexed { i, wp ->
                val raw = wp.distanceFromStartM.coerceIn(0.0, distance)
                if (wp.name.hasAny(BASECAMP_WORDS) && raw < min(250.0, distance * 0.08)) return@forEachIndexed
                val isSummit = wp.name.hasAny(SUMMIT_WORDS) || wp.symbol.orEmpty().hasAny(listOf("summit"))
                if (isSummit && (i == sorted.lastIndex || raw >= distance * 0.85)) {
                    summitName = wp.name
                    return@forEachIndexed
                }
                if (raw >= distance - 60) return@forEachIndexed
                val at = max(raw, previousDistance + 60)
                if (at >= distance - 40) return@forEachIndexed
                val elevation = wp.elevationM?.takeIf { it.isFinite() }?.let { max(it, previousElevation - 120) }
                    ?: max(previousElevation, basecamp + (summit - basecamp) * (at / distance))
                previousDistance = at
                previousElevation = elevation
                posts += RouteNode(wp.name, at, elevation, isPost = true, isCampCandidate = wp.name.hasAny(CAMP_WORDS))
            }
            if (posts.isEmpty()) {
                val count = if (distance < 3500) 1 else if (distance < 6500) 2 else if (distance < 10_000) 3 else 4
                for (i in 1..count) {
                    val fraction = i.toDouble() / (count + 1)
                    posts += RouteNode("Pos $i", distance * fraction, basecamp + (summit - basecamp) * fraction, isPost = true, isCampCandidate = i == count)
                }
            }
            return listOf(RouteNode("Basecamp", 0.0, basecamp)) + posts + RouteNode(summitName, distance, summit, isSummit = true)
        }

        private fun altitudeFatigue(elevationM: Double): Double = when {
            elevationM <= 2200 -> 1.0
            elevationM <= 3000 -> 1 + (elevationM - 2200) / 800 * 0.16
            else -> 1.16 + ((elevationM - 3000) / 1000 * 0.24).coerceIn(0.0, 0.36)
        }

        private fun ascentDuration(a: RouteNode, b: RouteNode, speedFactor: Double): Duration {
            val meters = max(50.0, b.distanceM - a.distanceM)
            val km = meters / 1000
            val delta = b.elevationM - a.elevationM
            val grade = (delta / meters).coerceIn(-0.6, 0.6)
            val naismith = km / 4.2 + max(0.0, delta) / 480 + max(0.0, -delta) / 1200
            val tobler = km / (5.2 * exp(-3.5 * abs(grade + 0.05))).coerceIn(0.45, 5.5)
            val steep = if (grade > 0.22) 1 + ((grade - 0.22) * 1.15).coerceIn(0.0, 0.45) else 1.0
            val hours = (naismith * 0.55 + tobler * 0.45) * steep * altitudeFatigue((a.elevationM + b.elevationM) / 2)
            return Duration.ofSeconds((hours / speedFactor * 3600).roundToLong().coerceIn(180, 43_200))
        }

        /** Turun lebih cepat daripada naik, tetapi ditahan saat gradien di atas 25%. */
        private fun descentDuration(upper: RouteNode, lower: RouteNode, pace: HikingPace, load: CarrierLoad): Duration {
            val meters = max(50.0, abs(upper.distanceM - lower.distanceM))
            val drop = max(0.0, upper.elevationM - lower.elevationM)
            val reclimb = max(0.0, lower.elevationM - upper.elevationM)
            val grade = (drop / meters).coerceIn(0.0, 0.6)
            val speed = (5.6 * exp(-3.5 * abs(-grade + 0.05))).coerceIn(0.75, 5.8)
            val hours = meters / 1000 / speed * 0.65 + drop / 1100 * 0.35 + reclimb / 500
            val braking = if (grade > 0.25) 1 + ((grade - 0.25) * 1.40).coerceIn(0.0, 0.55) else 1.0
            val factor = pace.speedFactor * load.speed.coerceIn(0.78, 1.0)
            return Duration.ofSeconds((hours * braking / factor * 3600).roundToLong().coerceIn(120, 28_800))
        }
    }
}

private val Duration.text: String get() = formatDurationShort(seconds)

/** Satu potong bilah siang/gelap di kartu total. */
data class DaylightSegment(val minutes: Long, val isDaylight: Boolean)

/** Port `_DaylightMarginProfile.fromPlan`: perjalanan dipotong di setiap terbit dan terbenam; kosong bila tanpa koordinat. */
fun daylightSegments(plan: HikingPlanEstimate): List<DaylightSegment> {
    val sunset = plan.sunsetLocal?.toLocalTime() ?: return emptyList()
    val sunrise = plan.sunriseLocal?.toLocalTime() ?: LocalTime.of(5, 45)
    val start = plan.startLocal
    val end = plan.returnBasecampLocal
    val cuts = generateSequence(start.toLocalDate()) { it.plusDays(1) }
        .takeWhile { !it.isAfter(end.toLocalDate()) }
        .flatMap { sequenceOf(it.atTime(sunrise), it.atTime(sunset)) }
        .filter { it.isAfter(start) && it.isBefore(end) }
    val segments = mutableListOf<DaylightSegment>()
    (sequenceOf(start, end) + cuts).sorted().zipWithNext().forEach { (a, b) ->
        val minutes = Duration.between(a, b).toMinutes()
        if (minutes <= 0) return@forEach
        val middle = a.plusMinutes(minutes / 2).toLocalTime()
        val day = !middle.isBefore(sunrise) && middle.isBefore(sunset)
        val last = segments.lastOrNull()
        if (last?.isDaylight == day) segments[segments.lastIndex] = last.copy(minutes = last.minutes + minutes) else segments += DaylightSegment(minutes, day)
    }
    return segments
}

/** Angka jalur dari katalog; [track] (GPX) menimpa jarak, tanjakan, elevasi, dan pos bila nilainya masuk akal. */
fun routeMetrics(pack: MountainPack, trail: MapTrail, track: TrackRoute? = null): RouteMetrics {
    val summit = trail.maxElevationM ?: pack.elevationM.toDouble()
    val gain = trail.elevationGainM ?: (summit * 0.45).coerceIn(400.0, 2200.0)
    val base = RouteMetrics(
        distanceM = trail.distanceM ?: 5500.0,
        elevationGainM = gain,
        basecampElevationM = (summit - gain).coerceIn(300.0, 3500.0),
        summitElevationM = summit,
        center = trail.points.lastOrNull() ?: pack.pack.offline.bounds.center,
    )
    if (track == null || track.isEmpty) return base
    return base.copy(
        distanceM = track.totalDistanceM.takeIf { it >= 100 } ?: base.distanceM,
        elevationGainM = track.totalElevationGainM.takeIf { it >= 50 } ?: base.elevationGainM,
        basecampElevationM = track.startPoint?.ele ?: track.minElevationM ?: base.basecampElevationM,
        summitElevationM = track.summitPoint?.ele ?: track.maxElevationM ?: base.summitElevationM,
        waypoints = track.waypoints,
    )
}
