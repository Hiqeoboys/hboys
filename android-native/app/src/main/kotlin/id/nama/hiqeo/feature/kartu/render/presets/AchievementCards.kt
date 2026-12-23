package id.nama.hiqeo.feature.kartu.render.presets

import id.nama.hiqeo.feature.achievements.domain.BadgeDefinition
import id.nama.hiqeo.feature.achievements.domain.DualLayerStreakSummary
import id.nama.hiqeo.feature.kartu.render.CardCanvas

internal fun CardCanvas.drawBadgeCard(badge: BadgeDefinition) {
    if (!hasPhoto) backdrop()
}

internal fun CardCanvas.drawStreakCard(summary: DualLayerStreakSummary) {
    if (!hasPhoto) backdrop()
}
