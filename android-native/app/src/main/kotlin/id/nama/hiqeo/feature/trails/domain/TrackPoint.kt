package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.LatLng
import java.time.Instant

// Port 1:1 dari app/lib/features/tracking/domain/track_point.dart.
data class TrackPoint(
    val lat: Double,
    val lon: Double,
    val timestampUtc: Instant,
    /** Perkiraan galat horizontal dari GPS, meter. */
    val accuracyM: Double,
    val altitudeM: Double? = null,
    val speedMps: Double? = null,
    /** Arah gerak 0..360 derajat searah jarum jam dari utara. */
    val heading: Double? = null,
    val speedAccuracyMps: Double? = null,
    val altitudeAccuracyM: Double? = null,
    val isMocked: Boolean = false,
    /** Jam dinding perangkat saat fix diterima; null untuk titik hasil putar ulang dari database. */
    val receivedAtUtc: Instant? = null,
) {
    val position: LatLng get() = LatLng(lat, lon)
}
