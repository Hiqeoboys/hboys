package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

class MenuAction(val label: String, val destructive: Boolean = false, val onClick: () -> Unit)

/** Tombol ⋯ dan menunya. [description] menyebut miliknya siapa, karena satu layar bisa berisi banyak tombol yang sama. */
@Composable
fun OverflowMenu(description: String, actions: List<MenuAction>, modifier: Modifier = Modifier, @DrawableRes icon: Int = R.drawable.ic_lucide_ellipsis) {
    val c = LocalHiqeoColors.current
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        IconButton({ open = true }, Modifier.size(48.dp)) { Icon(painterResource(icon), description, Modifier.size(20.dp), tint = c.textSecondary) }
        DropdownMenu(
            open,
            { open = false },
            shape = RoundedCornerShape(16.dp),
            containerColor = c.surface,
            tonalElevation = 0.dp,
            border = BorderStroke(1.dp, c.hairline),
        ) {
            actions.forEach { action ->
                DropdownMenuItem(
                    text = { Text(action.label, style = hiqeoText(14.5, FontWeight.SemiBold), color = if (action.destructive) c.warningText else c.textPrimary) },
                    onClick = {
                        open = false
                        action.onClick()
                    },
                )
            }
        }
    }
}
