package id.nama.hiqeo.feature.map.offline

import androidx.work.Data
import androidx.work.WorkInfo
import androidx.work.workDataOf
import id.nama.hiqeo.feature.map.data.GpxCatalog
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState.Downloading
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState.Failed
import id.nama.hiqeo.feature.map.ui.offlineLabel
import id.nama.hiqeo.feature.map.ui.withOfflineStatus
import java.io.File
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Test

/** Status per jalur dibaca dari WorkManager, jadi benar juga setelah aplikasi dibuka ulang. */
class OfflineStatusTest {
    private fun info(key: String, state: WorkInfo.State, progress: Data = Data.EMPTY, output: Data = Data.EMPTY, attempts: Int = 0, wifi: Boolean = false) = WorkInfo(
        UUID.randomUUID(), state, setOfNotNull(OfflineMapWorker.TAG, OfflineMapWorker.KEY_TAG + key, OfflineMapWorker.WIFI_TAG.takeIf { wifi }), output, progress, attempts,
    )

    @Test
    fun setiapJalurPunyaStatusSendiri() {
        val states = offlineStates(
            listOf(
                info("a", WorkInfo.State.RUNNING, workDataOf(OfflineMapWorker.FRACTION to 0.5, OfflineMapWorker.BYTES to 5L, OfflineMapWorker.TOTAL_BYTES to 10L, OfflineMapWorker.MESSAGE to "Mengunduh ubin peta…")),
                info("b", WorkInfo.State.FAILED, output = workDataOf(OfflineMapWorker.MESSAGE to "Ruang penuh")),
                info("c", WorkInfo.State.SUCCEEDED),
                info("d", WorkInfo.State.CANCELLED),
            ),
            online = true, cellularOnly = false,
        )
        assertEquals(mapOf("a" to Downloading(0.5, 5, 10, "Mengunduh ubin peta…"), "b" to Failed("Ruang penuh")), states)
    }

    @Test
    fun alasanMenungguDisebutkan() {
        fun message(online: Boolean, cellular: Boolean, wifi: Boolean, attempts: Int = 0) =
            (offlineStates(listOf(info("a", WorkInfo.State.ENQUEUED, attempts = attempts, wifi = wifi)), online, cellular).getValue("a") as Downloading).message
        assertEquals("Menunggu Wi-Fi…", message(online = true, cellular = true, wifi = true))
        assertEquals("Menunggu koneksi internet…", message(online = false, cellular = false, wifi = true))
        assertEquals("Sambungan terputus, mencoba lagi…", message(online = true, cellular = true, wifi = false, attempts = 2))
        assertEquals("Menyiapkan unduhan…", message(online = true, cellular = false, wifi = true))
    }

    @Test
    fun daftarGunungMenghitungJalurYangTersimpan() {
        val assets = File("src/main/assets")
        val pack = GpxCatalog.parse(File(assets, GpxCatalog.ASSET_PATH).readText())
            .buildPacks { path -> File(assets, path).takeIf { it.exists() }?.readText() }
            .first { it.pack.trails.size > 1 }
        val (first, second) = pack.pack.trails.map { it.id }

        val one = pack.withOfflineStatus(setOf(first), emptyMap())
        assertEquals("1 dari ${pack.trailCount} jalur", offlineLabel(one))
        assertEquals(MountainDownloadStatus.Downloaded, one.status)
        assertEquals("Offline", offlineLabel(pack.withOfflineStatus(pack.pack.trails.map { it.id }.toSet(), emptyMap())))
        assertEquals("Kunci gunung = unduhan lama yang memuat semua jalur", "Offline", offlineLabel(pack.withOfflineStatus(setOf(pack.id), emptyMap())))

        val both = pack.withOfflineStatus(setOf(first), mapOf(second to Downloading(0.4, 4, 10, "")))
        assertEquals(MountainDownloadStatus.Downloading, both.status)
        assertEquals(0.4, both.progress, 0.0)
    }

    @Test
    fun ukuranTidakMenampilkanTotalYangTidakDiketahui() {
        val mb = 1024L * 1024
        assertEquals("31 dari 110 MB", offlineProgressLabel(31 * mb, 110 * mb))
        assertEquals("31 MB", offlineProgressLabel(31 * mb, 0))
        assertEquals("110 MB", offlineSizeLabel(110 * mb + 5))
        // Ubinnya sudah ada di HP lewat jalur lain di gunung yang sama.
        assertEquals("< 1 MB", offlineSizeLabel(0))
    }
}
