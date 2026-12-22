package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

private val ID = Locale.forLanguageTag("id-ID")
private val HOUR_MINUTE = DateTimeFormatter.ofPattern("HH:mm", ID)
private val DAY_MONTH = DateTimeFormatter.ofPattern("dd/MM", ID)
private val DAY_SHORT = DateTimeFormatter.ofPattern("d MMM yyyy", ID)
private val DAY_FULL = DateTimeFormatter.ofPattern("d MMMM yyyy", ID)

/** Port `compareRoomsByLatestActivity`: pesan terbaru dulu, komunitas tanpa pesan di bawah (yang terbaru dibuat dulu). */
val COMMUNITY_ACTIVITY_ORDER: Comparator<CommunityDto> =
    compareByDescending<CommunityDto, Instant?>(nullsFirst()) { parseServerInstant(it.lastMessageAt) }
        .thenByDescending(nullsFirst()) { parseServerInstant(it.createdAt) }
        .thenBy { it.id }

fun chatTime(at: Instant, zone: ZoneId): String = HOUR_MINUTE.format(at.atZone(zone))

/** Port `formatSocialTimeShort`: jam untuk hari ini, `dd/MM` selain itu. */
fun socialTimeShort(at: Instant, now: Instant, zone: ZoneId): String {
    val local = at.atZone(zone)
    return (if (local.toLocalDate() == now.atZone(zone).toLocalDate()) HOUR_MINUTE else DAY_MONTH).format(local)
}

/** Port `formatChatDayDividerLabel`. */
fun chatDayLabel(day: LocalDate, today: LocalDate): String = when (day) {
    today -> "Hari ini"
    today.minusDays(1) -> "Kemarin"
    else -> DAY_SHORT.format(day)
}

/** Port `formatIndonesianFullDate`: "28 November 2026". */
fun chatFullDate(at: Instant, zone: ZoneId): String = DAY_FULL.format(at.atZone(zone))

/** Port `senderNameColor`: hash FNV 31 bit dari id pengirim, dipakai sebagai indeks palet nama. */
fun senderHueIndex(senderId: String, size: Int): Int {
    var hash = 2166136261L
    for (ch in senderId) hash = ((hash xor ch.code.toLong()) * 16777619L) and 0x7fffffffL
    return (hash % size).toInt()
}

/** Posisi pesan di klasternya; [dayHeader] diisi bila pil tanggal tampil di atasnya. */
data class ChatSlot(val first: Boolean, val last: Boolean, val dayHeader: LocalDate?)

/** [messages] urut naik. Klaster putus saat pengirim atau hari berganti, dan di pemisah pesan belum dibaca. */
fun chatSlots(messages: List<CommunityMessageDto>, firstUnreadId: String?, zone: ZoneId): List<ChatSlot> {
    val days = messages.map { parseServerInstant(it.createdAt)?.atZone(zone)?.toLocalDate() }
    val first = messages.indices.map { i ->
        i == 0 || messages[i].senderId != messages[i - 1].senderId || days[i] != days[i - 1] || messages[i].id == firstUnreadId
    }
    return messages.indices.map { i ->
        ChatSlot(first[i], last = i == messages.lastIndex || first[i + 1], dayHeader = days[i]?.takeIf { i == 0 || it != days[i - 1] })
    }
}

/** Port `formatVideoDurationSeconds`: "7 dtk", lalu "1:05" mulai satu menit. */
fun videoDuration(seconds: Int): String {
    val s = seconds.coerceAtLeast(0)
    return if (s < 60) "$s dtk" else "${s / 60}:${(s % 60).toString().padStart(2, '0')}"
}

/** Port `computeVideoRemainingSeconds`: sisa detik dibulatkan ke atas; saat berhenti di awal/akhir kembali ke durasi penuh. */
fun videoRemainingSeconds(totalMs: Long, positionMs: Long, playing: Boolean, fallbackSec: Int?): Int {
    val total = if (totalMs > 0) totalMs else (fallbackSec ?: 0) * 1000L
    if (total <= 0) return 0
    val left = if (!playing && (positionMs <= 0 || positionMs >= total)) total else (total - positionMs).coerceIn(0, total)
    return ((left + 999) / 1000).toInt()
}

private const val MEDIA_MIN_HEIGHT = 148f
private const val MEDIA_MAX_HEIGHT = 280f

/**
 * Port `computeAdaptiveMediaBoxSize`: lebar dan tinggi foto/video di gelembung (dp) untuk [ratio] lebar/tinggi, null selama
 * belum diketahui. [fillWidth] = media di dalam bingkai (nama, kutipan, atau keterangan), jadi lebarnya selalu [maxWidth].
 */
fun mediaBoxSize(ratio: Float?, maxWidth: Float, fillWidth: Boolean): Pair<Float, Float> {
    val r = ratio?.takeIf { it > 0f }?.coerceIn(0.72f, 1.78f)
    if (fillWidth) return maxWidth to (maxWidth / (r ?: 1.25f)).coerceIn(MEDIA_MIN_HEIGHT, MEDIA_MAX_HEIGHT)
    if (r == null) return maxWidth to (maxWidth * 0.72f).coerceIn(MEDIA_MIN_HEIGHT, MEDIA_MAX_HEIGHT)
    val height = maxWidth / r
    return when {
        height > MEDIA_MAX_HEIGHT -> (MEDIA_MAX_HEIGHT * r).coerceIn(minOf(maxWidth, 120f), maxWidth) to MEDIA_MAX_HEIGHT
        height < MEDIA_MIN_HEIGHT -> maxWidth to MEDIA_MIN_HEIGHT
        else -> maxWidth to height
    }
}
