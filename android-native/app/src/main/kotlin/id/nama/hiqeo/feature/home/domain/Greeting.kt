package id.nama.hiqeo.feature.home.domain

/**
 * Port `greetingForHour` (beranda_page.dart). Sapaan menurut jam lokal perangkat:
 * 18:00–02:59 malam (tidak berganti saat tengah malam), 03:00–10:59 pagi, 11:00–14:59 siang, 15:00–17:59 sore.
 */
fun greetingForHour(hour: Int): String {
    val h = Math.floorMod(hour, 24)
    return when {
        h >= 18 || h < 3 -> "Selamat malam"
        h < 11 -> "Selamat pagi"
        h < 15 -> "Selamat siang"
        else -> "Selamat sore"
    }
}
