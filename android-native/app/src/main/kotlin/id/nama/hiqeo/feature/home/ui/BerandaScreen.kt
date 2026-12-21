package id.nama.hiqeo.feature.home.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.home.domain.greetingForHour
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.LocalFramedCards
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.LocalTime

/** Tujuan dari Beranda; dipetakan ke rute oleh `HiqeoNavHost`. */
enum class BerandaLink { Profil, Notifikasi, SiapNaik, Sos, P3k, Kontak, Pencapaian, Riwayat, Plus, Panduan }

/** Port `BerandaPage` (K12): header sapaan, grid 2×2 telemetri/mesh, Fitur Lainnya, dan Panduan Pemula. Berbingkai. */
@Composable
fun BerandaScreen(onOpen: (BerandaLink) -> Unit, onOpenKartu: (String) -> Unit, viewModel: BerandaViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    LifecycleStartEffect(state.user?.id) {
        viewModel.refresh()
        onStopOrDispose {}
    }
    CompositionLocalProvider(LocalFramedCards provides true) {
        HiqeoTabColumn(title = null) {
            item(key = "header") { Header(state, onOpen) }
            item(key = "title") {
                Text(
                    "Siap Menuju\nPuncak Berikutnya",
                    Modifier.padding(top = 8.dp, bottom = 8.dp).semantics { heading() },
                    style = MaterialTheme.typography.displaySmall.copy(fontSize = 27.sp, lineHeight = 1.14.em, fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.6).sp),
                )
            }
            item(key = "row1") {
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    NextHikeCard(Modifier.weight(1f).fillMaxHeight()) { onOpen(BerandaLink.SiapNaik) }
                    MetricMeshCard(
                        palette = MeshPalette.SunburstSummit,
                        icon = R.drawable.ic_lucide_mountain,
                        label = "Elevasi Maks",
                        digits = state.maxElevationDigits,
                        unit = "MDPL",
                        description = if (state.hasMaxElevation) "Elevasi Maks ${state.maxElevationDigits} mdpl" else "Elevasi Maks belum tercatat",
                        modifier = Modifier.weight(1f).fillMaxHeight(),
                    )
                }
            }
            item(key = "row2") {
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    MetricMeshCard(
                        palette = MeshPalette.MintGlacier,
                        icon = R.drawable.ic_lucide_footprints,
                        label = "Hiking Terakhir",
                        digits = state.lastHikeKmDigits,
                        unit = "KILOMETER",
                        description = if (state.hasLastHike) "Hiking Terakhir ${state.lastHikeKmDigits} kilometer" else "Hiking Terakhir belum ada riwayat",
                        modifier = Modifier.weight(1f).fillMaxHeight(),
                    )
                    KartuCard(state.lastSessionId, onOpenKartu, Modifier.weight(1f).fillMaxHeight())
                }
            }
            item(key = "features") { FeaturesCard(onOpen) }
            item(key = "guide") { GuideCard { onOpen(BerandaLink.Panduan) } }
        }
    }
}

@Composable
private fun Header(state: BerandaState, onOpen: (BerandaLink) -> Unit) {
    val c = LocalHiqeoColors.current
    val user = state.user
    val name = user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username?.let { "@$it" } ?: "Pendaki"
    Row(Modifier.fillMaxWidth().padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Avatar(user?.avatarUrl, name, 44.dp, onClick = { onOpen(BerandaLink.Profil) })
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(greetingForHour(LocalTime.now().hour), style = MaterialTheme.typography.labelMedium.copy(fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold), color = c.textSecondary)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    name,
                    Modifier.weight(1f, fill = false),
                    style = MaterialTheme.typography.titleMedium.copy(fontSize = 16.5.sp, fontWeight = FontWeight.ExtraBold),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (user?.isOfficial == true) {
                    Spacer(Modifier.width(4.dp))
                    Icon(painterResource(R.drawable.ic_lucide_badge_check), "Akun resmi", Modifier.size(18.dp), tint = c.primary)
                }
            }
        }
        if (user != null) {
            Spacer(Modifier.width(12.dp))
            Box {
                HiqeoIconButton(
                    R.drawable.ic_lucide_bell,
                    if (state.hasUnread) "Notifikasi, ada pemberitahuan baru" else "Notifikasi",
                    onClick = { onOpen(BerandaLink.Notifikasi) },
                )
                if (state.hasUnread) Box(Modifier.align(Alignment.TopEnd).padding(10.dp).size(9.dp).background(c.notificationBadge, CircleShape))
            }
        }
    }
}

/** K12: rencana Siap Naik belum disimpan native, jadi kartu ini selalu berupa ajakan yang membuka Siap Naik. */
@Composable
private fun NextHikeCard(modifier: Modifier, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(modifier, onClick = onClick, onClickLabel = "Siapkan pendakian", padding = PaddingValues(15.dp), radius = 22.dp) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconTile(R.drawable.ic_lucide_compass)
            Spacer(Modifier.weight(1f))
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(18.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(14.dp))
        Overline("BERIKUTNYA")
        Spacer(Modifier.height(4.dp))
        Text("Atur gunung, jalur, dan perlengkapanmu.", style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.5.sp), color = c.textSecondary)
        Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
        Text("Siapkan pendakian", style = MaterialTheme.typography.labelLarge.copy(fontSize = 13.5.sp, fontWeight = FontWeight.ExtraBold), color = c.primary)
    }
}

/** Kartu mesh angka besar (Elevasi Maks / Hiking Terakhir). Pembaca layar membaca satu kalimat utuh. */
@Composable
private fun MetricMeshCard(palette: MeshPalette, @DrawableRes icon: Int, label: String, digits: String, unit: String, description: String, modifier: Modifier) {
    GradientCard(palette, modifier.clearAndSetSemantics { contentDescription = description }, radius = 22.dp, padding = PaddingValues(horizontal = 14.dp, vertical = 18.dp)) {
        Column(Modifier.fillMaxWidth().heightIn(min = 146.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Icon(painterResource(icon), null, Modifier.size(23.dp), tint = MeshInk.primary)
            Spacer(Modifier.height(8.dp))
            Text(label, style = MaterialTheme.typography.labelMedium.copy(fontSize = 12.5.sp, fontWeight = FontWeight.Bold), color = MeshInk.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(10.dp))
            DotMatrixText(digits, dot = 2.9.dp, gap = 0.9.dp, letterSpacing = 2.6.dp, color = MeshInk.primary)
            Spacer(Modifier.height(10.dp))
            Text(unit, style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp, fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
        }
    }
}

@Composable
private fun KartuCard(sessionId: String?, onOpenKartu: (String) -> Unit, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(
        modifier,
        onClick = sessionId?.let { id -> { onOpenKartu(id) } },
        onClickLabel = "Lihat Kartu",
        padding = PaddingValues(15.dp),
        radius = 22.dp,
    ) {
        IconTile(R.drawable.ic_lucide_image)
        Spacer(Modifier.height(14.dp))
        Overline("KARTU PENDAKIAN")
        Spacer(Modifier.height(4.dp))
        Text(
            if (sessionId != null) "Bagikan ringkasan pendakian terakhirmu." else "Selesaikan pendakian pertama untuk membuat kartu.",
            style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.5.sp),
            color = c.textSecondary,
        )
        Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
        if (sessionId != null) Text("Lihat Kartu", style = MaterialTheme.typography.labelLarge.copy(fontSize = 13.5.sp, fontWeight = FontWeight.ExtraBold), color = c.primary)
    }
}

private data class Feature(val link: BerandaLink, val label: String, @param:DrawableRes val icon: Int)

private val FEATURES = listOf(
    Feature(BerandaLink.Sos, "SOS", R.drawable.ic_lucide_siren),
    Feature(BerandaLink.P3k, "P3K", R.drawable.ic_lucide_shield_alert),
    Feature(BerandaLink.Kontak, "Kontak Darurat", R.drawable.ic_lucide_phone),
    Feature(BerandaLink.Pencapaian, "Pencapaian", R.drawable.ic_lucide_award),
    Feature(BerandaLink.Riwayat, "Riwayat", R.drawable.ic_lucide_history),
    Feature(BerandaLink.Plus, "Hiqeo Plus", R.drawable.ic_lucide_crown),
)

/** Port `ExpandableFeaturesCard`: tertutup di awal, grid 3 kolom ikon + label. */
@Composable
private fun FeaturesCard(onOpen: (BerandaLink) -> Unit) {
    val c = LocalHiqeoColors.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    val rotation by animateFloatAsState(if (expanded) 180f else 0f, label = "featuresChevron")
    TelemetrySurface(Modifier.fillMaxWidth(), padding = PaddingValues(0.dp), radius = 22.dp) {
        Row(
            Modifier
                .fillMaxWidth()
                .clickable(onClickLabel = if (expanded) "Sembunyikan Fitur Lainnya" else "Tampilkan Fitur Lainnya", role = Role.Button) { expanded = !expanded }
                .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
                .padding(15.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconTile(R.drawable.ic_lucide_layout_grid)
            Spacer(Modifier.width(12.dp))
            Text("Fitur Lainnya", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold))
            Icon(painterResource(R.drawable.ic_lucide_chevron_down), null, Modifier.size(20.dp).rotate(rotation), tint = c.textSecondary)
        }
        AnimatedVisibility(expanded) {
            Column(Modifier.padding(start = 9.dp, end = 9.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                FEATURES.chunked(3).forEach { row ->
                    Row(Modifier.fillMaxWidth()) {
                        row.forEach { f -> FeatureTile(f, Modifier.weight(1f)) { onOpen(f.link) } }
                        repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun FeatureTile(feature: Feature, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier
            .clip(RoundedCornerShape(16.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 10.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        IconTile(feature.icon, size = 44)
        Spacer(Modifier.height(6.dp))
        Text(feature.label, style = MaterialTheme.typography.labelMedium.copy(fontSize = 12.sp, fontWeight = FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun GuideCard(onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), radius = 22.dp, padding = PaddingValues(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Panduan Pemula", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold))
            IconTile(R.drawable.ic_lucide_compass)
        }
        Spacer(Modifier.height(8.dp))
        Text(
            "Bekal dasar naik gunung dengan diagram teknis lapangan: susun carrier, dirikan tenda, hingga etika jalur.",
            style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.5.sp),
            color = c.textSecondary,
        )
        Spacer(Modifier.height(14.dp))
        HiqeoButton("Buka Panduan Lengkap", onClick, variant = HiqeoButtonVariant.Secondary)
    }
}

@Composable
private fun Overline(text: String) {
    Text(text, style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.5.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = LocalHiqeoColors.current.textSecondary)
}

@Composable
private fun IconTile(@DrawableRes icon: Int, size: Int = 38) {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(size.dp).background(c.secondary, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), null, Modifier.size((size * 0.5f).dp), tint = c.textPrimary)
    }
}
