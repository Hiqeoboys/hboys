package id.nama.hiqeo.feature.map.ui

import android.hardware.Sensor
import android.hardware.SensorManager
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.bearingDegrees
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.HeadingProvider
import id.nama.hiqeo.feature.trails.domain.HeadingReading
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.sensor.compassEvents
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.map

internal fun SensorManager.hasCompass(): Boolean =
    getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR) != null ||
        (getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null && getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null)

/**
 * Arah hadap HP: kompas, atau arah gerak GPS saat berjalan. Sensor hanya aktif selama pemanggilnya tampil.
 * Dibaca lewat [State] agar 30 pembaruan per detik hanya menggambar ulang, bukan menyusun ulang panel.
 */
@Composable
internal fun rememberHeading(fix: TrackPoint?): State<HeadingReading?> {
    val context = LocalContext.current
    val view = LocalView.current
    val provider = remember { HeadingProvider() }
    LaunchedEffect(fix) { fix?.let(provider::updateGpsFix) }
    val readings = remember(context) {
        val sensors = context.getSystemService(SensorManager::class.java)
        if (sensors == null) emptyFlow()
        else compassEvents(sensors) { view.display?.rotation ?: 0 }.map {
            provider.updateCompassRaw(it.headingDeg, it.accuracyDeg)
            provider.currentReading
        }
    }
    return readings.collectAsStateWithLifecycle(initialValue = null)
}

/** Sudut beranimasi yang selalu mengambil putaran terpendek (359 ke 1 derajat bergerak 2 derajat, bukan 358). */
@Composable
internal fun animateAngle(target: Double, spec: AnimationSpec<Float>): State<Float> {
    val unwrapped = remember { doubleArrayOf(target) }
    unwrapped[0] += angleDelta(unwrapped[0], target)
    return animateFloatAsState(unwrapped[0].toFloat(), spec, label = "angle")
}

/** Tujuan kompas: puncak saat mendaki, basecamp saat turun. */
internal data class CompassTarget(val name: String, val position: LatLng)

/** Port `map_compass_card.dart`: dial 124 dp di kiri, derajat dan arah mata angin di kanan. */
@Composable
internal fun MapCompassCard(fix: TrackPoint?, target: CompassTarget?, onClose: () -> Unit) {
    val c = LocalHiqeoColors.current
    val context = LocalContext.current
    val available = remember(context) { context.getSystemService(SensorManager::class.java)?.hasCompass() == true }
    val reading = rememberHeading(fix)
    val loading by remember { derivedStateOf { reading.value == null } }
    val bearing = if (fix != null && target != null) bearingDegrees(fix.position, target.position) else null
    MapGlass(Modifier.fillMaxWidth(), RoundedCornerShape(24.dp)) {
        Column(Modifier.fillMaxWidth().padding(start = 18.dp, top = 6.dp, end = 6.dp, bottom = 18.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_compass), contentDescription = null, Modifier.size(18.dp), tint = c.textPrimary)
                Spacer(Modifier.width(8.dp))
                Text("Kompas", Modifier.weight(1f).semantics { heading() }, style = hiqeoText(15.0, FontWeight.Bold, height = 1.3))
                PanelIconButton(R.drawable.ic_lucide_x, "Tutup kompas", onClose)
            }
            Spacer(Modifier.height(6.dp))
            when {
                !available -> Row(Modifier.padding(end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(20.dp), tint = c.warningText)
                    Spacer(Modifier.width(10.dp))
                    Text("Sensor kompas tidak tersedia atau tidak aktif di perangkat ini.", style = hiqeoText(13.0, height = 1.4))
                }
                loading -> Row(Modifier.heightIn(min = 124.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(18.dp), color = c.primary, strokeWidth = 2.dp)
                    Spacer(Modifier.width(10.dp))
                    Text("Membaca sensor kompas...", style = hiqeoText(13.5, height = 1.4))
                }
                else -> Row(verticalAlignment = Alignment.CenterVertically) {
                    CompassDial(heading = { reading.value?.headingDeg?.toFloat() ?: 0f }, targetBearing = bearing?.toFloat(), Modifier.size(124.dp))
                    Spacer(Modifier.width(18.dp))
                    CompassReadout(reading, target, bearing, fix)
                }
            }
        }
    }
}

@Composable
private fun CompassReadout(reading: State<HeadingReading?>, target: CompassTarget?, bearing: Double?, fix: TrackPoint?) {
    val c = LocalHiqeoColors.current
    val degrees by remember { derivedStateOf { (reading.value?.headingDeg ?: 0.0).roundToInt() % 360 } }
    val calibrate by remember { derivedStateOf { reading.value?.needsCalibration == true } }
    Column(Modifier.padding(end = 12.dp)) {
        Column(Modifier.semantics(mergeDescendants = true) {}) {
            Row {
                Text("$degrees°", Modifier.alignByBaseline(), style = hiqeoText(32.0, FontWeight.ExtraBold, height = 1.1, spacing = -0.5).tabular())
                Spacer(Modifier.width(8.dp))
                Text(cardinalShort(degrees.toDouble()), Modifier.alignByBaseline(), style = hiqeoText(18.0, FontWeight.Bold, height = 1.1), color = c.warningText)
            }
            Text("Menghadap ${cardinalName(degrees.toDouble())}", style = hiqeoText(13.5, FontWeight.Medium, height = 1.4), color = c.textSecondary)
        }
        if (target != null && bearing != null && fix != null) {
            Row(
                Modifier
                    .padding(top = 10.dp)
                    .background(c.primary.copy(alpha = 0.16f), RoundedCornerShape(12.dp))
                    .border(1.dp, c.primary.copy(alpha = 0.35f), RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 7.dp)
                    .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(painterResource(R.drawable.ic_lucide_navigation_2), contentDescription = null, Modifier.size(16.dp).rotate((bearing - degrees).toFloat()), tint = c.textPrimary)
                Spacer(Modifier.width(8.dp))
                // Dua baris: di Flutter jarak jauh membuat teks satu baris ini terpotong.
                Column {
                    Text("${target.name} · ${formatDistance(distanceMeters(fix.position, target.position))}", style = hiqeoText(12.5, FontWeight.Bold, height = 1.35).tabular())
                    Text("${bearing.roundToInt() % 360}° ${cardinalName(bearing)}", style = hiqeoText(12.0, height = 1.35).tabular(), color = c.textSecondary)
                }
            }
        }
        if (calibrate) {
            Text(
                "Gerakkan ponsel membentuk angka 8 untuk kalibrasi kompas.",
                Modifier.padding(top = 8.dp),
                style = hiqeoText(12.0, height = 1.4),
                color = c.warningText,
            )
        }
    }
}

/** Dial berputar melawan arah hadap, jadi U selalu menunjuk utara; segitiga di atas adalah arah hadap HP. */
@Composable
private fun CompassDial(heading: () -> Float, targetBearing: Float?, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val measurer = rememberTextMeasurer()
    val label = hiqeoText(11.0, FontWeight.ExtraBold, height = 1.0, spacing = 0.0)
    Box(
        modifier.clearAndSetSemantics {}.drawWithCache {
            val labels = listOf("U", "T", "S", "B").map { measurer.measure(it, label) }
            val radius = size.minDimension / 2 - 4.dp.toPx()
            val center = Offset(size.width / 2, size.height / 2)
            fun triangle(tipY: Float, baseY: Float, half: Float) = Path().apply {
                moveTo(center.x, tipY)
                lineTo(center.x + half, baseY)
                lineTo(center.x - half, baseY)
                close()
            }
            val lubber = triangle(center.y - radius + 3.dp.toPx(), center.y - radius - 4.dp.toPx(), 4.5.dp.toPx())
            val north = triangle(center.y - (radius - 30.dp.toPx()), center.y, 5.5.dp.toPx())
            val south = triangle(center.y + (radius - 30.dp.toPx()), center.y, 5.5.dp.toPx())
            onDrawBehind {
                drawCircle(c.surface.copy(alpha = 0.72f), radius, center)
                drawCircle(c.textSecondary.copy(alpha = 0.25f), radius, center, style = Stroke(1.5.dp.toPx()))
                rotate(-heading(), center) {
                    for (deg in 0 until 360 step 15) {
                        val major = deg % 45 == 0
                        rotate(deg.toFloat(), center) {
                            drawLine(
                                if (major) c.textPrimary.copy(alpha = 0.75f) else c.textSecondary.copy(alpha = 0.35f),
                                Offset(center.x, center.y - radius + 3.dp.toPx()),
                                Offset(center.x, center.y - radius + (if (major) 11.dp else 7.dp).toPx()),
                                (if (major) 1.8.dp else 1.dp).toPx(),
                            )
                        }
                    }
                    labels.forEachIndexed { i, text ->
                        rotate(i * 90f, center) {
                            val at = Offset(center.x, center.y - radius + 21.dp.toPx())
                            // Huruf ditegakkan kembali agar tetap terbaca pada arah hadap mana pun.
                            rotate(heading() - i * 90f, at) {
                                drawText(text, if (i == 0) c.warningText else c.textSecondary, at - Offset(text.size.width / 2f, text.size.height / 2f))
                            }
                        }
                    }
                    drawPath(north, c.warning)
                    drawPath(south, c.textSecondary.copy(alpha = 0.45f))
                    if (targetBearing != null) {
                        rotate(targetBearing, center) {
                            val at = Offset(center.x, center.y - radius)
                            drawCircle(c.primary, 4.5.dp.toPx(), at)
                            drawCircle(c.background, 4.5.dp.toPx(), at, style = Stroke(1.2.dp.toPx()))
                        }
                    }
                }
                drawPath(lubber, c.textPrimary)
                drawCircle(c.textPrimary, 4.dp.toPx(), center)
            }
        },
    )
}
