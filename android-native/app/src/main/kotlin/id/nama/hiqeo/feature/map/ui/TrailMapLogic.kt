package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import id.nama.hiqeo.feature.trails.domain.normalizeHeading
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt

// Port logika murni track_geojson.dart, map_compass_card.dart, dan directions_panel.dart.

internal enum class WaypointKind { Basecamp, Post, Summit, TrailEnd }

internal data class WaypointItem(
    val kind: WaypointKind,
    val name: String,
    val position: LatLng,
    val elevationM: Double? = null,
    val distanceFromStartM: Double = 0.0,
    val symbol: String? = null,
    val description: String? = null,
) {
    val categoryLabel: String
        get() {
            val raw = "$name ${symbol.orEmpty()}".lowercase()
            return when {
                kind == WaypointKind.Basecamp -> "Basecamp"
                kind == WaypointKind.Summit -> "Puncak"
                kind == WaypointKind.TrailEnd -> "Akhir Jalur"
                Regex("\\bair\\b|water").containsMatchIn(raw) -> "Sumber Air"
                listOf("shelter", "camp", "pondok").any { it in raw } -> "Pos & Shelter"
                "pos" in raw -> "Pos Pendakian"
                else -> "Titik Jalur"
            }
        }

    /** "3.142 mdpl · 6,1 km dari awal". */
    val detail: String
        get() = listOfNotNull(
            elevationM?.let { "${groupDigits(it.roundToInt())} mdpl" },
            distanceFromStartM.takeIf { kind != WaypointKind.Basecamp && it > 0 }?.let { "${formatDistance(it)} dari awal" },
        ).joinToString(" · ")
}

/**
 * Basecamp, pos perantara, puncak, dan ujung jalur bila lebih dari 150 m dari puncak. Nama awal dan puncak diambil dari
 * waypoint GPX dalam 45 m; waypoint itu tidak digambar dua kali.
 */
internal fun waypointItems(route: TrackRoute): List<WaypointItem> {
    val named = route.waypoints.filter { it.lat.isFinite() && it.lon.isFinite() && it.name.isNotBlank() }
    fun nearest(anchor: LatLng): TrackWaypoint? = named.map { it to distanceMeters(it.position, anchor) }.filter { it.second <= 45.0 }.minByOrNull { it.second }?.first
    fun item(kind: WaypointKind, fallback: String, at: LatLng, ele: Double?, distance: Double): WaypointItem {
        val match = nearest(at)
        return WaypointItem(kind, match?.name?.trim() ?: fallback, at, match?.elevationM ?: ele, distance, match?.symbol, match?.description)
    }
    val start = route.startPoint ?: return emptyList()
    val summit = route.summitPoint ?: return emptyList()
    val end = route.endPoint?.takeIf { distanceMeters(it.position, summit.position) > 150.0 }
    val posts = named
        .filter { w -> listOfNotNull(start, summit, end).all { distanceMeters(w.position, it.position) >= 45.0 } }
        .map { WaypointItem(WaypointKind.Post, it.name.trim(), it.position, it.elevationM, it.distanceFromStartM, it.symbol, it.description) }
    return listOf(item(WaypointKind.Basecamp, "Basecamp", start.position, start.ele, 0.0)) + posts +
        listOfNotNull(
            item(WaypointKind.Summit, "Puncak", summit.position, summit.ele, nearest(summit.position)?.distanceFromStartM ?: if (end == null) route.totalDistanceM else 0.0),
            end?.let { item(WaypointKind.TrailEnd, "Akhir Jalur", it.position, it.ele, route.totalDistanceM) },
        )
}

/** Indeks titik layar terdekat dari ketukan dalam [radius] piksel, atau null. */
internal fun nearestWithin(points: List<Pair<Double, Double>>, x: Double, y: Double, radius: Double): Int? =
    points.withIndex().map { (i, p) -> i to hypot(p.first - x, p.second - y) }.filter { it.second <= radius }.minByOrNull { it.second }?.first

/** "850 m" atau "1,2 km"; ribuan kilometer memakai titik. */
internal fun formatDistance(meters: Double): String = when {
    meters < 1000 -> "${meters.roundToInt()} m"
    meters < 1_000_000 -> "${formatDecimal(meters / 1000)} km"
    else -> "${groupDigits((meters / 1000).roundToInt())} km"
}

private val CARDINALS = listOf("U", "TL", "T", "TG", "S", "BD", "B", "BL")
private val CARDINAL_NAMES = listOf("Utara", "Timur Laut", "Timur", "Tenggara", "Selatan", "Barat Daya", "Barat", "Barat Laut")

private fun octant(degrees: Double) = ((normalizeHeading(degrees) + 22.5) / 45).toInt() % 8

internal fun cardinalShort(degrees: Double): String = CARDINALS[octant(degrees)]

internal fun cardinalName(degrees: Double): String = CARDINAL_NAMES[octant(degrees)]

/** Selisih sudut bertanda, -180..180; positif berarti ke kanan. */
internal fun angleDelta(from: Double, to: Double): Double = normalizeHeading(to - from).let { if (it > 180) it - 360 else it }

internal fun turnLabel(targetBearingDeg: Double, headingDeg: Double): String {
    val delta = angleDelta(headingDeg, targetBearingDeg)
    return when {
        abs(delta) < 12 -> "Lurus"
        abs(delta) >= 168 -> "Putar balik"
        delta > 0 -> "Belok kanan ${delta.roundToInt()}°"
        else -> "Belok kiri ${abs(delta).roundToInt()}°"
    }
}
