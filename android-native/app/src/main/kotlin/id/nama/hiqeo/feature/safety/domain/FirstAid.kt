package id.nama.hiqeo.feature.safety.domain

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Satu topik Panduan P3K & Survival (data dari `assets/guides/first_aid.json`, dibuat `tools/sync-first-aid.mjs`). */
@Serializable
data class FirstAidTopic(
    val id: String,
    val title: String,
    val category: String,
    val summary: String,
    val isSurvivalChapter: Boolean = false,
    val dangerSigns: List<String>,
    val firstAidSteps: List<String>,
    val prohibitionsAndMyths: List<String>,
    /** Slug gambar `assets/guides/<slug>.webp` per langkah; null bila gambarnya tidak dibundel. */
    val stepImages: List<String?>,
)

@Serializable
data class FirstAidGuide(val categories: List<String>, val topics: List<FirstAidTopic>) {
    /** Kategori pertama ("Semua") menampilkan semua topik. */
    fun topicsIn(category: String?): List<FirstAidTopic> =
        if (category == null || category == categories.firstOrNull()) topics else topics.filter { it.category == category }

    companion object {
        const val ASSET = "guides/first_aid.json"

        fun parse(text: String): FirstAidGuide = Json { ignoreUnknownKeys = true }.decodeFromString(text)
    }
}
