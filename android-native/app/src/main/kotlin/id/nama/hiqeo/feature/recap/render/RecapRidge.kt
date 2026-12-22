package id.nama.hiqeo.feature.recap.render

import androidx.compose.ui.geometry.Offset
import id.nama.hiqeo.feature.recap.domain.RecapWeek
import kotlin.math.abs
import kotlin.math.pow

// Bentuk khas Rekap: tiap minggu aktif adalah satu puncak. Dipakai layar (Compose) dan poster (android.graphics).

private const val SAMPLES_PER_WEEK = 8

/** Turun per minggu dari puncak, dalam pecahan tinggi penuh. */
private const val NEAR_SLOPE = 0.24f
private const val FAR_SLOPE = 0.09f

/** Tinggi 0..1 per minggu. Pangkat < 1 menjaga minggu ringan tetap terlihat di samping minggu terberat. */
internal fun ridgeHeights(weeks: List<RecapWeek>): List<Float> {
    val top = weeks.maxOfOrNull { it.effort }?.takeIf { it > 0 } ?: return List(weeks.size) { 0f }
    return weeks.map { (it.effort / top).pow(0.75).toFloat() }
}

/** Garis punggungan depan. Lereng hanya bentuk: nilai minggu dibaca di puncaknya atau lewat keterangan. */
internal fun nearRidge(heights: List<Float>): List<Float> = slopes(heights, NEAR_SLOPE)

/** Pegunungan jauh di belakang: jumlah 7 minggu yang makin ringan ke tepi, dengan lereng landai, jadi musim ramai terbaca sebagai bukit. */
internal fun farRidge(heights: List<Float>): List<Float> {
    val smooth = heights.indices.map { i -> (i - 3..i + 3).sumOf { (heights.getOrElse(it) { 0f } * (4 - abs(it - i))).toDouble() }.toFloat() }
    val top = smooth.maxOrNull()?.takeIf { it > 0f } ?: 1f
    return slopes(smooth.map { it / top }, FAR_SLOPE)
}

/** Tinggi di tengah minggu [week] pada hasil [nearRidge]. */
internal fun List<Float>.atWeek(week: Int): Float = this[week * SAMPLES_PER_WEEK + SAMPLES_PER_WEEK / 2]

private fun slopes(heights: List<Float>, slope: Float): List<Float> = List(heights.size * SAMPLES_PER_WEEK + 1) { s ->
    val at = s / SAMPLES_PER_WEEK.toFloat() - 0.5f
    heights.indices.maxOf { heights[it] - abs(at - it) * slope }.coerceAtLeast(0f)
}

/** Titik garis dari tepi kiri ke tepi kanan; [height] adalah garis dasar dan puncak 1 berada di y = 0. */
internal fun ridgePoints(ridge: List<Float>, width: Float, height: Float): List<Offset> =
    ridge.mapIndexed { i, h -> Offset(i / (ridge.size - 1f) * width, height * (1f - h)) }
