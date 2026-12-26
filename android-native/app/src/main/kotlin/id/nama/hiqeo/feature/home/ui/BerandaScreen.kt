package id.nama.hiqeo.feature.home.ui

import android.view.accessibility.AccessibilityManager
import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Transition
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.updateTransition
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.auth.showsOfficialBadge
import id.nama.hiqeo.feature.home.domain.HomeWeatherPage
import id.nama.hiqeo.feature.home.domain.SlopeZone
import id.nama.hiqeo.feature.home.domain.WEATHER_HOLD_MS
import id.nama.hiqeo.feature.home.domain.awaitWeatherTurn
import id.nama.hiqeo.feature.home.domain.greetingForHour
import id.nama.hiqeo.feature.home.domain.kartuBarHeights
import id.nama.hiqeo.feature.home.domain.shortMountainName
import id.nama.hiqeo.feature.home.domain.shortTrailName
import id.nama.hiqeo.feature.home.domain.slopeZones
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.plus.ui.PlusGraceWarningCard
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.safety.ui.EmergencyContactsSheet
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.DotMatrixOdometer
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.LocalFramedCards
import id.nama.hiqeo.ui.components.LocalTabActive
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.ambientMotion
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.analytics
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.LocalTime
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.delay

/** Tujuan dari Beranda; dipetakan ke rute oleh `HiqeoNavHost`. */
enum class BerandaLink { Profil, Akun, Notifikasi, SiapNaik, Lacak, Sos, P3k, Pencapaian, Plus, Panduan }

private enum class BerandaSheet { Contacts, WeatherGateway }

/** Port `BerandaPage`: header sapaan, dua baris kartu, Fitur Lainnya, Panduan Pemula, dan Cuaca Rute. Kartu berbingkai. */
@Composable
fun BerandaScreen(
    onOpen: (BerandaLink) -> Unit,
    onOpenKartu: (String) -> Unit,
    onOpenWeather: (mountainId: String, trailId: String) -> Unit,
    viewModel: BerandaViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val weather by viewModel.weather.collectAsStateWithLifecycle()
    val refreshing by viewModel.refreshing.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    SnackbarEffect(message, viewModel::messageShown)
    var sheet by rememberSaveable { mutableStateOf<BerandaSheet?>(null) }
    LifecycleStartEffect(state.user?.id) {
        viewModel.refresh()
        onStopOrDispose {}
    }
    val close = { sheet = null }
    fun leave(link: BerandaLink) {
        close()
        onOpen(link)
    }
    GlassSheetHost(
        sheet = when (sheet) {
            null -> null
            BerandaSheet.Contacts -> {
                { EmergencyContactsSheet(onSignIn = { leave(BerandaLink.Akun) }, bottomInset = NAV_BAR_SPACE) }
            }
            BerandaSheet.WeatherGateway -> {
                {
                    PlusGatewaySheet(
                        feature = "Cuaca Rute",
                        signedIn = state.user != null,
                        onSignIn = { leave(BerandaLink.Akun) },
                        onOpenPlans = { leave(BerandaLink.Plus) },
                        onDismiss = close,
                        bottomInset = NAV_BAR_SPACE,
                        summary = "Buka prakiraan suhu puncak, peringatan bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.",
                    )
                }
            }
        },
        title = if (sheet == BerandaSheet.WeatherGateway) "Cuaca Rute di Hiqeo Plus" else "Kontak darurat",
        onDismiss = close,
        panelPadding = if (sheet == BerandaSheet.WeatherGateway) GATEWAY_PIKO_OFFSET else 0.dp,
    ) {
        HiqeoPullToRefresh(refreshing, viewModel::pullToRefresh, Modifier.fillMaxSize(), WindowInsets.safeDrawing.asPaddingValues().calculateTopPadding()) {
            BerandaContent(
                state = state,
                weather = weather,
                onOpen = onOpen,
                onOpenKartu = onOpenKartu,
                onContacts = { sheet = BerandaSheet.Contacts },
                onWeather = { page -> if (state.access.hasPlus) onOpenWeather(page.mountainId, page.trailId) else sheet = BerandaSheet.WeatherGateway },
                onShowWeather = viewModel::showWeather,
            )
        }
    }
}

/** Ruang navbar di dalam sheet, tanpa jarak tambahan 16 dp yang dipakai daftar tab. */
private val NAV_BAR_SPACE = NavBarReservedHeight - 16.dp

@Composable
internal fun BerandaContent(
    state: BerandaState,
    weather: List<HomeWeatherPage>,
    onOpen: (BerandaLink) -> Unit,
    onOpenKartu: (String) -> Unit,
    onContacts: () -> Unit,
    onWeather: (HomeWeatherPage) -> Unit,
    onShowWeather: (trailId: String, retry: Boolean) -> Unit,
    featuresExpanded: Boolean = false,
) {
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val dir = LocalLayoutDirection.current
    CompositionLocalProvider(LocalFramedCards provides true) {
        // Isinya sedikit dan selalu sama, jadi kolom biasa: kartu cuaca dan bar elevasi tidak dibuat ulang saat bergulir.
        Column(
            Modifier
                .fillMaxSize()
                .padding(top = insets.calculateTopPadding()) // isi terpotong di bawah status bar, seperti `SafeArea` Flutter
                .verticalScroll(rememberScrollState())
                .hiqeoContentWidth()
                .padding(
                    start = insets.calculateStartPadding(dir) + 16.dp,
                    end = insets.calculateEndPadding(dir) + 16.dp,
                    top = 14.dp,
                    bottom = insets.calculateBottomPadding() + NavBarReservedHeight,
                ),
        ) {
            Header(state, onOpen)
            if (state.access.isGrace) PlusGraceWarningCard(state.access, { onOpen(BerandaLink.Plus) }, Modifier.padding(top = 12.dp))
            Spacer(Modifier.height(20.dp))
            Text(
                "Siap Menuju\nPuncak Berikutnya",
                Modifier.semantics { heading() },
                style = MaterialTheme.typography.displaySmall.copy(fontSize = 27.sp, lineHeight = 1.14.em, letterSpacing = (-0.6).sp),
                color = LocalHiqeoColors.current.textPrimary,
            )
            Spacer(Modifier.height(20.dp))
            CardRow {
                val card = Modifier.weight(1f).fillMaxHeight()
                NextHikeCard(state.plan, card) { onOpen(BerandaLink.SiapNaik) }
                MetricMeshCard(MeshPalette.SunburstSummit, R.drawable.ic_lucide_mountain, "Elevasi Maks", state.maxElevationDigits, "MDPL", card)
            }
            Spacer(Modifier.height(12.dp))
            CardRow {
                val card = Modifier.weight(1f).fillMaxHeight()
                MetricMeshCard(MeshPalette.MintGlacier, R.drawable.ic_lucide_footprints, "Hiking Terakhir", state.lastDistanceDigits, "KILOMETER", card)
                KartuCard(state.kartu, onOpenKartu, { onOpen(BerandaLink.Lacak) }, card)
            }
            Spacer(Modifier.height(16.dp))
            FeaturesCard(state.weeklyStreak, onOpen, onContacts, featuresExpanded)
            Spacer(Modifier.height(16.dp))
            GuideCard { onOpen(BerandaLink.Panduan) }
            if (weather.isNotEmpty()) {
                Spacer(Modifier.height(16.dp))
                // Rencana berganti: kembali ke halaman pertama, tempat gunung rencana berada.
                key(weather.first().trailId) { RouteWeatherCard(weather, onShowWeather, onWeather) }
            }
        }
    }
}

@Composable
private fun CardRow(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp), content = content)

@Composable
private fun Header(state: BerandaState, onOpen: (BerandaLink) -> Unit) {
    val c = LocalHiqeoColors.current
    val user = state.user
    val name = listOf(user?.fullName, user?.username).firstOrNull { !it.isNullOrBlank() }?.trim() ?: "Pendaki"
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Avatar(user?.avatarUrl, name, 44.dp, plusRim = state.access.hasFullSocialAccess, planId = state.access.planId, onClick = { onOpen(BerandaLink.Profil) })
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(greetingForHour(LocalTime.now().hour), style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.5.sp, lineHeight = 1.45.em, fontWeight = FontWeight.Medium), color = c.textSecondary)
            Spacer(Modifier.height(1.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    name,
                    Modifier.weight(1f, fill = false),
                    style = MaterialTheme.typography.titleMedium.copy(fontSize = 16.5.sp, lineHeight = 1.4.em, fontWeight = FontWeight.ExtraBold),
                    color = c.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (user?.showsOfficialBadge == true) {
                    Spacer(Modifier.width(6.dp))
                    OfficialBadge()
                }
            }
        }
        Spacer(Modifier.width(8.dp))
        BellButton(state.hasUnread) { onOpen(BerandaLink.Notifikasi) }
    }
}

/** Port `_BerandaNotificationButton`: lingkaran 44 dp di area sentuh 48 dp, titik 10 dp dengan tepi warna latar. */
@Composable
private fun BellButton(hasUnread: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Box(Modifier.size(44.dp).background(c.glassFillSafe, CircleShape).border(1.dp, c.hairline, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.ic_lucide_bell), if (hasUnread) "Notifikasi, ada pemberitahuan baru" else "Notifikasi", Modifier.size(20.dp), tint = c.textPrimary)
        }
        if (hasUnread) {
            Box(Modifier.align(Alignment.TopEnd).padding(top = 2.dp, end = 2.dp).size(10.dp).background(c.notificationBadge, CircleShape).border(1.5.dp, c.background, CircleShape))
        }
    }
}

@Composable
private fun ChevronCircle() {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(34.dp).border(1.dp, c.hairline.copy(alpha = if (c.isDark) 0.35f else 0.25f), CircleShape), contentAlignment = Alignment.Center) {
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(16.dp), tint = c.textPrimary)
    }
}

/** Port `_NextHikeCard`: rencana dari Siapkan Pendakian, atau ajakan memilih gunung. */
@Composable
private fun NextHikeCard(plan: SoloHikePlan?, modifier: Modifier, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(modifier, onClick = onClick, onClickLabel = "Siapkan pendakian", padding = PaddingValues(15.dp), radius = 26.dp) {
        Column(Modifier.fillMaxWidth().weight(1f).heightIn(min = 150.dp), verticalArrangement = Arrangement.SpaceBetween) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                ChevronCircle()
                Spacer(Modifier.width(6.dp))
                Overline("BERIKUTNYA", Modifier.weight(1f), TextAlign.End)
            }
            Text(
                buildAnnotatedString {
                    if (plan == null) {
                        append("Atur gunung, jalur, dan perlengkapanmu.")
                    } else {
                        withStyle(SpanStyle(color = c.textPrimary, fontWeight = FontWeight.ExtraBold)) { append(shortMountainName(plan.mountainName)) }
                        val trail = plan.trailName?.let(::shortTrailName).orEmpty()
                        append(if (trail.isEmpty()) " siap dimulai." else " via $trail siap dimulai.")
                    }
                },
                Modifier.padding(vertical = 14.dp),
                style = hiqeoText(13.5, height = 1.38),
                color = c.textSecondary,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
            )
            ScaleDownText("Siapkan pendakian", hiqeoText(13.5, FontWeight.Bold, spacing = -0.15), c.textPrimary)
        }
    }
}

/** Kartu mesh angka besar (Elevasi Maks / Hiking Terakhir), tidak bisa diketuk. Pembaca layar membaca satu kalimat utuh. */
@Composable
private fun MetricMeshCard(palette: MeshPalette, @DrawableRes icon: Int, label: String, digits: String, unit: String, modifier: Modifier) {
    val description = if (digits == "-") "$label belum tercatat" else "$label $digits ${unit.lowercase()}"
    GradientCard(palette, modifier.clearAndSetSemantics { contentDescription = description }, padding = PaddingValues(horizontal = 14.dp, vertical = 18.dp)) {
        Column(Modifier.fillMaxWidth().weight(1f).heightIn(min = 146.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Icon(painterResource(icon), null, Modifier.size(23.dp), tint = MeshInk.primary)
            Spacer(Modifier.height(8.dp))
            Text(label, style = hiqeoText(12.5, FontWeight.Bold), color = MeshInk.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(10.dp))
            DotMatrixText(digits.replace('.', ','), dot = 2.9.dp, gap = 0.9.dp, letterSpacing = 2.6.dp, color = MeshInk.primary)
            Spacer(Modifier.height(10.dp))
            Text(unit, style = hiqeoText(11.0, FontWeight.Bold, spacing = 0.9), color = MeshInk.secondary, maxLines = 1)
        }
    }
}

/** Port `HomeViewKartuCard`: bar elevasi sesi terakhir, judul, dan ringkasan. Tanpa sesi, kartu ini membuka tab Track. */
@Composable
private fun KartuCard(kartu: KartuData?, onOpenKartu: (String) -> Unit, onRecord: () -> Unit, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    val title = when {
        kartu == null -> "Belum ada kartu"
        kartu.isJogging -> "Jogging ${kartu.dateText()}"
        else -> kartu.mountainName?.takeIf { it.isNotBlank() } ?: "Pendakian ${kartu.dateText()}"
    }
    val subtitle = when {
        kartu == null -> "Rekam aktivitas dulu"
        kartu.isJogging -> "${kartu.distanceLabel} · ${kartu.timeLabel}"
        else -> "${kartu.maxElevationLabel} · ${kartu.timeLabel}"
    }
    TelemetrySurface(modifier, onClick = { if (kartu == null) onRecord() else onOpenKartu(kartu.sessionId) }, onClickLabel = if (kartu == null) "Mulai rekam aktivitas" else "Lihat kartu", radius = 26.dp) {
        Column(Modifier.fillMaxWidth().weight(1f), verticalArrangement = Arrangement.SpaceBetween) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Overline(if (kartu == null) "KARTU" else "LIHAT KARTU", Modifier.weight(1f))
                Spacer(Modifier.width(6.dp))
                ChevronCircle()
            }
            ElevationBars(kartu, Modifier.padding(top = 8.dp, bottom = 10.dp).fillMaxWidth().height(46.dp))
            Column {
                Text(title, style = hiqeoText(14.0, FontWeight.ExtraBold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(2.dp))
                Text(subtitle, style = hiqeoText(11.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** Port `_ElevationSlopeBarsPainter`: 2,2 detik menggambar, 3 detik diam, 0,6 detik memudar, lalu mengulang. */
@Composable
private fun ElevationBars(kartu: KartuData?, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    val zones = c.analytics
    val heights = remember(kartu) { kartuBarHeights(kartu?.profile) }
    val slopes = remember(heights) { slopeZones(heights) }
    val time = if (kartu == null || !ambientMotion()) remember { mutableFloatStateOf(0.55f) } else barClock()
    Canvas(modifier.clearAndSetSemantics {}) {
        val spacing = size.width / heights.size
        val width = min(3.2.dp.toPx(), spacing * 0.42f)
        val base = size.height - 2.dp.toPx()
        val usable = base - 4.dp.toPx()
        fun bar(index: Int, height: Float, color: Color) =
            drawRoundRect(color, Offset((index + 0.5f) * spacing - width / 2, base - height), Size(width, height), CornerRadius(width / 2))
        drawLine(c.hairline, Offset(0f, base), Offset(size.width, base), 1.dp.toPx())
        if (kartu == null) {
            val muted = (if (c.isDark) Color.White else Color(0xFF111827)).copy(alpha = 0.16f)
            heights.forEachIndexed { i, h -> bar(i, usable * h.toFloat() * 0.55f, muted) }
            return@Canvas
        }
        val t = time.value
        val drawn = HiqeoMotion.standard.transform((t / BAR_DRAW_END).coerceAtMost(1f)) * heights.size
        val fade = if (t < BAR_HOLD_END) 1f else 1f - (t - BAR_HOLD_END) / (1f - BAR_HOLD_END)
        heights.forEachIndexed { i, h ->
            val reveal = (drawn - i).coerceIn(0f, 1f)
            if (reveal <= 0.01f) return@Canvas
            val color = when (slopes[i]) {
                SlopeZone.Climb -> zones.zoneClimb
                SlopeZone.Flat -> zones.zoneFlat
                SlopeZone.Descent -> zones.zoneDescent
            }
            bar(i, max(3.dp.toPx(), usable * h.toFloat() * (0.25f + 0.75f * reveal)), color.copy(alpha = 0.94f * reveal * fade.coerceIn(0f, 1f)))
        }
    }
}

@Composable
private fun barClock(): State<Float> =
    rememberInfiniteTransition(label = "kartuBars").animateFloat(0f, 1f, infiniteRepeatable(tween(BAR_CYCLE_MS, easing = LinearEasing)), label = "kartuBarsT")

private const val BAR_CYCLE_MS = 5_800
private const val BAR_DRAW_END = 2_200f / BAR_CYCLE_MS
private const val BAR_HOLD_END = 5_200f / BAR_CYCLE_MS

private val ExpandEasing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)

/** Port `ExpandableFeaturesCard`: tertutup di awal, lalu grid dua kolom dan petak SOS selebar kartu. */
@Composable
private fun FeaturesCard(weeklyStreak: Int, onOpen: (BerandaLink) -> Unit, onContacts: () -> Unit, initiallyExpanded: Boolean) {
    val c = LocalHiqeoColors.current
    var expanded by rememberSaveable { mutableStateOf(initiallyExpanded) }
    val ms = if (LocalVisualEffectPolicy.current.reduceMotion) 0 else EXPAND_MS
    val rotation by animateFloatAsState(if (expanded) 180f else 0f, tween(ms, easing = HiqeoMotion.easeInOutCubic), label = "featuresChevron")
    val intoView = remember { BringIntoViewRequester() }
    LaunchedEffect(expanded) {
        if (expanded && !initiallyExpanded) {
            delay(ms.toLong())
            intoView.bringIntoView()
        }
    }
    TelemetrySurface(Modifier.fillMaxWidth().bringIntoViewRequester(intoView), padding = PaddingValues(0.dp), radius = 26.dp) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .clickable(onClickLabel = if (expanded) "Sembunyikan fitur lainnya" else "Tampilkan fitur lainnya", role = Role.Button) { expanded = !expanded }
                .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
                .padding(horizontal = 20.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "Fitur Lainnya",
                Modifier.weight(1f),
                style = MaterialTheme.typography.titleMedium.copy(fontSize = 16.5.sp, lineHeight = 1.4.em, fontWeight = FontWeight.ExtraBold),
                color = c.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.width(12.dp))
            Icon(painterResource(R.drawable.ic_lucide_layout_grid), null, Modifier.size(19.dp), tint = c.textSecondary)
            Spacer(Modifier.width(6.dp))
            Icon(painterResource(R.drawable.ic_lucide_chevron_down), null, Modifier.size(18.dp).rotate(rotation), tint = c.textSecondary)
        }
        AnimatedVisibility(
            expanded,
            enter = expandVertically(tween(ms, easing = ExpandEasing), expandFrom = Alignment.Top),
            exit = shrinkVertically(tween(ms, easing = ExpandEasing), shrinkTowards = Alignment.Top),
        ) {
            Column(Modifier.padding(start = 16.dp, top = 2.dp, end = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                FeatureRow {
                    val tile = Modifier.weight(1f).fillMaxHeight()
                    FeatureTile(R.drawable.ic_lucide_award, "Pencapaian & Streak", tile, badge = if (weeklyStreak > 0) "$weeklyStreak mgg" else null) { onOpen(BerandaLink.Pencapaian) }
                    FeatureTile(R.drawable.ic_lucide_crown, "Hiqeo Plus", tile) { onOpen(BerandaLink.Plus) }
                }
                FeatureRow {
                    val tile = Modifier.weight(1f).fillMaxHeight()
                    FeatureTile(R.drawable.ic_lucide_phone, "Kontak Darurat", tile, onClick = onContacts)
                    FeatureTile(R.drawable.ic_lucide_shield_alert, "Panduan Keselamatan", tile) { onOpen(BerandaLink.P3k) }
                }
                FeatureSurface(Modifier.fillMaxWidth().heightIn(min = 64.dp), { onOpen(BerandaLink.Sos) }) {
                    Row(Modifier.fillMaxWidth().weight(1f).padding(horizontal = 16.dp, vertical = 14.dp), Arrangement.Center, Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_lucide_siren), null, Modifier.size(21.dp), tint = c.textPrimary)
                        Spacer(Modifier.width(10.dp))
                        Text("SOS Darurat", style = hiqeoText(15.0, FontWeight.ExtraBold, height = 1.2), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
}

private const val EXPAND_MS = 260

@Composable
private fun FeatureRow(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp), content = content)

@Composable
private fun FeatureSurface(modifier: Modifier, onClick: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier
            .clip(shape)
            .background(if (c.isDark) Color(0xFF1E2534) else Color(0xFFF3F6FA))
            .clickable(role = Role.Button, onClick = onClick)
            .border(1.dp, c.hairline, shape),
        content = content,
    )
}

/** Port `FeatureTile`: ikon 21 dp di atas, judul maksimal dua baris di bawah, lencana opsional di kanan atas. */
@Composable
private fun FeatureTile(@DrawableRes icon: Int, title: String, modifier: Modifier, badge: String? = null, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    FeatureSurface(modifier.heightIn(min = 104.dp), onClick) {
        Column(Modifier.fillMaxWidth().weight(1f).padding(14.dp), verticalArrangement = Arrangement.SpaceBetween) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                Icon(painterResource(icon), null, Modifier.size(21.dp), tint = c.textPrimary)
                if (badge != null) {
                    Text(
                        badge,
                        Modifier.background(c.hairline, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
                        style = hiqeoText(11.0, FontWeight.Bold).tabular(),
                        color = c.textPrimary,
                        maxLines = 1,
                    )
                }
            }
            Text(title, Modifier.padding(top = 12.dp), style = hiqeoText(14.5, FontWeight.Bold, height = 1.2), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** Port `BeginnerGuideHomeCard`. */
@Composable
private fun GuideCard(onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), radius = 26.dp, padding = PaddingValues(20.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Panduan Pemula", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
            Spacer(Modifier.width(12.dp))
            Icon(painterResource(R.drawable.ic_lucide_compass), null, Modifier.size(22.dp), tint = c.textPrimary)
        }
        Spacer(Modifier.height(16.dp))
        HiqeoButton("Buka Panduan Lengkap", onClick, minHeight = 48.dp)
    }
}

/**
 * Port `HomeRouteWeatherCard`: gunungnya berganti sendiri dan tidak bisa digeser, jadi tidak ada titik penunjuk. Kartunya
 * diam; hanya nama gunung, kondisi, dan suhu yang bergulir seperti odometer, lalu jeda [WEATHER_HOLD_MS] dimulai setelah
 * gulungannya benar-benar berhenti. Dengan TalkBack pergantiannya berhenti supaya tidak memotong bacaan; gunung lain
 * dibuka lewat aksi kustom.
 */
@Composable
private fun RouteWeatherCard(pages: List<HomeWeatherPage>, onShow: (trailId: String, retry: Boolean) -> Unit, onOpen: (HomeWeatherPage) -> Unit) {
    var index by rememberSaveable { mutableIntStateOf(0) }
    var forward by remember { mutableStateOf(true) }
    val current = index.coerceIn(pages.indices)
    val page = pages[current]
    val reading = page.reading
    val active = LocalTabActive.current
    val context = LocalContext.current
    val roll = updateTransition(page, label = "weather")
    LaunchedEffect(page.trailId) { onShow(page.trailId, false) }
    LaunchedEffect(page, pages.size, active) {
        if (!active || pages.size < 2) return@LaunchedEffect
        val accessibility = context.getSystemService(AccessibilityManager::class.java)
        awaitWeatherTurn(snapshotFlow { roll.currentState != page }) { accessibility?.isTouchExplorationEnabled == true }
        forward = true
        index = (current + 1) % pages.size
    }
    fun goTo(target: Int) = CustomAccessibilityAction(if (target > current) "Gunung berikutnya" else "Gunung sebelumnya") {
        forward = target > current
        index = target
        true
    }
    GradientCard(
        palette = reading?.condition?.homePalette ?: MeshPalette.AlpineCloudMist,
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {
            contentDescription = "Cuaca rute ${page.label}, " + when {
                reading != null -> "${reading.condition.label}, peluang hujan ${reading.rainPercent} persen, suhu ${reading.temperatureC} derajat Celsius"
                page.failed -> "belum tersedia"
                else -> "sedang dimuat"
            }
            if (pages.size > 1) stateDescription = "${current + 1} dari ${pages.size}"
            customActions = listOf(current - 1, current + 1).filter { it in pages.indices }.map(::goTo)
        },
        onClick = { if (page.failed) onShow(page.trailId, true) else onOpen(page) },
        onClickLabel = if (page.failed) "Coba lagi" else "Buka cuaca rute",
        padding = PaddingValues(horizontal = 20.dp, vertical = 18.dp),
        animatePalette = true,
    ) { WeatherReading(page, roll, forward) }
}

@Composable
private fun WeatherReading(page: HomeWeatherPage, roll: Transition<HomeWeatherPage>, forward: Boolean) {
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clearAndSetSemantics {}, verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            val overline = hiqeoText(11.0, FontWeight.Bold, spacing = 0.7)
            Row {
                Text("CUACA RUTE · ", style = overline, color = MeshInk.secondary, maxLines = 1)
                roll.RollingLine(forward, 0, reduceMotion, Modifier.weight(1f), { it.label.uppercase() }, overline, MeshInk.secondary)
            }
            Spacer(Modifier.height(6.dp))
            roll.RollingLine(forward, 1, reduceMotion, Modifier.fillMaxWidth(), { it.conditionText }, hiqeoText(14.5, FontWeight.Bold), MeshInk.primary)
        }
        Spacer(Modifier.width(14.dp))
        if (page.failed) {
            Icon(painterResource(R.drawable.ic_lucide_refresh_cw), null, Modifier.size(22.dp), tint = MeshInk.primary)
        } else {
            roll.DotMatrixOdometer(
                text = { page -> page.reading?.temperatureC?.toString().orEmpty() },
                spec = { slot -> if (reduceMotion) snap() else tween(WEATHER_ROLL_MS, (2 + slot) * WEATHER_ROLL_STAGGER_MS, HiqeoMotion.standard) },
                dot = 3.1.dp,
                gap = 1.dp,
                letterSpacing = 3.dp,
                color = MeshInk.primary,
            )
            // Tempatnya tetap ada selama suhu belum datang, supaya angkanya tidak bergeser.
            Text("°C", Modifier.align(Alignment.Top).padding(start = 4.dp, top = 1.dp), style = hiqeoText(12.5, FontWeight.Bold), color = if (page.reading != null) MeshInk.primary else Color.Transparent)
        }
    }
}

/** Satu baris teks yang bergulir vertikal di dalam tingginya sendiri: naik saat maju, turun saat mundur. */
@Composable
private fun Transition<HomeWeatherPage>.RollingLine(
    forward: Boolean,
    order: Int,
    reduceMotion: Boolean,
    modifier: Modifier,
    text: (HomeWeatherPage) -> String,
    style: TextStyle,
    color: Color,
) {
    AnimatedContent(
        modifier.clipToBounds(),
        transitionSpec = {
            val spec = tween<IntOffset>(WEATHER_ROLL_MS, order * WEATHER_ROLL_STAGGER_MS, HiqeoMotion.standard)
            val step = if (forward) 1 else -1
            when {
                reduceMotion -> EnterTransition.None togetherWith ExitTransition.None
                else -> slideInVertically(spec) { it * step } togetherWith slideOutVertically(spec) { -it * step }
            } using null
        },
        contentKey = { it.trailId to text(it) },
    ) { Text(text(it), Modifier.fillMaxWidth(), style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis) }
}

private const val WEATHER_ROLL_MS = 600
private const val WEATHER_ROLL_STAGGER_MS = 70

private val HomeWeatherPage.conditionText: String
    get() = when {
        reading != null -> reading.condition.label
        failed -> "Belum tersedia, coba lagi"
        else -> "Memuat cuaca…"
    }

private val WeatherCondition.homePalette: MeshPalette
    get() = when (this) {
        WeatherCondition.LightRain, WeatherCondition.Rain, WeatherCondition.HeavyRain -> MeshPalette.AlpineMonsoon
        WeatherCondition.PartlyCloudy -> MeshPalette.AlpineCloudMist
        WeatherCondition.Clear -> MeshPalette.AlpineSky
    }

@Composable
private fun Overline(text: String, modifier: Modifier = Modifier, align: TextAlign = TextAlign.Start) {
    Text(text, modifier, style = hiqeoText(11.0, FontWeight.Bold, spacing = 0.7), color = LocalHiqeoColors.current.textSecondary, textAlign = align, maxLines = 1, overflow = TextOverflow.Ellipsis)
}
