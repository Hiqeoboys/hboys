package id.nama.hiqeo.feature.auth

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.crypto.IdentityKeyStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.AuthApi
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.apiBaseUrl
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.GoogleLoginRequest
import id.nama.hiqeo.core.network.dto.IdentityDto
import id.nama.hiqeo.core.network.dto.LinkRequest
import id.nama.hiqeo.core.network.dto.LogoutRequest
import id.nama.hiqeo.core.network.dto.OAuthExchangeRequest
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.RegisterRequest
import id.nama.hiqeo.core.network.dto.TokenPairResponse
import id.nama.hiqeo.core.network.dto.UsernameAvailabilityDto
import id.nama.hiqeo.core.network.dto.UsernameRequest
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.realtime.RealtimeClient
import java.time.LocalDate
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.json.Json

@Singleton
class AuthRepository @Inject constructor(
    private val authApi: AuthApi,
    private val profileApi: ProfileApi,
    private val tokenStore: TokenStore,
    private val identityKeys: IdentityKeyStore,
    private val google: GoogleCredentialClient,
    private val json: Json,
    private val pushRegistrar: PushTokenRegistrar,
    private val realtime: RealtimeClient,
) {
    val session: StateFlow<StoredSession?> = tokenStore.session

    /** Memuat sesi tersimpan lalu menyegarkan profil. Offline: profil tersimpan tetap dipakai. */
    suspend fun restore() {
        tokenStore.load()
        if (tokenStore.session.value == null) return
        try {
            refreshProfile()
        } catch (e: ApiException) {
            if (e.code == "SESSION_EXPIRED") tokenStore.clear()
        }
    }

    suspend fun signInWithGoogle(activity: Activity) {
        val idToken = google.idToken(activity) ?: return
        save(apiCall(json) { authApi.google(GoogleLoginRequest(idToken)) })
    }

    /** Apple lewat browser; hasilnya kembali ke [completeOAuth] melalui deep link [OAUTH_REDIRECT]. */
    fun startAppleSignIn(context: Context) {
        if (apiBaseUrl.isEmpty()) throw ApiException(0, "API_NOT_CONFIGURED", "HIQEO_API_BASE_URL belum diatur.")
        val uri = Uri.parse("$apiBaseUrl/v1/auth/oauth/start").buildUpon()
            .appendQueryParameter("provider", "apple")
            .appendQueryParameter("redirect_to", OAUTH_REDIRECT)
            .build()
        try {
            CustomTabsIntent.Builder().build().launchUrl(context, uri)
        } catch (_: ActivityNotFoundException) {
            throw ApiException(0, "NO_BROWSER", "Tidak ada browser untuk masuk dengan Apple.")
        }
    }

    suspend fun completeOAuth(code: String) {
        save(apiCall(json) { authApi.exchange(OAuthExchangeRequest(code)) })
    }

    suspend fun refreshProfile() {
        val profile = apiCall(json) { profileApi.me() }.profile
        if (profile == null) tokenStore.clear() else tokenStore.updateUser(profile)
    }

    /**
     * Urutan sama dengan `completeOnboardingProfile` Flutter: daftarkan username + kunci publik X25519
     * (atau ganti username bila sudah ada), lalu PATCH nama dan tanggal lahir.
     */
    suspend fun completeOnboarding(username: String, fullName: String, birthDate: LocalDate?) {
        setUsername(username)
        val patch = ProfilePatch().fullName(fullName).birthDate(birthDate)
        update(apiCall(json) { profileApi.patchMe(patch.toJson()) }.profile)
    }

    /** Langkah username dari [completeOnboarding], juga dipakai tombol Ganti di layar Akun. */
    suspend fun setUsername(username: String) {
        when (session.value?.user?.username) {
            null -> update(apiCall(json) { profileApi.register(RegisterRequest(username, identityKeys.publicKeyBase64())) }.profile)
            username -> Unit
            else -> update(apiCall(json) { profileApi.changeUsername(UsernameRequest(username)) }.profile)
        }
    }

    suspend fun usernameAvailability(username: String): UsernameAvailabilityDto = apiCall(json) { profileApi.usernameAvailability(username) }

    suspend fun patchProfile(patch: ProfilePatch) = update(apiCall(json) { profileApi.patchMe(patch.toJson()) }.profile)

    suspend fun identities(): List<IdentityDto> = apiCall(json) { authApi.identities() }.identities

    suspend fun linkGoogle(activity: Activity) {
        val idToken = google.idToken(activity) ?: return
        apiCall(json) { authApi.link(LinkRequest("google", idToken)) }
    }

    suspend fun signOut(context: Context) {
        val refreshToken = tokenStore.session.value?.refreshToken
        // Token FCM dilepas selagi token akses masih ada, supaya perangkat ini tidak lagi menerima push SOS akun.
        pushRegistrar.unregister()
        try {
            apiCall(json) { authApi.logout(LogoutRequest(refreshToken)) }
        } catch (_: ApiException) {
            // Offline: sesi lokal tetap dihapus; refresh token di server kedaluwarsa sendiri.
        }
        // WebSocket ditutup (dan subscribe dikosongkan) sebelum sesi dihapus, supaya tidak ada koneksi akun lama yang tersisa.
        realtime.stop()
        tokenStore.clear()
        google.clearState(context)
    }

    suspend fun deleteAccount(context: Context) {
        apiCall(json) { authApi.deleteAccount() }
        realtime.stop()
        tokenStore.clear()
        google.clearState(context)
    }

    private suspend fun save(pair: TokenPairResponse) {
        tokenStore.save(StoredSession(pair.accessToken, pair.refreshToken, pair.user))
    }

    private suspend fun update(profile: ProfileDto?) {
        profile?.let { tokenStore.updateUser(it) }
    }
}
