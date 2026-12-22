package id.nama.hiqeo.feature.auth

import id.nama.hiqeo.core.network.dto.ProfileDto
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException

/**
 * Port 1:1 `app/lib/features/auth/domain/username_policy.dart` untuk umpan balik langsung.
 * Penegakan sebenarnya (regex dan `blocked_terms`) tetap di backend.
 */
object UsernamePolicy {
    const val MIN_LENGTH = 3
    const val MAX_LENGTH = 20
    const val OFFICIAL_ACCOUNT_EMAIL = "hiqeoofficial@gmail.com"
    const val OFFICIAL_USERNAME = "hiqeo"
    const val COOLDOWN_DAYS = 7

    private val allowedChars = Regex("^[a-z0-9_.]+$")
    private val uppercaseChars = Regex("[A-Z]")
    private val whitespaceChars = Regex("\\s")
    private val edgePunctuation = Regex("^[._]|[._]$")

    val reservedWords = setOf(
        "admin", "administrator", "hiqeo", "hiqeo_id", "hiqeo.id", "hiqeo_official", "timhiqeo",
        "support", "bantuan", "layanan", "moderator", "mod", "official", "resmi", "staff", "system",
        "sistem", "root", "help", "security", "keamanan", "info", "api", "bot", "owner", "founder",
        "null", "undefined", "test", "testing", "basarnas", "sar", "polisi", "darurat", "sos",
    )

    fun isOfficialEmail(email: String?): Boolean =
        email != null && email.trim().lowercase() == OFFICIAL_ACCOUNT_EMAIL

    fun isOfficialUsername(username: String?): Boolean =
        username != null && username.trim().removePrefix("@").lowercase() == OFFICIAL_USERNAME

    /** Sama dengan fungsi SQL `public.normalize_username`: leetspeak, buang pemisah, ciutkan huruf berulang. */
    fun normalizeForModeration(input: String): String {
        val mapped = buildString {
            for (ch in input.lowercase()) {
                when (ch) {
                    '0' -> append('o')
                    '1' -> append('i')
                    '3' -> append('e')
                    '4', '@' -> append('a')
                    '5', '$' -> append('s')
                    '7' -> append('t')
                    '.', '_', ' ', '-' -> Unit
                    else -> append(ch)
                }
            }
        }
        if (mapped.isEmpty()) return ""
        return buildString {
            append(mapped[0])
            for (i in 1 until mapped.length) if (mapped[i] != mapped[i - 1]) append(mapped[i])
        }
    }

    fun validate(rawInput: String, userEmail: String? = null): UsernameValidation {
        val trimmed = rawInput.trim()
        val candidate = trimmed.removePrefix("@")
        val hasWhitespace = whitespaceChars.containsMatchIn(candidate)
        val hasUppercase = uppercaseChars.containsMatchIn(candidate)
        val value = candidate.lowercase()

        val lengthOk = value.length in MIN_LENGTH..MAX_LENGTH
        val charsOnlyAllowed = candidate.isNotEmpty() && allowedChars.matches(candidate)
        val charsOk = candidate.isNotEmpty() && !hasWhitespace && !hasUppercase && charsOnlyAllowed
        val dotAtEdge = value.startsWith('.') || value.endsWith('.')
        val underscoreAtEdge = value.startsWith('_') || value.endsWith('_')
        val edgesOk = value.isNotEmpty() && !edgePunctuation.containsMatchIn(value)
        val noDoubleDot = !value.contains("..")

        val official = isOfficialEmail(userEmail)
        val whitelistedOfficial = official && value == OFFICIAL_USERNAME
        val normalizedMod = normalizeForModeration(value)
        val isReserved = !whitelistedOfficial &&
            (value in reservedWords || normalizedMod in reservedWords ||
                (!official && (value.contains("hiqeo") || normalizedMod.contains("hiqeo"))))

        val error = when {
            candidate.isEmpty() -> "Username wajib diisi."
            hasWhitespace -> "Username tidak boleh mengandung spasi."
            hasUppercase -> "Gunakan huruf kecil saja (a-z)."
            !charsOnlyAllowed -> "Hanya boleh huruf kecil, angka, titik (.), atau garis bawah (_)."
            dotAtEdge || !noDoubleDot -> "Tidak boleh diawali/diakhiri titik atau memakai titik beruntun."
            underscoreAtEdge -> "Tidak boleh diawali atau diakhiri garis bawah (_)."
            value.length < MIN_LENGTH -> "Username minimal 3 karakter."
            value.length > MAX_LENGTH -> "Username maksimal 20 karakter."
            isReserved -> "Username ini tidak diperbolehkan. Pilih yang lain."
            else -> null
        }
        return UsernameValidation(value, lengthOk, charsOk, edgesOk, noDoubleDot, isReserved, error)
    }

    /**
     * Sisa hari sebelum username bisa diganti lagi; 0 = boleh sekarang (belum pernah diganti, lewat 7 hari, atau username
     * lama melanggar aturan sehingga boleh langsung diperbaiki). [changedAt] = `username_changed_at` server.
     */
    fun cooldownDaysLeft(username: String?, changedAt: String?, now: Instant = Instant.now()): Int {
        val changed = try {
            OffsetDateTime.parse(changedAt ?: return 0).toInstant()
        } catch (_: DateTimeParseException) {
            return 0
        }
        if (username != null && !validate(username).isValid) return 0
        val left = Duration.ofDays(COOLDOWN_DAYS.toLong()) - Duration.between(changed, now)
        if (left.isNegative || left.isZero) return 0
        return ((left.seconds + 86_399) / 86_400).toInt().coerceIn(1, COOLDOWN_DAYS)
    }

    /** Hanya akun resmi terverifikasi yang boleh memakai nama tampilan "Hiqeo Official". */
    fun validateDisplayName(rawInput: String, userEmail: String? = null): String? {
        val trimmed = rawInput.trim()
        if (trimmed.isEmpty()) return "Nama akun tidak boleh kosong."
        if (trimmed.length > 40) return "Nama akun maksimal 40 karakter."
        if (!isOfficialEmail(userEmail)) {
            val mod = normalizeForModeration(trimmed)
            if (trimmed.lowercase().contains("hiqeo official") || mod.contains("hiqeofficial") || mod == OFFICIAL_USERNAME) {
                return "Nama tampilan \"Hiqeo Official\" khusus untuk akun resmi Hiqeo."
            }
        }
        return null
    }
}

data class UsernameValidation(
    val normalized: String,
    val lengthOk: Boolean,
    val charsOk: Boolean,
    val edgesOk: Boolean,
    val noDoubleDot: Boolean,
    val isReserved: Boolean,
    val errorMessage: String?,
) {
    val isValid: Boolean get() = lengthOk && charsOk && edgesOk && noDoubleDot && !isReserved
}

/** Centang biru: akun resmi, admin, atau username resmi Hiqeo. */
val ProfileDto.showsOfficialBadge: Boolean
    get() = isOfficial || role.trim().lowercase() == "admin" || UsernamePolicy.isOfficialUsername(username)
