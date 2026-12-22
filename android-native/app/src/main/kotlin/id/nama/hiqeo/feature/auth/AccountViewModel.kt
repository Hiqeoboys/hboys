package id.nama.hiqeo.feature.auth

import android.content.Context
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.mapbox.maps.extension.style.expressions.generated.Expression.Companion.get
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import java.io.File
import java.io.IOException
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** Status Plus dan ganti foto profil di layar Akun: kamera sistem atau Photo Picker, kompres WebP, unggah R2, lalu PATCH profil. */
@HiltViewModel
class AccountViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val auth: AuthRepository,
    private val uploader: R2Uploader,
    plus: PlusRepository,
) : ViewModel() {
    val access: StateFlow<PlusAccess> = plus.access

    private val mutableBusy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = mutableBusy.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    /** Berkas tetap supaya hasil kamera tetap ditemukan walau proses dibuat ulang saat aplikasi kamera terbuka. */
    private val captureFile get() = File(context.cacheDir, "camera/avatar_capture.jpg")

    fun newCaptureUri(): Uri {
        captureFile.parentFile?.mkdirs()
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", captureFile)
    }

    fun onCaptured(success: Boolean) {
        if (success) changeAvatar(newCaptureUri(), deleteAfter = true) else captureFile.delete()
    }

    fun cameraUnavailable() {
        mutableMessage.value = "Aplikasi kamera tidak ditemukan. Pilih foto dari galeri."
    }

    fun messageShown() {
        mutableMessage.value = null
    }

    fun changeAvatar(uri: Uri, deleteAfter: Boolean = false) {
        if (mutableBusy.value) return
        viewModelScope.launch {
            mutableBusy.value = true
            mutableMessage.value = try {
                val publicUrl = uploader.upload("avatar", compressAvatarWebp(context, uri), "image/webp")
                // Nama berkas avatar selalu sama, jadi ?v= memaksa cache gambar memuat versi baru.
                auth.patchProfile(ProfilePatch().avatarUrl("$publicUrl?v=${System.currentTimeMillis()}"))
                "Foto profil diperbarui."
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Butuh koneksi internet untuk mengganti foto profil." else e.message
            } catch (e: IOException) {
                e.message ?: "Foto tidak bisa diproses."
            } finally {
                // Foto kamera mentah bisa memuat GPS di EXIF: jangan dibiarkan di cache.
                if (deleteAfter) captureFile.delete()
                mutableBusy.value = false
            }
        }
    }
}
