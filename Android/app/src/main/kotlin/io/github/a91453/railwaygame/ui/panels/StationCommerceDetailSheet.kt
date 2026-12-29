package io.github.a91453.railwaygame.ui.panels

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationCommerceDetail
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 2413: a station's shops in the station panel (iOS
 * `StationCommerceSection`): the level, what it made yesterday and what the
 * next one would bring. It only tells: nothing here changes the game.
 */
@Composable
internal fun StationCommerceDetailCard(detail: StationCommerceDetail, language: AdvisorLanguage, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.accentGoldText, modifier = modifier) {
        AdvisorHeading(detail.heading(language)) {
            if (detail.yesterday != null) {
                AlongStatusBadge(text = stringResource(R.string.advisor_clearing_estimate_tag), tone = StatusTone.WARNING)
            }
        }
        for (row in detail.rows(language)) AdvisorKeyValue(row.label, row.value, if (row.isLoss) c.statusRed else c.textPrimary)
        detail.offerTitle(language)?.let { AdvisorCaption(it, c.textPrimary) }
        detail.offerText(language)?.let { AdvisorCaption(it, c.textSecondary) }
        for (note in detail.notes(language)) AdvisorCaption(note)
    }
}
