package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class StravaStatusDto(
    val isUnlimited: Boolean = false,
    val usedCount: Int = 0,
    val limit: Int? = null,
    val remaining: Int? = null,
    val oauthConfigured: Boolean = false,
    val oauthConnected: Boolean = false,
    val athleteName: String? = null,
)

@Serializable
data class StravaOAuthStartResponse(
    val authorizeUrl: String,
)

@Serializable
data class StravaActivitySummaryDto(
    val activityId: String,
    val externalKey: String,
    val name: String,
    val activityType: String = "hiking",
    val distanceM: Double = 0.0,
    val movingSeconds: Int = 0,
    val elevationGainM: Double = 0.0,
    val startedAt: String = "",
)

@Serializable
data class StravaActivitiesResponse(
    val items: List<StravaActivitySummaryDto> = emptyList(),
)

@Serializable
data class StravaImportRoutePointDto(
    val lat: Double,
    val lon: Double,
    val altitudeM: Double? = null,
    val timestampUtc: String,
)

/** Payload ketat `POST /v1/strava/import` (zod `.strict()`). */
@Serializable
data class StravaImportRequest(
    val id: String? = null,
    @SerialName("local_uuid") val localUuid: String? = null,
    @SerialName("external_key") val externalKey: String,
    @SerialName("source_format") val sourceFormat: String = "gpx",
    @SerialName("activity_type") val activityType: String,
    @SerialName("trail_name") val trailName: String? = null,
    @SerialName("distance_m") val distanceM: Double,
    @SerialName("moving_seconds") val movingSeconds: Int,
    @SerialName("elevation_gain_m") val elevationGainM: Double = 0.0,
    @SerialName("elevation_loss_m") val elevationLossM: Double = 0.0,
    @SerialName("max_elevation_m") val maxElevationM: Double = 0.0,
    val calories: Double? = null,
    @SerialName("avg_pace_sec_per_km") val avgPaceSecPerKm: Double? = null,
    @SerialName("route_points") val routePoints: List<StravaImportRoutePointDto>? = null,
    @SerialName("route_polyline_b64") val routePolylineB64: String? = null,
    @SerialName("started_at") val startedAt: String,
    @SerialName("ended_at") val endedAt: String,
)

@Serializable
data class StravaImportResponse(
    val ok: Boolean = true,
    val id: String? = null,
    val duplicate: Boolean = false,
    val isUnlimited: Boolean = false,
    val usedCount: Int = 0,
    val limit: Int? = null,
    val remaining: Int? = null,
)

@Serializable
data class StravaQuotaErrorDto(
    val code: String? = null,
    val message: String? = null,
    val isUnlimited: Boolean = false,
    val usedCount: Int = 3,
    val limit: Int? = 3,
    val remaining: Int? = 0,
)
