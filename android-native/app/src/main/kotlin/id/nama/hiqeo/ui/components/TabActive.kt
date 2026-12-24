package id.nama.hiqeo.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy

/** False di tab utama yang tersembunyi. Komposisinya dipertahankan `TabHost`, jadi jendela dan animasi tanpa akhir wajib memeriksanya. */
val LocalTabActive = compositionLocalOf { true }

/** Satu-satunya syarat animasi hias tanpa akhir: diizinkan `VisualEffectPolicy` dan layarnya sedang terlihat. */
@Composable
fun ambientMotion(): Boolean = LocalVisualEffectPolicy.current.ambientMotion && LocalTabActive.current
