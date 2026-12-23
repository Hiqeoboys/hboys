package id.nama.hiqeo.feature.plus.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import id.nama.hiqeo.R
import id.nama.hiqeo.core.plus.PLUS_GRACE_DAYS
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.Piko
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// Port app/lib/features/plus/presentation/widgets/.

private val DATE = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.forLanguageTag("id-ID")).withZone(ZoneId.systemDefault())

/** `formatDate` plus_format.dart: "24 Nov 2026". */
internal fun formatPlusDate(at: Instant): String = DATE.format(at)

/** Port `PlusScrollPage`: bar atas tetap, isi bergulir (tepi 16 dp), dan bilah bawah opsional dengan garis atas 1 dp. */
@Composable
fun PlusPage(title: String, onBack: () -> Unit, subtitle: String? = null, bottomBar: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(title, onBack, subtitle = subtitle)
        Column(
            Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .hiqeoContentWidth()
                .padding(start = HiqeoSpacing.lg, top = HiqeoSpacing.sm, end = HiqeoSpacing.lg, bottom = 40.dp),
            content = content,
        )
        if (bottomBar != null) {
            HorizontalDivider(thickness = 1.dp, color = LocalHiqeoColors.current.hairline)
            Box(Modifier.hiqeoContentWidth().padding(horizontal = HiqeoSpacing.lg, vertical = HiqeoSpacing.md)) { bottomBar() }
        }
    }
}

/** Port `PlusNotice`: ikon 16 dp dan kalimat kecil; [warning] memakai warna teks peringatan. [actionLabel] menambah pil di bawah kalimat. */
@Composable
fun PlusNotice(text: String, @DrawableRes icon: Int, modifier: Modifier = Modifier, warning: Boolean = false, actionLabel: String? = null, onAction: () -> Unit = {}) {
    val c = LocalHiqeoColors.current
    val color = if (warning) c.warningText else c.textSecondary
    Row(modifier.fillMaxWidth()) {
        Icon(painterResource(icon), null, Modifier.padding(top = 1.dp).size(16.dp), tint = color)
        Spacer(Modifier.width(HiqeoSpacing.sm))
        Column(Modifier.weight(1f)) {
            Text(text, style = MaterialTheme.typography.bodySmall, color = color)
            if (actionLabel != null) HiqeoPillButton(actionLabel, onAction, Modifier.padding(top = 4.dp))
        }
    }
}

/** Fitur yang tidak termasuk paket Starter (`PlusGate(requireFullPlan: true)`). */
const val FULL_PLAN_LABEL = "Khusus Hiqeo Plus Mahasiswa & Tahunan"

/** Port tampilan terkunci `PlusGate`: ada bila rute dibuka tanpa akses, misalnya paket berakhir saat layar terbuka. */
@Composable
fun PlusLockedPage(title: String, description: String, onBack: () -> Unit, onOpenPlans: () -> Unit) = PlusPage(title, onBack) {
    PlusEmptyState(FULL_PLAN_LABEL, description, R.drawable.ic_lucide_lock, "Buka Hiqeo Plus", onOpenPlans)
}

/** Port `PlusEmptyState`: ikon dalam lingkaran 40 dp, judul, penjelasan, dan satu tombol sekunder. */
@Composable
fun PlusEmptyState(title: String, message: String, @DrawableRes icon: Int, actionLabel: String, onAction: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), radius = HiqeoRadius.card) {
        Box(Modifier.size(40.dp).background(c.secondary.copy(alpha = 0.5f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), null, Modifier.size(20.dp), tint = c.primary)
        }
        Text(title, Modifier.padding(top = HiqeoSpacing.md, bottom = HiqeoSpacing.xs), style = MaterialTheme.typography.titleMedium, color = c.textPrimary)
        Text(message, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
        Spacer(Modifier.height(HiqeoSpacing.md))
        HiqeoButton(actionLabel, onAction, variant = HiqeoButtonVariant.Secondary)
    }
}

/** Port `PlusGraceWarningCard` untuk masa tenggang dan langganan yang sudah berakhir. */
@Composable
fun PlusGraceWarningCard(access: PlusAccess, onSubscribeAgain: () -> Unit, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val until = access.graceEndsAt?.let { " hingga ${formatPlusDate(it)}" }.orEmpty()
    val shape = RoundedCornerShape(12.dp)
    TelemetrySurface(modifier.fillMaxWidth(), radius = HiqeoRadius.card) {
        Column(Modifier.fillMaxWidth().background(c.warning.copy(alpha = 0.08f), shape).border(1.dp, c.warning.copy(alpha = 0.45f), shape).padding(HiqeoSpacing.md)) {
            Row {
                Icon(painterResource(R.drawable.ic_lucide_triangle_alert), null, Modifier.padding(top = 2.dp).size(18.dp), tint = c.warningText)
                Spacer(Modifier.width(HiqeoSpacing.sm))
                Text(
                    if (access.isGrace) "Masa aktif Hiqeo Plus telah berakhir" else "Langganan Hiqeo Plus kamu berakhir",
                    style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.ExtraBold),
                    color = c.warningText,
                )
            }
            Spacer(Modifier.height(HiqeoSpacing.xs))
            Text(
                if (access.isGrace) {
                    "Kamu masih mendapat masa tenggang $PLUS_GRACE_DAYS hari$until untuk memakai fitur umum Plus sebelum terkunci kembali. " +
                        "Khusus fitur obrolan Komunitas dan Leaderboard langsung terkunci begitu masa aktif berakhir."
                } else {
                    "Masa tenggang $PLUS_GRACE_DAYS hari sudah berakhir dan fitur Plus telah terkunci kembali. Riwayat pendakian serta peta offline kamu tetap aman."
                },
                style = MaterialTheme.typography.bodySmall,
                color = c.textPrimary,
            )
            Spacer(Modifier.height(HiqeoSpacing.md))
            HiqeoButton("Berlangganan lagi", onSubscribeAgain)
        }
    }
}

/**
 * Port `PikoPlusGatewaySheet` untuk fitur Plus umum, dipakai di dalam `GlassSheetHost`. Piko bertumpu di tepi atas panel
 * (80 dp di atasnya), jadi tinggi maksimal sheet perlu ditambah [GATEWAY_PIKO_OFFSET]. [bottomInset] = ruang navbar
 * di layar tab, supaya "Nanti saja" tidak tertutup.
 */
@Composable
fun BoxScope.PlusGatewaySheet(
    feature: String,
    signedIn: Boolean,
    onSignIn: () -> Unit,
    onOpenPlans: () -> Unit,
    onDismiss: () -> Unit,
    bottomInset: Dp = 0.dp,
    summary: String = "Aktifkan Hiqeo Plus untuk membuka $feature beserta prakiraan per pos, estimasi logistik, dan peta offline tanpa batas.",
    title: String = "$feature di Hiqeo Plus",
    subtitle: String? = "Tersedia di semua paket Hiqeo Plus",
    signInLabel: String = "Masuk Akun Hiqeo",
    showPlans: Boolean = true,
) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    GlassSheetPanel(Modifier.padding(start = 12.dp, top = GATEWAY_PIKO_OFFSET, end = 12.dp)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 20.dp, top = 28.dp, end = 20.dp, bottom = 16.dp + bottomInset).navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                title,
                Modifier.semantics { heading() },
                style = type.titleLarge.copy(fontWeight = FontWeight.ExtraBold, lineHeight = 1.2.em),
                color = c.textPrimary,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(4.dp))
            if (subtitle != null) Text(subtitle, style = type.labelMedium.copy(fontWeight = FontWeight.Bold), color = c.primary, textAlign = TextAlign.Center)
            Spacer(Modifier.height(10.dp))
            Text(summary, style = type.bodyMedium.copy(lineHeight = 1.45.em), color = c.textSecondary, textAlign = TextAlign.Center)
            Spacer(Modifier.height(18.dp))
            if (signedIn) {
                HiqeoButton("Tingkatkan ke Hiqeo Plus", onOpenPlans)
            } else {
                HiqeoButton(signInLabel, onSignIn)
                if (showPlans) {
                    Spacer(Modifier.height(8.dp))
                    HiqeoButton("Lihat Paket Hiqeo Plus", onOpenPlans, variant = HiqeoButtonVariant.Secondary)
                }
            }
            Spacer(Modifier.height(4.dp))
            Box(
                Modifier.heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onDismiss).padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center,
            ) { Text("Nanti saja", style = type.labelLarge, color = c.textSecondary) }
        }
    }
    Piko(Modifier.align(Alignment.TopCenter))
}

val GATEWAY_PIKO_OFFSET = 80.dp
