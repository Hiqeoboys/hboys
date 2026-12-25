package id.nama.hiqeo.feature.jejak.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.network.dto.JejakMediaDto
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.network.dto.JejakSessionDto
import id.nama.hiqeo.feature.notifications.ui.relativeTime
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.feature.social.ui.BlockDialog
import id.nama.hiqeo.feature.social.ui.ReportDialog
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuAction
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.OverflowMenu
import id.nama.hiqeo.ui.components.PhotoCounter
import id.nama.hiqeo.ui.components.PhotoPagerViewer
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SkeletonLines
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.Instant
import java.time.ZoneId

internal val JejakSessionDto.isJogging get() = activityType == TrackingSession.ACTIVITY_JOGGING

/** Label dan nilai yang datanya ada: jarak, waktu bergerak, lalu elevasi (pendakian) atau pace (jogging). */
internal fun jejakMetrics(session: JejakSessionDto): List<Pair<String, String>> = buildList {
    val distance = session.distanceM ?: 0.0
    val seconds = session.movingSeconds ?: 0
    if (distance >= 50) add("Jarak" to formatKm(distance))
    if (seconds >= 60) add("Waktu" to formatDurationShort(seconds.toLong()))
    if (session.isJogging) {
        if (distance >= 50 && seconds > 0) formatPaceValue(seconds / (distance / 1000)).takeIf { it != formatPaceValue(null) }?.let { add("Pace" to "$it /km") }
    } else {
        val summit = session.maxElevationM?.takeIf { it >= 1 }
        val gain = session.elevationGainM?.takeIf { it >= 1 }
        if (summit != null) add("Elevasi maks" to "${formatElevationValue(summit)} mdpl") else if (gain != null) add("Tanjakan" to "+${formatElevationValue(gain)} m")
    }
}

internal fun jejakPlace(post: JejakPostDto): String? {
    val mountain = post.mountainName?.takeIf { it.isNotBlank() }
    val trail = post.trailName?.takeIf { it.isNotBlank() && it != mountain }
    return if (mountain != null && trail != null) "$mountain via $trail" else mountain ?: trail
}

/** Rasio foto di daftar; ukuran yang tidak dikirim server dianggap persegi, supaya tinggi barisnya pasti sebelum foto dimuat. */
internal fun jejakPhotoRatio(media: JejakMediaDto): Float {
    val w = media.width?.takeIf { it > 0 } ?: return 1f
    val h = media.height?.takeIf { it > 0 } ?: return 1f
    return (w.toFloat() / h).coerceIn(4f / 5f, 1.91f)
}

private val JejakPostDto.photos get() = media.filter { it.mediaType == "image" && it.publicUrl.startsWith("https://") }

/** Dialog dan foto yang sedang dibuka dari sebuah daftar Jejak. */
@Stable
class JejakPrompts {
    internal var viewing by mutableStateOf<JejakPostDto?>(null)
    internal var deleting by mutableStateOf<JejakPostDto?>(null)
    internal var reporting by mutableStateOf<JejakPostDto?>(null)
    internal var blocking by mutableStateOf<JejakPostDto?>(null)
}

/** Dipasang sekali per layar, di luar daftarnya. */
@Composable
fun JejakPromptHost(prompts: JejakPrompts, list: JejakList) {
    prompts.viewing?.let { post -> PhotoPagerViewer(post.photos.map { it.publicUrl }, "Foto Jejak ${post.author.label}") { prompts.viewing = null } }
    prompts.deleting?.let { post ->
        HiqeoDialog(
            "Hapus Jejak ini?",
            "Jejak ini beserta suka dan komentarnya tidak tampil lagi untuk siapa pun. Sesinya tetap ada di Riwayat.",
            confirmLabel = "Hapus Jejak",
            onConfirm = {
                prompts.deleting = null
                list.delete(post)
            },
            onDismiss = { prompts.deleting = null },
            destructive = true,
        )
    }
    prompts.reporting?.let { post ->
        ReportDialog(
            "Laporkan Jejak",
            "Jejak ini akan hilang dari daftarmu dan ditinjau tim moderasi.",
            onDismiss = { prompts.reporting = null },
            blockName = post.author.label,
        ) { reason, details, alsoBlock -> list.report(post, reason, details, alsoBlock) }
    }
    prompts.blocking?.let { post -> BlockDialog(post.author.label, onDismiss = { prompts.blocking = null }) { list.block(post.authorId, post.author.label) } }
}

/** Tujuan dari sebuah postingan. [onProfile] null: daftarnya sudah berada di profil penulisnya, jadi baris penulis tidak ditampilkan. */
class JejakLinks(val onProfile: ((String) -> Unit)?, val onMountain: (String) -> Unit, val onComments: (JejakPostDto) -> Unit)

/** Isi daftar Jejak: kerangka, galat, keadaan kosong ([empty]), postingan, dan halaman berikutnya. */
fun LazyListScope.jejakItems(state: JejakListState, list: JejakList, prompts: JejakPrompts, myId: String?, links: JejakLinks, empty: @Composable () -> Unit) {
    val posts = state.posts
    when {
        posts == null && state.error != null -> item(key = "jejak_error") {
            HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Jejak belum bisa dimuat", state.error, Modifier.padding(top = 8.dp), actionLabel = "Coba lagi", onAction = list::refresh, isError = true)
        }
        posts == null -> item(key = "jejak_loading") { JejakSkeleton(author = links.onProfile != null) }
        posts.isEmpty() -> item(key = "jejak_empty") { empty() }
        else -> {
            if (state.offline) item(key = "jejak_offline") {
                Text("Versi offline. Tarik ke bawah saat ada sinyal.", Modifier.padding(vertical = 8.dp), style = hiqeoText(12.5), color = LocalHiqeoColors.current.textSecondary)
            }
            itemsIndexed(posts, key = { _, post -> post.id }) { i, post ->
                if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                JejakPost(post, mine = post.authorId == myId, links, onLike = { list.toggleLike(post) }, prompts)
            }
            if (state.nextCursor != null) item(key = "jejak_more") {
                if (state.moreFailed) {
                    Column(Modifier.fillMaxWidth().padding(vertical = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("Jejak berikutnya belum bisa dimuat.", style = hiqeoText(13.0), color = LocalHiqeoColors.current.textSecondary)
                        HiqeoPillButton("Coba lagi", list::loadMore, Modifier.padding(top = 4.dp))
                    }
                } else {
                    LaunchedEffect(state.nextCursor) { list.loadMore() }
                    JejakSkeleton(author = links.onProfile != null, posts = 1)
                }
            }
        }
    }
}

@Composable
private fun JejakSkeleton(author: Boolean, posts: Int = 2) = HiqeoSkeleton(Modifier.padding(vertical = 16.dp), spacing = 28.dp) {
    repeat(posts) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (author) SkeletonRow(40.dp)
            SkeletonLines()
            SkeletonBlock(Modifier.fillMaxWidth().height(180.dp), 20.dp)
        }
    }
}

/** Satu Jejak di kanvas terbuka: penulis, cerita, foto atau angka sesinya, tempat, lalu suka dan komentar. */
@Composable
internal fun JejakPost(post: JejakPostDto, mine: Boolean, links: JejakLinks, onLike: () -> Unit, prompts: JejakPrompts, modifier: Modifier = Modifier) {
    val photos = post.photos
    val metrics = remember(post.session) { post.session?.let(::jejakMetrics).orEmpty() }
    Column(modifier.fillMaxWidth().padding(top = 10.dp, bottom = 4.dp)) {
        JejakHeader(post, mine, links.onProfile, prompts)
        if (post.caption.isNotBlank()) Caption(post.caption)
        if (photos.isNotEmpty()) {
            JejakPhoto(photos.first(), photos.size, post.author.label) { prompts.viewing = post }
        } else if (post.session != null && metrics.isNotEmpty()) {
            SessionPanel(post.session, metrics)
        }
        jejakPlace(post)?.let { Place(it, post.mountainId?.let { id -> { links.onMountain(id) } }) }
        if (photos.isNotEmpty() && metrics.isNotEmpty()) MetricRow(metrics, Modifier.padding(top = 10.dp))
        Reactions(post, onLike) { links.onComments(post) }
    }
}

@Composable
private fun JejakHeader(post: JejakPostDto, mine: Boolean, onProfile: ((String) -> Unit)?, prompts: JejakPrompts) {
    val c = LocalHiqeoColors.current
    val author = post.author
    val time = remember(post.id) { parseServerInstant(post.createdAt)?.let { relativeTime(it, Instant.now(), ZoneId.systemDefault()) } }
    val meta = listOfNotNull(time, "Teman".takeIf { post.visibility == "friends" }).joinToString(" · ")
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (onProfile == null) {
            MetaLine(meta, post.isHidden, Modifier.weight(1f))
        } else {
            Row(Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = "Buka profil") { onProfile(post.authorId) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Avatar(post.avatarUrl, author.label, 40.dp, plusRim = post.hasPlusRim)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(author.label, Modifier.weight(1f, fill = false), style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (post.isOfficial) OfficialBadge(Modifier.padding(start = 4.dp), 15.dp)
                    }
                    MetaLine(meta, post.isHidden)
                }
            }
        }
        OverflowMenu(
            "Menu Jejak ${author.label}",
            if (mine) {
                listOf(MenuAction("Hapus Jejak", destructive = true) { prompts.deleting = post })
            } else {
                listOf(MenuAction("Laporkan Jejak") { prompts.reporting = post }, MenuAction("Blokir ${author.label}", destructive = true) { prompts.blocking = post })
            },
        )
    }
}

@Composable
private fun MetaLine(meta: String, hidden: Boolean, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    Column(modifier) {
        if (meta.isNotEmpty()) Text(meta, style = hiqeoText(12.0), color = c.textSecondary)
        if (hidden) Text("Disembunyikan tim moderasi", style = hiqeoText(12.0, FontWeight.SemiBold), color = c.warningText)
    }
}

/** Empat baris; ketuk untuk membaca sisanya. */
@Composable
private fun Caption(text: String) {
    val c = LocalHiqeoColors.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    var overflows by remember(text) { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().clickable(enabled = overflows && !expanded, onClickLabel = "Baca selengkapnya") { expanded = true }.padding(top = 4.dp, bottom = 10.dp)) {
        Text(
            text,
            style = hiqeoText(14.5, height = 1.45),
            color = c.textPrimary,
            maxLines = if (expanded) Int.MAX_VALUE else 4,
            overflow = TextOverflow.Ellipsis,
            onTextLayout = { overflows = it.hasVisualOverflow },
        )
        if (overflows && !expanded) Text("Selengkapnya", Modifier.padding(top = 4.dp), style = hiqeoText(13.0, FontWeight.Bold), color = c.textSecondary)
    }
}

/** Hanya foto pertama: geseran di dalam daftar akan berebut dengan geseran antar-tab. Sisanya dibuka di penampil. */
@Composable
private fun JejakPhoto(photo: JejakMediaDto, count: Int, author: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    var broken by remember(photo.id) { mutableStateOf(false) }
    Box(
        Modifier
            .fillMaxWidth()
            .aspectRatio(jejakPhotoRatio(photo))
            .clip(RoundedCornerShape(20.dp))
            .background(c.secondary)
            .clickable(role = Role.Button, onClickLabel = "Lihat foto", onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (broken) Icon(painterResource(R.drawable.ic_material_broken_image), contentDescription = null, Modifier.size(28.dp), tint = c.textSecondary)
        AsyncImage(photo.publicUrl, if (count > 1) "Foto Jejak $author, 1 dari $count" else "Foto Jejak $author", Modifier.fillMaxSize(), contentScale = ContentScale.Crop, onError = { broken = true }, onSuccess = { broken = false })
        if (count > 1) PhotoCounter(1, count, Modifier.align(Alignment.TopEnd).padding(10.dp).clearAndSetSemantics {})
    }
}

/** Pengganti foto: angka sesinya di atas mesh jenis aktivitasnya. */
@Composable
private fun SessionPanel(session: JejakSessionDto, metrics: List<Pair<String, String>>) {
    val distance = session.distanceM?.takeIf { it >= 50 }
    GradientCard(
        if (session.isJogging) MeshPalette.AquaSprint else MeshPalette.ApricotRidge,
        Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = metrics.joinToString { (label, value) -> "$label $value" } },
        radius = 20.dp,
        padding = PaddingValues(horizontal = 18.dp, vertical = 16.dp),
        glowIntensity = 0.5f,
    ) {
        Text(if (session.isJogging) "Jogging" else "Pendakian", style = hiqeoText(12.5, FontWeight.Bold), color = MeshInk.secondary)
        if (distance != null) {
            Spacer(Modifier.height(14.dp))
            Row(verticalAlignment = Alignment.Bottom) {
                DotMatrixText(formatDistanceValue(distance), Modifier.weight(1f, fill = false).scaleDownToWidth(), dot = 3.1.dp, gap = 1.1.dp, letterSpacing = 2.8.dp, color = MeshInk.primary)
                Text("km", Modifier.padding(start = 8.dp), style = hiqeoText(14.0, FontWeight.Bold), color = MeshInk.secondary)
            }
        }
        FlowRow(Modifier.padding(top = 12.dp), Arrangement.spacedBy(16.dp), Arrangement.spacedBy(4.dp)) {
            metrics.drop(if (distance != null) 1 else 0).forEach { (_, value) -> Text(value, style = hiqeoText(14.0, FontWeight.ExtraBold).tabular(), color = MeshInk.primary) }
        }
    }
}

@Composable
private fun Place(name: String, onClick: (() -> Unit)?) {
    val c = LocalHiqeoColors.current
    Row(
        Modifier.then(if (onClick != null) Modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClickLabel = "Buka detail gunung", onClick = onClick).heightIn(min = 48.dp) else Modifier.padding(top = 12.dp)),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_map_pin), contentDescription = null, Modifier.size(15.dp), tint = c.textSecondary)
        Text(name, Modifier.weight(1f, fill = false), style = hiqeoText(13.5, FontWeight.Bold), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (onClick != null) Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(15.dp), tint = c.textSecondary)
    }
}

/** Angka dengan label kecil di atasnya, sama seperti baris aktivitas di profil. */
@Composable
internal fun MetricRow(metrics: List<Pair<String, String>>, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    FlowRow(modifier, Arrangement.spacedBy(18.dp), Arrangement.spacedBy(10.dp)) {
        metrics.forEach { (label, value) ->
            Column(Modifier.semantics(mergeDescendants = true) {}) {
                Text(label, style = hiqeoText(11.0, FontWeight.Medium), color = c.textSecondary)
                Text(value, style = hiqeoText(13.5, FontWeight.Bold).tabular(), color = c.textPrimary)
            }
        }
    }
}

@Composable
private fun Reactions(post: JejakPostDto, onLike: () -> Unit, onComments: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val row = Modifier.heightIn(min = 48.dp).padding(end = 20.dp)
    val text = hiqeoText(13.5, FontWeight.SemiBold).tabular()
    Row(verticalAlignment = Alignment.CenterVertically) {
        Row(
            Modifier
                .clip(CircleShape)
                .toggleable(post.viewerLiked, role = Role.Checkbox) {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onLike()
                }
                .clearAndSetSemantics { contentDescription = "Suka, ${post.likesCount}" }
                .then(row),
            Arrangement.spacedBy(7.dp),
            Alignment.CenterVertically,
        ) {
            Icon(painterResource(if (post.viewerLiked) R.drawable.ic_heart_filled else R.drawable.ic_lucide_heart), contentDescription = null, Modifier.size(20.dp), tint = c.textPrimary)
            Text(if (post.likesCount > 0) "${post.likesCount}" else "Suka", style = text, color = c.textPrimary)
        }
        Row(
            Modifier
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = onComments)
                .clearAndSetSemantics { contentDescription = "Komentar, ${post.commentsCount}" }
                .then(row),
            Arrangement.spacedBy(7.dp),
            Alignment.CenterVertically,
        ) {
            Icon(painterResource(R.drawable.ic_lucide_message_square), contentDescription = null, Modifier.size(19.dp), tint = c.textPrimary)
            Text(if (post.commentsCount > 0) "${post.commentsCount}" else "Komentar", style = text, color = c.textPrimary)
        }
    }
}
