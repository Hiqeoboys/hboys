package id.nama.hiqeo.ui.glass

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LifecycleStartEffect

enum class PowerProfile { Normal, Saver, Critical }

enum class DeviceTier { Capable, LowEnd }

/**
 * Port app/lib/design/motion/visual_effect_policy.dart, ditambah syarat API 31 untuk blur RenderEffect dan mode ringan
 * [light] yang lebih ketat daripada Flutter: susunan, warna, dan mesh tetap sama, hanya efek yang mahal dimatikan.
 */
@Immutable
data class VisualEffectPolicy(
    val powerProfile: PowerProfile,
    val reduceMotion: Boolean,
    val deviceTier: DeviceTier,
    val sdkInt: Int,
) {
    /** Perangkat lemah, baterai kritis, atau Penghemat Baterai menyala. */
    val light: Boolean get() = deviceTier == DeviceTier.LowEnd || powerProfile == PowerProfile.Critical

    /** Blur kaca: bukan mode ringan dan API ≥ 31. Selain itu fill pekat tanpa blur. */
    val glassBlur: Boolean get() = !light && sdkInt >= MIN_SDK_FOR_BLUR

    val gooey: Boolean get() = powerProfile == PowerProfile.Normal && !light && !reduceMotion

    /** Ayunan aura latar: menggambar ulang satu layar penuh terus-menerus. */
    val backgroundDrift: Boolean get() = powerProfile == PowerProfile.Normal && !light && !reduceMotion

    /** Animasi hias tanpa akhir (Piko, bingkai avatar, bar elevasi). Transisi singkat tetap mengikuti [reduceMotion]. */
    val ambientMotion: Boolean get() = !light && !reduceMotion

    /** Bayangan kedua kartu mesh, dan bayangan blur lensa navbar. */
    val layeredShadows: Boolean get() = !light

    /** Mesh dihitung GPU per piksel di setiap frame; mode ringan memakai bitmap yang dihitung sekali. */
    val meshShader: Boolean get() = !light && sdkInt >= Build.VERSION_CODES.TIRAMISU

    companion object {
        const val MIN_SDK_FOR_BLUR = Build.VERSION_CODES.S

        val Full = VisualEffectPolicy(PowerProfile.Normal, reduceMotion = false, deviceTier = DeviceTier.Capable, sdkInt = MIN_SDK_FOR_BLUR)

        /**
         * Perangkat lemah: Android Go (`isLowRamDevice`), sampai 4 inti, RAM sampai 4 GB, atau Android 9 ke bawah (HP keluaran
         * 2018 atau lebih lama). HP "4 GB" melaporkan sedikit di bawah 4 GiB karena sebagian dipakai kernel.
         */
        fun probeDeviceTier(processorCount: Int, totalMemoryBytes: Long?, lowRamDevice: Boolean = false, sdkInt: Int = MIN_SDK_FOR_BLUR): DeviceTier = when {
            lowRamDevice || processorCount <= 4 || sdkInt < Build.VERSION_CODES.Q -> DeviceTier.LowEnd
            totalMemoryBytes != null && totalMemoryBytes in 1 until 4L * 1024 * 1024 * 1024 -> DeviceTier.LowEnd
            else -> DeviceTier.Capable
        }

        // shortcut: dibaca saat aplikasi tampil, tanpa histeresis 43%/23%; ikuti PowerProfileManager bila efeknya terlihat berkedip di batas.
        fun powerProfileFor(batteryPercent: Int?, powerSaveMode: Boolean = false): PowerProfile = when {
            powerSaveMode -> PowerProfile.Critical
            batteryPercent == null || batteryPercent < 0 -> PowerProfile.Normal
            batteryPercent < 20 -> PowerProfile.Critical
            batteryPercent < 40 -> PowerProfile.Saver
            else -> PowerProfile.Normal
        }

        fun detect(context: Context): VisualEffectPolicy {
            val activities = context.getSystemService(ActivityManager::class.java)
            val memory = activities?.let { am -> ActivityManager.MemoryInfo().also(am::getMemoryInfo).totalMem }
            val powerSave = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
            val battery = context.getSystemService(BatteryManager::class.java)?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            val animatorScale = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
            return VisualEffectPolicy(
                powerProfile = powerProfileFor(battery, powerSave),
                reduceMotion = animatorScale == 0f,
                deviceTier = probeDeviceTier(Runtime.getRuntime().availableProcessors(), memory, activities?.isLowRamDevice == true, Build.VERSION.SDK_INT),
                sdkInt = Build.VERSION.SDK_INT,
            )
        }
    }
}

val LocalVisualEffectPolicy = staticCompositionLocalOf { VisualEffectPolicy.Full }

/** Dibaca ulang setiap aplikasi tampil dan seketika saat Penghemat Baterai dinyalakan atau dimatikan. */
@Composable
fun rememberVisualEffectPolicy(): VisualEffectPolicy {
    val context = LocalContext.current
    var policy by remember(context) { mutableStateOf(VisualEffectPolicy.detect(context)) }
    LifecycleStartEffect(context) {
        policy = VisualEffectPolicy.detect(context)
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, intent: Intent) {
                policy = VisualEffectPolicy.detect(context)
            }
        }
        ContextCompat.registerReceiver(context, receiver, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED)
        onStopOrDispose { context.unregisterReceiver(receiver) }
    }
    return policy
}
