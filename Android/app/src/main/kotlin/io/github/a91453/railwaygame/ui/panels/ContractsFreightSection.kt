package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.ContractCardModel
import io.github.a91453.railwaygame.ContractIconKind
import io.github.a91453.railwaygame.ContractStatus
import io.github.a91453.railwaygame.ContractsBoardModel
import io.github.a91453.railwaygame.ContractsFreightSnapshot
import io.github.a91453.railwaygame.FreightConsistAdviceModel
import io.github.a91453.railwaygame.FreightExpressCardModel
import io.github.a91453.railwaygame.FreightExpressLineRowModel
import io.github.a91453.railwaygame.FreightExpressYardRowModel
import io.github.a91453.railwaygame.IndustryChainRowModel
import io.github.a91453.railwaygame.WorldRuleModifierItem
import io.github.a91453.railwaygame.WorldRulesCardModel
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.util.Locale

/*
 * Decision 2490 (Android 1.0 P1 [G-06]): standalone embeddable Compose cards for
 * World Rules (`WorldRulesCardModel`), Government & Multi-Region Contracts
 * (`ContractsBoardModel` / `ContractCardModel`), and Freight Express / Industry
 * Supply Chains / Tonnage Advice (`FreightExpressCardModel`).
 *
 * Designed to embed cleanly inside `GoalsPanel` or `OperationalPanels` with:
 * - Zero nested vertical scrollers (the host HUD sheet scrolls vertically);
 * - Strict `AlongTheme` high-contrast tokens (dark & light WCAG AA, no fill-only
 *   amber/gold text, no hard-coded `Color.White`);
 * - Adaptive stacking at large font scales (`AlongAdaptiveRow`) and >=48 dp
 *   action targets (`AlongActionButton`);
 * - 100% verbatim iOS trilingual text delivered solely through
 *   `ContractsFreightSnapshot` (zero invented player-facing copy).
 */

/** Maps an Android [Locale] to the matching [AdvisorLanguage]. */
internal fun contractsFreightLanguageFor(locale: Locale): AdvisorLanguage =
    when (locale.language.lowercase(Locale.ROOT)) {
        "zh" -> AdvisorLanguage.TRADITIONAL_CHINESE
        "ja" -> AdvisorLanguage.JAPANESE
        else -> AdvisorLanguage.ENGLISH
    }

/**
 * Combined embeddable section displaying World Rules, Government & Cross-Region
 * Contracts, and Freight Express & Industry Chain summaries.
 */
@Composable
internal fun ContractsFreightSection(
    snapshot: ContractsFreightSnapshot,
    modifier: Modifier = Modifier,
    onAcceptContract: ((Long) -> Unit)? = null,
    onDeclineContract: ((Long) -> Unit)? = null,
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        WorldRulesSummaryCard(model = snapshot.worldRules)
        ContractsBoardSection(
            model = snapshot.contracts,
            onAcceptContract = onAcceptContract,
            onDeclineContract = onDeclineContract,
        )
        FreightExpressSummarySection(model = snapshot.freight)
    }
}

// region 1. World Rules Card

@Composable
internal fun WorldRulesSummaryCard(
    model: WorldRulesCardModel,
    modifier: Modifier = Modifier,
    /** Decision 2527: whether the rules are listed; they are not beside controls that say the same. */
    showsModifiers: Boolean = true,
    /** `null` where the deeper economy cannot be changed: it is only told then. */
    onToggleEconomyDepth: (() -> Unit)? = null,
    controls: @Composable () -> Unit = {},
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val borderAccent = when {
        model.easesTheGame -> c.statusOrange
        !model.isStandard -> c.accentTeal
        else -> c.divider
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = model.sectionTitle,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.semantics { heading() },
        )
        ContractsFreightCardFrame(borderColor = borderAccent) {
            Column(
                verticalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.semantics(mergeDescendants = true) {
                    contentDescription = model.accessibilityText
                },
            ) {
                AlongAdaptiveRow(
                    stacked = policy.stackTrailingContent,
                    leading = { leading ->
                        Text(
                            text = model.sectionTitle,
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle,
                            modifier = leading,
                        )
                    },
                    trailing = {
                        AlongStatusBadge(
                            text = model.presetTitle,
                            tone = when {
                                model.easesTheGame -> StatusTone.WARNING
                                model.isStandard -> StatusTone.ON_TIME
                                else -> StatusTone.WARNING
                            },
                        )
                    },
                )
                Text(
                    text = model.presetExplanation,
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            }

            controls()

            if (showsModifiers) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (item in model.modifiers) {
                        WorldRuleModifierRow(item = item)
                    }
                }
            }

            model.fixedNotice?.let { notice ->
                ContractsNoticeStrip(
                    text = notice,
                    fg = c.textSecondary,
                    bg = c.surfaceChip,
                )
            }

            model.uncountedWarning?.let { warning ->
                ContractsNoticeStrip(
                    text = warning,
                    fg = c.statusOrange,
                    bg = c.statusOrangeBg,
                )
            }

            // Deeper economy summary footer inside the rules card
            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .background(c.surfaceChip, RoundedCornerShape(8.dp))
                    .border(
                        1.dp,
                        if (model.economyDepthEnabled) c.accentTeal else c.divider,
                        RoundedCornerShape(8.dp),
                    )
                    .padding(horizontal = 10.dp, vertical = 8.dp)
                    // The switch is a control of its own, apart from the text under it.
                    .then(if (onToggleEconomyDepth == null) Modifier.semantics(mergeDescendants = true) {} else Modifier),
            ) {
                if (onToggleEconomyDepth != null) {
                    InteractiveSwitchRow(
                        title = model.economyDepthTitle,
                        subtitle = null,
                        stateText = model.economyDepthStatusText,
                        isOn = model.economyDepthEnabled,
                        onToggle = onToggleEconomyDepth,
                    )
                } else {
                    AlongAdaptiveRow(
                        stacked = policy.stackTrailingContent,
                        leading = { leading ->
                            Text(
                                text = model.economyDepthTitle,
                                color = c.textPrimary,
                                style = AlongTheme.typography.bodyCompact,
                                fontWeight = FontWeight.SemiBold,
                                modifier = leading,
                            )
                        },
                        trailing = {
                            AlongStatusBadge(
                                text = model.economyDepthStatusText,
                                tone = if (model.economyDepthEnabled) StatusTone.ON_TIME else StatusTone.WARNING,
                            )
                        },
                    )
                }
                Text(
                    text = model.economyDepthDescription,
                    color = c.textSecondary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        }
    }
}

@Composable
private fun WorldRuleModifierRow(item: WorldRuleModifierItem) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val valueColor = when {
        item.easesRule -> c.statusOrange
        item.isModifiedFromStandard -> c.accentTeal
        else -> c.textSecondary
    }
    val rowModifier = if (item.isModifiedFromStandard) {
        Modifier
            .fillMaxWidth()
            .background(
                if (item.easesRule) c.statusOrangeBg else c.surfaceChip,
                RoundedCornerShape(8.dp),
            )
            .border(
                1.dp,
                if (item.easesRule) c.statusOrange.copy(alpha = 0.45f) else c.accentTeal.copy(alpha = 0.45f),
                RoundedCornerShape(8.dp),
            )
            .padding(horizontal = 8.dp, vertical = 6.dp)
    } else {
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 2.dp, vertical = 2.dp)
    }
    Box(modifier = rowModifier.semantics(mergeDescendants = true) {}) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = item.label,
                    color = if (item.isModifiedFromStandard) c.textPrimary else c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = if (item.isModifiedFromStandard) FontWeight.SemiBold else FontWeight.Medium,
                    modifier = leading,
                )
            },
            trailing = {
                Text(
                    text = item.valueText,
                    color = valueColor,
                    style = AlongTheme.typography.metricValue,
                    maxLines = 1,
                    softWrap = false,
                )
            },
        )
    }
}

// endregion

// region 2. Government & Multi-Region Contracts Board

@Composable
internal fun ContractsBoardSection(
    model: ContractsBoardModel,
    modifier: Modifier = Modifier,
    onAcceptContract: ((Long) -> Unit)? = null,
    onDeclineContract: ((Long) -> Unit)? = null,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val actionableActive = model.claimable + model.active

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = model.sectionTitle,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.semantics { heading() },
        )

        // Totals header card
        ContractsFreightCardFrame {
            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.semantics(mergeDescendants = true) {},
            ) {
                AlongAdaptiveRow(
                    stacked = policy.stackTrailingContent,
                    leading = { leading ->
                        Text(
                            text = model.handText,
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle,
                            modifier = leading,
                        )
                    },
                    trailing = {
                        if (!model.hasRoom) {
                            AlongStatusBadge(
                                text = model.activeGroupTitle,
                                tone = StatusTone.WARNING,
                            )
                        }
                    },
                )
                Text(
                    text = model.totalsText,
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
                model.punctualityText?.let { punctuality ->
                    Text(
                        text = punctuality,
                        color = c.statusGreen,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
            }

            if (model.offers.isEmpty()) {
                Text(
                    text = model.emptyOffersText,
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            } else {
                GroupSubheading(model.offersGroupTitle)
                for (card in model.offers) {
                    ContractCardItem(
                        card = card,
                        hasRoom = model.hasRoom,
                        capacityFullText = model.capacityFullText,
                        onAcceptContract = onAcceptContract,
                        onDeclineContract = onDeclineContract,
                    )
                }
            }

            if (actionableActive.isNotEmpty()) {
                GroupSubheading(model.activeGroupTitle)
                for (card in actionableActive) {
                    ContractCardItem(
                        card = card,
                        hasRoom = model.hasRoom,
                        capacityFullText = model.capacityFullText,
                        onAcceptContract = onAcceptContract,
                        onDeclineContract = onDeclineContract,
                    )
                }
            }

            if (model.results.isNotEmpty()) {
                GroupSubheading(model.resultsGroupTitle)
                for (card in model.results) {
                    ContractResultItem(card = card)
                }
            }

            Text(
                text = model.helpText,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

@Composable
private fun ContractCardItem(
    card: ContractCardModel,
    hasRoom: Boolean,
    capacityFullText: String,
    onAcceptContract: ((Long) -> Unit)?,
    onDeclineContract: ((Long) -> Unit)?,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val badgeTone = when (card.status) {
        ContractStatus.CLAIMABLE, ContractStatus.COMPLETED -> StatusTone.ON_TIME
        ContractStatus.ACTIVE -> if (card.warningText != null) StatusTone.WARNING else StatusTone.ON_TIME
        ContractStatus.OFFER -> StatusTone.WARNING
        ContractStatus.EXPIRED -> StatusTone.DELAY
    }
    val meterColor = when (card.status) {
        ContractStatus.CLAIMABLE, ContractStatus.COMPLETED -> c.statusGreen
        ContractStatus.EXPIRED -> c.statusRed
        else -> if (card.warningText != null) c.statusOrange else c.accentTeal
    }
    val borderColor = when (card.status) {
        ContractStatus.CLAIMABLE -> c.statusGreen
        ContractStatus.EXPIRED -> c.statusRed.copy(alpha = 0.5f)
        else -> if (card.warningText != null) c.statusOrange else c.divider
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceCard, RoundedCornerShape(10.dp))
            .border(1.dp, borderColor, RoundedCornerShape(10.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.Top,
            modifier = Modifier
                .fillMaxWidth()
                .semantics(mergeDescendants = true) {
                    contentDescription = card.accessibilityText
                },
        ) {
            ContractIconBubble(iconKind = card.iconKind, status = card.status)
            Column(
                verticalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.weight(1f),
            ) {
                AlongAdaptiveRow(
                    stacked = policy.stackTrailingContent,
                    leading = { leading ->
                        Text(
                            text = card.title,
                            color = c.textPrimary,
                            style = AlongTheme.typography.bodyCompact,
                            fontWeight = FontWeight.SemiBold,
                            modifier = leading,
                        )
                    },
                    trailing = {
                        AlongStatusBadge(text = card.statusLabel, tone = badgeTone)
                    },
                )
                Text(
                    text = card.detail,
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
                Text(
                    text = card.rewardText,
                    color = c.statusGreen,
                    style = AlongTheme.typography.chipLabel,
                )
                card.penaltyText?.let { penalty ->
                    Text(
                        text = penalty,
                        color = c.statusRed,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
                if (card.progressText != null) {
                    AlongMeterBar(
                        fraction = card.progressFraction,
                        fillColor = meterColor,
                        trackColor = c.surfaceChip,
                    )
                    Text(
                        text = card.progressText,
                        color = c.textSecondary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
                card.earnedText?.let { earned ->
                    Text(
                        text = earned,
                        color = c.textPrimary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
                card.warningText?.let { warning ->
                    ContractsNoticeStrip(
                        text = warning,
                        fg = c.statusOrange,
                        bg = c.statusOrangeBg,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    )
                }
                card.daysLeftText?.let { days ->
                    Text(
                        text = days,
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
            }
        }

        if (card.status == ContractStatus.OFFER && !hasRoom) {
            ContractsNoticeStrip(
                text = capacityFullText,
                fg = c.statusOrange,
                bg = c.statusOrangeBg,
            )
        }

        val govId = card.governmentContractId
        val acceptLabel = card.acceptActionLabel
        val declineLabel = card.declineActionLabel
        val acceptCallback = onAcceptContract
        val declineCallback = onDeclineContract
        val showAccept = acceptLabel != null && acceptCallback != null
        val showDecline = declineLabel != null && declineCallback != null
        if (govId != null && (showAccept || showDecline)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                if (acceptLabel != null && acceptCallback != null) {
                    AlongActionButton(
                        text = acceptLabel,
                        style = CtaStyle.TEAL,
                        enabled = card.canAccept,
                        modifier = Modifier
                            .weight(1f)
                            .semantics {
                                card.acceptAccessibilityLabel?.let { contentDescription = it }
                            },
                        onClick = { acceptCallback(govId) },
                    )
                }
                if (declineLabel != null && declineCallback != null) {
                    AlongActionButton(
                        text = declineLabel,
                        style = CtaStyle.SECONDARY,
                        enabled = card.canDeclineOrAbandon,
                        modifier = Modifier
                            .weight(1f)
                            .semantics {
                                card.declineAccessibilityLabel?.let { contentDescription = it }
                            },
                        onClick = { declineCallback(govId) },
                    )
                }
            }
        }
    }
}

@Composable
private fun ContractResultItem(card: ContractCardModel) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val succeeded = card.status == ContractStatus.COMPLETED
    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
        modifier = Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) {
                contentDescription = card.accessibilityText
            },
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(26.dp)
                .background(if (succeeded) c.statusGreenBg else c.surfaceChip, CircleShape)
                .border(1.dp, if (succeeded) c.statusGreen else c.divider, CircleShape),
        ) {
            AlongGlyphIcon(
                glyph = if (succeeded) AlongGlyph.Check else AlongGlyph.Close,
                tint = if (succeeded) c.statusGreen else c.textTertiary,
                size = 13.dp,
            )
        }
        Column(
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.weight(1f),
        ) {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leading ->
                    Text(
                        text = card.title,
                        color = c.textPrimary,
                        style = AlongTheme.typography.bodyCompact,
                        fontWeight = FontWeight.SemiBold,
                        modifier = leading,
                    )
                },
                trailing = {
                    AlongStatusBadge(
                        text = card.statusLabel,
                        tone = if (succeeded) StatusTone.ON_TIME else StatusTone.DELAY,
                    )
                },
            )
            Text(
                text = card.resultText ?: card.detail,
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

@Composable
private fun ContractIconBubble(
    iconKind: ContractIconKind,
    status: ContractStatus,
) {
    val c = AlongTheme.colors
    val glyph = when (iconKind) {
        ContractIconKind.RURAL_BRANCH -> AlongGlyph.Train
        ContractIconKind.AIRPORT_LINK -> AlongGlyph.Lines
        ContractIconKind.LOW_EMISSION -> AlongGlyph.Spark
        ContractIconKind.REGIONAL_FREIGHT -> AlongGlyph.Fleet
        ContractIconKind.BORDER_PORTAL -> AlongGlyph.MapPin
    }
    val (bg, tint, border) = when (status) {
        ContractStatus.CLAIMABLE, ContractStatus.COMPLETED ->
            Triple(c.statusGreenBg, c.statusGreen, c.statusGreen)
        ContractStatus.ACTIVE ->
            Triple(c.surfaceChip, c.accentTeal, c.accentTeal)
        ContractStatus.OFFER ->
            Triple(c.surfaceChip, c.accentGoldText, c.divider)
        ContractStatus.EXPIRED ->
            Triple(c.statusRedBg, c.statusRed, c.statusRed)
    }
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(28.dp)
            .background(bg, CircleShape)
            .border(1.dp, border, CircleShape),
    ) {
        AlongGlyphIcon(glyph = glyph, tint = tint, size = 14.dp)
    }
}

// endregion

// region 3. Freight Express, Industry Chains & Tonnage Advice

@Composable
internal fun FreightExpressSummarySection(
    model: FreightExpressCardModel,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = model.sectionTitle,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.semantics { heading() },
        )

        ContractsFreightCardFrame {
            if (model.isEmpty) {
                model.emptyStateText?.let { empty ->
                    Text(
                        text = empty,
                        color = c.textSecondary,
                        style = AlongTheme.typography.bodyCompact,
                    )
                }
                Text(
                    text = model.expressHelpText,
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            } else {
                // Header & revenue summary
                Column(
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.semantics(mergeDescendants = true) {
                        contentDescription = model.accessibilityText
                    },
                ) {
                    AlongAdaptiveRow(
                        stacked = policy.stackTrailingContent,
                        leading = { leading ->
                            Text(
                                text = model.expressSectionLabel,
                                color = c.textPrimary,
                                style = AlongTheme.typography.cardTitle,
                                modifier = leading,
                            )
                        },
                        trailing = {
                            if (model.activeExpressYardCount > 0) {
                                AlongStatusBadge(
                                    text = "${model.activeExpressYardCount}/${model.totalYardCount}",
                                    tone = StatusTone.ON_TIME,
                                )
                            }
                        },
                    )
                    model.totalsSummaryText?.let { summary ->
                        Text(
                            text = summary,
                            color = c.textSecondary,
                            style = AlongTheme.typography.bodyCompact,
                        )
                    }
                    KeyValueMetricRow(
                        label = model.freightRevenueLabel,
                        value = model.formattedFreightRevenue,
                        valueColor = c.statusGreen,
                    )
                    model.formattedExportRevenue?.let { exportRev ->
                        KeyValueMetricRow(
                            label = model.exportRevenueLabel,
                            value = exportRev,
                            valueColor = c.statusGreen,
                        )
                    }
                    model.formattedStorageRent?.let { rent ->
                        KeyValueMetricRow(
                            label = model.storageRentLabel,
                            value = rent,
                            valueColor = c.statusOrange,
                        )
                    }
                }

                // Active yards
                if (model.yards.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (yard in model.yards) {
                            FreightYardItem(yard = yard)
                        }
                    }
                }

                // Active freight lines
                if (model.lines.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (line in model.lines) {
                            FreightLineItem(line = line, expressBadge = model.expressSectionLabel)
                        }
                    }
                }

                // Industry freight chains
                if (model.industryChains.isNotEmpty()) {
                    model.campaignRankTitle?.let { rank ->
                        AlongAdaptiveRow(
                            stacked = policy.stackTrailingContent,
                            leading = { leading ->
                                Text(
                                    text = rank,
                                    color = c.accentGoldText,
                                    style = AlongTheme.typography.chipLabel,
                                    modifier = leading,
                                )
                            },
                            trailing = {
                                if (model.campaignTotalChapters > 0) {
                                    Text(
                                        text = "${model.campaignCompletedChapters}/${model.campaignTotalChapters}",
                                        color = c.textSecondary,
                                        style = AlongTheme.typography.chipLabel,
                                    )
                                }
                            },
                        )
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (chain in model.industryChains) {
                            IndustryChainItem(chain = chain)
                        }
                    }
                }

                // Tonnage & siding advice cards
                if (model.consistAdvices.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (advice in model.consistAdvices) {
                            FreightConsistAdviceItem(advice = advice)
                        }
                    }
                }

                Text(
                    text = model.expressHelpText,
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        }
    }
}

@Composable
private fun FreightYardItem(yard: FreightExpressYardRowModel) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val meterColor = when {
        yard.occupancyFraction >= 0.9f -> c.statusRed
        yard.occupancyFraction >= 0.75f -> c.statusOrange
        else -> c.accentTeal
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceCard, RoundedCornerShape(10.dp))
            .border(
                1.dp,
                if (yard.isExpress) c.accentTeal.copy(alpha = 0.55f) else c.divider,
                RoundedCornerShape(10.dp),
            )
            .padding(10.dp)
            .semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = yard.stationName,
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                AlongStatusBadge(
                    text = yard.expressBadgeLabel ?: yard.productLabel,
                    tone = if (yard.isExpress) StatusTone.ON_TIME else StatusTone.WARNING,
                )
            },
        )
        AlongMeterBar(
            fraction = yard.occupancyFraction,
            fillColor = meterColor,
            trackColor = c.surfaceChip,
        )
        Text(
            text = yard.waitingText,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
        )
        Text(
            text = yard.dailySupplyText,
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
}

@Composable
private fun FreightLineItem(
    line: FreightExpressLineRowModel,
    expressBadge: String,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceCard, RoundedCornerShape(10.dp))
            .border(1.dp, c.divider, RoundedCornerShape(10.dp))
            .padding(10.dp)
            .semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = line.lineName,
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                if (line.carriesExpress) {
                    AlongStatusBadge(text = expressBadge, tone = StatusTone.ON_TIME)
                }
            },
        )
        AlongMeterBar(
            fraction = line.loadFraction,
            fillColor = c.accentTeal,
            trackColor = c.surfaceChip,
        )
        Text(
            text = line.carryingText,
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
        )
    }
}

@Composable
private fun IndustryChainItem(chain: IndustryChainRowModel) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val tone = when {
        chain.criticalAlertCount > 0 -> StatusTone.DELAY
        chain.warningAlertCount > 0 || !chain.isChainUnbroken -> StatusTone.WARNING
        else -> StatusTone.ON_TIME
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceCard, RoundedCornerShape(10.dp))
            .border(1.dp, c.divider, RoundedCornerShape(10.dp))
            .padding(10.dp)
            .semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = chain.title,
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                AlongStatusBadge(text = chain.bonusText, tone = tone)
            },
        )
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = "${chain.formattedOutputTons} / ${chain.formattedDeliveredTons}",
                    color = c.textSecondary,
                    style = AlongTheme.typography.chipLabel,
                    modifier = leading,
                )
            },
            trailing = {
                Text(
                    text = chain.formattedCredits,
                    color = c.statusGreen,
                    style = AlongTheme.typography.chipLabel,
                )
            },
        )
    }
}

@Composable
private fun FreightConsistAdviceItem(advice: FreightConsistAdviceModel) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val tone = when {
        !advice.isAvailable -> StatusTone.WARNING
        advice.needsAction || advice.sidingWarning -> StatusTone.WARNING
        else -> StatusTone.ON_TIME
    }
    val border = if (advice.needsAction || advice.sidingWarning) c.statusOrange else c.divider

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceCard, RoundedCornerShape(10.dp))
            .border(1.dp, border, RoundedCornerShape(10.dp))
            .padding(10.dp)
            .semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            leading = { leading ->
                Text(
                    text = advice.lineName.ifBlank { advice.title },
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                    fontWeight = FontWeight.SemiBold,
                    modifier = leading,
                )
            },
            trailing = {
                AlongStatusBadge(text = advice.tractionText, tone = tone)
            },
        )
        advice.tonnageText?.let { tonnage ->
            Text(
                text = tonnage,
                color = c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
        }
        advice.summaryText?.let { summary ->
            Text(
                text = summary,
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
        advice.shuntingText?.let { shunting ->
            Text(
                text = shunting,
                color = if (advice.sidingWarning) c.statusOrange else c.statusGreen,
                style = AlongTheme.typography.chipLabel,
            )
        }
        advice.sidingDetailsText?.let { details ->
            Text(
                text = details,
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
        advice.noteText?.let { note ->
            Text(
                text = note,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

// endregion

// region Shared card chrome

@Composable
private fun GroupSubheading(title: String) {
    val c = AlongTheme.colors
    Text(
        text = title,
        color = c.textSecondary,
        style = AlongTheme.typography.chipLabel,
        modifier = Modifier.semantics { heading() },
    )
}

@Composable
private fun KeyValueMetricRow(
    label: String,
    value: String,
    valueColor: Color,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        leading = { leading ->
            Text(
                text = label,
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
                modifier = leading,
            )
        },
        trailing = {
            Text(
                text = value,
                color = valueColor,
                style = AlongTheme.typography.metricValue,
                maxLines = 1,
                softWrap = false,
            )
        },
    )
}

@Composable
private fun ContractsNoticeStrip(
    text: String,
    fg: Color,
    bg: Color,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(8.dp)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .background(bg, shape)
            .border(1.dp, fg.copy(alpha = 0.35f), shape)
            .padding(horizontal = 10.dp, vertical = 8.dp),
    ) {
        Text(
            text = text,
            color = fg,
            style = AlongTheme.typography.bodyCompact,
        )
    }
}

@Composable
private fun ContractsFreightCardFrame(
    borderColor: Color = AlongTheme.colors.divider,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, borderColor, RoundedCornerShape(12.dp))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        content = content,
    )
}

// endregion
