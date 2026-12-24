package id.nama.hiqeo.feature.map.offline

import android.content.Context
import android.net.NetworkCapabilities
import androidx.test.core.app.ApplicationProvider
import androidx.work.Configuration
import androidx.work.ListenableWorker
import androidx.work.ListenableWorker.Result
import androidx.work.NetworkType
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerFactory
import androidx.work.WorkerParameters
import androidx.work.testing.SynchronousExecutor
import androidx.work.testing.TestListenableWorkerBuilder
import androidx.work.testing.WorkManagerTestInitHelper
import androidx.work.workDataOf
import id.nama.hiqeo.core.network.CatalogApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import id.nama.hiqeo.feature.trails.data.GpxRepository
import java.io.File
import java.io.IOException
import java.util.Collections
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import okhttp3.ResponseBody
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.shadows.ShadowStatFs
import retrofit2.Response

/** Unduhan latar satu jalur, dengan [OfflineMapStore] palsu sebagai ganti pustaka native Mapbox. */
@RunWith(RobolectricTestRunner::class)
class OfflineMapWorkerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val calls = Collections.synchronizedList(mutableListOf<String>())
    private var gpx: () -> String = { GPX }
    private val store = FakeStore()
    private lateinit var catalog: MountainCatalogRepository
    private lateinit var packs: OfflinePackRepository
    private lateinit var pack: MountainPack
    private lateinit var trails: List<MapTrail>

    private inner class FakeStore : OfflineMapStore {
        var failure: OfflineMapException? = null
        var hang = false
        val done = mutableMapOf<String, Long>()
        val areas = mutableListOf<ResolvedOfflineRegionGeometry>()
        override val isConfigured = true
        override suspend fun completed() = done.toMap()
        override suspend fun estimate(downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry) = OfflineEstimate(storageBytes = 10, transferBytes = 4)
        override suspend fun load(
            downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry, totalBytes: Long, onProgress: (OfflineProgress) -> Unit,
        ) {
            calls += "ubin $downloadKey dari $totalBytes"
            areas += geometry
            failure?.let { throw it }
            onProgress(OfflineProgress(0.4, 4, "Mengunduh ubin peta…"))
            if (hang) awaitCancellation()
            done[downloadKey] = 7
        }

        override suspend fun remove(downloadKey: String) {
            done -= downloadKey
        }
    }

    private val api = object : CatalogApi {
        override suspend fun mountains(): JsonObject = throw IOException()
        override suspend fun gpx(trailId: String, etag: String?): Response<ResponseBody> {
            calls += "gpx $trailId"
            return Response.success(gpx().toResponseBody())
        }
    }

    @Before
    fun setUp() {
        WorkManagerTestInitHelper.initializeTestWorkManager(context, Configuration.Builder().setExecutor(SynchronousExecutor()).build())
        disk(freeBlocks = 1_000_000)
        catalog = MountainCatalogRepository(context, api, OfflineGetCache(tmp.newFolder(), hiqeoJson), hiqeoJson)
        packs = OfflinePackRepository(context, store)
        pack = runBlocking { catalog.packs() }.first { it.pack.trails.size > 1 }
        trails = pack.pack.trails
    }

    /** Robolectric melaporkan disk 0 byte; satu blok = 4 KB. */
    private fun disk(freeBlocks: Int) = ShadowStatFs.registerStats(context.filesDir.path, freeBlocks, freeBlocks, freeBlocks)

    private fun run(trailId: String = trails.last().id, attempt: Int = 0, virtualTime: Boolean = false): Result {
        val factory = object : WorkerFactory() {
            override fun createWorker(appContext: Context, workerClassName: String, workerParameters: WorkerParameters): ListenableWorker =
                OfflineMapWorker(appContext, workerParameters, catalog, GpxRepository(api, File(tmp.root, "gpx").apply { mkdirs() }), store, packs)
        }
        val input = workDataOf(OfflineMapWorker.MOUNTAIN_ID to pack.id, OfflineMapWorker.TRAIL_ID to trailId)
        val worker = TestListenableWorkerBuilder<OfflineMapWorker>(context, input).setRunAttemptCount(attempt).setWorkerFactory(factory).build()
        if (!virtualTime) return runBlocking { worker.doWork() }
        var result: Result? = null
        runTest { result = worker.doWork() }
        return result!!
    }

    private fun message(result: Result) = result.outputData.getString(OfflineMapWorker.MESSAGE).orEmpty()

    @Test
    fun hanyaJalurTerpilihYangDiunduhDanGpxLebihDulu() {
        val trail = trails.last().id
        assertEquals(Result.success(), run(trail))
        assertEquals(listOf("gpx $trail", "ubin $trail dari 10"), calls)
        assertEquals(setOf(trail), packs.downloaded.value)
        assertEquals(mapOf(trail to 7L), packs.sizes.value)

        // Area ubinnya milik jalur itu sendiri, bukan gabungan semua jalur di gunung ini.
        val whole = runBlocking { catalog.geometryFor(pack, null) }
        assertNotEquals(whole.rings, store.areas.single().rings)
        assertEquals(runBlocking { catalog.geometryFor(pack, trail) }.rings, store.areas.single().rings)
    }

    @Test
    fun sambunganTerputusDiulangLaluGagalDenganPesan() {
        store.failure = OfflineMapException("Unduhan peta terputus.", retryable = true)
        assertEquals(Result.retry(), run())
        val last = run(attempt = OfflineMapWorker.MAX_ATTEMPTS - 1)
        assertTrue(last is Result.Failure)
        assertEquals("Unduhan peta terputus.", message(last))
        assertEquals(emptySet<String>(), packs.downloaded.value)
    }

    @Test
    fun unduhanYangMacetTanpaGalatDiulang() {
        store.hang = true // Waktu virtual, supaya batas macet 3 menit tidak ditunggu sungguhan.
        assertEquals(Result.retry(), run(virtualTime = true))
        val last = run(attempt = OfflineMapWorker.MAX_ATTEMPTS - 1, virtualTime = true)
        assertTrue(last is Result.Failure)
        assertTrue("tidak bergerak" in message(last))
    }

    @Test
    fun gpxYangGagalTidakMengunduhUbin() {
        gpx = { throw IOException("offline") }
        assertEquals(Result.retry(), run())
        gpx = { "bukan gpx" }
        assertTrue(run() is Result.Failure)
        assertTrue(calls.none { it.startsWith("ubin") })
    }

    @Test
    fun ruangPenuhLangsungGagalTanpaMengulang() {
        disk(freeBlocks = 10)
        val result = run()
        assertTrue(result is Result.Failure)
        assertEquals(DISK_FULL, message(result))
        assertEquals(emptyList<String>(), calls)
    }

    @Test
    fun jalurYangHilangDariKatalogGagalDenganPesan() {
        val result = run("tidak_ada")
        assertTrue(result is Result.Failure)
        assertTrue(message(result).isNotBlank())
    }

    @Test
    fun setiapJalurPunyaPekerjaanSendiriDanKetukDuaKaliTidakMenggandakan() {
        val work = WorkManager.getInstance(context)
        val (first, second) = trails
        runBlocking {
            packs.download(pack.id, first.id, wifiOnly = true)
            packs.download(pack.id, first.id, wifiOnly = true)
            packs.download(pack.id, second.id, wifiOnly = false)
            assertEquals(setOf(first.id, second.id), packs.activeKeys())
        }
        val infos = work.getWorkInfosForUniqueWork(OfflineMapWorker.uniqueName(first.id)).get()
        assertEquals(1, infos.size)
        assertTrue("Menunggu Wi-Fi", infos.single().constraints.requiredNetworkRequest!!.hasTransport(NetworkCapabilities.TRANSPORT_WIFI))
        val cellularAllowed = work.getWorkInfosForUniqueWork(OfflineMapWorker.uniqueName(second.id)).get().single()
        assertEquals(NetworkType.CONNECTED, cellularAllowed.constraints.requiredNetworkType)
        packs.cancel(first.id)
        assertEquals(WorkInfo.State.CANCELLED, work.getWorkInfosForUniqueWork(OfflineMapWorker.uniqueName(first.id)).get().single().state)
        assertEquals(setOf(second.id), runBlocking { packs.activeKeys() })
    }

    private companion object {
        const val GPX = """<?xml version="1.0"?><gpx version="1.1"><trk><trkseg>
            <trkpt lat="-7.38" lon="110.07"><ele>1700</ele></trkpt><trkpt lat="-7.381" lon="110.071"><ele>1750</ele></trkpt>
            <trkpt lat="-7.382" lon="110.072"><ele>1800</ele></trkpt></trkseg></trk></gpx>"""
    }
}
