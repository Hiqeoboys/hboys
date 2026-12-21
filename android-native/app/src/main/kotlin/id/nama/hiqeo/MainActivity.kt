package id.nama.hiqeo

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import id.nama.hiqeo.core.push.AppRoute
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.core.push.SafetyNotifications
import id.nama.hiqeo.core.push.SosAlert
import id.nama.hiqeo.feature.safety.isPushConfigured
import kotlinx.serialization.json.Json
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.DisposableEffect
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
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.data.ThemeMode
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    private val authViewModel: AuthViewModel by viewModels()

    @Inject lateinit var trackingController: TrackingController

    @Inject lateinit var gpxRepository: GpxRepository

    @Inject lateinit var alerts: SafetyAlerts

    @Inject lateinit var pushRegistrar: PushTokenRegistrar

    @Inject lateinit var appPreferences: AppPreferences

    private val notificationPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        // Manifest memakai Theme.Hiqeo.Launch untuk splash; ganti ke tema jendela biasa sebelum jendela dibuat.
        setTheme(R.style.Theme_Hiqeo)
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Saat activity dibuat ulang, intent lama masih membawa kode OAuth yang sudah terpakai.
        if (savedInstanceState == null) {
            handleDeepLink(intent)
            requestNotificationPermissionIfNeeded()
        }
        setContent {
            val theme by appPreferences.themeMode.collectAsStateWithLifecycle(ThemeMode.System)
            val dark = when (theme) {
                ThemeMode.System -> isSystemInDarkTheme()
                ThemeMode.Light -> false
                ThemeMode.Dark -> true
            }
            // Ikon bilah sistem mengikuti tema aplikasi, bukan mode gelap sistem (tema Terang di sistem Gelap tetap terbaca).
            DisposableEffect(dark) {
                enableEdgeToEdge(
                    statusBarStyle = SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT) { dark },
                    navigationBarStyle = SystemBarStyle.auto(NAV_SCRIM_LIGHT, NAV_SCRIM_DARK) { dark },
                )
                onDispose {}
            }
            HiqeoTheme(dark = dark) { HiqeoNavHost(authViewModel, alerts) }
        }
        // Sesi aktif yang tertinggal (proses dibunuh OS) dilanjutkan saat aplikasi terlihat, tempat FGS lokasi boleh dimulai.
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                trackingController.recoverIfNeeded(hasFineLocation(this@MainActivity) && isLocationEnabled(this@MainActivity), gpxRepository::load)
                // Supaya server bisa memilih perangkat ini sebagai penerima SOS sekitar (dibatasi tiap 10 menit).
                pushRegistrar.syncDeviceLocation()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        alerts.appInForeground = true
    }

    override fun onPause() {
        alerts.appInForeground = false
        super.onPause()
    }

    /** Penerima SOS sekitar butuh notifikasi; diminta sekali per peluncuran, Android sendiri berhenti bertanya setelah ditolak dua kali. */
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !isPushConfigured(this)) return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleDeepLink(intent)
    }

    private fun handleDeepLink(intent: Intent?) {
        oauthCodeFrom(intent?.dataString)?.let(authViewModel::completeOAuth)
        // Ketukan notifikasi push: SOS dibuka sebagai overlay di layar aktif.
        intent?.getStringExtra(SafetyNotifications.EXTRA_ALERT)?.let { raw ->
            runCatching { Json.decodeFromString(SosAlert.serializer(), raw) }.getOrNull()?.let(alerts::show)
            intent.removeExtra(SafetyNotifications.EXTRA_ALERT)
        }
        // Rute ketukan notifikasi (ruang komunitas, teman, kontak). onCreate hanya memprosesnya saat savedInstanceState null,
        // jadi rotasi layar tidak membuka rute yang sama dua kali.
        intent?.getStringExtra(SafetyNotifications.EXTRA_ROUTE)?.let { raw ->
            AppRoute.parse(raw)?.let(alerts::requestRoute)
            intent.removeExtra(SafetyNotifications.EXTRA_ROUTE)
        }
    }
}

// Scrim navigasi 3 tombol bawaan enableEdgeToEdge (konstanta androidx.activity bersifat internal).
private val NAV_SCRIM_LIGHT = android.graphics.Color.argb(0xE6, 0xFF, 0xFF, 0xFF)
private val NAV_SCRIM_DARK = android.graphics.Color.argb(0x80, 0x1B, 0x1B, 0x1B)
