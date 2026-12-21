package id.nama.hiqeo.feature.map.ui

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Asset MapLibre disajikan lewat domain asset HTTPS agar origin tidak `null` dan Web Worker MapLibre jalan. */
const val TRAIL_3D_URL = "https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/maplibre/trail_3d_map.html"

/** Navigasi hanya ke domain asset lokal dan `about:blank`; tile jarak jauh adalah sub-resource, bukan navigasi. */
internal fun isAllowedTrail3DNavigation(url: Uri): Boolean =
    url.toString() == "about:blank" || (url.scheme == "https" && url.host == WebViewAssetLoader.DEFAULT_DOMAIN)

@Composable
fun Trail3DScreen(onBack: () -> Unit, onOpen2D: () -> Unit, viewModel: TrailViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val dark = LocalHiqeoColors.current.isDark
    Box(Modifier.fillMaxSize()) {
        when (val s = state) {
            TrailLoadState.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            is TrailLoadState.Failed -> Text(stringResource(R.string.map_gpx_failed, s.message), Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl))
            is TrailLoadState.Loaded -> {
                var rendererGone by remember { mutableStateOf(false) }
                var webGlUnavailable by remember { mutableStateOf(false) }
                if (webGlUnavailable) {
                    Column(Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(stringResource(R.string.map_3d_unsupported))
                        TextButton(onClick = onOpen2D) { Text(stringResource(R.string.map_open_2d)) }
                    }
                } else if (rendererGone) {
                    Text(stringResource(R.string.map_3d_stopped), Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl))
                } else {
                    AndroidView(
                        factory = { context ->
                            Trail3DWebView(
                                context,
                                trailInitConfig(s.route, dark, isSatellite = false),
                                onRendererGone = { rendererGone = true },
                                onWebGlUnavailable = { webGlUnavailable = true },
                            )
                        },
                        modifier = Modifier.fillMaxSize(),
                        onRelease = { it.release() },
                    )
                }
            }
        }
        GlassSurface(Modifier.safeDrawingPadding().padding(HiqeoSpacing.sm), tier = GlassTier.OverMap) {
            BackTopBar((state as? TrailLoadState.Loaded)?.route?.name.orEmpty(), onBack)
        }
    }
}

/** WebView peta 3D dengan jembatan `HiqeoTrail3DBridge` (port trail_maplibre_3d_view.dart). */
@SuppressLint("SetJavaScriptEnabled", "ViewConstructor") // JS wajib untuk MapLibre; konten hanya dari asset lokal.
private class Trail3DWebView(
    context: Context,
    private val initConfig: JsonObject,
    private val onRendererGone: () -> Unit,
    private val onWebGlUnavailable: () -> Unit,
) : WebView(context) {
    private val main = Handler(Looper.getMainLooper())
    private var configSent = false
    private var released = false
    private var rendererGone = false

    init {
        val loader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(context))
            .build()
        setBackgroundColor(0xFF0E1624.toInt())
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        // allowUniversalAccessFromFileURLs/allowFileAccessFromFileURLs sengaja dibiarkan default (false).
        webViewClient = object : WebViewClientCompat() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
                loader.shouldInterceptRequest(request.url)

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                !isAllowedTrail3DNavigation(request.url)

            override fun onPageFinished(view: WebView, url: String) = pushInitialConfig()

            // Renderer mati (crash/OOM): tanpa ini seluruh aplikasi ikut mati. Composable lalu membuang WebView ini.
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                rendererGone = true
                main.removeCallbacksAndMessages(null)
                onRendererGone()
                return true
            }
        }
        addJavascriptInterface(Bridge(), BRIDGE_NAME)
        loadUrl(TRAIL_3D_URL)
    }

    private inner class Bridge {
        // Dipanggil dari thread JavaBridge; semua kerja WebView pindah ke main thread.
        @JavascriptInterface
        fun postMessage(message: String) {
            val type = runCatching { Json.parseToJsonElement(message).jsonObject["type"]?.jsonPrimitive?.content }.getOrNull()
            if (type == "htmlLoaded" || type == "ready") main.post(::pushInitialConfig)
            if (type == "webglUnavailable") main.post { if (!released) onWebGlUnavailable() }
        }
    }

    /** Sama dengan Flutter: cek dulu `initTrail3DMap` sudah terdefinisi, lalu kirim konfigurasi sekali. */
    private fun pushInitialConfig() {
        if (configSent || released || rendererGone) return
        evaluateJavascript("typeof window.initTrail3DMap === 'function'") { ready ->
            if (ready != "true" || configSent || released) return@evaluateJavascript
            configSent = true
            evaluateJavascript("window.initTrail3DMap && window.initTrail3DMap($initConfig);", null)
        }
    }

    /** `destroyTrailMap()` melepas konteks WebGL MapLibre sebelum WebView dihancurkan. */
    fun release() {
        if (released) return
        released = true
        // Renderer sudah mati: WebView tidak boleh dipakai lagi selain destroy().
        if (rendererGone) return destroy()
        var done = false
        val once = Runnable {
            if (done) return@Runnable
            done = true
            main.removeCallbacksAndMessages(null)
            removeJavascriptInterface(BRIDGE_NAME)
            loadUrl("about:blank")
            destroy()
        }
        evaluateJavascript("window.destroyTrailMap && window.destroyTrailMap();") { main.post(once) }
        // Jaga-jaga bila callback JS tidak pernah datang.
        main.postDelayed(once, 1_000)
    }

    private companion object {
        const val BRIDGE_NAME = "HiqeoTrail3DBridge"
    }
}
