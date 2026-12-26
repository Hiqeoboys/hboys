package id.nama.hiqeo.feature.preparation.ui

import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.CatalogApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/** Katalog asli dari aset; server sengaja tidak ada, jadi angka GPX jatuh ke angka katalog. */
@RunWith(RobolectricTestRunner::class)
class EstimateViewModelTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val api by lazy {
        val base = "http://127.0.0.1:1"
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(CatalogApi::class.java)
    }
    private val catalog by lazy { MountainCatalogRepository(ApplicationProvider.getApplicationContext(), api, OfflineGetCache(tmp.newFolder(), hiqeoJson), hiqeoJson) }

    private fun settled(mountainId: String, trailId: String): EstimateState {
        val viewModel = EstimateViewModel(SavedStateHandle(mapOf("mountainId" to mountainId, "trailId" to trailId)), catalog, GpxRepository(api, tmp.newFolder()))
        val deadline = System.nanoTime() + 10_000_000_000
        while (viewModel.state.value == EstimateState.Loading && System.nanoTime() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(10)
        }
        return viewModel.state.value
    }

    @Test
    fun gunungAtauJalurTidakDikenalTidakMembuatLayarKosong() {
        val pack = runBlocking { catalog.packs().first() }
        assertEquals(EstimateState.NotFound, settled("gunung-tidak-ada", "jalur-tidak-ada"))
        assertEquals(EstimateState.NotFound, settled(pack.id, "jalur-tidak-ada"))
    }

    @Test
    fun jalurKatalogLangsungBisaDihitungTanpaInternet() {
        val pack = runBlocking { catalog.packs().first() }
        val trail = pack.pack.trails.first()
        val route = (settled(pack.id, trail.id) as EstimateState.Loaded).route
        assertEquals("${pack.name} · ${trail.name}", route.name)
        assertTrue(route.metrics.distanceM > 0)
    }

    @Test
    fun katalogYangSudahDibacaLangsungTampilTanpaKeadaanMemuat() {
        assertNull(catalog.loadedPacks)
        val pack = runBlocking { catalog.packs().first() }
        assertSame(pack, catalog.loadedPacks!!.first())
        val viewModel = EstimateViewModel(SavedStateHandle(mapOf("mountainId" to pack.id, "trailId" to pack.pack.trails.first().id)), catalog, GpxRepository(api, tmp.newFolder()))
        assertTrue(viewModel.state.value is EstimateState.Loaded)
    }
}
