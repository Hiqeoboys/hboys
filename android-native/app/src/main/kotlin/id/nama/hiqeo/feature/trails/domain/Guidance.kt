package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.LatLng
import java.time.Duration
import kotlin.math.max

// Port 1:1 dari guidance_config.dart, guidance_state.dart, dan straight_line_guidance_texts.dart.

/** Parameter mesin pemandu kembali ke jalur. */
data class GuidanceConfig(
    /** Jarak minimal keluar jalur sebelum dinyatakan menyimpang. */
    val offRouteMinM: Double = 40.0,
    /** Pengali akurasi GPS untuk ambang keluar jalur dinamis. */
    val offRouteAccuracyFactor: Double = 2.0,
    /** Lama berturut-turut di luar ambang sebelum status keluar jalur aktif. */
    val offRouteDwell: Duration = Duration.ofSeconds(5),
    val returnToleranceM: Double = 20.0,
    /** Lama berturut-turut di dalam toleransi sebelum dinyatakan kembali. */
    val returnDwell: Duration = Duration.ofSeconds(3),
    /** Jarak pandang ke depan pada jejak mundur untuk titik target. */
    val lookaheadM: Double = 25.0,
    /** Jarak ke target untuk maju ke titik berikutnya. */
    val targetReachedM: Double = 12.0,
    /** Akurasi maksimal titik jejak yang boleh dipakai. */
    val trailMaxAccuracyM: Double = 35.0,
    val trailResampleM: Double = 5.0,
    val simplifyToleranceM: Double = 4.0,
    /** Umur fix GPS sebelum dianggap basi. */
    val staleFixSeconds: Int = 10,
    /** Ambang kecepatan untuk memilih course GPS vs kompas. */
    val headingSpeedThresholdMps: Double = 1.0,
    /** Jendela maju-mundur sepanjang rute untuk preferensi segmen switchback. */
    val switchbackWindowMeters: Double = 300.0,
) {
    fun offRouteThresholdM(accuracyM: Double) = max(offRouteMinM, offRouteAccuracyFactor * accuracyM)
    fun returnThresholdM(accuracyM: Double) = max(returnToleranceM, accuracyM)
}

enum class GuidanceUnavailableReason {
    /** Layanan lokasi sistem mati. */
    NeedsLocation,
    /** Izin lokasi belum diberikan. */
    NeedsPermission,
    /** Belum ada rute utama. */
    NoRoute,
    /** Belum ada sinyal GPS atau fix terakhir basi. */
    WaitingGps,
}

sealed interface GuidanceState {
    data class Unavailable(val reason: GuidanceUnavailableReason) : GuidanceState

    /** Pengguna meminta petunjuk dan sistem menunggu fix GPS (maks 3 detik). */
    data object CheckingPosition : GuidanceState

    data class OnRoute(val distanceToRouteM: Double) : GuidanceState

    /** Dipandu mundur menyusuri jejak rekaman. [bearingDeg] mutlak dari utara; UI mengurangi arah hadap HP. */
    data class FollowingTrail(
        val bearingDeg: Double,
        val distToNextM: Double,
        val remainingTrailM: Double,
        val offRouteM: Double,
        val progress: Double,
        val targetPoint: LatLng,
        val guidePath: List<LatLng>,
    ) : GuidanceState

    /** Garis lurus ke titik jalur terdekat saat tidak ada jejak yang bisa diikuti. */
    data class StraightLine(
        val bearingDeg: Double,
        val distToRouteM: Double,
        val progress: Double,
        val targetPoint: LatLng,
        val accuracyM: Double? = null,
    ) : GuidanceState

    data object Returned : GuidanceState
}

/**
 * Teks resmi mode garis lurus. PERINGATAN KESELAMATAN: jangan menambahkan kata "aman" atau
 * "rute aman"; garis lurus bukan rute terverifikasi dan bisa menembus tebing, jurang, atau sungai.
 */
object StraightLineGuidanceTexts {
    const val MODE_LABEL = "Garis lurus, bukan rute"
    const val DIALOG_TITLE = "Peringatan penting"
    const val DIALOG_CONTENT =
        "Petunjuk ini hanya garis lurus ke jalur terdekat, bukan rute yang sudah kamu lalui. " +
            "Di antaranya bisa ada tebing, jurang, sungai, atau medan berbahaya yang tidak terlihat di peta. " +
            "Jangan menembus medan yang tidak kamu lihat jelas. Bila ragu, berhenti, tetap di tempat, dan minta bantuan."
    const val DIALOG_CANCEL = "Batal"
    const val DIALOG_SOS = "SOS"
    const val DIALOG_ACKNOWLEDGE = "Saya mengerti"
    const val WARNING_CARD_TEXT =
        "Ini hanya arah lurus. Di antaranya bisa ada tebing, jurang, atau sungai. " +
            "Jangan menembus medan yang tidak terlihat jelas. Bila ragu, berhenti dan minta bantuan."
    /** Jarak ke jalur > 1.000 m. */
    const val FAR_FROM_ROUTE_WARNING = "Kamu jauh dari jalur. Pertimbangkan berhenti dan minta bantuan."
    /** Akurasi GPS > 30 m. */
    const val LOW_ACCURACY_WARNING = "Akurasi GPS rendah, arah bisa meleset."
    const val PENDING_ACKNOWLEDGE_NOTICE = "Konfirmasi peringatan untuk melihat arah garis lurus"
    const val OPEN_DIALOG_BUTTON = "Buka peringatan"

    val allUserFacingTexts = listOf(
        MODE_LABEL, DIALOG_TITLE, DIALOG_CONTENT, DIALOG_CANCEL, DIALOG_SOS, DIALOG_ACKNOWLEDGE,
        WARNING_CARD_TEXT, FAR_FROM_ROUTE_WARNING, LOW_ACCURACY_WARNING, PENDING_ACKNOWLEDGE_NOTICE, OPEN_DIALOG_BUTTON,
    )
}
