package id.nama.hiqeo.feature.strava.ui

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.StravaActivitySummaryDto
import id.nama.hiqeo.feature.strava.data.StravaActivitiesResult
import id.nama.hiqeo.feature.strava.data.StravaImportResult
import id.nama.hiqeo.feature.strava.data.StravaOAuthStartResult
import id.nama.hiqeo.feature.strava.data.StravaQuota
import id.nama.hiqeo.feature.strava.data.StravaRepository
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class StravaUiState(
    val loading: Boolean = false,
    val busy: Boolean = false,
    val importingActivityId: String? = null,
    val quota: StravaQuota? = null,
    val oauthConfigured: Boolean = false,
    val oauthConnected: Boolean = false,
    val athleteName: String? = null,
    val activities: List<StravaActivitySummaryDto> = emptyList(),
    val oauthNotConfiguredMessage: String? = null,
    val notConnectedMessage: String? = null,
    val limitReachedMessage: String? = null,
    val errorMessage: String? = null,
    val infoMessage: String? = null,
    val pendingAuthorizeUrl: String? = null,
    val importedSessionId: String? = null,
)

@HiltViewModel
class StravaViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val repository: StravaRepository,
) : ViewModel() {
    private val mutable = MutableStateFlow(StravaUiState())
    val state: StateFlow<StravaUiState> = mutable.asStateFlow()

    /** Dipanggil saat lembar dibuka dan saat `ON_RESUME` setelah kembali dari Custom Tabs OAuth. */
    fun refresh() {
        if (mutable.value.loading) return
        mutable.update { it.copy(loading = true, errorMessage = null) }
        viewModelScope.launch {
            val status = try {
                repository.status()
            } catch (e: ApiException) {
                mutable.update {
                    it.copy(
                        loading = false,
                        errorMessage = if (e.statusCode == 0 || e.statusCode == 504) "Offline: tidak dapat memeriksa status Strava." else e.message,
                    )
                }
                return@launch
            }
            val quota = StravaQuota.from(status)
            mutable.update {
                it.copy(
                    quota = quota,
                    oauthConfigured = status.oauthConfigured,
                    oauthConnected = status.oauthConnected,
                    athleteName = status.athleteName,
                    oauthNotConfiguredMessage = if (!status.oauthConfigured) {
                        "Koneksi Strava OAuth di server belum dikonfigurasi. Kamu tetap bisa mengimpor berkas .gpx."
                    } else null,
                    notConnectedMessage = if (status.oauthConfigured && !status.oauthConnected) {
                        "Hubungkan akun Strava untuk melihat 20 aktivitas terbaru."
                    } else null,
                    limitReachedMessage = if (quota.isLimitReached) {
                        "Kuota impor Strava gratis (3x) sudah habis. Tingkatkan ke Hiqeo Plus untuk impor tanpa batas."
                    } else null,
                )
            }
            if (status.oauthConfigured && status.oauthConnected) {
                loadActivities()
            } else {
                mutable.update { it.copy(loading = false, activities = emptyList()) }
            }
        }
    }

    private suspend fun loadActivities() {
        when (val result = repository.activities()) {
            is StravaActivitiesResult.Loaded -> mutable.update {
                it.copy(loading = false, activities = result.items, notConnectedMessage = null, oauthNotConfiguredMessage = null)
            }
            is StravaActivitiesResult.NotConfigured -> mutable.update {
                it.copy(loading = false, oauthConfigured = false, activities = emptyList(), oauthNotConfiguredMessage = result.message)
            }
            is StravaActivitiesResult.NotConnected -> mutable.update {
                it.copy(loading = false, oauthConnected = false, activities = emptyList(), notConnectedMessage = result.message)
            }
            is StravaActivitiesResult.Error -> mutable.update {
                it.copy(loading = false, errorMessage = result.message)
            }
        }
    }

    fun connectOAuth() {
        if (mutable.value.busy) return
        mutable.update { it.copy(busy = true, errorMessage = null, infoMessage = null) }
        viewModelScope.launch {
            when (val result = repository.startOAuth()) {
                is StravaOAuthStartResult.Ready -> mutable.update {
                    it.copy(busy = false, pendingAuthorizeUrl = result.authorizeUrl)
                }
                is StravaOAuthStartResult.NotConfigured -> mutable.update {
                    it.copy(busy = false, oauthConfigured = false, oauthNotConfiguredMessage = result.message)
                }
                is StravaOAuthStartResult.Error -> mutable.update {
                    it.copy(busy = false, errorMessage = result.message)
                }
            }
        }
    }

    fun consumeAuthorizeUrl() {
        mutable.update { it.copy(pendingAuthorizeUrl = null) }
    }

    fun consumeImportedSession() {
        mutable.update { it.copy(importedSessionId = null, infoMessage = null) }
    }

    fun importActivity(activityId: String) {
        if (mutable.value.busy) return
        mutable.update { it.copy(busy = true, importingActivityId = activityId, errorMessage = null, infoMessage = null) }
        viewModelScope.launch {
            handleImportResult(repository.importActivity(activityId))
        }
    }

    fun importGpxUri(uri: Uri) {
        if (mutable.value.busy) return
        mutable.update { it.copy(busy = true, errorMessage = null, infoMessage = null) }
        viewModelScope.launch {
            val fileName = resolveFileName(uri) ?: "aktivitas.gpx"
            val result = withContext(Dispatchers.IO) {
                val stream = context.contentResolver.openInputStream(uri)
                    ?: return@withContext StravaImportResult.Error("Tidak dapat membuka berkas yang dipilih.")
                stream.use { repository.importGpxStream(fileName, it) }
            }
            handleImportResult(result)
        }
    }

    private fun handleImportResult(result: StravaImportResult) {
        when (result) {
            is StravaImportResult.Imported -> mutable.update {
                it.copy(
                    busy = false,
                    importingActivityId = null,
                    quota = result.quota,
                    limitReachedMessage = null,
                    infoMessage = if (result.duplicate) "Aktivitas sudah pernah diimpor, membuka sesi." else "Aktivitas berhasil diimpor.",
                    importedSessionId = result.sessionId,
                )
            }
            is StravaImportResult.LimitReached -> mutable.update {
                it.copy(
                    busy = false,
                    importingActivityId = null,
                    quota = result.quota,
                    limitReachedMessage = result.message,
                )
            }
            is StravaImportResult.NotConnected -> mutable.update {
                it.copy(
                    busy = false,
                    importingActivityId = null,
                    oauthConnected = false,
                    activities = emptyList(),
                    notConnectedMessage = result.message,
                )
            }
            is StravaImportResult.Error -> mutable.update {
                it.copy(busy = false, importingActivityId = null, errorMessage = result.message)
            }
        }
    }

    private fun resolveFileName(uri: Uri): String? = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }.getOrNull() ?: uri.lastPathSegment
}
