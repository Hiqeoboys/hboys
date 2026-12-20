package id.nama.hiqeo

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import dagger.hilt.android.AndroidEntryPoint
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.feature.tracking.service.isLocationEnabled
import id.nama.hiqeo.feature.trails.data.GpxRepository
import javax.inject.Inject
import kotlinx.coroutines.launch
import id.nama.hiqeo.feature.auth.AuthViewModel
import id.nama.hiqeo.feature.auth.oauthCodeFrom
import id.nama.hiqeo.ui.HiqeoNavHost
import id.nama.hiqeo.ui.theme.HiqeoTheme

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    private val authViewModel: AuthViewModel by viewModels()

    @Inject lateinit var trackingController: TrackingController

    @Inject lateinit var gpxRepository: GpxRepository

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Saat activity dibuat ulang, intent lama masih membawa kode OAuth yang sudah terpakai.
        if (savedInstanceState == null) handleDeepLink(intent)
        setContent {
            HiqeoTheme { HiqeoNavHost(authViewModel) }
        }
        // Sesi aktif yang tertinggal (proses dibunuh OS) dilanjutkan saat aplikasi terlihat, tempat FGS lokasi boleh dimulai.
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                trackingController.recoverIfNeeded(hasFineLocation(this@MainActivity) && isLocationEnabled(this@MainActivity), gpxRepository::load)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleDeepLink(intent)
    }

    private fun handleDeepLink(intent: Intent?) {
        oauthCodeFrom(intent?.dataString)?.let(authViewModel::completeOAuth)
    }
}
