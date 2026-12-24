package id.nama.hiqeo.feature.plus.domain

// Port 1:1 academic_email_validator.dart. Aturannya sama atau lebih ketat dari server (backend/src/services/email.ts),
// yang tetap memeriksa ulang.

enum class AcademicEmailCategory { University, School }

enum class AcademicEmailRejection { InvalidFormat, FreeOrDisposable, BlockedNonStudent, DomainNotAllowed }

sealed interface AcademicEmailCheck {
    val email: String

    data class Valid(override val email: String, val domain: String, val category: AcademicEmailCategory) : AcademicEmailCheck

    /** [suggestDocument]: emailnya tidak akan pernah diterima, jadi tawarkan unggah kartu. */
    data class Invalid(override val email: String, val reason: AcademicEmailRejection, val message: String, val suggestDocument: Boolean = false) : AcademicEmailCheck
}

private val LOCAL_PART = Regex("^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}$")
private val DOMAIN_LABEL = Regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")
private val WHITESPACE = Regex("\\s")

private val NON_STUDENT_LABELS = setOf("guru", "admin", "dinas", "tendik", "pegawai", "staff", "dosen", "alumni", "sd", "smp")

private val FREE_OR_DISPOSABLE = setOf(
    "gmail.com", "googlemail.com", "yahoo.com", "yahoo.co.id", "ymail.com", "outlook.com", "hotmail.com", "live.com", "msn.com",
    "icloud.com", "me.com", "mac.com", "proton.me", "protonmail.com", "aol.com", "zoho.com", "gmx.com", "mail.com", "yandex.com",
    "mailinator.com", "guerrillamail.com", "10minutemail.com", "tempmail.com", "temp-mail.org", "yopmail.com", "sharklasers.com",
    "throwawaymail.com", "trashmail.com", "getnada.com", "dispostable.com", "maildrop.cc", "fakeinbox.com",
)

private val ID_SUFFIXES = listOf(".ac.id", ".edu.id", ".sch.id", ".belajar.id", ".go.id")

private fun String.isOrUnder(root: String) = this == root || endsWith(".$root")

fun checkAcademicEmail(raw: String): AcademicEmailCheck {
    val email = raw.trim().lowercase()
    fun malformed(message: String) = AcademicEmailCheck.Invalid(email, AcademicEmailRejection.InvalidFormat, message)
    if (email.isEmpty() || email.length > 254 || WHITESPACE.containsMatchIn(email)) return malformed("Masukkan alamat email akademik yang valid.")
    val parts = email.split('@')
    if (parts.size != 2) return malformed("Format alamat email tidak valid.")
    val (local, domain) = parts
    if (local.startsWith('.') || local.endsWith('.') || ".." in local || !LOCAL_PART.matches(local) || domain.isEmpty() || domain.length > 253 || ".." in domain) {
        return malformed("Format alamat email tidak valid.")
    }
    val labels = domain.split('.')
    if (labels.size < 2 || labels.any { !DOMAIN_LABEL.matches(it) }) return malformed("Domain email tidak valid.")

    if (FREE_OR_DISPOSABLE.any(domain::isOrUnder)) {
        return AcademicEmailCheck.Invalid(
            email,
            AcademicEmailRejection.FreeOrDisposable,
            "Gunakan email resmi kampus atau sekolah, bukan email pribadi atau sekali pakai. Belum punya? Unggah kartu pelajar.",
            suggestDocument = true,
        )
    }
    val suffix = if (ID_SUFFIXES.any(domain::endsWith)) 2 else 1
    if (labels.dropLast(suffix).any { it in NON_STUDENT_LABELS }) {
        return AcademicEmailCheck.Invalid(
            email,
            AcademicEmailRejection.BlockedNonStudent,
            "Email staf, guru, dinas, alumni, SD, atau SMP tidak bisa diverifikasi otomatis. Unggah KTM atau kartu pelajar.",
            suggestDocument = true,
        )
    }
    val category = when {
        (domain.endsWith(".ac.id") || domain.endsWith(".edu.id")) && labels.size >= 3 || domain.endsWith(".edu") -> AcademicEmailCategory.University
        domain.endsWith(".sch.id") && labels.size >= 3 ||
            listOf("sma.belajar.id", "smk.belajar.id", "siswa.belajar.id").any(domain::isOrUnder) ||
            domain == "madrasah.kemenag.go.id" -> AcademicEmailCategory.School
        else -> return AcademicEmailCheck.Invalid(
            email,
            AcademicEmailRejection.DomainNotAllowed,
            "Domain ini belum didukung. Gunakan email .ac.id, .sch.id, .edu, .edu.id, atau belajar.id, atau unggah kartu pelajar.",
            suggestDocument = true,
        )
    }
    return AcademicEmailCheck.Valid(email, domain, category)
}
