package id.nama.hiqeo.feature.social.domain

import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException

private val SHORT_OFFSET = Regex("[+-]\\d{2}$")

/** Waktu dari server: ISO (kolom `Date` di JSON) atau teks Postgres `::text` seperti `2026-11-20 10:00:00.123+00`. */
fun parseServerInstant(raw: String?): Instant? {
    val text = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    var iso = text.replaceFirst(' ', 'T')
    if (SHORT_OFFSET.containsMatchIn(iso)) iso += ":00"
    return try {
        OffsetDateTime.parse(iso).toInstant()
    } catch (_: DateTimeParseException) {
        null
    }
}

/** Port `SocialUnreadStore.resolveCommunitySnippetFromRow`. */
fun communitySnippet(senderName: String?, messageType: String?, content: String?, isDeleted: Boolean): String {
    val prefix = senderName?.trim()?.takeIf { it.isNotEmpty() }?.let { "$it: " }.orEmpty()
    if (isDeleted) return "${prefix}Pesan telah dihapus"
    return when (messageType) {
        "image" -> "${prefix}Foto"
        "video" -> "${prefix}Video"
        else -> content?.trim()?.takeIf { it.isNotEmpty() }?.let { prefix + it } ?: "${prefix}Pesan baru"
    }
}

/** Penanda baca: waktu baca (epoch ms) dan id pesan terakhir yang sudah dibaca. */
data class ReadMark(val atMs: Long, val messageId: String?)

/** Pesan terakhir satu ruang + kursor baca server (`GET /v1/communities` digabung `latest-unread`, K7). */
data class UnreadRow(
    val roomId: String,
    val messageId: String?,
    val senderId: String?,
    val senderName: String?,
    val messageType: String?,
    val content: String?,
    val isDeleted: Boolean,
    val createdAt: Instant?,
    val serverReadAt: Instant? = null,
    val serverReadMessageId: String? = null,
    /** `joined_at`, `first_entered_at`, `account_created_at`: pesan sebelum batas ini tidak pernah dihitung. */
    val floors: List<Instant?> = emptyList(),
)

data class RoomPreview(val roomId: String, val snippet: String, val hasUnread: Boolean, val lastMessageId: String?)

/** Aturan `SocialUnreadStore.refresh`: pesan orang lain, belum dibaca per id, dan lebih baru dari semua batas. */
fun hasUnread(row: UnreadRow, myUserId: String, local: ReadMark?): Boolean {
    val created = row.createdAt?.toEpochMilli() ?: return false
    val sender = row.senderId.orEmpty()
    if (sender.isEmpty() || sender == myUserId) return false
    val messageId = row.messageId.orEmpty()
    if (messageId.isNotEmpty() && (messageId == local?.messageId || messageId == row.serverReadMessageId)) return false
    val floor = maxOf(local?.atMs ?: 0, row.serverReadAt?.toEpochMilli() ?: 0, row.floors.maxOfOrNull { it?.toEpochMilli() ?: 0 } ?: 0)
    return created > floor
}

/**
 * Penanda baca lokal di memori, supaya titik unread hilang saat ruang dibuka walau `POST read` belum sampai server.
 * shortcut: tidak bertahan saat proses mati; server tetap sumber `last_read_at` sesudah POST berhasil.
 */
class UnreadTracker {
    private val local = HashMap<String, ReadMark>()

    @Synchronized
    fun previews(rows: List<UnreadRow>, myUserId: String): Map<String, RoomPreview> = rows.associate { row ->
        row.roomId to RoomPreview(
            roomId = row.roomId,
            snippet = communitySnippet(row.senderName, row.messageType, row.content, row.isDeleted),
            hasUnread = hasUnread(row, myUserId, local[row.roomId]),
            lastMessageId = row.messageId,
        )
    }

    /** Waktu baca hanya maju; id pesan diganti bila diberikan. */
    @Synchronized
    fun markRead(roomId: String, atMs: Long, messageId: String?) {
        val previous = local[roomId]
        local[roomId] = ReadMark(maxOf(atMs, previous?.atMs ?: 0), messageId ?: previous?.messageId)
    }

    @Synchronized
    fun clear() = local.clear()
}
