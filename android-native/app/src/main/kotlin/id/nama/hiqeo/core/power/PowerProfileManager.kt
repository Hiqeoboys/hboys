package id.nama.hiqeo.core.power

import id.nama.hiqeo.ui.glass.PowerProfile
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

// Port 1:1 dari app/lib/infrastructure/power/power_profile_manager.dart (histeresis 40/20 turun, 43/23 naik).

class PowerProfileManager(initial: PowerProfile = PowerProfile.Normal) {
    var profile: PowerProfile = initial
        private set

    fun update(batteryPercent: Int, charging: Boolean = false): PowerProfile {
        if (charging) {
            profile = PowerProfile.Normal
            return profile
        }
        profile = when (profile) {
            PowerProfile.Normal -> when {
                batteryPercent < 20 -> PowerProfile.Critical
                batteryPercent < 40 -> PowerProfile.Saver
                else -> PowerProfile.Normal
            }
            PowerProfile.Saver -> when {
                batteryPercent < 20 -> PowerProfile.Critical
                batteryPercent >= 43 -> PowerProfile.Normal
                else -> PowerProfile.Saver
            }
            PowerProfile.Critical -> when {
                batteryPercent >= 43 -> PowerProfile.Normal
                batteryPercent >= 23 -> PowerProfile.Saver
                else -> PowerProfile.Critical
            }
        }
        return profile
    }
}

/** Interval GPS per profil daya (PowerProfileConfig.gpsInterval). */
fun gpsIntervalFor(profile: PowerProfile): Duration = if (profile == PowerProfile.Critical) 5.seconds else 1.seconds
