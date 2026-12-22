package id.nama.hiqeo.core.format

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoField
import java.time.temporal.TemporalAccessor
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

// Port app/lib/features/plus/domain/plus_format.dart (bagian yang dipakai Estimasi dan Cuaca rute).

/** Bilangan bulat dengan titik ribuan, mis. 1.250; negatif memakai tanda minus U+2212. */
fun groupDigits(value: Int): String {
    val digits = abs(value.toLong()).toString().reversed().chunked(3).joinToString(".").reversed()
    return if (value < 0) "\u2212$digits" else digits
}

fun formatDecimal(value: Double, digits: Int = 1): String = String.format(Locale.ROOT, "%.${digits}f", value).replace('.', ',')

fun formatKm(meters: Double): String = "${formatDecimal(meters / 1000, if (meters >= 100_000) 0 else 1)} km"

/** "13j 39m", atau "45 mnt" di bawah satu jam. */
fun formatDurationShort(seconds: Long): String {
    val total = seconds.coerceAtLeast(0)
    val hours = total / 3600
    val minutes = total % 3600 / 60
    return if (hours > 0) "${hours}j ${minutes.toString().padStart(2, '0')}m" else "$minutes mnt"
}

/** "06.05". */
fun formatClock(time: TemporalAccessor): String =
    "${time.get(ChronoField.HOUR_OF_DAY).toString().padStart(2, '0')}.${time.get(ChronoField.MINUTE_OF_HOUR).toString().padStart(2, '0')}"

fun formatTemperature(celsius: Double): String = "${celsius.roundToInt()}°C"

fun formatUvIndex(value: Double): String = if (!value.isFinite() || value <= 0) "0,0" else formatDecimal(value)

/** "Senin", atau "Senin, 24 Nov" dengan [withDate]. */
fun formatDay(date: LocalDate, withDate: Boolean = false): String = date.format(if (withDate) DAY_DATE else DAY)

/** "24 Nov". */
fun formatDayMonth(date: LocalDate): String = date.format(DAY_MONTH)

private val INDONESIA = Locale.forLanguageTag("id-ID")
private val DAY = DateTimeFormatter.ofPattern("EEEE", INDONESIA)
private val DAY_DATE = DateTimeFormatter.ofPattern("EEEE, d MMM", INDONESIA)
private val DAY_MONTH = DateTimeFormatter.ofPattern("d MMM", INDONESIA)
