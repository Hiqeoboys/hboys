package id.nama.hiqeo.core.plus

import id.nama.hiqeo.core.network.dto.PlusConfigDto
import id.nama.hiqeo.core.network.dto.PlusPlanDto
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Paket Plus untuk Paywall. [priceIdr] null berarti harga belum bisa dimuat (fallback offline). */
data class PlusPlan(val id: String, val title: String, val priceIdr: Long?, val durationDays: Int?) {
    val priceLabel: String get() = priceIdr?.let(::formatRupiah) ?: "Harga dimuat saat online"

    val periodLabel: String
        get() = when (durationDays) {
            null -> "seumur hidup"
            365 -> "/ tahun"
            30 -> "/ bulan"
            else -> "$durationDays hari"
        }
}

/**
 * Dipakai bila `/v1/plus/config` gagal dan cache kosong. ID dan judul sama dengan `DEFAULT_PLUS_CONFIG` server; harga
 * sengaja tidak ditanam supaya UI tidak pernah menampilkan harga yang bisa berbeda dari server.
 */
val FALLBACK_PLUS_PLANS = listOf(
    PlusPlan("starter", "Tiket Sekali Naik", null, 3),
    PlusPlan("alam_monthly", "Hiqeo Alam Bulanan", null, 30),
    PlusPlan("student_alam", "Pelajar & Mahasiswa", null, 365),
    PlusPlan("annual", "Hiqeo Plus Tahunan", null, 365),
)

/** Entri rusak (id/judul kosong, harga negatif, durasi ≤ 0, ID ganda) dilewati, bukan menggagalkan semua. */
fun parsePlusPlans(payload: JsonElement, json: Json): List<PlusPlan> {
    val config = try {
        json.decodeFromJsonElement(PlusConfigDto.serializer(), payload)
    } catch (_: SerializationException) {
        return emptyList()
    } catch (_: IllegalArgumentException) {
        return emptyList()
    }
    val seen = mutableSetOf<String>()
    return config.plans.mapNotNull { raw ->
        val dto = try {
            json.decodeFromJsonElement(PlusPlanDto.serializer(), raw)
        } catch (_: SerializationException) {
            return@mapNotNull null
        } catch (_: IllegalArgumentException) {
            return@mapNotNull null
        }
        val valid = dto.id.isNotBlank() && dto.title.isNotBlank() && dto.priceIdr >= 0 && (dto.durationDays == null || dto.durationDays > 0)
        if (!valid || !seen.add(dto.id)) null else PlusPlan(dto.id.trim(), dto.title.trim(), dto.priceIdr, dto.durationDays)
    }
}

/** 7900 -> "Rp7.900" (port formatRupiah Flutter). */
fun formatRupiah(amount: Long): String {
    val digits = kotlin.math.abs(amount).toString()
    val grouped = digits.reversed().chunked(3).joinToString(".").reversed()
    return if (amount < 0) "-Rp$grouped" else "Rp$grouped"
}
