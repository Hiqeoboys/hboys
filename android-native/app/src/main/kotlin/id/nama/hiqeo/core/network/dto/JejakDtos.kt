package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Ringkasan sesi yang dilampirkan ke Jejak. Null untuk aktivitas Strava dan dari server lama. */
@Serializable
data class JejakSessionDto(
    @SerialName("activity_type") val activityType: String? = null,
    @SerialName("distance_m") val distanceM: Double? = null,
    @SerialName("moving_seconds") val movingSeconds: Int? = null,
    @SerialName("elevation_gain_m") val elevationGainM: Double? = null,
    @SerialName("max_elevation_m") val maxElevationM: Double? = null,
    @SerialName("reached_summit") val reachedSummit: Boolean = false,
)

@Serializable
data class JejakMediaDto(
    val id: String,
    @SerialName("public_url") val publicUrl: String,
    @SerialName("media_type") val mediaType: String = "image",
    val width: Int? = null,
    val height: Int? = null,
    @SerialName("thumbnail_url") val thumbnailUrl: String? = null,
)

@Serializable
data class JejakPostDto(
    val id: String,
    @SerialName("author_id") val authorId: String,
    val caption: String = "",
    @SerialName("mountain_id") val mountainId: String? = null,
    @SerialName("mountain_name") val mountainName: String? = null,
    @SerialName("trail_name") val trailName: String? = null,
    /** `public|friends`. */
    val visibility: String = "public",
    /** Hanya bisa true di daftar milik pemiliknya: disembunyikan moderator. */
    @SerialName("is_hidden") val isHidden: Boolean = false,
    @SerialName("likes_count") val likesCount: Int = 0,
    @SerialName("comments_count") val commentsCount: Int = 0,
    @SerialName("viewer_liked") val viewerLiked: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
    val session: JejakSessionDto? = null,
    val media: List<JejakMediaDto> = emptyList(),
) {
    val author: UserSummaryDto get() = UserSummaryDto(authorId, username, fullName, avatarUrl, isOfficial, hasPlusRim, plusPlanId)
}

/** [canView] false: pemiliknya menutup Jejak dari pembuka profil, atau ia diblokir pembuka profil. */
@Serializable
data class JejakPageDto(
    val items: List<JejakPostDto> = emptyList(),
    val nextCursor: String? = null,
    @SerialName("can_view_jejak") val canView: Boolean = true,
)

@Serializable
data class JejakCommentDto(
    val id: String,
    @SerialName("post_id") val postId: String,
    @SerialName("author_id") val authorId: String,
    val content: String,
    @SerialName("created_at") val createdAt: String? = null,
    /** Hanya bisa true untuk penulisnya dan pemilik Jejak. */
    @SerialName("is_hidden") val isHidden: Boolean = false,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
) {
    val author: UserSummaryDto get() = UserSummaryDto(authorId, username, fullName, avatarUrl, isOfficial, hasPlusRim, plusPlanId)
}

@Serializable
data class JejakCommentsEnvelope(val comments: List<JejakCommentDto> = emptyList())

@Serializable
data class JejakCommentEnvelope(val comment: JejakCommentDto)

@Serializable
data class JejakCommentBody(val content: String)

@Serializable
data class JejakCommentHiddenBody(val hidden: Boolean)

@Serializable
data class JejakReportBody(val reason: String, val details: String? = null)

/** Tanpa nilai bawaan: nilai bawaan tidak ikut terkirim, sedangkan server mewajibkannya. */
@Serializable
data class JejakMediaBody(
    val objectKey: String,
    val publicUrl: String,
    val mediaType: String,
    val contentType: String,
    val byteSize: Int,
    val width: Int,
    val height: Int,
)

@Serializable
data class CreateJejakBody(
    val caption: String,
    val visibility: String,
    val media: List<JejakMediaBody>,
    val hikeSessionId: String? = null,
    val mountainId: String? = null,
    val mountainName: String? = null,
    val trailName: String? = null,
)
