package id.nama.hiqeo.feature.preparation.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Port app/lib/features/preparation/application/packing_list_store.dart (bagian murni) dan preset siap_naik_page.dart.

@Serializable
data class PackingItem(
    val id: String,
    val name: String,
    val category: String = "Lainnya",
    @SerialName("is_custom") val isCustom: Boolean = false,
)

const val CUSTOM_PACKING_CATEGORY = "Tambahan"

/** Katalog perlengkapan pendakian (tropis hingga gunung bersalju). */
val DEFAULT_PACKING_CATALOG: List<PackingItem> = listOf(
    // Tas & Tidur
    PackingItem("carrier", "Carrier / Daypack + Rain Cover", "Tas & Tidur"),
    PackingItem("tenda", "Tenda 3–4 Musim & Footprint", "Tas & Tidur"),
    PackingItem("sleeping_bag", "Sleeping Bag (Termal / Ekstrem)", "Tas & Tidur"),
    PackingItem("matras", "Matras Insulasi / Sleeping Pad", "Tas & Tidur"),
    PackingItem("bivvy", "Bivvy Bag / Emergency Shelter", "Tas & Tidur"),
    // Pakaian & Dingin
    PackingItem("base_layer", "Thermal Base Layer (Atasan & Celana)", "Pakaian & Dingin"),
    PackingItem("fleece", "Mid Layer Fleece / Polar", "Pakaian & Dingin"),
    PackingItem("down_jacket", "Jaket Bulu Angsa (Down Jacket)", "Pakaian & Dingin"),
    PackingItem("hardshell", "Jaket Hardshell / Windproof Waterproof", "Pakaian & Dingin"),
    PackingItem("raincoat", "Jas Hujan / Ponco Darurat", "Pakaian & Dingin"),
    PackingItem("pants", "Celana Gunung Quick-Dry", "Pakaian & Dingin"),
    PackingItem("extra_clothes", "Baju & Kaus Kaki Ganti Kering (Dry Bag)", "Pakaian & Dingin"),
    PackingItem("insulated_gloves", "Sarung Tangan Tahan Air / Insulated", "Pakaian & Dingin"),
    PackingItem("beanie_buff", "Kupluk / Balaclava / Buff", "Pakaian & Dingin"),
    // Kaki & Ekstrem
    PackingItem("hiking_boots", "Sepatu Gunung / Mountaineering Boots", "Kaki & Ekstrem"),
    PackingItem("gaiters", "Gaiter Lumpur / Salju", "Kaki & Ekstrem"),
    PackingItem("trekking_pole", "Trekking Pole (Sepasang)", "Kaki & Ekstrem"),
    PackingItem("crampon", "Crampon / Microspikes Es & Salju", "Kaki & Ekstrem"),
    PackingItem("ice_axe", "Ice Axe / Kapak Es & Helm Gunung", "Kaki & Ekstrem"),
    PackingItem("snow_goggles", "Kacamata UV / Snow Goggles", "Kaki & Ekstrem"),
    // Logistik & Masak
    PackingItem("water", "Air Minum / Water Bladder + Filter", "Logistik & Masak"),
    PackingItem("food", "Makanan Utama & Camilan Berkalori Tinggi", "Logistik & Masak"),
    PackingItem("stove_gas", "Kompor & Gas High-Altitude + Korek", "Logistik & Masak"),
    PackingItem("nesting", "Nesting, Sendok & Mug", "Logistik & Masak"),
    PackingItem("electrolyte", "Oralit / Minuman Elektrolit", "Logistik & Masak"),
    // Navigasi & P3K
    PackingItem("headlamp", "Headlamp + Baterai Cadangan", "Navigasi & P3K"),
    PackingItem("powerbank", "Powerbank + Kabel Charger", "Navigasi & P3K"),
    PackingItem("first_aid", "Kotak P3K & Obat Pribadi", "Navigasi & P3K"),
    PackingItem("thermal_blanket", "Emergency Foil Blanket", "Navigasi & P3K"),
    PackingItem("whistle", "Peluit Darurat & Pisau Lipat", "Navigasi & P3K"),
    PackingItem("trash_bag", "Trash Bag (Bawa Turun Sampah)", "Navigasi & P3K"),
    PackingItem("id_permit", "Identitas Diri (KTP) & SIMAKSI", "Navigasi & P3K"),
)

/** Daftar perlengkapan dua tahap: tahap 1 memilih barang, tahap 2 menandai barang yang sudah masuk tas. */
@Serializable
data class PackingList(
    val selected: Set<String> = emptySet(),
    val packed: Set<String> = emptySet(),
    val stage1Done: Boolean = false,
    val customItems: List<PackingItem> = emptyList(),
) {
    val catalog: List<PackingItem> get() = DEFAULT_PACKING_CATALOG + customItems
    val hasPackingList: Boolean get() = selected.isNotEmpty()
    val selectedItems: List<PackingItem> get() = catalog.filter { it.id in selected }
    val missingItems: List<PackingItem> get() = selectedItems.filter { it.id !in packed }
    val allPacked: Boolean get() = hasPackingList && missingItems.isEmpty()

    /** Membersihkan data tersimpan: barang di tas harus terpilih, dan tahap 2 butuh minimal satu barang. */
    fun sanitized() = copy(packed = packed intersect selected, stage1Done = stage1Done && selected.isNotEmpty())

    fun toggleSelected(id: String): PackingList =
        (if (id in selected) copy(selected = selected - id, packed = packed - id) else copy(selected = selected + id)).sanitized()

    fun togglePacked(id: String): PackingList = when (id) {
        !in selected -> this
        in packed -> copy(packed = packed - id)
        else -> copy(packed = packed + id)
    }

    /** Barang buatan pengguna langsung terpilih; nama kosong diabaikan. */
    fun addCustom(id: String, rawName: String): PackingList {
        val name = rawName.trim()
        if (name.isEmpty()) return this
        return copy(customItems = customItems + PackingItem(id, name, CUSTOM_PACKING_CATEGORY, isCustom = true), selected = selected + id)
    }

    fun finishStage1(): PackingList = if (selected.isEmpty()) this else copy(stage1Done = true).sanitized()

    fun editStage1(): PackingList = copy(stage1Done = false)

    fun applyPreset(ids: Collection<String>): PackingList {
        val valid = catalog.mapTo(HashSet()) { it.id }
        return copy(selected = ids.filterTo(LinkedHashSet()) { it in valid }, stage1Done = false).sanitized()
    }

    fun setAllPacked(all: Boolean): PackingList = if (selected.isEmpty()) this else copy(packed = if (all) selected else emptySet())

    /** Barang buatan pengguna tetap disimpan, seperti `clearAll` Flutter. */
    fun cleared(): PackingList = PackingList(customItems = customItems)
}

val TEKTOK_PRESET: List<String> = listOf(
    "carrier", "hardshell", "raincoat", "pants", "hiking_boots", "water", "food", "electrolyte", "headlamp",
    "powerbank", "first_aid", "whistle", "trash_bag", "id_permit",
)

val CAMP_PRESET: List<String> = TEKTOK_PRESET + listOf(
    "tenda", "sleeping_bag", "matras", "base_layer", "fleece", "down_jacket", "extra_clothes", "insulated_gloves",
    "beanie_buff", "stove_gas", "nesting", "thermal_blanket",
)

/** Preset "Rekomendasi jalur ini"; [summitM] null berarti gunung belum dipilih. */
fun routeRecommendedPreset(summitM: Double?, distanceM: Double?): List<String> = when {
    summitM == null -> TEKTOK_PRESET + listOf("base_layer", "beanie_buff", "thermal_blanket")
    summitM >= 2700 || (distanceM ?: 5500.0) >= 7000 ->
        CAMP_PRESET + listOfNotNull("trekking_pole", "gaiters", "bivvy".takeIf { summitM >= 3100 }, "snow_goggles".takeIf { summitM >= 3600 })
    else -> TEKTOK_PRESET + listOfNotNull("base_layer", "fleece".takeIf { summitM >= 2000 }, "beanie_buff", "thermal_blanket")
}

/** Gunung dan jalur yang dipilih di Siapkan Pendakian; tampil di kartu "BERIKUTNYA" Beranda. */
@Serializable
data class SoloHikePlan(
    @SerialName("mountain_id") val mountainId: String,
    @SerialName("mountain_name") val mountainName: String,
    @SerialName("trail_id") val trailId: String? = null,
    @SerialName("trail_name") val trailName: String? = null,
)
