package id.nama.hiqeo.feature.safety.domain

import java.net.URLEncoder
import java.util.Locale
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.random.Random

// Port dari sos_action_service.dart, safe_url_launcher.dart, sos_offline_queue_service.dart, dan nearby_sos_modal_overlay.dart.

const val EMERGENCY_NUMBER_NATIONAL = "112"
const val EMERGENCY_NUMBER_BASARNAS = "115"

/** Fix GPS untuk SOS: hanya koordinat valid dengan akurasi ≤ 1.500 m (backend menolak lebih buruk). */
data class SosFix(val lat: Double, val lon: Double, val accuracyM: Double? = null, val altitudeM: Double? = null)

/** Satu pulsa Morse; [on] = senter menyala. */
data class MorseStep(val on: Boolean, val durationMs: Long)

/** Pola ITU Morse SOS `· · · — — — · · ·` lalu jeda sebelum berulang (sama dengan kSosMorsePattern). */
val SOS_MORSE_PATTERN: List<MorseStep> = buildList {
    fun letter(onMs: Long, gapAfterMs: Long) {
        repeat(3) { i ->
            add(MorseStep(true, onMs))
            add(MorseStep(false, if (i < 2) 200 else gapAfterMs))
        }
    }
    letter(200, 450)
    letter(600, 450)
    letter(200, 1200)
}

/** `tel:` aman untuk `Intent.ACTION_DIAL` (tanpa izin CALL_PHONE). */
fun buildEmergencyCallUri(number: String): String = "tel:" + number.replace(Regex("[^0-9+]"), "")

private fun fixed5(value: Double) = String.format(Locale.ROOT, "%.5f", value)

/** Sama dengan `Uri.encodeComponent` Dart: spasi menjadi `%20`, bukan `+`. */
fun encodeUriComponent(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20")

fun formatSosEmergencyMessage(senderName: String, fix: SosFix?, mountainName: String?, batteryPercent: Int?, category: SosCategory): String {
    val mountain = mountainName?.trim()?.takeIf { it.isNotEmpty() } ?: "Lokasi saat ini"
    val coords = fix?.let { "${fixed5(it.lat)}, ${fixed5(it.lon)} (https://maps.google.com/?q=${fixed5(it.lat)},${fixed5(it.lon)})" }
        ?: "Koordinat GPS belum tersedia"
    val elevation = fix?.altitudeM?.let { "${it.roundToInt()} mdpl" } ?: "Tidak diketahui"
    val battery = batteryPercent?.let { "$it%" } ?: "Tidak diketahui"
    return "DARURAT SOS HIQEO\n" +
        "Pendaki: $senderName\n" +
        "Gunung: $mountain\n" +
        "Koordinat: $coords\n" +
        "Elevasi: $elevation\n" +
        "Baterai: $battery\n" +
        "Kategori: ${category.label}"
}

/** Teks ringkas untuk "Salin Koordinat" (radio HT, telepon, SMS). */
fun formatSosCoordinatesForCopy(fix: SosFix?, mountainName: String? = null): String {
    fix ?: return "Koordinat GPS belum tersedia"
    val lat = fixed5(fix.lat)
    val lon = fixed5(fix.lon)
    val parts = mutableListOf("$lat, $lon")
    fix.altitudeM?.let { parts += "${it.roundToInt()} mdpl" }
    mountainName?.trim()?.takeIf { it.isNotEmpty() }?.let { parts += it }
    parts += "https://maps.google.com/?q=$lat,$lon"
    return parts.joinToString(" | ")
}

/** `sms:` berisi semua nomor valid dan isi ter-encode persen, tanpa izin SEND_SMS. */
fun buildEmergencySmsUri(phones: List<String>, body: String): String {
    val pattern = Regex("^\\+?[0-9]{6,16}$")
    val recipients = phones.map(String::trim).filter(pattern::matches).joinToString(",")
    return "sms:$recipients?body=${encodeUriComponent(body)}"
}

/** `whatsapp://send`, atau `https://wa.me/` bila [webFallback]. Null bila nomor tidak 8–15 digit. */
fun buildWhatsappUri(phoneE164: String, message: String, webFallback: Boolean = false): String? {
    val digits = phoneE164.replace(Regex("[^0-9]"), "")
    if (!Regex("^[0-9]{8,15}$").matches(digits)) return null
    val text = encodeUriComponent(message)
    return if (webFallback) "https://wa.me/$digits?text=$text" else "whatsapp://send?phone=$digits&text=$text"
}

fun formatNearbySosDistance(meters: Double): String {
    if (!meters.isFinite() || meters < 0) return "Di sekitar Anda"
    if (meters < 1000) return "${meters.roundToInt()} m"
    return String.format(Locale.ROOT, "%.1f", meters / 1000).replace('.', ',') + " km"
}

/** Backoff antrean SOS Flutter: `min(300, 5·2^min(n,5) + jitter 0..3)` detik. */
fun sosRetryDelaySeconds(failures: Int, random: Random = Random.Default): Long =
    min(300L, 5L * (1L shl failures.coerceIn(0, 5)) + random.nextInt(4))

/** Batas pesan yang disimpan/dikirim, sama dengan Flutter (backend menerima ≤ 500). */
const val SOS_MESSAGE_MAX = 240

/** Hasil aktivasi untuk tangga status di layar SOS. */
data class SosOutcome(
    val tracker: SosStatusTracker = SosStatusTracker().mark(SosDeliveryStage.SavedLocally),
    val signedIn: Boolean = false,
    val queued: Boolean = false,
    val rejectedMessage: String? = null,
    /** WhatsApp/SMS benar-benar terbuka dengan pesan darurat; bukan bukti pesan terkirim. */
    val messagingOpened: Boolean = false,
)

/** Server menerima aktivasi: hitungan dari respons `/v1/sos/activate` menentukan klaim yang boleh tampil. */
fun SosOutcome.withServerResult(nearbyCount: Int, emergencyContactsNotified: Int): SosOutcome {
    var t = tracker.mark(SosDeliveryStage.ForwardedToServer)
    if (nearbyCount > 0) t = t.mark(SosDeliveryStage.SentToPeers, peers = nearbyCount)
    if (emergencyContactsNotified > 0) t = t.mark(SosDeliveryStage.DeliveredToEmergencyContact)
    return copy(tracker = t, queued = false, rejectedMessage = null)
}

data class SosStatusBanner(val keyId: String, val text: String, val isWarning: Boolean = false)

/** Hanya kondisi yang benar-benar tercapai yang ditampilkan (aturan status jujur). */
fun buildSosStatusBanners(outcome: SosOutcome?): List<SosStatusBanner> {
    outcome ?: return emptyList()
    val t = outcome.tracker
    return buildList {
        if (t.reached(SosDeliveryStage.SavedLocally)) add(SosStatusBanner("sos-status-saved", "SOS tersimpan di perangkat"))
        if (t.reached(SosDeliveryStage.ForwardedToServer)) add(SosStatusBanner("sos-status-server", "SOS diterima server Hiqeo"))
        if (t.peerCount > 0) add(SosStatusBanner("sos-status-nearby", "SOS dikirim ke ${t.peerCount} pendaki sekitar (radius 5 km)"))
        if (t.mayClaimDeliveredToContact) add(SosStatusBanner("sos-status-contacts", "SOS diteruskan ke kontak darurat akun Hiqeo"))
        if (outcome.messagingOpened) add(SosStatusBanner("sos-status-messaging", "Pesan darurat dibuka di WhatsApp/SMS. Pastikan sudah terkirim."))
        if (outcome.queued) {
            add(SosStatusBanner("sos-status-offline-queue", "Sedang offline · Sinyal masuk antrean kirim otomatis saat sinyal kembali", isWarning = true))
        }
        outcome.rejectedMessage?.let { add(SosStatusBanner("sos-status-rejected", "SOS gagal diterima server: $it", isWarning = true)) }
        if (!outcome.signedIn) {
            add(SosStatusBanner("sos-status-guest", "Mode tamu: SOS tidak dikirim ke server. Pakai telepon 112/115 atau SMS.", isWarning = true))
        }
    }
}
