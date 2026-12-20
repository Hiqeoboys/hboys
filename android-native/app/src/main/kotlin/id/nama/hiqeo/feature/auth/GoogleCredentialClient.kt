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
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.network.ApiException
import javax.inject.Inject

/** ID token Google lewat Credential Manager. Audience = `GOOGLE_WEB_CLIENT_ID`, sama seperti Flutter. */
class GoogleCredentialClient @Inject constructor() {

    /** Null bila pengguna menutup dialog pemilih akun. */
    suspend fun idToken(activity: Activity): String? {
        if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isBlank()) {
            throw ApiException(0, "GOOGLE_NOT_CONFIGURED", "GOOGLE_WEB_CLIENT_ID belum diatur.")
        }
        val option = GetGoogleIdOption.Builder()
            .setServerClientId(BuildConfig.GOOGLE_WEB_CLIENT_ID)
            .setFilterByAuthorizedAccounts(false)
            .build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val credential = try {
            CredentialManager.create(activity).getCredential(activity, request).credential
        } catch (_: GetCredentialCancellationException) {
            return null
        } catch (_: NoCredentialException) {
            throw ApiException(0, "GOOGLE_NO_ACCOUNT", "Belum ada akun Google di perangkat ini.")
        } catch (e: GetCredentialException) {
            throw ApiException(0, "GOOGLE_AUTH_FAILED", e.message ?: "Masuk dengan Google gagal.")
        }
        if (credential !is CustomCredential || credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
            throw ApiException(0, "GOOGLE_AUTH_FAILED", "Kredensial Google tidak dikenali.")
        }
        return GoogleIdTokenCredential.createFrom(credential.data).idToken
    }

    suspend fun clearState(context: Context) {
        try {
            CredentialManager.create(context).clearCredentialState(ClearCredentialStateRequest())
        } catch (_: ClearCredentialException) {
            // Tidak kritis: sesi lokal sudah dihapus.
        }
    }
}
