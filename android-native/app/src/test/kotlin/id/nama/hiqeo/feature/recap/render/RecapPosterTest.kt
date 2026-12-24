package id.nama.hiqeo.feature.recap.render

import android.content.Context
import androidx.compose.ui.geometry.Offset
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.domain.HardestSession
import id.nama.hiqeo.feature.recap.domain.RecapDay
import id.nama.hiqeo.feature.recap.domain.RecapWeek
import java.time.LocalDate
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Mode lama tidak menggambar piksel, sehingga semua poster tampak sama.
class RecapPosterTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val day = LocalDate.of(2026, 5, 16)

    private fun recap(place: String? = "Gunung Merbabu") = AnnualRecap(
        year = 2026,
        through = LocalDate.of(2026, 12, 22),
        sessionCount = 38,
        distanceM = 312_400.0,
        elevationGainM = 14_230.0,
        days = (0 until 38).map { RecapDay(LocalDate.ofYearDay(2026, 4 + it * 9), 1, 8_000.0, 6.0 + it * 7 % 19) },
        landmark = AnnualRecap.landmarkStat(14_230.0, emptyList()),
        tagline = "Setiap sesi di 2026 membangun fondasi kebugaran jalurmu.",
        evidences = listOf("12 dari 38 sesi dimulai sebelum pukul 07.00", "Rata-rata menanjak 374 m per sesi"),
        hardest = HardestSession("s1", day, 18_200.0, 1_640.0, 31_000, place, listOf(NormalizedPoint(0.1f, 0.9f), NormalizedPoint(0.4f, 0.5f), NormalizedPoint(0.5f, 0.6f), NormalizedPoint(0.9f, 0.1f))),
    )

    @Test
    fun semuaVarianBerukuran9x16DanLokasiBisaDisembunyikan() {
        for (variant in RecapPosterVariant.entries) {
            val bitmap = renderRecapPoster(context, recap(), variant, hideLocation = false)
            assertEquals(1080, bitmap.width)
            assertEquals(1920, bitmap.height)
        }
        val hidden = renderRecapPoster(context, recap(), RecapPosterVariant.Hardest, hideLocation = true)
        val noTrace = renderRecapPoster(context, recap(place = null).let { it.copy(hardest = it.hardest!!.copy(route = emptyList())) }, RecapPosterVariant.Hardest, hideLocation = false)
        assertTrue("poster tersembunyi tidak boleh memuat nama tempat atau rute", hidden.sameAs(noTrace))
        assertFalse(hidden.sameAs(renderRecapPoster(context, recap(), RecapPosterVariant.Hardest, hideLocation = false)))
    }

    @Test
    fun punggunganMengikutiMingguTerberat() {
        fun week(effort: Double) = RecapWeek(day, day, 1, 0.0, effort)
        assertEquals(listOf(0f, 0.125f, 1f), ridgeHeights(listOf(week(0.0), week(1.25), week(20.0))).map { (it * 1000).roundToInt() / 1000f })
        assertEquals(List(3) { 0f }, ridgeHeights(List(3) { week(0.0) }))
        val ridge = nearRidge(List(20) { if (it == 7) 1f else if (it == 15) 0.5f else 0f })
        assertEquals(1f, ridge.atWeek(7))
        assertEquals(0.5f, ridge.atWeek(15))
        assertEquals(0f, ridge.atWeek(0))
        val far = farRidge(List(20) { if (it == 7) 1f else 0f })
        assertEquals("satu minggu aktif = satu puncak, bukan deretan gerigi", 1, far.count { it == 1f })
        assertEquals(1f, far.atWeek(7))
        assertEquals(listOf(Offset(0f, 40f), Offset(100f, 0f)), ridgePoints(listOf(0f, 1f), width = 100f, height = 40f))
    }
}
