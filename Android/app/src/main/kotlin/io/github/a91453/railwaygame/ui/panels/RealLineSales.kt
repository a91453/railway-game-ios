package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.BuyableLineSummary
import io.github.a91453.railwaygame.GameSfxCue
import io.github.a91453.railwaygame.LocalAudioEngine
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionText
import io.github.a91453.railwaygame.RealLineDesk
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

/** What the real lines for sale read, and how a tap reaches the GameCore thread (decision 2214). */
internal class RealLineSales(
    val state: StateFlow<RealLineDesk.State>,
    val offer: (List<RealBranchLine>) -> Unit,
    val close: () -> Unit,
    val buy: (borrowing: Boolean) -> Unit,
    val dismissAcquired: () -> Unit,
)

/** `null` (nothing provides it) leaves the section out. */
internal val LocalRealLineSales = staticCompositionLocalOf<RealLineSales?> { null }

/**
 * iOS's `RealLineOfferCard` and `AcquisitionCompleteCard`, inside the build panel, which already
 * holds the game still. Drawn only where a map has real lines for sale.
 */
@Composable
internal fun ColumnScope.RealLineSalesSection(catalog: List<BuyableLineSummary>) {
    val sales = LocalRealLineSales.current ?: return
    val audio = LocalAudioEngine.current
    val state by sales.state.collectAsStateWithLifecycle()
    val bundles = remember(state.bundles, catalog) { state.forSale(catalog) }
    if (bundles.isEmpty() && state.card == null && state.acquired == null && !state.preparing) return
    val locales = LocalConfiguration.current.locales
    val language = OperationalAdvisorLanguage.of(if (locales.isEmpty) null else locales[0].language)
    val text = remember(language) { RealLineAcquisitionText(language) }

    state.acquired?.let { acquired ->
        SaleSurface {
            SaleTitle(text.sealText(acquired))
            text.sizeTexts(acquired).forEach { SaleNote(it) }
            SaleNote(text.handoverText(acquired.startsToday))
            SaleNote(text.timetableText(acquired))
            AlongActionButton(text = text.doneText(), modifier = Modifier.fillMaxWidth(), onClick = sales.dismissAcquired)
        }
    }
    if (state.preparing) SaleNote(text.loadingText(), Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    if (bundles.isNotEmpty()) SaleTitle(text.forSaleTitle())
    val card = state.card
    for (bundle in bundles) key(bundle.joinToString("+") { it.id }) {
        SaleSurface {
            SaleTitle(text.title(bundle))
            text.togetherText(bundle)?.let { SaleNote(it) }
            if (card?.bundle == bundle) OfferCard(card, text, sales)
            else AlongActionButton(
                text = text.seePriceText(), style = CtaStyle.SECONDARY, modifier = Modifier.fillMaxWidth(),
                onClick = {
                    audio?.playSfx(GameSfxCue.WHOOSH)
                    sales.offer(bundle)
                },
            )
        }
    }
}

@Composable
private fun OfferCard(card: RealLineDesk.Card, text: RealLineAcquisitionText, sales: RealLineSales) {
    val offers = card.offers
    val price = card.price
    val stopped = card.refusal?.let(text::refusalText) ?: card.error?.let(text::errorText)
        ?: offers?.let { text.problemText(card.bundle, it) }
    if (offers == null && stopped == null) {
        SaleNote(text.preparingText(), Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    }
    if (offers != null && price != null) {
        offers.forEach { SaleNote(if (offers.size == 1) text.summaryText(it) else text.name(it.line) + "\n" + text.summaryText(it)) }
        SaleNote(text.handoverText(card.startsToday))
        val rows = text.priceRows(offers, price)
        rows.forEachIndexed { i, (label, amount) -> PriceRow(label, text.money(amount), total = i == rows.lastIndex) }
        offers.mapNotNull(text::monthlyFeeText).forEach { SaleNote(it) }
        if (!card.realTransfers) SaleNote(text.transfersOffText())
    }
    if (stopped != null) SaleWarning(stopped)
    val loan = card.loan
    if (price != null) {
        // With a button that borrows right under it, only how much is missing.
        val short = card.shortOf?.let {
            text.shortfallText(price.total, price.total - it, card.availableLoan.takeIf { loan == null })
        }
        if (short != null) SaleWarning(short)
        if (loan != null) {
            SaleNote(text.interestText(loan))
            AlongActionButton(text = text.borrowText(loan), modifier = Modifier.fillMaxWidth(), onClick = { sales.buy(true) })
        } else {
            AlongActionButton(
                text = text.buyText(card.bundle), enabled = card.shortOf == null, modifier = Modifier.fillMaxWidth(),
                onClick = { sales.buy(false) },
            )
        }
    }
    AlongActionButton(text = text.cancelText(), style = CtaStyle.SECONDARY, modifier = Modifier.fillMaxWidth(), onClick = sales.close)
}

@Composable
private fun SaleSurface(content: @Composable ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, c.divider),
    ) {
        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(7.dp), content = content)
    }
}

@Composable
private fun SaleTitle(text: String) = Text(
    text = text,
    color = AlongTheme.colors.textPrimary,
    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
    modifier = Modifier.semantics { heading() },
)

@Composable
private fun SaleNote(text: String, modifier: Modifier = Modifier) =
    Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.microLabel, modifier = modifier)

@Composable
private fun SaleWarning(text: String) = Text(
    text = text,
    color = AlongTheme.colors.statusOrange,
    style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.SemiBold),
    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
)

@Composable
private fun PriceRow(label: String, amount: String, total: Boolean) {
    val c = AlongTheme.colors
    val weight = if (total) FontWeight.Bold else FontWeight.Normal
    AlongAdaptiveRow(
        stacked = rememberPanelLayoutPolicy().stackTrailingContent,
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
        leading = { Text(label, it, color = c.textSecondary, style = AlongTheme.typography.microLabel.copy(fontWeight = weight)) },
        trailing = { Text(amount, color = c.textPrimary, style = AlongTheme.typography.chipLabel.copy(fontWeight = weight)) },
    )
}
