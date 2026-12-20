package id.nama.hiqeo.feature.safety.domain

// Port 1:1 dari phone_validator.dart.

const val MAX_EMERGENCY_CONTACTS = 3

/** Pemilik kontak lokal bila pengguna belum masuk (tamu). */
const val LOCAL_EMERGENCY_CONTACT_OWNER = "local-device"

object IndonesianPhoneValidator {
    private val e164Indonesia = Regex("^\\+62[1-9][0-9]{7,12}$")

    /** `0812-3456-7890`, `62812...`, `+62 812 3456 7890` menjadi `+6281234567890`; null bila tidak valid. */
    fun toE164(raw: String): String? {
        val cleaned = raw.trim().replace(Regex("[\\s\\-().]"), "")
        if (cleaned.isEmpty()) return null
        var normalized = when {
            cleaned.startsWith("+62") -> cleaned
            cleaned.startsWith("62") -> "+$cleaned"
            cleaned.startsWith("0") -> "+62${cleaned.substring(1)}"
            else -> return null
        }
        // +620... = salah tulis 0 setelah kode negara.
        if (normalized.startsWith("+620")) normalized = "+62${normalized.substring(4)}"
        return normalized.takeIf(e164Indonesia::matches)
    }

    fun validateError(raw: String): String? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return "Masukkan nomor telepon."
        if (toE164(trimmed) == null) return "Gunakan nomor Indonesia yang valid (mis. 08123456789 atau +628123456789)."
        return null
    }

    /** `+6281234567890` menjadi `+62 812-••••-7890`. */
    fun mask(phoneE164: String): String {
        val digits = phoneE164.trim()
        if (digits.startsWith("+62") && digits.length >= 10) {
            val rest = digits.substring(3)
            return "+62 ${rest.take(3)}-••••-${rest.takeLast(4)}"
        }
        if (digits.length > 6) return "${digits.take(4)}••••${digits.takeLast(3)}"
        return digits
    }
}
