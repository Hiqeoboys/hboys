package id.nama.hiqeo.feature.auth

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** Kerangka sheet form Akun: panel kaca mengambang, gagang, judul, dan penjelasan. */
@Composable
private fun FormSheet(title: String, subtitle: String, content: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(HiqeoSpacing.md)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 20.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(16.dp))
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
            Spacer(Modifier.height(4.dp))
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
            Spacer(Modifier.height(20.dp))
            content()
        }
    }
}

/** Kolom pertama langsung aktif supaya papan ketik terbuka bersama sheet. */
@Composable
private fun Modifier.focusOnOpen(): Modifier {
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    return focusRequester(focus)
}

/** Port sheet "Ganti nama akun" `account_page.dart`. */
@Composable
internal fun NameSheet(user: ProfileDto?, busy: Boolean, onSave: (String) -> Unit) {
    val current = user?.fullName.orEmpty().trim()
    var name by rememberSaveable { mutableStateOf(current) }
    val error = UsernamePolicy.validateDisplayName(name, user?.email)
    val canSave = error == null && name.trim() != current && !busy
    val save = { if (canSave) onSave(name.trim()) }
    FormSheet("Ganti nama akun", "Maksimal 40 karakter. Langsung tampil di Beranda, Profil, dan chat.") {
        HiqeoOutlinedField(
            name,
            { name = it },
            "Nama akun",
            maxLength = 40,
            modifier = Modifier.focusOnOpen(),
            capitalization = KeyboardCapitalization.Words,
            imeAction = ImeAction.Done,
            radius = 16.dp,
            fill = LocalHiqeoColors.current.surface,
            error = error.takeIf { name.trim() != current },
            onDone = save,
        )
        Spacer(Modifier.height(20.dp))
        HiqeoButton(if (busy) "Menyimpan…" else "Simpan nama", save, enabled = canSave, loading = busy, minHeight = 52.dp)
    }
}

/** Port `ChangeUsernameSheet`: aturan diperiksa langsung saat mengetik, dan terkunci selama jeda 7 hari. */
@Composable
internal fun UsernameSheet(user: ProfileDto?, busy: Boolean, onSave: (String) -> Unit) {
    val current = user?.username.orEmpty()
    var username by rememberSaveable { mutableStateOf(current) }
    val check = UsernamePolicy.validate(username, user?.email)
    val lockedDays = UsernamePolicy.cooldownDaysLeft(user?.username, user?.usernameChangedAt)
    val changed = check.normalized != current
    val canSave = lockedDays == 0 && check.isValid && changed && !busy
    val save = { if (canSave) onSave(check.normalized) }
    FormSheet(if (current.isEmpty()) "Buat username" else "Ganti username", "Bisa diganti sekali tiap 7 hari.") {
        if (lockedDays > 0) {
            val c = LocalHiqeoColors.current
            val shape = RoundedCornerShape(16.dp)
            Text(
                usernameCooldownNote(lockedDays),
                Modifier.fillMaxWidth().background(c.warning.copy(alpha = 0.14f), shape).insetBorder(1.dp, c.warning.copy(alpha = 0.5f), shape).padding(12.dp),
                style = hiqeoText(13.0, FontWeight.Bold),
                color = c.warningText,
            )
            Spacer(Modifier.height(16.dp))
        }
        UsernameField(username, { username = it }, check, enabled = lockedDays == 0, onDone = save, modifier = if (lockedDays == 0) Modifier.focusOnOpen() else Modifier, untouched = !changed)
        Spacer(Modifier.height(20.dp))
        HiqeoButton(if (busy) "Menyimpan…" else "Simpan username", save, enabled = canSave, loading = busy, minHeight = 52.dp)
    }
}

internal fun usernameCooldownNote(days: Int) = "Username baru bisa diganti lagi dalam $days hari"

/** Kolom username dengan awalan `@` dan empat aturan yang menyala satu per satu; dipakai juga di Lengkapi profil. */
@Composable
internal fun UsernameField(
    value: String,
    onValueChange: (String) -> Unit,
    check: UsernameValidation,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    untouched: Boolean = value.isEmpty(),
    imeAction: ImeAction = ImeAction.Done,
    onDone: (() -> Unit)? = null,
) {
    // Aturan panjang dan karakter sudah terlihat di daftar; pesan di kolom hanya untuk kata yang dipesan atau dilarang.
    HiqeoOutlinedField(
        value,
        onValueChange,
        "Username",
        UsernamePolicy.MAX_LENGTH,
        modifier,
        enabled = enabled,
        capitalization = KeyboardCapitalization.None,
        imeAction = imeAction,
        radius = 16.dp,
        fill = LocalHiqeoColors.current.surface,
        prefix = "@",
        error = check.errorMessage.takeIf { check.isReserved && !untouched },
        keyboardType = KeyboardType.Ascii,
        onDone = onDone,
    )
    Spacer(Modifier.height(8.dp))
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        UsernameRule("${UsernamePolicy.MIN_LENGTH}–${UsernamePolicy.MAX_LENGTH} karakter", check.lengthOk, untouched)
        UsernameRule("Huruf kecil, angka, titik (.), garis bawah (_)", check.charsOk, untouched)
        UsernameRule("Tidak diawali atau diakhiri titik / garis bawah", check.edgesOk, untouched)
        UsernameRule("Tidak ada dua titik berurutan (..)", check.noDoubleDot, untouched)
    }
}

@Composable
private fun UsernameRule(text: String, passed: Boolean, neutral: Boolean) {
    val c = LocalHiqeoColors.current
    val color = if (neutral) c.textSecondary else if (passed) c.textPrimary else c.warningText
    Row(Modifier.semantics(mergeDescendants = true) { if (!neutral) stateDescription = if (passed) "Terpenuhi" else "Belum terpenuhi" }) {
        Icon(painterResource(if (passed || neutral) R.drawable.ic_lucide_check else R.drawable.ic_lucide_x), contentDescription = null, Modifier.padding(top = 2.dp).size(14.dp), tint = color)
        Spacer(Modifier.width(8.dp))
        Text(text, style = hiqeoText(12.5, height = 1.4), color = color)
    }
}

/** Port sheet sumber foto: kamera sistem atau Photo Picker. */
@Composable
internal fun AvatarSourceSheet(onCamera: () -> Unit, onGallery: () -> Unit) {
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(16.dp)) {
        Column(Modifier.fillMaxWidth().padding(start = 8.dp, top = 12.dp, end = 8.dp, bottom = 10.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(8.dp))
            SourceRow(R.drawable.ic_material_photo_camera, "Ambil dari kamera", onCamera)
            SourceRow(R.drawable.ic_material_photo_library, "Pilih dari galeri", onGallery)
        }
    }
}

@Composable
private fun SourceRow(@DrawableRes icon: Int, label: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).clickable(role = Role.Button, onClick = onClick).heightIn(min = 56.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(24.dp), tint = c.textPrimary)
        Spacer(Modifier.width(16.dp))
        Text(label, style = MaterialTheme.typography.bodyLarge, color = c.textPrimary)
    }
}
