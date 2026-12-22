package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** Baris `GET /v1/communities` (LIMIT 200). `last_read_at` di-cast `::text`, jadi formatnya teks Postgres, bukan ISO. */
@Serializable
data class CommunityDto(
    val id: String,
    val name: String,
    val description: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("owner_id") val ownerId: String? = null,
    @SerialName("member_count") val memberCount: Int = 0,
    @SerialName("last_message_at") val lastMessageAt: String? = null,
    @SerialName("last_message_id") val lastMessageId: String? = null,
    @SerialName("last_message_sender_id") val lastMessageSenderId: String? = null,
    @SerialName("last_message_sender_name") val lastMessageSenderName: String? = null,
    @SerialName("last_message_type") val lastMessageType: String? = null,
    @SerialName("last_message_preview") val lastMessagePreview: String? = null,
    @SerialName("last_message_is_deleted") val lastMessageIsDeleted: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("is_member") val isMember: Boolean = false,
    @SerialName("my_role") val myRole: String? = null,
    @SerialName("last_read_at") val lastReadAt: String? = null,
)

@Serializable
data class CommunitiesEnvelope(val communities: List<CommunityDto> = emptyList())

@Serializable
data class CommunityEnvelope(val community: CommunityDto? = null)

/** `POST /v1/communities` `.strict()`: name 1–80, description ≤ 400, avatar_url https. */
@Serializable
data class CreateCommunityRequest(
    val name: String,
    val description: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
)

/** PATCH memakai `coalesce`, jadi field null tidak menghapus nilai lama; field null tidak dikirim. */
@Serializable
data class UpdateCommunityRequest(
    val name: String? = null,
    val description: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
)

@Serializable
data class CommunityMemberDto(
    @SerialName("user_id") val userId: String,
    val role: String = "member",
    @SerialName("joined_at") val joinedAt: String? = null,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
) {
    val label: String
        get() = fullName?.trim()?.takeIf { it.isNotEmpty() } ?: username?.trim()?.removePrefix("@")?.takeIf { it.isNotEmpty() }?.let { "@$it" } ?: "Pendaki"
}

@Serializable
data class MembersEnvelope(val members: List<CommunityMemberDto> = emptyList())

@Serializable
data class FirstEntryResponse(val firstEnteredAt: String? = null)

/** Baris `community_messages` dari GET (urut naik) dan event WS `community_message` (tanpa kolom join reply/plus). */
@Serializable
data class CommunityMessageDto(
    val id: String,
    @SerialName("community_id") val communityId: String,
    @SerialName("sender_id") val senderId: String,
    @SerialName("sender_name") val senderName: String? = null,
    @SerialName("sender_avatar") val senderAvatar: String? = null,
    @SerialName("message_type") val messageType: String = "text",
    val content: String? = null,
    @SerialName("media_url") val mediaUrl: String? = null,
    @SerialName("media_thumbnail_url") val mediaThumbnailUrl: String? = null,
    @SerialName("media_mime") val mediaMime: String? = null,
    @SerialName("media_duration_sec") val mediaDurationSec: Int? = null,
    @SerialName("is_deleted") val isDeleted: Boolean = false,
    @SerialName("reply_to_message_id") val replyToMessageId: String? = null,
    @SerialName("mentioned_user_ids") val mentionedUserIds: List<String> = emptyList(),
    @SerialName("created_at") val createdAt: String,
    @SerialName("sender_has_plus_rim") val senderHasPlusRim: Boolean = false,
    @SerialName("sender_is_official") val senderIsOfficial: Boolean = false,
    @SerialName("sender_plus_plan_id") val senderPlusPlanId: String? = null,
    @SerialName("reply_sender_name") val replySenderName: String? = null,
    @SerialName("reply_content") val replyContent: String? = null,
    @SerialName("reply_is_deleted") val replyIsDeleted: Boolean? = null,
)

@Serializable
data class MessagesEnvelope(val messages: List<CommunityMessageDto> = emptyList())

@Serializable
data class MessageEnvelope(val message: CommunityMessageDto)

/**
 * `POST /v1/communities/{id}/messages` `.strict()`. Field null tidak dikirim (explicitNulls = false), jadi hanya kunci
 * yang diisi yang sampai ke server. `message_type` tanpa default supaya selalu ter-encode.
 */
@Serializable
data class SendMessageRequest(
    @SerialName("message_type") val messageType: String,
    val content: String? = null,
    @SerialName("media_url") val mediaUrl: String? = null,
    @SerialName("media_thumbnail_url") val mediaThumbnailUrl: String? = null,
    @SerialName("media_mime") val mediaMime: String? = null,
    /** Video saja, 1–60. */
    @SerialName("media_duration_sec") val mediaDurationSec: Int? = null,
    @SerialName("reply_to_message_id") val replyToMessageId: String? = null,
    @SerialName("mentioned_user_ids") val mentionedUserIds: List<String>? = null,
)

@Serializable
data class ReadRequest(val messageId: String? = null)

/** Baris `GET /v1/communities/latest-unread`: hanya komunitas yang saya ikuti dan punya pesan terakhir. */
@Serializable
data class LatestUnreadDto(
    @SerialName("room_kind") val roomKind: String = "community",
    @SerialName("room_id") val roomId: String,
    @SerialName("message_id") val messageId: String? = null,
    @SerialName("sender_id") val senderId: String? = null,
    @SerialName("sender_name") val senderName: String? = null,
    @SerialName("message_type") val messageType: String? = null,
    val content: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("last_read_at") val lastReadAt: String? = null,
    @SerialName("last_read_message_id") val lastReadMessageId: String? = null,
    @SerialName("joined_at") val joinedAt: String? = null,
    @SerialName("first_entered_at") val firstEnteredAt: String? = null,
    @SerialName("account_created_at") val accountCreatedAt: String? = null,
)

@Serializable
data class LatestUnreadEnvelope(val items: List<LatestUnreadDto> = emptyList())

@Serializable
data class MuteDto(
    @SerialName("room_type") val roomType: String,
    @SerialName("room_id") val roomId: String,
    @SerialName("is_muted") val isMuted: Boolean = true,
    @SerialName("muted_until") val mutedUntil: String? = null,
)

@Serializable
data class MutesEnvelope(val mutes: List<MuteDto> = emptyList())

/** `PUT /v1/mutes` `.strict()`; `is_muted` tanpa default supaya `false` tetap terkirim. */
@Serializable
data class MuteRequest(
    @SerialName("room_type") val roomType: String,
    @SerialName("room_id") val roomId: String,
    @SerialName("is_muted") val isMuted: Boolean,
    @SerialName("muted_until") val mutedUntil: String? = null,
)

/** Baris `user_notifications`: `friend_request`, `sos`, `sos_nearby`, `emergency_contact_request`. */
@Serializable
data class NotificationDto(
    val id: String,
    val type: String,
    val title: String? = null,
    val body: String? = null,
    @SerialName("actor_id") val actorId: String? = null,
    @SerialName("target_id") val targetId: String? = null,
    @SerialName("room_type") val roomType: String? = null,
    @SerialName("room_id") val roomId: String? = null,
    @SerialName("message_id") val messageId: String? = null,
    val data: JsonObject? = null,
    @SerialName("is_read") val isRead: Boolean = false,
    @SerialName("created_at") val createdAt: String? = null,
)

@Serializable
data class NotificationsEnvelope(val notifications: List<NotificationDto> = emptyList())
