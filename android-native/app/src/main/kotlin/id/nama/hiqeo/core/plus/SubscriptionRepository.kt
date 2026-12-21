package id.nama.hiqeo.core.plus

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.feature.auth.AuthRepository
import javax.inject.Inject
import javax.inject.Singleton

/** Port `PlusBillingResult` Flutter. */
sealed interface SubscriptionResult {
    data object Purchased : SubscriptionResult
    data object Cancelled : SubscriptionResult
    data object NothingToRestore : SubscriptionResult
    data class Unavailable(val message: String) : SubscriptionResult
}

/**
 * Batas billing (K1). Implementasi Google Play Billing dipasang di sini begitu backend punya endpoint verifikasi
 * pembelian yang menerbitkan grant akun atau token Ed25519; layar Paywall tidak perlu berubah.
 */
interface SubscriptionRepository {
    suspend fun purchase(planId: String): SubscriptionResult

    suspend fun restore(): SubscriptionResult
}

/**
 * Setara `MockSubscriptionRepository` Flutter: tidak ada pembayaran. Pulihkan hanya membaca ulang profil, jadi Plus
 * yang diberikan admin di server ikut terbaca.
 */
@Singleton
class MockSubscriptionRepository @Inject constructor(
    private val auth: AuthRepository,
    private val plus: PlusRepository,
) : SubscriptionRepository {
    override suspend fun purchase(planId: String): SubscriptionResult =
        SubscriptionResult.Unavailable("Pembayaran di aplikasi belum tersedia. Paket tetap bisa diaktifkan oleh tim Hiqeo.")

    override suspend fun restore(): SubscriptionResult {
        if (auth.session.value == null) return SubscriptionResult.Unavailable("Masuk dulu untuk memulihkan Hiqeo Plus.")
        try {
            auth.refreshProfile()
        } catch (e: ApiException) {
            return SubscriptionResult.Unavailable(e.message ?: "Gagal memeriksa status Plus.")
        }
        return if (plus.refresh().hasPlus) SubscriptionResult.Purchased else SubscriptionResult.NothingToRestore
    }
}
