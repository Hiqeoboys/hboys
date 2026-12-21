package id.nama.hiqeo.feature.social.domain

import id.nama.hiqeo.core.network.dto.MuteDto
import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset

/** Konvensi server dan Flutter (`chat_mute_service.dart`) untuk "bisu selamanya". */
val MUTE_FOREVER: Instant = Instant.parse("9999-12-31T23:59:59Z")

fun muteKey(roomType: String, roomId: String): String = "${roomType.trim().lowercase()}:${roomId.trim().lowercase()}"

fun isMuted(until: Instant?, now: Instant): Boolean = until != null && until.isAfter(now)

fun isMutedForever(until: Instant?): Boolean = until != null && until.atOffset(ZoneOffset.UTC).year >= 9999

/** Empat pilihan `chat_mute_sheet.dart`. */
enum class MuteChoice(val label: String) { Off("Mati"), OneDay("1 hari"), OneWeek("1 minggu"), Forever("Selamanya") }

fun muteChoice(until: Instant?, now: Instant): MuteChoice = when {
    !isMuted(until, now) -> MuteChoice.Off
    isMutedForever(until) -> MuteChoice.Forever
    Duration.between(now, until).toHours() > 36 -> MuteChoice.OneWeek
    else -> MuteChoice.OneDay
}

fun muteUntil(choice: MuteChoice, now: Instant): Instant? = when (choice) {
    MuteChoice.Off -> null
    MuteChoice.OneDay -> now.plus(Duration.ofDays(1))
    MuteChoice.OneWeek -> now.plus(Duration.ofDays(7))
    MuteChoice.Forever -> MUTE_FOREVER
}

/** Port `chatMuteStatusShortLabel`: kosong bila notifikasi aktif. */
fun muteStatusLabel(until: Instant?, now: Instant): String {
    if (!isMuted(until, now)) return ""
    if (isMutedForever(until)) return "Selamanya"
    val left = Duration.between(now, until)
    return when {
        left.toDays() >= 1 -> "${left.toDays()} hari lagi"
        left.toHours() >= 1 -> "${left.toHours()} jam lagi"
        else -> "Aktif sementara"
    }
}

/** `until == null` dengan `pending` berarti unmute yang belum sampai server. */
data class MuteEntry(val until: Instant?, val pending: Boolean = false)

/**
 * Port `ChatMuteService.refreshFromServer`: baris server dengan `muted_until` null berarti selamanya, mute yang sudah
 * lewat dibuang, dan entri lokal yang masih pending (aksi offline) tidak ditimpa server.
 */
fun mergeServerMutes(rows: List<MuteDto>, local: Map<String, MuteEntry>, now: Instant): Map<String, MuteEntry> {
    val next = HashMap<String, MuteEntry>()
    for (row in rows) {
        if (!row.isMuted || row.roomType.isBlank() || row.roomId.isBlank()) continue
        val until = parseServerInstant(row.mutedUntil) ?: MUTE_FOREVER
        if (isMuted(until, now)) next[muteKey(row.roomType, row.roomId)] = MuteEntry(until)
    }
    // Entri pending tetap disimpan (termasuk unmute, until null) supaya dikirim ulang pada refresh berikutnya.
    for ((key, entry) in local) if (entry.pending) next[key] = entry
    return next
}
