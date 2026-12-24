package id.nama.hiqeo.feature.auth

import android.app.Activity
import android.content.Context
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenParsingException
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.network.ApiException
import javax.inject.Inject

/** ID token Google lewat Credential Manager. Audience = `GOOGLE_WEB_CLIENT_ID`, sama seperti Flutter. */
class GoogleCredentialClient @Inject constructor() {

    /** Selalu mengembalikan token atau melempar [ApiException]; pembatalan pun punya pesan (`GOOGLE_CANCELLED`). */
    suspend fun idToken(activity: Activity): String {
        if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isBlank()) {
            throw ApiException(0, "GOOGLE_NOT_CONFIGURED", "GOOGLE_WEB_CLIENT_ID belum diatur.")
        }
        // Alur tombol, bukan `GetGoogleIdOption` (One Tap): One Tap diblokir sementara oleh Google setelah beberapa kali
        // ditutup dan gagal dengan "[16] Account reauth failed" untuk akun yang perlu dikonfirmasi ulang.
        val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val credential = try {
            CredentialManager.create(activity).getCredential(activity, request).credential
        } catch (e: GetCredentialException) {
            throw googleSignInError(e)
        }
        if (credential !is CustomCredential || credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
            throw ApiException(0, "GOOGLE_AUTH_FAILED", "Kredensial Google tidak dikenali.$TRY_BROWSER")
        }
        return try {
            GoogleIdTokenCredential.createFrom(credential.data).idToken
        } catch (_: GoogleIdTokenParsingException) {
            throw ApiException(0, "GOOGLE_AUTH_FAILED", "Jawaban dari Google tidak bisa dibaca.$TRY_BROWSER")
        }
    }

    suspend fun clearState(context: Context) {
        try {
            CredentialManager.create(context).clearCredentialState(ClearCredentialStateRequest())
        } catch (_: ClearCredentialException) {
            // Tidak kritis: sesi lokal sudah dihapus.
        }
    }
}

private const val TRY_BROWSER = " Coba lagi, atau masuk lewat browser."
private val PLAY_SERVICES_CODE = Regex("""\[(\d+)]""")

/**
 * Play services melaporkan kegagalan berkode 16 (akun perlu dikonfirmasi ulang, permintaan diblokir, SHA-1 tidak cocok)
 * sebagai pembatalan juga. Bedanya dengan pengguna yang menutup dialog hanya kode `[..]` di awal pesannya.
 */
internal fun googleSignInError(e: GetCredentialException): ApiException {
    val code = PLAY_SERVICES_CODE.find(e.message.orEmpty())?.groupValues?.get(1)
    return when {
        e is GetCredentialCancellationException && code == null ->
            ApiException(0, "GOOGLE_CANCELLED", "Masuk dibatalkan. Akunmu belum terhubung.")
        e is NoCredentialException ->
            ApiException(0, "GOOGLE_NO_ACCOUNT", "Belum ada akun Google yang bisa dipakai di HP ini. Tambahkan akunnya di Setelan, atau masuk lewat browser.")
        e is GetCredentialProviderConfigurationException ->
            ApiException(0, "GOOGLE_UNAVAILABLE", "Layanan Google Play di HP ini belum siap. Perbarui layanannya, atau masuk lewat browser.")
        else ->
            ApiException(0, "GOOGLE_AUTH_FAILED", "Google menolak masuk di HP ini${code?.let { " (kode $it)" }.orEmpty()}.$TRY_BROWSER")
    }
}
