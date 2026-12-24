package id.nama.hiqeo.core.plus

import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.PlusApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.SubscriptionHistoryDto
import id.nama.hiqeo.core.network.dto.SubscriptionHistoryEnvelope
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement

/** Hasil daftar paket: dari server/cache, atau fallback ID server tanpa harga bila keduanya tidak ada. */
data class PlusPlansResult(val plans: List<PlusPlan>, val fromCache: Boolean, val unavailable: Boolean)

/**
 * Sumber status Plus tunggal (port PlusController Flutter, tanpa billing). Dua sumber digabung [mergePlusAccess]:
 * grant akun dari profil di [TokenStore] (sumber kebenaran produksi) dan token Ed25519 tersimpan (opsional).
 * Evaluasi murni lokal, jadi status tetap benar saat offline; jam efektif tidak pernah mundur dari `lastSeen`.
 */
@Singleton
class PlusRepository internal constructor(
    private val tokenStore: TokenStore,
    private val store: EntitlementStore,
    private val plusApi: PlusApi,
    private val cache: OfflineGetCache,
    private val json: Json,
    private val verifier: EntitlementVerifier,
    /** Debug saja: token uji dipertahankan di akun gratis agar gerbang klien bisa diuji. Release mencabutnya seperti Flutter. */
    private val keepTokenOnFreeAccount: Boolean,
    private val clock: () -> Instant,
) {
    @Inject
    constructor(tokenStore: TokenStore, store: EntitlementStore, plusApi: PlusApi, cache: OfflineGetCache, json: Json) : this(
        tokenStore,
        store,
        plusApi,
        cache,
        json,
        // Release: hanya PLUS_PUBLIC_KEY (fallback null). Debug: kunci dev bila PLUS_PUBLIC_KEY kosong.
        EntitlementVerifier(BuildConfig.PLUS_PUBLIC_KEY.ifBlank { PlusDevTools.fallbackPublicKey.orEmpty() }),
        BuildConfig.DEBUG,
        Instant::now,
    )

    private val mutex = Mutex()
    private val mutable = MutableStateFlow(PlusAccess.FREE)
    val access: StateFlow<PlusAccess> = mutable.asStateFlow()

    /** Subjek token yang sah untuk sesi ini: userId, atau `local-device` untuk tamu (sama dengan penerbit dev Flutter). */
    fun currentSubject(): String = tokenStore.current()?.user?.id ?: GUEST_SUBJECT

    /** Hitung ulang dari profil + token + jam. Dipanggil saat sesi/profil berubah dan saat aplikasi kembali ke depan. */
    suspend fun refresh(): PlusAccess = mutex.withLock {
        val lastSeen = store.lastSeen()
        val clockNow = clock()
        val now = if (lastSeen != null && lastSeen.isAfter(clockNow)) lastSeen else clockNow
        val user = tokenStore.current()?.user
        val subject = user?.id ?: GUEST_SUBJECT

        // Sama dengan syncAccountPlus Flutter: token dibuang bila subjeknya lain atau akun yang login bukan Plus (kecuali debug).
        val revokeForFreeAccount = !keepTokenOnFreeAccount && user != null && !user.isPlus
        val payload = store.token()?.let { raw ->
            val parsed = verifier.verify(raw)?.takeIf { it.subject == subject && !revokeForFreeAccount }
            if (parsed == null) store.clearToken()
            parsed
        }
        val account = user?.let { evaluateAccountPlus(it.isPlus, it.plusPlanId, it.plusExpiresAt, now) } ?: PlusAccess.FREE
        val next = mergePlusAccess(account, evaluatePlusAccess(payload, now))
        if (lastSeen == null || now.isAfter(lastSeen)) store.saveLastSeen(now)
        mutable.value = next
        next
    }

    /** Simpan token bila tanda tangan dan subjeknya sah (jalur billing nanti, dan tombol uji debug). */
    suspend fun installToken(token: String): Boolean {
        val payload = verifier.verify(token) ?: return false
        if (payload.subject != currentSubject()) return false
        store.saveToken(token)
        refresh()
        return true
    }

    suspend fun clearToken() {
        store.clearToken()
        refresh()
    }

    suspend fun plans(): PlusPlansResult = try {
        val entry = cache.get(CONFIG_CACHE_KEY) { apiCall(json) { plusApi.config() } }
        val plans = parsePlusPlans(entry.payload, json)
        if (plans.isEmpty()) PlusPlansResult(FALLBACK_PLUS_PLANS, fromCache = false, unavailable = true) else PlusPlansResult(plans, entry.fromCache, false)
    } catch (_: ApiException) {
        PlusPlansResult(FALLBACK_PLUS_PLANS, fromCache = false, unavailable = true)
    }

    /** Riwayat langganan akun ini; kosong untuk tamu. Tanpa sinyal memakai cache privat terakhir. */
    suspend fun subscriptionHistory(): List<SubscriptionHistoryDto> {
        val userId = tokenStore.current()?.user?.id ?: return emptyList()
        val entry = cache.get("plus_subscription_history", userId) { apiCall(json) { plusApi.subscriptionHistory() } }
        return json.decodeFromJsonElement<SubscriptionHistoryEnvelope>(entry.payload).items
    }

    companion object {
        const val GUEST_SUBJECT = "local-device"
        private const val CONFIG_CACHE_KEY = "plus_config"
    }
}
