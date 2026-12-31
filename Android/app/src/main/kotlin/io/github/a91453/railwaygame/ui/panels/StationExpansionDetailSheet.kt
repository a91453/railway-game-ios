package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationExpansionDetail
import io.github.a91453.railwaygame.StationExpansionRequest
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 2515: a station's room to wait in the station panel (iOS
 * `StationExpansionSection`): how many can wait and do, and the next expansion
 * with its price, open once the station is busy enough; [feedback] is what
 * became of the last one.
 */
@Composable
internal fun StationExpansionDetailCard(
    detail: StationExpansionDetail,
    language: AdvisorLanguage,
    onRequest: (StationExpansionRequest) -> Unit,
    modifier: Modifier = Modifier,
    feedback: @Composable () -> Unit = {},
) {
    val c = AlongTheme.colors
    AdvisorCardSurface(accent = c.accentTeal, modifier = modifier) {
        AdvisorHeading(detail.heading(language)) {}
        AdvisorKeyValue(detail.levelLabel(language), detail.levelText(language), c.textPrimary)
        AdvisorCaption(detail.capacityText(language), c.textSecondary)
        feedback()
        detail.offerTitle(language)?.let { title ->
            val request = detail.request()
            AlongActionButton(
                text = title,
                style = CtaStyle.GOLD,
                enabled = request != null,
                modifier = Modifier.fillMaxWidth().testTag("station-expansion-build"),
                onClick = { request?.let(onRequest) },
            )
            if (detail.isShortOfMoney) AdvisorCaption(stringResource(R.string.station_commerce_short_of_money), c.statusOrange)
        }
        AdvisorCaption(detail.offerText(language), c.textSecondary)
        detail.note(language)?.let { AdvisorCaption(it) }
    }
}
