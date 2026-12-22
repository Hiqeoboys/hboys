package id.nama.hiqeo.feature.achievements.domain

// Port dari IndonesiaRegionResolver.resolve di app/lib/features/map/domain/indonesia_region_resolver.dart, hanya jalur
// koordinat yang dipakai AchievementEngine (tanpa regionHint/description). Zona waktu hanya dari koordinat, untuk estimasi pendakian.

private class RegionBox(val south: Double, val west: Double, val north: Double, val east: Double, val label: String) {
    fun contains(lat: Double, lon: Double) = lat >= south && lat <= north && lon >= west && lon <= east
}

object IndonesiaRegionResolver {
    /** Urutan penting: kotak spesifik lebih dulu, area luas belakangan. */
    private val provinceZones = listOf(
        RegionBox(-8.21, 110.00, -7.54, 110.84, "DI Yogyakarta"),
        RegionBox(-6.40, 106.68, -6.08, 106.98, "DKI Jakarta"),
        RegionBox(-7.10, 105.05, -5.85, 106.45, "Banten"),
        RegionBox(-7.85, 106.35, -5.90, 108.85, "Jawa Barat"),
        RegionBox(-8.25, 108.85, -6.40, 111.25, "Jawa Tengah"),
        RegionBox(-8.85, 111.18, -6.75, 114.65, "Jawa Timur"),
        RegionBox(2.30, 95.00, 5.95, 98.25, "Aceh"),
        RegionBox(-0.65, 97.50, 4.30, 100.35, "Sumatera Utara"),
        RegionBox(-1.65, 98.50, 0.90, 101.60, "Sumatera Barat"),
        RegionBox(-2.65, 101.10, -1.05, 104.50, "Jambi"),
        RegionBox(-1.10, 100.05, 2.55, 103.85, "Riau"),
        RegionBox(-4.95, 102.85, -1.60, 106.20, "Sumatera Selatan"),
        RegionBox(-5.50, 101.00, -2.25, 103.75, "Bengkulu"),
        RegionBox(-6.15, 103.55, -3.70, 106.10, "Lampung"),
        RegionBox(-8.85, 114.40, -8.00, 115.75, "Bali"),
        RegionBox(-9.15, 115.75, -8.00, 119.25, "Nusa Tenggara Barat"),
        RegionBox(-11.05, 119.25, -8.00, 125.20, "Nusa Tenggara Timur"),
        RegionBox(-3.05, 108.80, 2.10, 114.20, "Kalimantan Barat"),
        RegionBox(-3.60, 110.70, 0.80, 115.85, "Kalimantan Tengah"),
        RegionBox(-4.25, 114.20, -1.30, 116.65, "Kalimantan Selatan"),
        RegionBox(-2.40, 113.80, 2.60, 119.00, "Kalimantan Timur"),
        RegionBox(1.15, 114.50, 4.45, 118.20, "Kalimantan Utara"),
        RegionBox(0.30, 123.10, 2.10, 125.45, "Sulawesi Utara"),
        RegionBox(0.25, 121.10, 1.15, 123.55, "Gorontalo"),
        RegionBox(-2.40, 119.40, 1.40, 124.20, "Sulawesi Tengah"),
        RegionBox(-3.60, 118.70, -0.80, 119.90, "Sulawesi Barat"),
        RegionBox(-5.75, 120.75, -2.75, 124.65, "Sulawesi Tenggara"),
        RegionBox(-6.10, 118.95, -1.85, 121.85, "Sulawesi Selatan"),
        RegionBox(-2.50, 124.20, 2.85, 129.90, "Maluku Utara"),
        RegionBox(-8.40, 125.45, -2.50, 135.00, "Maluku"),
        RegionBox(-4.90, 135.00, -2.85, 138.65, "Papua Tengah"),
        RegionBox(-5.30, 138.00, -3.10, 141.05, "Papua Pegunungan"),
        RegionBox(-9.20, 137.00, -5.00, 141.05, "Papua Selatan"),
        RegionBox(-2.55, 130.00, 0.55, 133.20, "Papua Barat Daya"),
        RegionBox(-4.30, 132.00, -0.70, 135.20, "Papua Barat"),
        RegionBox(-3.50, 135.00, -0.80, 141.05, "Papua"),
    )

    /** Nama provinsi dari kotak pertama yang memuat titik, atau "Indonesia". */
    fun resolve(lat: Double, lon: Double): String {
        if (lat.isFinite() && lon.isFinite()) provinceZones.firstOrNull { it.contains(lat, lon) }?.let { return it.label }
        return "Indonesia"
    }

    /** Port `resolveTimeZone` tanpa nama provinsi: garis bujur, dengan pengecualian Bali barat. */
    fun timeZoneAt(lat: Double, lon: Double): IndonesiaTimeZone = when {
        !lon.isFinite() -> IndonesiaTimeZone.Wib
        lon >= 127.8 -> IndonesiaTimeZone.Wit
        lon >= 114.6 || (lat.isFinite() && lat < -7.9 && lon >= 114.4) -> IndonesiaTimeZone.Wita
        else -> IndonesiaTimeZone.Wib
    }
}

enum class IndonesiaTimeZone(val label: String, val offsetHours: Int) { Wib("WIB", 7), Wita("WITA", 8), Wit("WIT", 9) }
