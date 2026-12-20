package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Port payload dari trail_maplibre_3d_view.dart untuk `initTrail3DMap` dan `updateTrailData`.

private const val MAX_TRAIL_POINTS = 1800

private fun coord(p: TrackRoutePoint?): JsonElement =
    if (p == null || !p.lat.isFinite() || !p.lon.isFinite()) JsonNull else JsonArray(listOf(JsonPrimitive(p.lon), JsonPrimitive(p.lat)))

private fun sampleSegment(pts: List<TrackRoutePoint>, maxPoints: Int): List<TrackRoutePoint> {
    val finite = pts.filter { it.lat.isFinite() && it.lon.isFinite() }
    if (finite.size <= maxPoints) return finite
    val step = (finite.size - 1).toDouble() / (maxPoints - 1)
    return (0 until maxPoints - 1).map { finite[(it * step).roundToInt()] } + finite.last()
}

private fun List<TrackRoutePoint>.toJsonCoords() = JsonArray(map { coord(it) })

/** Multi-segmen dikirim sebagai daftar segmen agar tidak ada garis lompat antarsegmen. */
fun trailCoordsJson(route: TrackRoute?): JsonArray {
    if (route == null) return JsonArray(emptyList())
    val segs = (route.simplifiedSegments.ifEmpty { route.segments }).filter { it.size >= 2 }
    if (segs.size <= 1) return sampleSegment(route.simplifiedPoints, MAX_TRAIL_POINTS).toJsonCoords()
    val total = segs.sumOf { it.size }
    return JsonArray(
        segs.map { seg ->
            sampleSegment(seg, if (total <= MAX_TRAIL_POINTS) seg.size else max(2, (MAX_TRAIL_POINTS.toDouble() * seg.size / total).roundToInt()))
        }.filter { it.size >= 2 }.map { it.toJsonCoords() },
    )
}

/** Nama basecamp/puncak dari pos dalam radius 45 m titik awal/akhir; sisanya jadi pos antara. */
fun trailUpdatePayload(route: TrackRoute?, fitBounds: Boolean): JsonObject {
    var basecampName = "Basecamp"
    var summitName = "Puncak"
    val intermediate = mutableListOf<JsonObject>()
    val start = route?.startPoint?.position
    val end = route?.endPoint?.position
    route?.waypoints.orEmpty().forEach { w ->
        val name = w.name.trim()
        if (name.isEmpty() || !w.lat.isFinite() || !w.lon.isFinite()) return@forEach
        when {
            start != null && distanceMeters(w.position, start) < 45 -> if (basecampName == "Basecamp") basecampName = name
            end != null && distanceMeters(w.position, end) < 45 -> if (summitName == "Puncak") summitName = name
            else -> intermediate += buildJsonObject {
                put("name", name)
                put("lat", w.lat)
                put("lon", w.lon)
            }
        }
    }
    return buildJsonObject {
        put("trailCoords", trailCoordsJson(route))
        put("basecamp", coord(route?.startPoint))
        put("summit", coord(route?.endPoint))
        put("basecampName", basecampName)
        put("summitName", summitName)
        put("waypoints", JsonArray(intermediate))
        put("fitBounds", fitBounds)
    }
}

fun trailInitConfig(route: TrackRoute?, isDark: Boolean, isSatellite: Boolean): JsonObject {
    val trail = trailUpdatePayload(route, fitBounds = false)
    return buildJsonObject {
        put("theme", if (isDark) "dark" else "light")
        put("isSatellite", isSatellite)
        put("initialBearing", 0.0)
        trail.forEach { (k, v) -> if (k != "fitBounds") put(k, v) }
        put("recordedTrack", JsonArray(emptyList()))
        put("userLocation", JsonNull)
    }
}
