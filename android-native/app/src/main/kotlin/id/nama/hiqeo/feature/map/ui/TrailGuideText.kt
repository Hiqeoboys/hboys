package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.network.dto.TrailGuideDto
import java.net.URI
import java.net.URISyntaxException
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

// Port logika tampil mountain_trail_guide_card.dart dan mountain_trail_guide.dart (murni, tanpa Compose).

/** "Rp25000" menjadi "Rp 25.000", "Rp. 20,000-35,000" menjadi "Rp 20.000 - 35.000"; "Rp 1,5 jt" dibiarkan. */
internal fun normalizeHtmEstimate(raw: String): String {
    val text = raw.trim()
        .replace(Regex("\\s+"), " ")
        .replace(Regex("\\.{2,}"), ".")
        .replace(Regex("\\b[rR][pP]\\.?\\s*(?=\\d)"), "Rp ")
        .replace(Regex("\\s*[\u2013\u2014]\\s*"), " - ")
        .replace(Regex("(\\d)\\s*-\\s*(\\d)"), "$1 - $2")
    return Regex("\\d+(?:[.,]\\d+)*").replace(text) { match ->
        val token = match.value
        if (SHORT_DECIMAL.matches(token) && MULTIPLIER_AHEAD.containsMatchIn(text.substring(match.range.last + 1))) return@replace token
        val digits = (if (TRAILING_CENTS.matches(token)) token.dropLast(3) else token).filter(Char::isDigit)
        digits.toIntOrNull()?.let(::groupDigits) ?: token
    }
}

private val SHORT_DECIMAL = Regex("\\d{1,3}[.,]\\d{1,2}")
private val TRAILING_CENTS = Regex("\\d{1,3}(?:\\.\\d{3})+,00")
private val MULTIPLIER_AHEAD = Regex("^\\s*(?:jt|juta|miliar|milyar|ribu|rb)\\b", RegexOption.IGNORE_CASE)

/** 1 sampai 4 batang sinyal. Tanpa tingkat dari server, dipakai total tanjakan. */
internal fun difficultyBars(guide: TrailGuideDto?, gainM: Double): Int = when {
    guide?.difficultyLevel == "pemula" -> 1
    guide?.difficultyLevel == "menengah" -> if (gainM >= 1100) 3 else 2
    guide?.difficultyLevel == "mahir" -> 4
    guide?.beginnerFriendly == true -> 1
    gainM >= 1400 -> 4
    gainM >= 900 -> 3
    gainM >= 450 -> 2
    else -> 1
}

internal fun difficultyLabel(bars: Int): String = listOf("Pemula", "Menengah", "Menengah+", "Mahir")[bars - 1]

internal fun guidePolicyLabel(policy: String?): String? = when (policy) {
    "mandatory" -> "Wajib Guide"
    "recommended" -> "Disarankan"
    "optional" -> "Opsional"
    else -> null
}

internal fun ticketLabel(bookingType: String?): String? = when (bookingType) {
    "online" -> "Online"
    "onsite" -> "Di Lokasi"
    "both" -> "Online & Lokasi"
    else -> null
}

/** Daftar pos selalu diawali titik mulai; jalur tanpa nama pos menjadi Basecamp dan Puncak. */
internal fun trailStops(names: List<String>): List<String> = when {
    names.isEmpty() -> listOf("Basecamp", "Puncak")
    isTrailhead(names.first()) -> names
    else -> listOf("Basecamp") + names
}

private fun isTrailhead(name: String) = listOf("basecamp", "gerbang", "pintu").any { it in name.lowercase() }

internal enum class StopKind { Start, Post, Summit }

/** "Puncak Bayangan" bukan puncak, jadi tetap pos biasa kecuali memang titik terakhir. */
internal fun stopKind(name: String, first: Boolean, last: Boolean): StopKind {
    val lower = name.lowercase()
    return when {
        first || isTrailhead(name) -> StopKind.Start
        last || ("bayangan" !in lower && listOf("puncak", "summit", "kawah").any { it in lower }) -> StopKind.Summit
        else -> StopKind.Post
    }
}

/**
 * Pos ditandai punya air dari namanya atau dari [waterSourceInfo]. Kalimat yang menyangkal ("tidak ada air di pos 3") dan
 * kata umum seperti "shelter" diabaikan: penanda air yang keliru berbahaya bagi pendaki.
 */
internal fun stopHasWater(name: String, waterSourceInfo: String?): Boolean {
    val lower = name.lowercase()
    if (WATER_NAME.containsMatchIn(lower)) return true
    val info = waterSourceInfo.orEmpty().lowercase().split('.', ';', '\n').filterNot { WATER_DENIED.containsMatchIn(it) }.joinToString("\n")
    if (info.isBlank()) return false
    val post = Regex("pos\\s*(\\d+)").find(lower)?.groupValues?.get(1)
    if (post != null && Regex("pos\\s*$post\\b").containsMatchIn(info)) return true
    return lower.split(Regex("[\\s/,-]+")).any { it.length >= 4 && it !in GENERIC_STOP_WORDS && it in info }
}

private val WATER_NAME = Regex("\\b(?:air|sumber|sungai|kali|sendang|danau|ranu|telaga|curug)\\b|cibereum|kalimati|kandang badak|segara")
private val WATER_DENIED = Regex("\\b(?:tidak|tanpa|belum|bukan|kering|habis)\\b")
private val GENERIC_STOP_WORDS = setOf("basecamp", "puncak", "shelter", "camp", "area", "bayangan", "jalur", "hutan", "sabana", "savana", "gerbang", "pintu", "batas", "sumber")

internal fun bookingLabel(raw: String?): String {
    val label = raw?.trim().orEmpty()
    return when {
        label.isEmpty() -> "Booking Online Resmi"
        label.startsWith("booking", ignoreCase = true) -> label
        else -> "Booking Online $label"
    }
}

/** Tautan booking dari server hanya dibuka bila https dengan host dan tanpa userinfo (`https://bank.id@evil.example`). */
internal fun safeBookingUrl(raw: String?): String? = try {
    raw?.trim()?.let(::URI)?.takeIf { it.scheme.equals("https", ignoreCase = true) && !it.host.isNullOrEmpty() && it.rawUserInfo == null }?.toString()
} catch (_: URISyntaxException) {
    null
}

/** "Desember 2026", atau null bila [iso] kosong atau rusak. */
internal fun verifiedMonthYear(iso: String?, zone: ZoneId = ZoneId.systemDefault()): String? = try {
    iso?.let { OffsetDateTime.parse(it).atZoneSameInstant(zone).format(MONTH_YEAR) }
} catch (_: DateTimeParseException) {
    null
}

private val MONTH_YEAR = DateTimeFormatter.ofPattern("MMMM yyyy", Locale.forLanguageTag("id-ID"))

/** Kondisi dan peluang hujan dalam satu baris; kata "Hujan" tidak diulang. */
internal fun rainSummary(condition: String, percent: Int): String =
    if (condition.startsWith("Hujan")) "$condition · $percent%" else "$condition · Hujan $percent%"
