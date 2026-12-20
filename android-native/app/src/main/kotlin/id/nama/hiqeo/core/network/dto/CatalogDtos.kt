package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Satu baris `public.mountain_trail_guides` (snake_case, apa adanya dari backend). */
@Serializable
data class TrailGuideDto(
    @SerialName("trail_id") val trailId: String,
    @SerialName("mountain_name") val mountainName: String,
    @SerialName("route_name") val routeName: String,
    @SerialName("gpx_filename") val gpxFilename: String? = null,
    @SerialName("distance_km") val distanceKm: Double? = null,
    @SerialName("max_elevation_m") val maxElevationM: Int? = null,
    @SerialName("elevation_gain_m") val elevationGainM: Int? = null,
    @SerialName("estimated_ascent_minutes") val estimatedAscentMinutes: Int? = null,
    @SerialName("estimated_descent_minutes") val estimatedDescentMinutes: Int? = null,
    @SerialName("waypoint_names") val waypointNames: List<String> = emptyList(),
    /** `open`, `closed`, atau `restricted`. */
    @SerialName("trail_status") val trailStatus: String = "open",
    @SerialName("trail_status_note") val trailStatusNote: String? = null,
    /** `pemula`, `menengah`, atau `mahir`. */
    @SerialName("difficulty_level") val difficultyLevel: String? = null,
    @SerialName("beginner_friendly") val beginnerFriendly: Boolean? = null,
    @SerialName("htm_estimate") val htmEstimate: String? = null,
    @SerialName("htm_note") val htmNote: String? = null,
    /** `online`, `onsite`, atau `both`. */
    @SerialName("booking_type") val bookingType: String? = null,
    @SerialName("booking_url") val bookingUrl: String? = null,
    @SerialName("booking_label") val bookingLabel: String? = null,
    /** `optional`, `recommended`, atau `mandatory`. */
    @SerialName("guide_policy") val guidePolicy: String? = null,
    val requirements: List<String> = emptyList(),
    @SerialName("water_source_info") val waterSourceInfo: String? = null,
    @SerialName("facilities_info") val facilitiesInfo: String? = null,
    @SerialName("safety_notes") val safetyNotes: String? = null,
    @SerialName("verified_at") val verifiedAt: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
)
