package id.nama.hiqeo.feature.map.offline

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.data.AccountPrefs
import javax.inject.Inject
import javax.inject.Singleton

/** [blockerKey]: downloadKey yang memegang slot gratis (atau unduhan lain yang sedang memakai slot). */
data class OfflineMapGate(val allowed: Boolean, val blockerKey: String? = null)

/** Keputusan murni beserta isi slot sesudahnya (null = slot kosong). */
internal data class SlotDecision(val gate: OfflineMapGate, val slot: String?)

/**
 * Port 1:1 `OfflineMapAccessGuard.evaluateOpen` Flutter. Slot yang petanya sudah tidak terunduh dilepas, jadi menghapus
 * peta pemegang slot selalu membebaskan slot untuk gunung lain.
 */
internal fun evaluateOfflineOpen(hasPlus: Boolean, slot: String?, downloaded: Set<String>, target: String): SlotDecision {
    if (hasPlus) return SlotDecision(OfflineMapGate(true), slot)
    val held = slot?.takeIf { it in downloaded }
    return when (held) {
        null -> SlotDecision(OfflineMapGate(true), target) // ketukan pertama mengklaim slot
        target -> SlotDecision(OfflineMapGate(true), held)
        else -> SlotDecision(OfflineMapGate(false, held), held)
    }
}

/** Port 1:1 `evaluateDownload` Flutter. Unduhan tidak mengklaim slot; [occupied] = terunduh + sedang diunduh. */
internal fun evaluateOfflineDownload(hasPlus: Boolean, slot: String?, occupied: Set<String>, target: String): SlotDecision {
    if (hasPlus) return SlotDecision(OfflineMapGate(true), slot)
    val held = slot?.takeIf { it in occupied }
    if (held != null && held != target) return SlotDecision(OfflineMapGate(false, held), held)
    val other = occupied.firstOrNull { it != target }
    if (other != null) return SlotDecision(OfflineMapGate(false, held ?: other), held)
    return SlotDecision(OfflineMapGate(true), held)
}

/**
 * Gerbang peta offline: Plus (termasuk masa tenggang) tanpa batas, gratis dan tamu satu slot per identitas
 * (`user_<id>` atau `guest`). Tamu tidak pernah dianggap Plus, sama seperti Flutter. Berkas peta tidak pernah dihapus
 * di sini; slot direset saat akun berganti ([AccountPrefs.clearOfflineSlots]).
 */
@Singleton
class PlusOfflineMapGuard @Inject constructor(
    private val plus: PlusRepository,
    private val tokenStore: TokenStore,
    private val prefs: AccountPrefs,
) : OfflineMapAccessGuard {
    private fun scope(): String = tokenStore.current()?.user?.id?.let { "user_$it" } ?: "guest"

    // refresh(), bukan access.value: masa aktif atau tenggang bisa habis selagi aplikasi terbuka.
    private suspend fun hasPlus(): Boolean = tokenStore.current()?.user != null && plus.refresh().hasPlus

    suspend fun evaluateOpen(target: String, downloaded: Set<String>): OfflineMapGate =
        apply(evaluateOfflineOpen(hasPlus(), prefs.offlineSlot(scope()), downloaded, target))

    suspend fun evaluateDownload(target: String, occupied: Set<String>): OfflineMapGate =
        apply(evaluateOfflineDownload(hasPlus(), prefs.offlineSlot(scope()), occupied, target))

    /** Peta yang sedang memegang slot gratis, tanpa mengklaim atau melepas slot; null bila tidak ada batas. */
    suspend fun slotHolder(downloaded: Set<String>): String? = if (hasPlus()) null else prefs.offlineSlot(scope())?.takeIf { it in downloaded }

    override suspend fun canDownload(downloadKey: String, occupiedKeys: Set<String>): Boolean =
        evaluateDownload(downloadKey, occupiedKeys).allowed

    private suspend fun apply(decision: SlotDecision): OfflineMapGate {
        val scope = scope()
        val stored = prefs.offlineSlot(scope)
        if (decision.slot != stored) {
            if (decision.slot == null) prefs.clearOfflineSlot(scope) else prefs.setOfflineSlot(scope, decision.slot)
        }
        return decision.gate
    }
}
