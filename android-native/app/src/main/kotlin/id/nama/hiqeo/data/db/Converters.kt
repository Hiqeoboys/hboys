package id.nama.hiqeo.data.db

import androidx.room.TypeConverter
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * Tanggal disimpan sebagai teks ISO-8601 UTC dengan milidetik tetap, sama seperti drift
 * (`toIso8601String`). Lebar tetap menjaga urutan indeks teks tetap kronologis.
 */
class Converters {
    @TypeConverter
    fun fromInstant(value: Instant?): String? = value?.let(FORMAT::format)

    @TypeConverter
    fun toInstant(value: String?): Instant? = value?.let(Instant::parse)

    private companion object {
        val FORMAT: DateTimeFormatter =
            DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)
    }
}
