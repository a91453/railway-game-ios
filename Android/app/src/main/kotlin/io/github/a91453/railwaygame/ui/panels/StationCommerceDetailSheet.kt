package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationCommerceDetail
import io.github.a91453.railwaygame.StationCommerceRequest
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 2413: a station's shops in the station panel (iOS
 * `StationCommerceSection`): the level, what it made yesterday and what the
 * next one would bring. Decision 2441: the button that builds that level, and
 * demolishing the shops, asked again first; [feedback] is what became of it.
 */
@Composable
internal fun StationCommerceDetailCard(
    detail: StationCommerceDetail,
    language: AdvisorLanguage,
    onRequest: (StationCommerceRequest) -> Unit,
    modifier: Modifier = Modifier,
    feedback: @Composable () -> Unit = {},
) {
    val c = AlongTheme.colors
    // Another station, or other shops than were asked about, is another question.
    var confirmingDemolition by remember(detail.stationId, detail.level) { mutableStateOf(false) }
    AdvisorCardSurface(accent = c.accentGoldText, modifier = modifier) {
        AdvisorHeading(detail.heading(language)) {
            if (detail.yesterday != null) {
                AlongStatusBadge(text = stringResource(R.string.advisor_clearing_estimate_tag), tone = StatusTone.WARNING)
            }
        }
        for (row in detail.rows(language)) AdvisorKeyValue(row.label, row.value, if (row.isLoss) c.statusRed else c.textPrimary)
        feedback()
        detail.offerTitle(language)?.let { title ->
            val request = detail.buildRequest()
            AlongActionButton(
                text = title,
                style = CtaStyle.GOLD,
                enabled = request != null,
                modifier = Modifier.fillMaxWidth().testTag("station-commerce-build"),
                onClick = { request?.let(onRequest) },
            )
            if (request == null) AdvisorCaption(stringResource(R.string.station_commerce_short_of_money), c.statusOrange)
        }
        detail.offerText(language)?.let { AdvisorCaption(it, c.textSecondary) }
        if (detail.demolishRequest() != null) {
            AlongActionButton(
                text = stringResource(R.string.station_commerce_demolish),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth().testTag("station-commerce-demolish"),
                onClick = { confirmingDemolition = true },
            )
        }
        for (note in detail.notes(language)) AdvisorCaption(note)
    }
    if (confirmingDemolition) {
        DemolishShopsDialog(
            onDemolish = {
                confirmingDemolition = false
                detail.demolishRequest()?.let(onRequest)
            },
            onCancel = { confirmingDemolition = false },
        )
    }
}

/** iOS's confirmation: the back button and a tap outside keep the shops. */
@Composable
private fun DemolishShopsDialog(onDemolish: () -> Unit, onCancel: () -> Unit) {
    val c = AlongTheme.colors
    Dialog(onDismissRequest = onCancel) {
        AlongFloatingCard(
            modifier = Modifier.widthIn(max = 420.dp).testTag("station-commerce-demolish-dialog"),
            borderColor = c.statusRed,
        ) {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = stringResource(R.string.station_commerce_demolish_question),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                )
                AlongActionButton(
                    text = stringResource(R.string.station_commerce_demolish_confirm),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onDemolish,
                )
                AlongActionButton(
                    text = stringResource(R.string.action_cancel),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onCancel,
                )
            }
        }
    }
}
