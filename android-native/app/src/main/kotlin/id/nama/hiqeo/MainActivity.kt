package id.nama.hiqeo

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import dagger.hilt.android.AndroidEntryPoint
import id.nama.hiqeo.feature.auth.AuthViewModel
import id.nama.hiqeo.feature.auth.oauthCodeFrom
import id.nama.hiqeo.ui.HiqeoNavHost

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    private val authViewModel: AuthViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Saat activity dibuat ulang, intent lama masih membawa kode OAuth yang sudah terpakai.
        if (savedInstanceState == null) handleDeepLink(intent)
        setContent {
            MaterialTheme {
                Surface { HiqeoNavHost(authViewModel) }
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
