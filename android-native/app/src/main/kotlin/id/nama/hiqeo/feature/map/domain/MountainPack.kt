package id.nama.hiqeo.feature.map.domain

// Port dari app/lib/features/map/domain/mountain_pack.dart.

enum class MountainDownloadStatus { NotDownloaded, Downloading, Downloaded, UpdateAvailable, Failed }

data class MountainPack(
    val id: String,
    val name: String,
    val province: String,
    val elevationM: Int,
    val trailCount: Int,
    val sizeMb: Int,
    val pack: MountainMapPackage,
    val status: MountainDownloadStatus = MountainDownloadStatus.NotDownloaded,
    val progress: Double = 0.0,
    /** Jalur yang petanya tersimpan di HP; peta diunduh per jalur, jadi bisa kurang dari [trailCount]. */
    val downloadedTrails: Int = 0,
) {
    val isDownloaded: Boolean get() = status == MountainDownloadStatus.Downloaded
    val isDownloading: Boolean get() = status == MountainDownloadStatus.Downloading

    val formattedElevation: String get() = "${formatGrouped(elevationM)} mdpl"
    val subtitle: String get() = "$province · $formattedElevation"

    val statusText: String
        get() = when (status) {
            MountainDownloadStatus.NotDownloaded -> "$trailCount jalur · $sizeMb MB"
            MountainDownloadStatus.Downloading -> "Mengunduh ${(progress * 100).coerceIn(0.0, 100.0).toInt()}%"
            MountainDownloadStatus.Downloaded -> "Tersedia offline"
            MountainDownloadStatus.UpdateAvailable -> "Pembaruan tersedia"
            MountainDownloadStatus.Failed -> "Unduhan gagal"
        }

    companion object {
        /** Pemisah ribuan titik, mis. 3142 menjadi "3.142". */
        fun formatGrouped(value: Int): String {
            val digits = kotlin.math.abs(value).toString()
            val grouped = digits.reversed().chunked(3).joinToString(".").reversed()
            return if (value < 0) "-$grouped" else grouped
        }
    }
}
