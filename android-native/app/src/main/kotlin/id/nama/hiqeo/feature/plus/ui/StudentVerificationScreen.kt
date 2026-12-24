package id.nama.hiqeo.feature.plus.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.feature.plus.data.StudentDocument
import id.nama.hiqeo.feature.plus.domain.StudentStatus
import id.nama.hiqeo.feature.plus.domain.studentFormErrors
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.delay

private enum class StudentMethod(val label: String) { Email("Email"), Card("Foto kartu") }

/** Isian form; hidup di atas form supaya tidak hilang saat status dimuat ulang. */
private class StudentForm(val email: String, val onEmail: (String) -> Unit, val name: String, val onName: (String) -> Unit, val institution: String, val onInstitution: (String) -> Unit, val studentId: String, val onStudentId: (String) -> Unit)

/** Port `StudentVerificationPage`: email akademik dengan OTP, atau foto/PDF kartu yang ditinjau manual. */
@Composable
fun StudentVerificationScreen(onBack: () -> Unit, onSignIn: () -> Unit, onContinue: () -> Unit, viewModel: StudentVerificationViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    var method by rememberSaveable { mutableStateOf(StudentMethod.Email) }
    var picking by rememberSaveable { mutableStateOf(false) }
    var email by rememberSaveable { mutableStateOf("") }
    var name by rememberSaveable { mutableStateOf(viewModel.profileName) }
    var institution by rememberSaveable { mutableStateOf("") }
    var studentId by rememberSaveable { mutableStateOf("") }
    val form = StudentForm(email, { email = it }, name, { name = it }, institution, { institution = it }, studentId, { studentId = it })
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture(), viewModel::onCaptured)
    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(viewModel::pickPhoto) }
    val pdf = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(viewModel::pickPdf) }
    LifecycleResumeEffect(Unit) {
        viewModel.refresh()
        onPauseOrDispose {}
    }
    SnackbarEffect(message, viewModel::messageShown)
    fun close(then: () -> Unit) = {
        picking = false
        then()
    }
    GlassSheetHost(
        sheet = if (picking) {
            {
                HiqeoSheet("Kartu pelajar atau KTM", "Pastikan nama, foto, dan institusi terbaca.") {
                    MenuRow(R.drawable.ic_material_photo_camera, "Ambil foto", close {
                        try {
                            camera.launch(viewModel.newCaptureUri())
                        } catch (_: ActivityNotFoundException) {
                            viewModel.cameraUnavailable()
                        }
                    })
                    MenuRow(R.drawable.ic_material_photo_library, "Pilih dari galeri", close { gallery.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })
                    MenuRow(R.drawable.ic_lucide_id_card, "Pilih berkas PDF", close { pdf.launch(arrayOf(StudentDocument.PDF_MIME)) }, subtitle = "Maksimal 5 MB")
                }
            }
        } else {
            null
        },
        title = "Kartu pelajar atau KTM",
        onDismiss = { picking = false },
    ) {
        val approved = state.status as? StudentStatus.Approved
        PlusPage("Verifikasi Pelajar", onBack, bottomBar = if (approved != null && viewModel.canBuyPlan) ({ HiqeoButton("Lanjut ke Paket Pelajar", onContinue) }) else null) {
            when (val status = state.status) {
                null -> when {
                    !state.signedIn -> PlusEmptyState("Masuk akun dulu", "Status pelajar menempel ke akunmu, jadi verifikasinya butuh akun Hiqeo.", R.drawable.ic_lucide_user, "Masuk akun", onSignIn)
                    state.loadError != null -> HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Status belum bisa dimuat", state.loadError.orEmpty(), actionLabel = "Periksa lagi", onAction = viewModel::refresh, isError = true)
                    else -> HiqeoSkeleton {
                        SkeletonBlock(Modifier.fillMaxWidth().height(52.dp))
                        SkeletonBlock(Modifier.fillMaxWidth().height(150.dp))
                    }
                }
                is StudentStatus.Approved -> ApprovedCard(status)
                is StudentStatus.Pending -> {
                    val details = listOfNotNull(status.institution, status.submittedAt?.let { "dikirim ${formatPlusDate(it)}" }).joinToString(", ")
                    StatusCard(R.drawable.ic_lucide_clock, "Kartumu sedang ditinjau", details, "Hasilnya muncul di halaman ini. Buka lagi nanti untuk memeriksanya.")
                    OpenCanvasDivider()
                    SectionTitle("Punya email kampus atau sekolah?", "Verifikasi lewat email langsung selesai tanpa menunggu peninjauan.")
                    EmailForm(state, form, viewModel, onUseCard = null)
                }
                is StudentStatus.Rejected, StudentStatus.NotSubmitted -> {
                    if (status is StudentStatus.Rejected) {
                        StatusCard(R.drawable.ic_lucide_circle_alert, "Pengajuan sebelumnya belum disetujui", status.reason, "Perbaiki lalu kirim ulang, atau pakai email kampus.", warning = true)
                        Spacer(Modifier.height(HiqeoSpacing.lg))
                    }
                    SectionTitle("Buktikan kamu pelajar", "Paket Pelajar untuk siswa SMA, SMK, MA, dan mahasiswa. Pilih salah satu cara.")
                    SegmentedSelector(StudentMethod.entries, method, { method = it }, { it.label })
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                    when (method) {
                        StudentMethod.Email -> EmailForm(state, form, viewModel, onUseCard = { method = StudentMethod.Card })
                        StudentMethod.Card -> CardForm(state, form, onPick = { picking = true }) { viewModel.submitCard(name, institution, studentId) }
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(title: String, body: String) {
    val c = LocalHiqeoColors.current
    Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
    Text(body, Modifier.padding(top = 4.dp, bottom = HiqeoSpacing.lg), style = MaterialTheme.typography.bodyMedium, color = c.textSecondary)
}

@Composable
private fun ApprovedCard(status: StudentStatus.Approved) {
    val type = MaterialTheme.typography
    val via = if (status.viaEmail) "Lewat email akademik" else "Lewat peninjauan kartu"
    PlusHeroCard(MeshPalette.PlusStudentTeal, "Pelajar", listOfNotNull("Status pelajar terverifikasi", status.institution, via).joinToString(", "), chip = {
        Icon(painterResource(R.drawable.ic_lucide_badge_check), null, Modifier.size(24.dp), tint = MeshInk.primary)
    }) {
        Spacer(Modifier.height(16.dp))
        Text("Status pelajar terverifikasi", style = type.headlineSmall.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
        Spacer(Modifier.height(8.dp))
        status.institution?.let { Text(it, style = type.titleSmall, color = MeshInk.primary) }
        Text(via, style = type.bodyMedium, color = MeshInk.secondary)
    }
    PlusNotice("Status ini tersimpan di akunmu dan menjadi syarat Paket Pelajar.", R.drawable.ic_lucide_info, Modifier.padding(top = HiqeoSpacing.lg))
}

@Composable
private fun StatusCard(@DrawableRes icon: Int, title: String, detail: String, note: String, warning: Boolean = false) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp) {
        Row {
            Icon(painterResource(icon), null, Modifier.padding(top = 2.dp).size(20.dp), tint = if (warning) c.warningText else c.primary)
            Spacer(Modifier.width(HiqeoSpacing.md))
            Column(Modifier.weight(1f)) {
                Text(title, Modifier.semantics { heading() }, style = type.titleMedium, color = c.textPrimary)
                if (detail.isNotEmpty()) Text(detail, Modifier.padding(top = 4.dp), style = type.bodyMedium, color = c.textPrimary)
                Text(note, Modifier.padding(top = 4.dp), style = type.bodySmall, color = c.textSecondary)
            }
        }
    }
}

/** [onUseCard] null saat kartu sedang ditinjau: pengajuan kedua tidak dibuka. */
@Composable
private fun EmailForm(state: StudentUiState, form: StudentForm, viewModel: StudentVerificationViewModel, onUseCard: (() -> Unit)?) {
    val otpEmail by viewModel.otpEmail.collectAsStateWithLifecycle()
    val resendAt by viewModel.resendAt.collectAsStateWithLifecycle()
    val sentTo = otpEmail
    if (sentTo != null) {
        OtpForm(sentTo, resendAt, state, viewModel, onUseCard)
        return
    }
    val send = { viewModel.requestOtp(form.email) }
    HiqeoOutlinedField(
        form.email,
        form.onEmail,
        "Email kampus atau sekolah",
        254,
        enabled = !state.busy,
        capitalization = KeyboardCapitalization.None,
        imeAction = ImeAction.Done,
        error = state.emailError,
        note = "Berakhiran .ac.id, .edu, .sch.id, atau belajar.id",
        keyboardType = KeyboardType.Email,
        onDone = send,
    )
    if (state.suggestDocument && onUseCard != null) HiqeoPillButton("Pakai foto kartu", onUseCard, Modifier.padding(top = HiqeoSpacing.sm))
    Spacer(Modifier.height(HiqeoSpacing.lg))
    HiqeoButton(if (state.busy) "Mengirim kode…" else "Kirim kode", send, loading = state.busy)
}

@Composable
private fun OtpForm(email: String, resendAt: Long, state: StudentUiState, viewModel: StudentVerificationViewModel, onUseCard: (() -> Unit)?) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    var otp by rememberSaveable(email) { mutableStateOf("") }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(resendAt) {
        while (System.currentTimeMillis() < resendAt) {
            now = System.currentTimeMillis()
            delay(500)
        }
        now = System.currentTimeMillis()
    }
    val wait = resendSeconds(resendAt, now)
    Text("Masukkan kode 6 angka", Modifier.semantics { heading() }, style = type.titleMedium, color = c.textPrimary)
    Text("Dikirim ke $email.", Modifier.padding(top = 4.dp, bottom = HiqeoSpacing.md), style = type.bodyMedium, color = c.textSecondary)
    val confirm = { viewModel.confirmOtp(otp) }
    // Batas 12: kode yang ditempel bisa membawa spasi atau tanda hubung; hanya angkanya yang dipakai.
    HiqeoOutlinedField(otp, { otp = it.filter(Char::isDigit).take(OTP_LENGTH) }, "Kode OTP", 12, enabled = !state.busy, imeAction = ImeAction.Done, error = state.otpError, note = "Berlaku 10 menit", keyboardType = KeyboardType.Number, onDone = confirm)
    Spacer(Modifier.height(HiqeoSpacing.lg))
    HiqeoButton(if (state.busy) "Memeriksa…" else "Verifikasi", confirm, loading = state.busy)
    FlowRow(Modifier.fillMaxWidth().padding(top = HiqeoSpacing.xs), horizontalArrangement = Arrangement.SpaceBetween) {
        HiqeoTextButton("Ganti email", viewModel::changeEmail, enabled = !state.busy)
        HiqeoTextButton(if (wait > 0) "Kirim ulang ($wait dtk)" else "Kirim ulang", { viewModel.requestOtp(email) }, enabled = wait == 0 && !state.busy)
    }
    PlusNotice(
        "Belum masuk? Periksa folder spam. Email kampus kadang butuh beberapa menit.",
        R.drawable.ic_lucide_mail_check,
        Modifier.padding(top = HiqeoSpacing.sm),
        actionLabel = "Pakai foto kartu".takeIf { onUseCard != null },
        onAction = onUseCard ?: {},
    )
}

/** Detik sampai kode boleh diminta lagi, dibulatkan ke atas; maksimal 60 supaya jam HP yang dimundurkan tidak mengunci tombol. */
internal fun resendSeconds(resendAt: Long, now: Long): Int = ((resendAt - now + 999) / 1000).coerceIn(0, 60).toInt()

/** "412 KB" atau "1,2 MB". */
internal fun documentSize(bytes: Int): String =
    if (bytes < 1024 * 1024) "${(bytes + 1023) / 1024} KB" else "${formatDecimal(bytes / (1024.0 * 1024.0), 1)} MB"

@Composable
private fun CardForm(state: StudentUiState, form: StudentForm, onPick: () -> Unit, onSubmit: () -> Unit) {
    var submitted by rememberSaveable { mutableStateOf(false) }
    val errors = studentFormErrors(form.name, form.institution, state.document != null)
    Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
        HiqeoOutlinedField(form.name, form.onName, "Nama lengkap sesuai kartu", 120, enabled = !state.busy, capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next, error = errors.name.takeIf { submitted })
        HiqeoOutlinedField(form.institution, form.onInstitution, "Kampus atau sekolah", 160, enabled = !state.busy, capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next, error = errors.institution.takeIf { submitted })
        HiqeoOutlinedField(form.studentId, form.onStudentId, "Nomor induk (opsional)", 80, enabled = !state.busy, capitalization = KeyboardCapitalization.Characters, imeAction = ImeAction.Done)
        DocumentPicker(state.document, state.preparing, enabled = !state.busy, onPick)
        (state.documentError ?: errors.document.takeIf { submitted })?.let {
            Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.warningText)
        }
        PlusNotice(
            "Kartu disimpan privat untuk ditinjau tim Hiqeo. Lokasi dan data kamera dihapus dari foto, sedangkan PDF dikirim apa adanya.",
            R.drawable.ic_lucide_lock,
        )
        HiqeoButton(if (state.busy) "Mengirim…" else "Kirim untuk ditinjau", {
            submitted = true
            if (!errors.any) onSubmit()
        }, enabled = !state.preparing, loading = state.busy)
    }
}

@Composable
private fun DocumentPicker(document: StudentDocument?, preparing: Boolean, enabled: Boolean, onPick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val shape = RoundedCornerShape(16.dp)
    TelemetrySurface(Modifier.fillMaxWidth().clip(shape).clickable(enabled && !preparing, role = Role.Button, onClick = onPick), framed = true, radius = 16.dp) {
        if (document != null) {
            val image = remember(document) { document.preview.asImageBitmap() }
            Image(image, "Pratinjau kartu", Modifier.fillMaxWidth().height(180.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Fit)
            Spacer(Modifier.height(HiqeoSpacing.sm))
        }
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(if (document == null) R.drawable.ic_lucide_image_plus else R.drawable.ic_lucide_circle_check), null, Modifier.size(20.dp), tint = c.primary)
            Spacer(Modifier.width(HiqeoSpacing.md))
            Column(Modifier.weight(1f)) {
                Text(
                    when {
                        preparing -> "Memproses berkas…"
                        document == null -> "Pilih foto atau PDF kartu"
                        else -> "${if (document.isPdf) "PDF" else "Foto"}, ${documentSize(document.bytes.size)}"
                    },
                    style = type.titleSmall,
                    color = c.textPrimary,
                )
                Text(if (document == null) "Kamera, galeri, atau berkas. Maksimal 5 MB." else "Ketuk untuk mengganti", style = type.bodySmall, color = c.textSecondary)
            }
        }
    }
}
