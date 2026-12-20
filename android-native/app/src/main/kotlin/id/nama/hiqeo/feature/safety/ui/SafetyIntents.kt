package id.nama.hiqeo.feature.safety.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import id.nama.hiqeo.feature.safety.domain.buildEmergencyCallUri
import id.nama.hiqeo.feature.safety.domain.buildEmergencySmsUri
import id.nama.hiqeo.feature.safety.domain.buildWhatsappUri

// Semua aplikasi luar dibuka lewat Intent biasa; false bila tidak ada aplikasi yang bisa menangani.

private fun Context.launch(action: String, uri: String, extras: Intent.() -> Unit = {}): Boolean = try {
    startActivity(Intent(action, Uri.parse(uri)).apply(extras))
    true
} catch (_: ActivityNotFoundException) {
    false
}

/** Membuka dialer dengan nomor terisi; pengguna menekan panggil sendiri (tanpa izin CALL_PHONE). */
fun Context.dialEmergency(number: String) = launch(Intent.ACTION_DIAL, buildEmergencyCallUri(number))

/** Aplikasi WhatsApp dulu, lalu `wa.me` di browser. */
fun Context.openWhatsapp(phoneE164: String, message: String): Boolean =
    buildWhatsappUri(phoneE164, message)?.let { launch(Intent.ACTION_VIEW, it) } == true ||
        buildWhatsappUri(phoneE164, message, webFallback = true)?.let { launch(Intent.ACTION_VIEW, it) } == true

/** `sms:` tanpa izin SEND_SMS; `sms_body` untuk aplikasi SMS yang mengabaikan `?body=`. */
fun Context.openSms(phones: List<String>, message: String) =
    launch(Intent.ACTION_SENDTO, buildEmergencySmsUri(phones, message)) { putExtra("sms_body", message) }

fun Context.openMaps(lat: Double, lon: Double) = launch(Intent.ACTION_VIEW, "https://maps.google.com/?q=$lat,$lon")
