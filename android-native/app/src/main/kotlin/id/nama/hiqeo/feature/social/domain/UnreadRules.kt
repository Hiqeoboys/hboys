package id.nama.hiqeo.feature.social.domain

import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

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
 * Penanda baca lokal, supaya titik unread hilang saat ruang dibuka walau `POST read` belum sampai server. Isinya disimpan
 * per akun lewat [snapshot]/[restore] (`AccountPrefs.chatReadMarks`) sehingga bertahan saat proses mati.
 */
class UnreadTracker {
    private val local = HashMap<String, ReadMark>()

    @Synchronized
    fun mark(roomId: String): ReadMark? = local[roomId]

    @Synchronized
    fun snapshot(): Map<String, ReadMark> = HashMap(local)

    @Synchronized
    fun restore(marks: Map<String, ReadMark>) {
        local.clear()
        local.putAll(marks)
    }

    /** Buang penanda ruang yang tidak lagi diikuti; true bila ada yang dibuang. */
    @Synchronized
    fun retain(roomIds: Set<String>): Boolean = local.keys.retainAll(roomIds)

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

/** `{roomId: {"at": epochMs, "id": messageId?}}` untuk `AccountPrefs.chatReadMarks`. */
fun encodeReadMarks(marks: Map<String, ReadMark>): String = buildJsonObject {
    marks.forEach { (roomId, mark) ->
        putJsonObject(roomId) {
            put("at", mark.atMs)
            mark.messageId?.let { put("id", it) }
        }
    }
}.toString()

/** Kebalikan [encodeReadMarks]; isi rusak atau kosong berarti belum ada penanda (server tetap punya kursornya). */
fun decodeReadMarks(raw: String?): Map<String, ReadMark> {
    if (raw.isNullOrBlank()) return emptyMap()
    return try {
        Json.parseToJsonElement(raw).jsonObject.mapNotNull { (roomId, value) ->
            val obj = value.jsonObject
            val at = obj["at"]?.jsonPrimitive?.longOrNull ?: return@mapNotNull null
            roomId to ReadMark(at, obj["id"]?.jsonPrimitive?.contentOrNull)
        }.toMap()
    } catch (_: IllegalArgumentException) {
        emptyMap()
    }
}

/** Gabungan kursor baca: waktu terbaru menang, beserta id pesannya. */
fun latestReadMark(a: ReadMark?, b: ReadMark?): ReadMark? = when {
    a == null -> b
    b == null -> a
    b.atMs > a.atMs -> b
    else -> a
}

/** Posisi pemisah "N pesan belum dibaca": id pesan belum dibaca pertama dan jumlahnya. */
data class UnreadMarker(val firstUnreadId: String, val count: Int)

/**
 * Port `computeUnreadMarker` Flutter. [messages] urut naik. Mulai setelah id pesan kursor bila ditemukan, lalu hitung pesan
 * orang lain yang lebih baru dari waktu kursor. Tanpa kursor (kunjungan pertama) tidak ada pemisah.
 */
fun <T> computeUnreadMarker(
    messages: List<T>,
    cursor: ReadMark?,
    myUserId: String,
    idOf: (T) -> String,
    senderIdOf: (T) -> String?,
    createdAtOf: (T) -> Instant?,
): UnreadMarker? {
    if (messages.isEmpty() || cursor == null || (cursor.atMs <= 0 && cursor.messageId.isNullOrEmpty())) return null
    val start = cursor.messageId?.takeIf { it.isNotEmpty() }?.let { id -> messages.indexOfFirst { idOf(it) == id } + 1 } ?: 0
    var first: String? = null
    var count = 0
    for (i in start until messages.size) {
        val m = messages[i]
        val sender = senderIdOf(m).orEmpty()
        val isOwn = sender.isNotEmpty() && sender == myUserId
        val afterCursor = if (cursor.atMs > 0) (createdAtOf(m)?.toEpochMilli() ?: 0) > cursor.atMs else start > 0
        if (afterCursor && !isOwn) {
            if (first == null) first = idOf(m)
            count++
        }
    }
    return first?.let { UnreadMarker(it, count) }
}
