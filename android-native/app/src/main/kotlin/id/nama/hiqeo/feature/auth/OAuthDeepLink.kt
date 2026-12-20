package id.nama.hiqeo.feature.auth

import java.net.URI
import java.net.URISyntaxException
import java.net.URLDecoder

/** Backend hanya menerima `redirect_to` berawalan `hiqeo://` atau `id.nama.namaapp://` (milik Flutter). */
const val OAUTH_REDIRECT = "hiqeo://login-callback"

/** Mengambil kode sekali pakai dari `hiqeo://login-callback?code=...`, atau null bila bukan callback OAuth. */
fun oauthCodeFrom(data: String?): String? {
    if (data == null) return null
    val uri = try {
        URI(data)
    } catch (_: URISyntaxException) {
        return null
    }
    if (uri.scheme != "hiqeo" || uri.host != "login-callback") return null
    val code = uri.rawQuery.orEmpty().split('&')
        .map { it.split('=', limit = 2) }
        .firstOrNull { it.size == 2 && it[0] == "code" }
        ?.let { URLDecoder.decode(it[1], "UTF-8") }
    // Backend menolak kode di bawah 10 karakter (`z.string().min(10)`).
    return code?.takeIf { it.length >= 10 }
}
