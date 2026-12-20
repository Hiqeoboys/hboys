package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint

// Port 1:1 dari app/lib/features/tracking/domain/distance_calculator.dart.

/** Jumlah Haversine antar titik yang lolos filter. */
class DistanceCalculator(val minStepMeters: Double = 2.0, val minMovingSpeedMps: Double = 0.8) {
    private var anchor: TrackPoint? = null
    var totalMeters = 0.0
        private set

    /** Memutus jangkar (mis. jeda manual) agar perpindahan selama jeda tidak dihitung garis lurus. */
    fun breakSegment() {
        anchor = null
    }

    fun add(p: TrackPoint) {
        val a = anchor
        if (a == null) {
            anchor = p
            return
        }
        val d = distanceMeters(a.position, p.position)
        if (d >= minStepMeters || (p.speedMps ?: 0.0) > minMovingSpeedMps) {
            totalMeters += d
            anchor = p
        }
    }
}
