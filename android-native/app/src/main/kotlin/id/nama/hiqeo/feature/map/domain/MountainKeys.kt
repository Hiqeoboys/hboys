package id.nama.hiqeo.feature.map.domain

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.StandardCharsets

// Port dari MountainPackData.canonicalMountainKey + _safeDecodeUri (mountain_pack_data.dart) dan slugifyTrailToken
// (gpx_trail_parser.dart).

private val PERCENT_RUN = Regex("(?:%[0-9A-Fa-f]{2})+")
private val PUNCTUATION = Regex("[-_—–.,/]+")
private val SPACES = Regex("\\s+")
private val MOUNTAIN_PREFIX = Regex("^(?:gunung|gn|mt)\\s+")
private val NON_SLUG = Regex("[^a-z0-9]+")
private val EDGE_UNDERSCORES = Regex("^_+|_+$")

/** Urutan `%XX` didekode sebagai UTF-8; urutan yang bukan UTF-8 sah dibiarkan apa adanya (sama dengan Dart). */
private fun safeDecodeUri(raw: String): String {
    if (!raw.contains('%')) return raw
    return PERCENT_RUN.replace(raw) { match ->
        val bytes = match.value.chunked(3).map { it.substring(1).toInt(16).toByte() }.toByteArray()
        try {
            StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: CharacterCodingException) {
            match.value
        }
    }
}

fun slugifyTrailToken(value: String, fallback: String = "jalur"): String =
    value.lowercase().replace(NON_SLUG, "_").replace(EDGE_UNDERSCORES, "").ifEmpty { fallback }

/** Kunci anti-duplikasi nama gunung: abaikan kapitalisasi, tanda baca, dan awalan "Gunung ", "Gn. ", "Mt. ". */
fun canonicalMountainKey(raw: String): String {
    var s = safeDecodeUri(raw).lowercase().replace(PUNCTUATION, " ").replace(SPACES, " ").trim()
    while (MOUNTAIN_PREFIX.containsMatchIn(s)) s = s.replaceFirst(MOUNTAIN_PREFIX, "").trim()
    return slugifyTrailToken(s, fallback = "gunung")
}
