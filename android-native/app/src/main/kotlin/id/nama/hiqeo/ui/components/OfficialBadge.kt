package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** Port `OfficialVerifiedBadge`: `Icons.verified_rounded` biru untuk akun resmi Hiqeo. */
@Composable
fun OfficialBadge(modifier: Modifier = Modifier, size: Dp = 18.dp) {
    Icon(
        painterResource(R.drawable.ic_material_verified),
        "Akun resmi Hiqeo terverifikasi",
        modifier.size(size),
        tint = if (LocalHiqeoColors.current.isDark) Color(0xFF38BDF8) else Color(0xFF0284C7),
    )
}

/** Port `UltimaBadge`: pil emas untuk paket seumur hidup. */
@Composable
fun UltimaBadge(modifier: Modifier = Modifier) {
    val dark = LocalHiqeoColors.current.isDark
    Row(
        modifier
            .background(if (dark) Color(0xFF2B2314) else Color(0xFF1F2430), CircleShape)
            .insetBorder(1.dp, if (dark) Color(0xFF7B6027) else Color(0xFF5A481E), CircleShape)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val ink = if (dark) Color(0xFFF6D27A) else Color(0xFFFFD875)
        Icon(painterResource(R.drawable.ic_material_workspace_premium), contentDescription = null, Modifier.size(14.dp), tint = ink)
        Spacer(Modifier.width(4.dp))
        Text("Ultima", style = hiqeoText(11.5, FontWeight.ExtraBold, spacing = 0.3), color = ink)
    }
}

/** Pil paket Plus `primary` di bawah nama (`_PlusTierBadge`). */
@Composable
fun PlusTierBadge(@DrawableRes icon: Int, label: String, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    Row(modifier.background(c.primary, CircleShape).padding(horizontal = 12.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(13.dp), tint = c.onPrimary)
        Spacer(Modifier.width(5.dp))
        Text(label, style = hiqeoText(11.5, FontWeight.Bold), color = c.onPrimary)
    }
}

/** Nama di tengah layar dengan centang resmi; ruang kosong di kiri selebar centang menjaga nama tetap di tengah. */
@Composable
fun CenteredName(name: String, official: Boolean, style: TextStyle, modifier: Modifier = Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        if (official) Spacer(Modifier.width(26.dp))
        Text(name, Modifier.weight(1f, fill = false).semantics { heading() }, style = style, color = LocalHiqeoColors.current.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        if (official) OfficialBadge(Modifier.padding(start = 6.dp), 20.dp)
    }
}
