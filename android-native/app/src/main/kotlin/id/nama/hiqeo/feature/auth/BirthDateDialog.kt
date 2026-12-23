package id.nama.hiqeo.feature.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogProperties
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

private val INDONESIAN: Locale = Locale.forLanguageTag("id-ID")
private val LONG_DATE = DateTimeFormatter.ofPattern("d MMMM yyyy", INDONESIAN)

/** Batas `showDatePicker` Flutter: 1920 sampai sepuluh tahun lalu, mulai dari 14 Mei 2001 bila belum diisi. */
private val DEFAULT_BIRTH_DATE: LocalDate = LocalDate.of(2001, 5, 14)
private const val FIRST_YEAR = 1920
private const val MIN_AGE_YEARS = 10L

/** "8 April 1945"; null bila [raw] kosong atau bukan tanggal ISO. */
internal fun formatBirthDate(raw: String?): String? = raw?.let(::parseDateOrNull)?.format(LONG_DATE)

internal fun parseDateOrNull(raw: String): LocalDate? = try {
    LocalDate.parse(raw.take(10))
} catch (_: DateTimeParseException) {
    null
}

/** Pemilih tanggal lahir berbahasa Indonesia (di Flutter bulan dan harinya tampil dalam bahasa Inggris). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BirthDateDialog(initial: LocalDate?, busy: Boolean, onDismiss: () -> Unit, onPick: (LocalDate) -> Unit) {
    val c = LocalHiqeoColors.current
    val state = remember {
        val latest = LocalDate.now().minusYears(MIN_AGE_YEARS)
        DatePickerState(
            locale = INDONESIAN,
            initialSelectedDateMillis = (initial ?: DEFAULT_BIRTH_DATE).atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(),
            yearRange = FIRST_YEAR..latest.year,
            selectableDates = object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = !utcTimeMillis.toUtcDate().isAfter(latest)
                override fun isSelectableYear(year: Int) = year in FIRST_YEAR..latest.year
            },
        )
    }
    val picked = state.selectedDateMillis?.toUtcDate()
    val colors = DatePickerDefaults.colors(containerColor = c.surface)
    // Kalender M3 selalu 360 dp; di HP selebar itu dikecilkan supaya dialog tetap punya jarak 16 dp dari tepi layar.
    val fit = ((LocalConfiguration.current.screenWidthDp - 32) / 360f).coerceIn(0.8f, 1f)
    BasicAlertDialog(onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        val density = LocalDensity.current
        Column(Modifier.width(360.dp * fit).clip(RoundedCornerShape(HiqeoRadius.hero)).background(c.surface).padding(bottom = 24.dp)) {
            CompositionLocalProvider(LocalDensity provides Density(density.density * fit, density.fontScale)) {
                DatePicker(
                    state,
                    Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()),
                    colors = colors,
                    showModeToggle = false,
                    title = { Text("Pilih tanggal lahir", Modifier.padding(start = 24.dp, top = 20.dp, end = 24.dp), style = MaterialTheme.typography.bodySmall, color = c.textSecondary) },
                    headline = {
                        Text(picked?.format(LONG_DATE) ?: "Belum dipilih", Modifier.padding(start = 24.dp, end = 24.dp, bottom = 12.dp), style = MaterialTheme.typography.headlineSmall, color = c.textPrimary)
                    },
                )
            }
            // Susunan tombol sama dengan `HiqeoDialog`, di luar kepadatan kalender supaya ukurannya utuh.
            Column(Modifier.padding(start = 24.dp, top = 8.dp, end = 24.dp), Arrangement.spacedBy(10.dp)) {
                HiqeoButton("Simpan", { picked?.let(onPick) }, enabled = picked != null, loading = busy, minHeight = 52.dp)
                HiqeoButton("Batal", onDismiss, variant = HiqeoButtonVariant.Secondary, enabled = !busy, minHeight = 52.dp)
            }
        }
    }
}

private fun Long.toUtcDate(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneOffset.UTC).toLocalDate()
