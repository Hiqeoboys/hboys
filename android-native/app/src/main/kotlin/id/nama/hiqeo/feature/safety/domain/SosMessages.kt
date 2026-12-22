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

/** Derajat dengan 5 desimal (ketelitian sekitar 1 m). */
internal fun fixed5(value: Double) = String.format(Locale.ROOT, "%.5f", value)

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

/** `whatsapp://send`. Null bila nomor tidak 8–15 digit. */
fun buildWhatsappUri(phoneE164: String, message: String): String? {
    val digits = phoneE164.replace(Regex("[^0-9]"), "")
    if (!Regex("^[0-9]{8,15}$").matches(digits)) return null
    val text = encodeUriComponent(message)
    return "whatsapp://send?phone=$digits&text=$text"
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

/**
 * Ringkasan pengiriman untuk pil, judul, dan pesan di layar SOS. Klaim "terkirim" hanya untuk SOS yang sudah diterima server.
 */
enum class SosDelivery(val pill: String, val title: String, val body: String) {
    Sending("Mengirim", "Mengirim SOS…", "Tetap di tempat aman. Biarkan layar ini terbuka."),
    NoLocation("Belum terkirim", "SOS belum terkirim", "GPS belum didapat. Telepon 112/115, lalu coba lagi di tempat terbuka."),
    Sent("Terkirim", "SOS terkirim", "Tetap di tempat aman bila memungkinkan dan hemat baterai."),
    Queued("Antre", "Menunggu sinyal", "Masuk antrean, terkirim otomatis saat sinyal kembali. Coba telepon 112/115."),
    Rejected("Gagal", "SOS ditolak server", "Telepon 112/115 atau kirim SMS darurat sekarang."),
    Guest("Tidak terkirim", "SOS hanya di HP ini", "Mode tamu tidak mengirim ke server. Telepon 112/115 atau kirim SMS."),

    /** SOS dari pembukaan sebelumnya yang tidak lagi antre: server menerima atau menolak, tetapi hasilnya tidak disimpan. */
    Unknown("Aktif", "SOS masih aktif", "Hasil kirim sebelumnya tidak tercatat. Telepon 112/115 bila masih darurat."),
}

/** [outcome] null berarti SOS belum tersimpan (menunggu atau gagal mendapat GPS). */
fun sosDelivery(outcome: SosOutcome?, sending: Boolean): SosDelivery = when {
    outcome == null -> if (sending) SosDelivery.Sending else SosDelivery.NoLocation
    outcome.tracker.reached(SosDeliveryStage.ForwardedToServer) -> SosDelivery.Sent
    outcome.rejectedMessage != null -> SosDelivery.Rejected
    !outcome.signedIn -> SosDelivery.Guest
    outcome.queued -> SosDelivery.Queued
    sending -> SosDelivery.Sending
    else -> SosDelivery.Unknown
}

enum class SosStepState { Done, Waiting, Problem, Skipped }

data class SosDeliveryStep(val title: String, val detail: String, val state: SosStepState)

/**
 * Tangga status: selalu empat baris yang sama, jadi isi layar tidak bergeser saat status berubah. Hanya tahap yang
 * benar-benar tercapai yang ditandai [SosStepState.Done] (aturan status jujur).
 */
fun sosDeliverySteps(outcome: SosOutcome?, sending: Boolean): List<SosDeliveryStep> {
    val delivery = sosDelivery(outcome, sending)
    val peers = outcome?.tracker?.peerCount ?: 0
    val accountContact = outcome?.tracker?.mayClaimDeliveredToContact == true
    val messaging = outcome?.messagingOpened == true
    fun step(title: String, state: SosStepState, detail: String) = SosDeliveryStep(title, detail, state)
    return listOf(
        when {
            outcome != null -> step("HP ini", SosStepState.Done, "SOS tersimpan.")
            sending -> step("HP ini", SosStepState.Waiting, "Mencari lokasi GPS…")
            else -> step("HP ini", SosStepState.Problem, "Belum tersimpan karena lokasi GPS belum didapat.")
        },
        when (delivery) {
            SosDelivery.Sent -> step("Server Hiqeo", SosStepState.Done, "SOS diterima.")
            SosDelivery.Sending -> step("Server Hiqeo", SosStepState.Waiting, "Menunggu jawaban server…")
            SosDelivery.Queued -> step("Server Hiqeo", SosStepState.Problem, "Offline. Dikirim otomatis saat sinyal kembali.")
            SosDelivery.Rejected -> step("Server Hiqeo", SosStepState.Problem, "Ditolak: ${outcome?.rejectedMessage}")
            SosDelivery.Guest -> step("Server Hiqeo", SosStepState.Skipped, "Tidak dikirim karena belum masuk akun.")
            SosDelivery.NoLocation -> step("Server Hiqeo", SosStepState.Skipped, "Belum dikirim.")
            SosDelivery.Unknown -> step("Server Hiqeo", SosStepState.Skipped, "Hasil kirim sebelumnya tidak tercatat.")
        },
        when {
            peers > 0 -> step("Pendaki sekitar", SosStepState.Done, "$peers pendaki dalam radius 5 km diberi tahu.")
            delivery == SosDelivery.Sent -> step("Pendaki sekitar", SosStepState.Skipped, "Belum ada pendaki dalam radius 5 km yang menerima.")
            delivery == SosDelivery.Sending || delivery == SosDelivery.Queued -> step("Pendaki sekitar", SosStepState.Waiting, "Menunggu server.")
            delivery == SosDelivery.Unknown -> step("Pendaki sekitar", SosStepState.Skipped, "Tidak tercatat.")
            else -> step("Pendaki sekitar", SosStepState.Skipped, "Tidak diberi tahu.")
        },
        when {
            accountContact && messaging -> step("Kontak darurat", SosStepState.Done, "Akun Hiqeo diberi tahu. Pastikan pesan WhatsApp/SMS juga terkirim.")
            accountContact -> step("Kontak darurat", SosStepState.Done, "Akun Hiqeo kontak daruratmu diberi tahu.")
            // Terbukanya aplikasi pesan bukan bukti pesan terkirim.
            messaging -> step("Kontak darurat", SosStepState.Waiting, "Pesan dibuka di WhatsApp/SMS. Pastikan sudah terkirim.")
            else -> step("Kontak darurat", SosStepState.Skipped, "Belum dihubungi. Kirim SMS atau WhatsApp.")
        },
    )
}
