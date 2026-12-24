package id.nama.hiqeo.feature.plus.domain

import id.nama.hiqeo.core.network.dto.SubscriptionHistoryDto
import id.nama.hiqeo.core.plus.PLUS_GRACE_DAYS
import id.nama.hiqeo.core.plus.isLifetimePlan
import java.time.Duration
import java.time.Instant

enum class SubscriptionStatus(val label: String) {
    Active("Aktif"),
    Lifetime("Seumur hidup"),
    Grace("Masa tenggang"),
    Expired("Berakhir"),
    Cancelled("Dibatalkan"),
}

/** [title] null: server tidak mengirim judul, jadi layar memakai nama paket dari [planId]. */
data class SubscriptionEntry(val id: String, val planId: String?, val title: String?, val status: SubscriptionStatus, val startedAt: Instant, val expiresAt: Instant?)

internal fun instantOrNull(raw: String?): Instant? = raw?.let { runCatching { Instant.parse(it) }.getOrNull() }

/**
 * Baris riwayat dengan status yang dihitung dari tanggal: `status` server hanya ditulis panel admin, jadi "active" bisa
 * sudah basi (K10). Masa tenggang hanya berlaku untuk langganan terbaru; yang lebih lama sudah digantikan.
 */
fun subscriptionEntries(items: List<SubscriptionHistoryDto>, now: Instant): List<SubscriptionEntry> =
    items.mapNotNull { item -> instantOrNull(item.startedAt)?.let { item to it } }
        .sortedByDescending { it.second }
        .mapIndexed { index, (item, startedAt) ->
            val expiresAt = instantOrNull(item.expiresAt)
            val raw = item.status?.trim()?.lowercase()
            val status = when {
                raw == "cancelled" -> SubscriptionStatus.Cancelled
                isLifetimePlan(item.planId) -> SubscriptionStatus.Lifetime
                expiresAt == null || now.isBefore(expiresAt) -> if (raw == "expired") SubscriptionStatus.Expired else SubscriptionStatus.Active
                index == 0 && now.isBefore(expiresAt.plus(Duration.ofDays(PLUS_GRACE_DAYS))) -> SubscriptionStatus.Grace
                else -> SubscriptionStatus.Expired
            }
            SubscriptionEntry(item.id, item.planId, item.planTitle?.trim()?.ifEmpty { null }, status, startedAt, expiresAt)
        }

/** Sisa hari dibulatkan ke atas: kurang dari 24 jam tetap "1 hari", tepat habis menjadi 0. */
fun daysLeft(until: Instant, now: Instant): Int =
    ((Duration.between(now, until).seconds.coerceAtLeast(0) + SECONDS_PER_DAY - 1) / SECONDS_PER_DAY).toInt()

private const val SECONDS_PER_DAY = 86_400L
