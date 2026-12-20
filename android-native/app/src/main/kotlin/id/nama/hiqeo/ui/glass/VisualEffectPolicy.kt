package id.nama.hiqeo.ui.glass

import android.app.ActivityManager
import android.content.Context
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf

enum class PowerProfile { Normal, Saver, Critical }

enum class DeviceTier { Capable, LowEnd }

/** Port app/lib/design/motion/visual_effect_policy.dart, ditambah syarat API 31 untuk blur RenderEffect. */
@Immutable
data class VisualEffectPolicy(
    val powerProfile: PowerProfile,
    val reduceMotion: Boolean,
    val deviceTier: DeviceTier,
    val sdkInt: Int,
) {
    /** Blur kaca: bukan baterai kritis, bukan perangkat lemah, dan API ≥ 31. Selain itu fill pekat tanpa blur. */
    val glassBlur: Boolean get() = powerProfile != PowerProfile.Critical && deviceTier != DeviceTier.LowEnd && sdkInt >= MIN_SDK_FOR_BLUR

    val gooey: Boolean get() = powerProfile == PowerProfile.Normal && deviceTier != DeviceTier.LowEnd && !reduceMotion

    companion object {
        const val MIN_SDK_FOR_BLUR = Build.VERSION_CODES.S

        val Full = VisualEffectPolicy(PowerProfile.Normal, reduceMotion = false, deviceTier = DeviceTier.Capable, sdkInt = MIN_SDK_FOR_BLUR)

        /** ≤ 2 inti atau RAM < 2 GB berarti perangkat lemah. */
        fun probeDeviceTier(processorCount: Int, totalMemoryBytes: Long?): DeviceTier = when {
            processorCount <= 2 -> DeviceTier.LowEnd
            totalMemoryBytes != null && totalMemoryBytes < 2L * 1024 * 1024 * 1024 -> DeviceTier.LowEnd
            else -> DeviceTier.Capable
        }

        // shortcut: dibaca sekali saat start tanpa histeresis 43%/23%; ikuti PowerProfileManager saat Fase 3 mem-port-nya.
        fun powerProfileFor(batteryPercent: Int?): PowerProfile = when {
            batteryPercent == null || batteryPercent < 0 -> PowerProfile.Normal
            batteryPercent < 20 -> PowerProfile.Critical
            batteryPercent < 40 -> PowerProfile.Saver
            else -> PowerProfile.Normal
        }

        fun detect(context: Context): VisualEffectPolicy {
            val memory = context.getSystemService(ActivityManager::class.java)?.let { am ->
                ActivityManager.MemoryInfo().also(am::getMemoryInfo).totalMem
            }
            val battery = context.getSystemService(BatteryManager::class.java)?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            val animatorScale = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
            return VisualEffectPolicy(
                powerProfile = powerProfileFor(battery),
                reduceMotion = animatorScale == 0f,
                deviceTier = probeDeviceTier(Runtime.getRuntime().availableProcessors(), memory),
                sdkInt = Build.VERSION.SDK_INT,
            )
        }
    }
}

val LocalVisualEffectPolicy = staticCompositionLocalOf { VisualEffectPolicy.Full }
