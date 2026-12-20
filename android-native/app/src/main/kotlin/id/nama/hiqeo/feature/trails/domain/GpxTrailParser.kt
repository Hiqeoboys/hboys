package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import java.io.StringReader
import java.time.Instant
import javax.xml.parsers.SAXParserFactory
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.helpers.DefaultHandler

// Port dari app/lib/features/trails/domain/gpx_trail_parser.dart. Paket Dart `gpx` + regex `<rpt>`
// diganti satu pass SAX JDK (jalan di JVM test dan Android).

class GpxFormatException(message: String) : IllegalArgumentException(message)

private class RawWpt {
    var lat: Double? = null
    var lon: Double? = null
    var ele: Double? = null
    var time: Instant? = null
    var name: String? = null
    var desc: String? = null
    var cmt: String? = null
    var sym: String? = null
    /** Sub-titik kurva Garmin `<gpxx:rpt>` di dalam `<rtept>`. */
    val rpts = mutableListOf<TrackRoutePoint>()
}

private class RawRte {
    var name: String? = null
    val rtepts = mutableListOf<RawWpt>()
}

private class RawGpx {
    var metaName: String? = null
    var metaDesc: String? = null
    val trkNames = mutableListOf<String?>()
    val trkDescs = mutableListOf<String?>()
    /** Segmen per trk, berurutan. */
    val trkSegs = mutableListOf<MutableList<MutableList<RawWpt>>>()
    val rtes = mutableListOf<RawRte>()
    val wpts = mutableListOf<RawWpt>()
}

private class GpxHandler : DefaultHandler() {
    val gpx = RawGpx()
    private val path = ArrayDeque<String>()
    private val text = StringBuilder()
    private var point: RawWpt? = null
    private var rte: RawRte? = null

    // GPX tidak butuh entitas eksternal; jangan pernah mengambil berkas/jaringan (XXE).
    override fun resolveEntity(publicId: String?, systemId: String?) = InputSource(StringReader(""))

    override fun startElement(uri: String?, localName: String?, qName: String, attributes: Attributes) {
        val name = qName.substringAfter(':').lowercase()
        val parent = path.lastOrNull()
        when (name) {
            "trk" -> if (parent == "gpx") {
                gpx.trkNames += null
                gpx.trkDescs += null
                gpx.trkSegs += mutableListOf<MutableList<RawWpt>>()
            }
            "trkseg" -> if (parent == "trk") gpx.trkSegs.lastOrNull()?.add(mutableListOf())
            "rte" -> if (parent == "gpx") rte = RawRte().also { gpx.rtes += it }
            "trkpt", "rtept", "wpt" -> point = RawWpt().apply {
                lat = attr(attributes, "lat")
                lon = attr(attributes, "lon")
            }
            "rpt" -> point?.let { p ->
                val lat = attr(attributes, "lat")
                val lon = attr(attributes, "lon")
                if (lat != null && lon != null && validCoordinate(lat, lon)) p.rpts += TrackRoutePoint(lat, lon)
            }
        }
        path.addLast(name)
        text.setLength(0)
    }

    override fun characters(ch: CharArray, start: Int, length: Int) {
        text.appendRange(ch, start, start + length)
    }

    override fun endElement(uri: String?, localName: String?, qName: String) {
        val name = path.removeLast()
        val parent = path.lastOrNull()
        val value = text.toString().trim()
        text.setLength(0)
        val p = point
        when {
            name == "trkpt" && p != null -> { gpx.trkSegs.lastOrNull()?.lastOrNull()?.add(p); point = null }
            name == "rtept" && p != null -> { rte?.rtepts?.add(p); point = null }
            name == "wpt" && p != null -> { if (parent == "gpx") gpx.wpts += p; point = null }
            name == "rte" -> rte = null
            p != null && parent in POINT_TAGS -> when (name) {
                "ele" -> p.ele = value.toDoubleOrNull()?.takeIf { it.isFinite() }
                "time" -> p.time = runCatching { Instant.parse(value) }.getOrNull()
                "name" -> p.name = value
                "desc" -> p.desc = value
                "cmt" -> p.cmt = value
                "sym" -> p.sym = value
            }
            parent == "metadata" || parent == "gpx" -> when (name) {
                "name" -> if (gpx.metaName == null) gpx.metaName = value
                "desc" -> if (gpx.metaDesc == null) gpx.metaDesc = value
            }
            parent == "trk" && gpx.trkNames.isNotEmpty() -> when (name) {
                "name" -> gpx.trkNames[gpx.trkNames.lastIndex] = value
                "desc" -> gpx.trkDescs[gpx.trkDescs.lastIndex] = value
            }
            parent == "rte" -> if (name == "name") rte?.name = value
        }
    }

    private fun attr(attributes: Attributes, name: String): Double? =
        attributes.getValue(name)?.trim()?.toDoubleOrNull()

    companion object {
        val POINT_TAGS = setOf("trkpt", "rtept", "wpt")
    }
}

private fun validCoordinate(lat: Double, lon: Double) =
    lat.isFinite() && lon.isFinite() && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180

private val REGION_TAG = Regex(
    """<\s*(?:[a-zA-Z0-9_-]+:)?region\s*>\s*([^<]+?)\s*<\s*/\s*(?:[a-zA-Z0-9_-]+:)?region\s*>""",
    RegexOption.IGNORE_CASE,
)
private val DOCTYPE = Regex("<!\\s*(doctype|entity)", RegexOption.IGNORE_CASE)

private fun RawWpt.toRoutePoint(): TrackRoutePoint? {
    val la = lat ?: return null
    val lo = lon ?: return null
    if (!validCoordinate(la, lo)) return null
    return TrackRoutePoint(la, lo, ele, time)
}

private fun samePoint(a: TrackRoutePoint, b: TrackRoutePoint) = abs(a.lat - b.lat) < 1e-7 && abs(a.lon - b.lon) < 1e-7

private fun extractWaypoints(raw: List<RawWpt>, points: List<TrackRoutePoint>): List<TrackWaypoint> {
    if (raw.isEmpty()) return emptyList()
    val cumulative = DoubleArray(points.size)
    for (i in 1 until points.size) cumulative[i] = cumulative[i - 1] + distanceMeters(points[i - 1].position, points[i].position)
    return raw.mapNotNull { w ->
        val lat = w.lat ?: return@mapNotNull null
        val lon = w.lon ?: return@mapNotNull null
        val name = w.name?.trim()
        if (name.isNullOrEmpty() || !validCoordinate(lat, lon)) return@mapNotNull null
        var ele = w.ele
        var distFromStart = 0.0
        if (points.isNotEmpty()) {
            val pos = LatLng(lat, lon)
            val bestIdx = points.indices.minBy { distanceMeters(pos, points[it].position) }
            distFromStart = cumulative[bestIdx]
            ele = ele ?: points[bestIdx].ele
        }
        TrackWaypoint(
            name = name,
            lat = lat,
            lon = lon,
            elevationM = ele,
            distanceFromStartM = distFromStart,
            symbol = w.sym?.trim(),
            description = w.desc?.trim()?.takeIf { it.isNotEmpty() } ?: w.cmt?.trim()?.takeIf { it.isNotEmpty() },
        )
    }.sortedBy { it.distanceFromStartM }
}

/** Mem-parsing XML GPX menjadi [TrackRoute]. DTD/entitas ditolak, karena GPX tidak memakainya. */
fun parseGpxXmlString(
    xmlString: String,
    id: String = "gpx_route",
    defaultName: String = "Jalur GPX",
    simplifyToleranceM: Double = 5.0,
    elevationThresholdM: Double = 2.5,
): TrackRoute {
    if (DOCTYPE.containsMatchIn(xmlString)) throw GpxFormatException("GPX tidak boleh memuat DOCTYPE/ENTITY")
    val handler = GpxHandler()
    try {
        val factory = SAXParserFactory.newInstance()
        runCatching { factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true) }
        runCatching { factory.setFeature("http://xml.org/sax/features/external-general-entities", false) }
        runCatching { factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
        factory.newSAXParser().parse(InputSource(StringReader(xmlString)), handler)
    } catch (e: GpxFormatException) {
        throw e
    } catch (e: Exception) {
        throw GpxFormatException("GPX tidak valid: ${e.message}")
    }
    val gpx = handler.gpx

    val segments = mutableListOf<List<TrackRoutePoint>>()
    var resolvedName: String? = null
    var resolvedDescription = gpx.metaDesc?.trim()
    gpx.trkSegs.forEachIndexed { trkIdx, segs ->
        val trkName = gpx.trkNames[trkIdx]?.trim()
        if (resolvedName == null && !trkName.isNullOrEmpty()) resolvedName = trkName
        val trkDesc = gpx.trkDescs[trkIdx]?.trim()
        if (resolvedDescription.isNullOrEmpty() && !trkDesc.isNullOrEmpty()) resolvedDescription = trkDesc
        for (seg in segs) {
            val segPoints = mutableListOf<TrackRoutePoint>()
            for (pt in seg) {
                val converted = pt.toRoutePoint() ?: continue
                if (segPoints.isNotEmpty() && samePoint(segPoints.last(), converted)) continue
                segPoints += converted
            }
            if (segPoints.isNotEmpty()) segments += segPoints
        }
    }

    if (segments.isEmpty()) {
        for (rte in gpx.rtes) {
            if (resolvedName == null && !rte.name?.trim().isNullOrEmpty()) resolvedName = rte.name!!.trim()
            val segPoints = mutableListOf<TrackRoutePoint>()
            for (rtept in rte.rtepts) {
                rtept.toRoutePoint()?.let { if (segPoints.isEmpty() || !samePoint(segPoints.last(), it)) segPoints += it }
                for (sub in rtept.rpts) {
                    if (segPoints.isNotEmpty() && samePoint(segPoints.last(), sub)) continue
                    segPoints += sub
                }
            }
            if (segPoints.isNotEmpty()) segments += segPoints
        }
    } else if (resolvedName == null) {
        resolvedName = gpx.rtes.firstNotNullOfOrNull { it.name?.trim()?.takeIf(String::isNotEmpty) }
    }

    val name = resolvedName?.takeIf { it.isNotEmpty() } ?: gpx.metaName?.trim()?.takeIf { it.isNotEmpty() } ?: defaultName
    val points = segments.flatten()
    val waypoints = extractWaypoints(gpx.wpts, points)
    val maxWptElevation = waypoints.mapNotNull { it.elevationM }.filter { it.isFinite() }.maxOrNull()

    return TrackRoute.fromSegments(
        id = id,
        name = name,
        segments = segments,
        waypoints = waypoints,
        simplifyToleranceM = simplifyToleranceM,
        elevationThresholdM = elevationThresholdM,
        description = resolvedDescription?.takeIf { it.isNotEmpty() },
        regionHint = REGION_TAG.find(xmlString)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotEmpty() },
        maxElevationOverrideM = maxWptElevation,
    )
}

/** Estimasi durasi naik dan turun (aturan Naismith) dari jarak + tanjakan, dalam menit. */
fun estimateTrailDurationsNaismith(distanceM: Double, elevationGainM: Double): Pair<Int, Int> {
    val safeDistance = if (distanceM.isFinite() && distanceM > 0) distanceM else 100.0
    val safeGain = if (elevationGainM.isFinite() && elevationGainM > 0) elevationGainM else 0.0
    val km = max(0.1, safeDistance / 1000.0)
    val ascent = ((km / 5.0 + safeGain / 600.0) * 60.0).roundToInt().coerceIn(30, 1440)
    val descent = (ascent * 0.65).roundToInt().coerceIn(20, 1200)
    return ascent to descent
}

/** Nama pos berurutan tanpa duplikat (abaikan kapitalisasi) dan tanpa string kosong. */
fun extractOrderedWaypointNames(route: TrackRoute): List<String> {
    val seen = HashSet<String>()
    return route.waypoints.map { it.name.trim() }.filter { it.isNotEmpty() && seen.add(it.lowercase()) }
}
