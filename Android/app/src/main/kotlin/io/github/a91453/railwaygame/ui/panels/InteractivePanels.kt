package io.github.a91453.railwaygame.ui.panels

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.net.toUri
import androidx.core.os.ConfigurationCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.ApronAirRoute
import io.github.a91453.railwaygame.ApronAirport
import io.github.a91453.railwaygame.BuildCatalogFilter
import io.github.a91453.railwaygame.BuyableLineSummary
import io.github.a91453.railwaygame.CLAY_OVERVIEW_DEFAULT
import io.github.a91453.railwaygame.FESTIVE_DECORATIONS_DEFAULT
import io.github.a91453.railwaygame.DeviceMemoryTier
import io.github.a91453.railwaygame.ContractsFreightFeedback
import io.github.a91453.railwaygame.FeedbackKind
import io.github.a91453.railwaygame.FeedbackTone
import io.github.a91453.railwaygame.GlobalCleanupSummary
import io.github.a91453.railwaygame.GuardSnapshot
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.InteractiveActionFeedback
import io.github.a91453.railwaygame.LaunchRegions
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.StationCommerceLevel
import io.github.a91453.railwaygame.nameInSentence
import io.github.a91453.railwaygame.OverseasCatalogLines
import io.github.a91453.railwaygame.PackDownloadErrorKind
import io.github.a91453.railwaygame.PlayRegionalAssetPack
import io.github.a91453.railwaygame.RegionDownloadUiState
import io.github.a91453.railwaygame.RegionDownloads
import io.github.a91453.railwaygame.RegionPickStatus
import io.github.a91453.railwaygame.RegionPickerState
import io.github.a91453.railwaygame.LineDispatchState
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.MapPackDownloadControls
import io.github.a91453.railwaygame.MapPackLayer
import io.github.a91453.railwaygame.MapPackStorageSnapshot
import io.github.a91453.railwaygame.PackConfirmationReason
import io.github.a91453.railwaygame.RegionRemovalUiState
import io.github.a91453.railwaygame.CombinedMapPackStorageReport
import io.github.a91453.railwaygame.CombinedRegionStorageRow
import io.github.a91453.railwaygame.LaunchStorageRegion
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.RegionalM3daPack
import io.github.a91453.railwaygame.RegionalPackStatus
import io.github.a91453.railwaygame.Map3DTrafficDensity
import io.github.a91453.railwaygame.RenderTier3D
import io.github.a91453.railwaygame.SaveHealthGrade
import io.github.a91453.railwaygame.SaveHealthIssueKind
import io.github.a91453.railwaygame.SaveHealthReport
import io.github.a91453.railwaygame.SaveSlotSummary
import io.github.a91453.railwaygame.StorageSpaceTier
import io.github.a91453.railwaygame.ThemePreference
import io.github.a91453.railwaygame.TrainLiveryChoice
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.canAddTrainToLine
import io.github.a91453.railwaygame.canPurchaseCatalogLine
import io.github.a91453.railwaygame.canRemoveTrainFromLine
import io.github.a91453.railwaygame.filterCatalogLines
import io.github.a91453.railwaygame.formatCompactMoney
import io.github.a91453.railwaygame.formatSaveTimestamp
import io.github.a91453.railwaygame.formatStorageBytes
import io.github.a91453.railwaygame.formatTrackLengthKm
import io.github.a91453.railwaygame.messageRes
import io.github.a91453.railwaygame.sortSaveSlots
import io.github.a91453.railwaygame.stepHeadwayMinutes
import io.github.a91453.railwaygame.actionLabelMaxLines
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongLineBadge
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.AlongTouchTargetBox
import io.github.a91453.railwaygame.ui.components.AlongUnderlineTabs
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.alongPointerHover
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.SlateCockpitDarkColors
import io.github.a91453.railwaygame.ui.theme.tagInk
import kotlinx.coroutines.flow.StateFlow
import java.net.URLEncoder
import java.util.Locale

private val BUILD_FEEDBACK_KINDS = setOf(
    FeedbackKind.LINE_BUILT,
    FeedbackKind.LINE_ALREADY_OWNED,
    FeedbackKind.LINE_INSUFFICIENT_FUNDS,
    FeedbackKind.LINE_BUILD_FAILED,
)

private val DISPATCH_FEEDBACK_KINDS = setOf(
    FeedbackKind.DISPATCH_RESUMED,
    FeedbackKind.DISPATCH_SUSPENDED,
    FeedbackKind.DISPATCH_TRAIN_ADDED,
    FeedbackKind.DISPATCH_TRAIN_REMOVED,
    FeedbackKind.DISPATCH_HEADWAY_UPDATED,
    FeedbackKind.DISPATCH_INSUFFICIENT_FUNDS,
    FeedbackKind.DISPATCH_FAILED,
)

internal val COMMERCE_FEEDBACK_KINDS = setOf(
    FeedbackKind.COMMERCE_BUILT,
    FeedbackKind.COMMERCE_DEMOLISHED,
    FeedbackKind.COMMERCE_INSUFFICIENT_FUNDS,
    FeedbackKind.COMMERCE_MAXED_OUT,
    FeedbackKind.COMMERCE_NONE,
    FeedbackKind.COMMERCE_FAILED,
)

/** Decision 2515. */
internal val EXPANSION_FEEDBACK_KINDS = setOf(
    FeedbackKind.EXPANSION_BUILT,
    FeedbackKind.EXPANSION_INSUFFICIENT_FUNDS,
    FeedbackKind.EXPANSION_MAXED_OUT,
    FeedbackKind.EXPANSION_TOO_QUIET,
    FeedbackKind.EXPANSION_NOT_FULL,
    FeedbackKind.EXPANSION_FAILED,
)

/** Decision 2527: each card of the money rules, contracts, yards and freight lines says its own. */
internal val WORLD_RULES_FEEDBACK_KINDS = setOf(
    FeedbackKind.WORLD_RULES_CHANGED,
    FeedbackKind.WORLD_RULES_FIXED,
    FeedbackKind.ECONOMY_DEPTH_ON,
    FeedbackKind.ECONOMY_DEPTH_OFF,
    FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT,
    FeedbackKind.WORLD_CHANGE_FAILED,
)

internal val CONTRACTS_FEEDBACK_KINDS = setOf(
    FeedbackKind.CONTRACT_ACCEPTED,
    FeedbackKind.CONTRACT_GIVEN_UP,
    FeedbackKind.CONTRACT_TURNED_DOWN,
    FeedbackKind.CONTRACTS_FULL,
    FeedbackKind.WORLD_CHANGE_FAILED,
)

internal val FREIGHT_YARD_FEEDBACK_KINDS = setOf(
    FeedbackKind.FREIGHT_YARD_BUILT,
    FeedbackKind.FREIGHT_YARD_REMOVED,
    FeedbackKind.FREIGHT_YARD_EXPRESS_ON,
    FeedbackKind.FREIGHT_YARD_EXPRESS_OFF,
    FeedbackKind.FREIGHT_YARD_SENDS_GOODS,
    FeedbackKind.FREIGHT_YARD_SENDS_MATERIALS,
    FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS,
    FeedbackKind.WORLD_CHANGE_FAILED,
)

internal val LINE_FREIGHT_FEEDBACK_KINDS = setOf(
    FeedbackKind.LINE_FREIGHT_ON,
    FeedbackKind.LINE_FREIGHT_OFF,
    FeedbackKind.LINE_FREIGHT_HAS_TRAINS,
    FeedbackKind.WORLD_CHANGE_FAILED,
)

internal val FINANCE_FEEDBACK_KINDS = setOf(
    FeedbackKind.FINANCE_FARES_FLAT_UPDATED,
    FeedbackKind.FINANCE_FARES_DISTANCE_UPDATED,
    FeedbackKind.FINANCE_DAY_PASS_ENABLED,
    FeedbackKind.FINANCE_DAY_PASS_DISABLED,
    FeedbackKind.FINANCE_LOAN_BORROWED,
    FeedbackKind.FINANCE_LOAN_REPAID,
    FeedbackKind.FINANCE_TERM_LOAN_SIGNED,
    FeedbackKind.FINANCE_TERM_LOAN_REPAID,
    FeedbackKind.FINANCE_QUOTE_STALE,
    FeedbackKind.FINANCE_INSUFFICIENT_FUNDS,
    FeedbackKind.FINANCE_LOAN_ALREADY_SETTLED,
    FeedbackKind.FINANCE_INVALID_AMOUNT,
    FeedbackKind.FINANCE_NEEDS_MANAGEMENT,
    FeedbackKind.FINANCE_UNLIMITED_FUNDS,
    FeedbackKind.FINANCE_ACTION_FAILED,
)

private val SAVE_FEEDBACK_KINDS = setOf(
    FeedbackKind.SAVE_CREATED,
    FeedbackKind.SAVE_LOADED,
    FeedbackKind.SAVE_LOADED_PAUSED_LINES_LOST,
    FeedbackKind.SAVE_DELETED,
    FeedbackKind.SAVE_FAILED,
    FeedbackKind.NEW_GAME_STARTED,
)

@Composable
private fun rememberPanelLocale(): Locale {
    val configuration = LocalConfiguration.current
    return ConfigurationCompat.getLocales(configuration).get(0) ?: Locale.ROOT
}

@Composable
private fun localizedCatalogLineName(line: BuyableLineSummary): String = when (line.key) {
    "tymc:A" -> stringResource(R.string.catalog_line_tymc_a)
    "trtc:BL" -> stringResource(R.string.catalog_line_trtc_bl)
    "trtc:R" -> stringResource(R.string.catalog_line_trtc_r)
    "trtc:G" -> stringResource(R.string.catalog_line_trtc_g)
    "trtc:BR" -> stringResource(R.string.catalog_line_trtc_br)
    "trtc:Y" -> stringResource(R.string.catalog_line_trtc_y)
    "ntdlrt:V" -> stringResource(R.string.catalog_line_ntdlrt_v)
    "ntalrt:K" -> stringResource(R.string.catalog_line_ntalrt_k)
    "sanying:LB" -> stringResource(R.string.catalog_line_sanying_lb)
    else -> OverseasCatalogLines.name(line.key, OperationalAdvisorLanguage.of(rememberPanelLocale().language)) ?: line.defaultName
}

@Composable
private fun formatFeedbackMessage(feedback: InteractiveActionFeedback, locale: Locale): String = when (feedback.kind) {
    FeedbackKind.LINE_BUILT -> stringResource(
        R.string.feedback_line_built_fmt,
        feedback.subject,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.LINE_ALREADY_OWNED -> stringResource(R.string.feedback_line_already_owned_fmt, feedback.subject)
    FeedbackKind.LINE_INSUFFICIENT_FUNDS -> stringResource(R.string.feedback_line_insufficient_fmt, feedback.subject)
    FeedbackKind.LINE_BUILD_FAILED -> stringResource(R.string.feedback_line_build_failed_fmt, feedback.subject)
    FeedbackKind.DISPATCH_RESUMED -> stringResource(R.string.feedback_dispatch_resumed_fmt, feedback.subject)
    FeedbackKind.DISPATCH_SUSPENDED -> stringResource(R.string.feedback_dispatch_suspended_fmt, feedback.subject)
    FeedbackKind.DISPATCH_TRAIN_ADDED -> stringResource(
        R.string.feedback_train_added_fmt,
        feedback.subject,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.DISPATCH_TRAIN_REMOVED -> stringResource(
        R.string.feedback_train_removed_fmt,
        feedback.subject,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.DISPATCH_HEADWAY_UPDATED -> stringResource(
        R.string.feedback_headway_updated_fmt,
        feedback.subject,
        feedback.numericValue,
    )
    FeedbackKind.DISPATCH_INSUFFICIENT_FUNDS -> stringResource(R.string.feedback_dispatch_insufficient_fmt, feedback.subject)
    FeedbackKind.DISPATCH_FAILED -> stringResource(R.string.feedback_dispatch_failed_fmt, feedback.subject)
    // The price as the button wrote it, not shortened.
    FeedbackKind.COMMERCE_BUILT -> stringResource(
        R.string.feedback_commerce_built_fmt,
        feedback.subject,
        StationCommerceLevel.fromRawValue(feedback.numericValue)?.nameInSentence(OperationalAdvisorLanguage.of(locale.language)).orEmpty(),
        AdvisorText.moneyText(feedback.amountCents),
    )
    FeedbackKind.COMMERCE_DEMOLISHED -> stringResource(R.string.feedback_commerce_demolished_fmt, feedback.subject)
    FeedbackKind.COMMERCE_INSUFFICIENT_FUNDS -> stringResource(R.string.feedback_commerce_insufficient_fmt, feedback.subject)
    FeedbackKind.COMMERCE_MAXED_OUT -> stringResource(R.string.feedback_commerce_maxed_out)
    FeedbackKind.COMMERCE_NONE -> stringResource(R.string.feedback_commerce_none)
    FeedbackKind.COMMERCE_FAILED -> stringResource(R.string.feedback_commerce_failed_fmt, feedback.subject)
    FeedbackKind.EXPANSION_BUILT -> stringResource(
        R.string.feedback_expansion_built_fmt,
        feedback.subject,
        AdvisorText.grouped(feedback.numericValue),
        AdvisorText.moneyText(feedback.amountCents),
    )
    FeedbackKind.EXPANSION_INSUFFICIENT_FUNDS -> stringResource(R.string.feedback_expansion_insufficient_fmt, feedback.subject)
    FeedbackKind.EXPANSION_MAXED_OUT -> stringResource(R.string.feedback_expansion_maxed_out)
    FeedbackKind.EXPANSION_TOO_QUIET -> stringResource(
        R.string.feedback_expansion_too_quiet_fmt,
        AdvisorText.grouped(feedback.numericValue),
    )
    FeedbackKind.EXPANSION_NOT_FULL -> stringResource(R.string.feedback_expansion_not_full)
    FeedbackKind.EXPANSION_FAILED -> stringResource(R.string.feedback_expansion_failed_fmt, feedback.subject)
    FeedbackKind.WORLD_RULES_CHANGED,
    FeedbackKind.WORLD_RULES_FIXED,
    FeedbackKind.ECONOMY_DEPTH_ON,
    FeedbackKind.ECONOMY_DEPTH_OFF,
    FeedbackKind.ECONOMY_DEPTH_NEEDS_MANAGEMENT,
    FeedbackKind.CONTRACT_ACCEPTED,
    FeedbackKind.CONTRACT_GIVEN_UP,
    FeedbackKind.CONTRACT_TURNED_DOWN,
    FeedbackKind.CONTRACTS_FULL,
    FeedbackKind.FREIGHT_YARD_BUILT,
    FeedbackKind.FREIGHT_YARD_REMOVED,
    FeedbackKind.FREIGHT_YARD_EXPRESS_ON,
    FeedbackKind.FREIGHT_YARD_EXPRESS_OFF,
    FeedbackKind.FREIGHT_YARD_SENDS_GOODS,
    FeedbackKind.FREIGHT_YARD_SENDS_MATERIALS,
    FeedbackKind.LINE_FREIGHT_ON,
    FeedbackKind.LINE_FREIGHT_OFF,
    FeedbackKind.LINE_FREIGHT_HAS_TRAINS,
    -> ContractsFreightFeedback.text(feedback, contractsFreightLanguageFor(locale)).orEmpty()
    FeedbackKind.FREIGHT_YARD_INSUFFICIENT_FUNDS -> stringResource(R.string.station_commerce_short_of_money)
    FeedbackKind.WORLD_CHANGE_FAILED -> stringResource(R.string.finance_feedback_failed)
    FeedbackKind.SAVE_CREATED -> stringResource(R.string.feedback_save_created_fmt, feedback.subject)
    FeedbackKind.SAVE_LOADED -> stringResource(R.string.feedback_save_loaded_fmt, feedback.subject)
    FeedbackKind.SAVE_LOADED_PAUSED_LINES_LOST -> stringResource(
        R.string.feedback_save_loaded_paused_lines_fmt,
        feedback.subject,
    )
    FeedbackKind.SAVE_DELETED -> stringResource(R.string.feedback_save_deleted_fmt, feedback.subject)
    FeedbackKind.SAVE_FAILED -> stringResource(R.string.feedback_save_failed_fmt, feedback.subject)
    FeedbackKind.NEW_GAME_STARTED -> stringResource(R.string.feedback_new_game_started_fmt, feedback.subject)
    FeedbackKind.FINANCE_FARES_FLAT_UPDATED -> stringResource(
        R.string.finance_feedback_flat_fare_fmt,
        AdvisorText.centsText(feedback.amountCents),
    )
    FeedbackKind.FINANCE_FARES_DISTANCE_UPDATED -> stringResource(
        R.string.finance_feedback_distance_fare_fmt,
        AdvisorText.centsText(feedback.amountCents),
    )
    FeedbackKind.FINANCE_DAY_PASS_ENABLED -> stringResource(
        R.string.finance_feedback_day_pass_on_fmt,
        AdvisorText.centsText(feedback.amountCents),
    )
    FeedbackKind.FINANCE_DAY_PASS_DISABLED -> stringResource(R.string.finance_feedback_day_pass_off)
    FeedbackKind.FINANCE_LOAN_BORROWED -> stringResource(
        R.string.finance_feedback_loan_borrowed_fmt,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.FINANCE_LOAN_REPAID -> stringResource(
        R.string.finance_feedback_loan_repaid_fmt,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.FINANCE_TERM_LOAN_SIGNED -> {
        val years = feedback.numericValue.coerceAtLeast(1)
        val yearsText = pluralStringResource(R.plurals.finance_term_years_fmt, years, years)
        stringResource(
            R.string.finance_feedback_term_signed_fmt,
            formatCompactMoney(feedback.amountCents, locale),
            yearsText,
        )
    }
    FeedbackKind.FINANCE_TERM_LOAN_REPAID -> stringResource(
        R.string.finance_feedback_term_repaid_fmt,
        formatCompactMoney(feedback.amountCents, locale),
    )
    FeedbackKind.FINANCE_QUOTE_STALE -> stringResource(R.string.finance_feedback_quote_stale)
    FeedbackKind.FINANCE_INSUFFICIENT_FUNDS -> stringResource(R.string.finance_feedback_insufficient_funds)
    FeedbackKind.FINANCE_LOAN_ALREADY_SETTLED -> stringResource(R.string.finance_feedback_loan_settled)
    FeedbackKind.FINANCE_INVALID_AMOUNT -> stringResource(R.string.finance_feedback_invalid_amount)
    FeedbackKind.FINANCE_NEEDS_MANAGEMENT -> stringResource(R.string.finance_feedback_needs_management)
    FeedbackKind.FINANCE_UNLIMITED_FUNDS -> stringResource(R.string.finance_feedback_unlimited_funds)
    FeedbackKind.FINANCE_ACTION_FAILED -> stringResource(R.string.finance_feedback_failed)
}

@Composable
internal fun ActionFeedbackBanner(
    feedback: InteractiveActionFeedback?,
    allowedKinds: Set<FeedbackKind>,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val active = feedback?.takeIf { it.kind in allowedKinds } ?: return
    val c = AlongTheme.colors
    val locale = rememberPanelLocale()
    val policy = rememberPanelLayoutPolicy()
    val closeLabel = stringResource(R.string.action_close)
    val (fg, bg) = when (active.tone) {
        FeedbackTone.SUCCESS -> c.statusGreen to c.statusGreenBg
        FeedbackTone.WARNING -> c.statusOrange to c.statusOrangeBg
        FeedbackTone.ERROR -> c.statusRed to c.statusRedBg
    }
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        color = bg,
        border = BorderStroke(1.dp, fg.copy(alpha = 0.45f)),
    ) {
        Row(
            // The 48 dp dismiss target supplies the row's height, so no vertical padding.
            modifier = Modifier.padding(start = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = formatFeedbackMessage(active, locale),
                color = fg,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.SemiBold),
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).padding(vertical = 7.dp).padding(end = 2.dp),
            )
            // Decision 1406: 22 dp glyph inside a 48 dp touch target.
            AlongTouchTargetBox(
                onClick = onDismiss,
                modifier = Modifier.semantics { contentDescription = closeLabel },
            ) {
                Box(
                    modifier = Modifier
                        .size(22.dp)
                        .clip(CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    AlongGlyphIcon(glyph = AlongGlyph.Close, tint = fg, size = 11.dp)
                }
            }
        }
    }
}

/**
 * Interactive Build / Expand Network panel (Decision 1253): lists real Taipei–Taoyuan
 * corridors from `GameCoreC`, shows treasury & daily net banner, filter chips, and
 * gold primary CTAs that construct track, stations, and live trains atomically.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BuildPanelLeaf(
    economyFlow: StateFlow<WorldEconomySummary?>,
    buyableLinesFlow: StateFlow<List<BuyableLineSummary>>,
    linesFlow: StateFlow<List<LineSummary>>,
    feedbackFlow: StateFlow<InteractiveActionFeedback?>,
    onBuyLine: (line: BuyableLineSummary, displayName: String) -> Unit,
    onOpenOwnedLine: (Int) -> Unit,
    onDismissFeedback: () -> Unit,
    onClose: () -> Unit,
    // Decision 1731: the blueprint and apron cards under the catalogue; the
    // world's airports and air routes when a caller has them (none yet).
    showSpecialAdvisors: Boolean = true,
    specialAdvisorAirports: List<ApronAirport> = emptyList(),
    specialAdvisorAirRoutes: List<ApronAirRoute> = emptyList(),
    specialAdvisorStandCounts: Map<String, Int> = emptyMap(),
) {
    val economy by economyFlow.collectAsStateWithLifecycle()
    val everyLine by buyableLinesFlow.collectAsStateWithLifecycle()
    // Decision 2291: a real line for sale stands here instead of the plainer one of the same name.
    val realLines = LocalRealLineSales.current?.state?.collectAsStateWithLifecycle()?.value
    val catalog = remember(everyLine, realLines) { realLines?.listed(everyLine) ?: everyLine }
    val realLinesOnSale = realLines != null && (realLines.preparing || realLines.forSale(everyLine).isNotEmpty())
    val activeLines by linesFlow.collectAsStateWithLifecycle()
    val feedback by feedbackFlow.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    val locale = rememberPanelLocale()
    val policy = rememberPanelLayoutPolicy()
    var filter by remember { mutableStateOf(BuildCatalogFilter.ALL) }

    val filtered = remember(catalog, filter) { filterCatalogLines(catalog, filter) }
    val ownedCount = remember(catalog) { catalog.count { it.isOwned } }
    val availableCount = catalog.size - ownedCount
    val balanceCents = economy?.balanceCents ?: 0L
    val unlimitedFunds = economy?.unlimitedFunds == true

    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Build,
            title = stringResource(R.string.panel_build_title),
            subtitle = stringResource(R.string.panel_build_subtitle),
            onClose = onClose,
        )

        // Treasury + Net Cashflow banner
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(10.dp),
            color = c.surfaceInset,
            border = BorderStroke(1.dp, c.divider),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val cashStr = if (unlimitedFunds) {
                    stringResource(R.string.finance_unlimited_funds)
                } else {
                    formatCompactMoney(balanceCents, locale)
                }
                val netStr = formatCompactMoney(economy?.todayNetCents ?: 0L, locale, signed = true)
                Text(
                    text = stringResource(R.string.build_cash_banner_fmt, cashStr, netStr),
                    color = if (unlimitedFunds || balanceCents >= 0L) c.statusGreen else c.statusRed,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f).padding(end = 8.dp),
                )
                Text(
                    text = "$ownedCount/${catalog.size}",
                    color = c.accentTeal,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                    softWrap = false,
                )
            }
        }

        ActionFeedbackBanner(
            feedback = feedback,
            allowedKinds = BUILD_FEEDBACK_KINDS,
            onDismiss = onDismissFeedback,
        )

        // Filter chips wrap onto another line in narrow cards and at large font
        // scales instead of hiding off the edge (decision 1406).
        FlowRow(
            modifier = Modifier
                .fillMaxWidth()
                .selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            InteractiveFilterChip(
                label = "${stringResource(R.string.build_filter_all)} (${catalog.size})",
                selected = filter == BuildCatalogFilter.ALL,
                onClick = { filter = BuildCatalogFilter.ALL },
            )
            InteractiveFilterChip(
                label = "${stringResource(R.string.build_filter_available)} ($availableCount)",
                selected = filter == BuildCatalogFilter.AVAILABLE,
                onClick = { filter = BuildCatalogFilter.AVAILABLE },
            )
            InteractiveFilterChip(
                label = "${stringResource(R.string.build_filter_owned)} ($ownedCount)",
                selected = filter == BuildCatalogFilter.OWNED,
                onClick = { filter = BuildCatalogFilter.OWNED },
            )
        }

        RealLineSalesSection(everyLine)

        if (filtered.isEmpty() && realLinesOnSale && filter != BuildCatalogFilter.OWNED) {
            // The real lines above are all there is to buy: nothing is missing.
        } else if (filtered.isEmpty()) {
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(10.dp),
                color = c.surfaceInset,
                border = BorderStroke(1.dp, c.divider),
            ) {
                Text(
                    text = stringResource(R.string.build_empty_state),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    modifier = Modifier.padding(10.dp),
                )
            }
        } else Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
            filtered.forEach { item ->
                val accent = if (item.colorRgb >= 0) Color(0xFF000000L or item.colorRgb.toLong()) else c.accentTeal
                val displayName = localizedCatalogLineName(item)
                val affordable = canPurchaseCatalogLine(item, balanceCents, unlimitedFunds)
                val costFormatted = formatCompactMoney(item.costCents, locale)
                val matchingLineIndex = remember(activeLines, item.code, item.defaultName) {
                    // By its code first (decision 2241): 西九州新幹線 holds 九州新幹線's name too.
                    val line = activeLines.firstOrNull { it.code.equals(item.code, ignoreCase = true) }
                        ?: activeLines.firstOrNull { it.name.contains(item.defaultName, ignoreCase = true) }
                    line?.index
                }

                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(12.dp),
                    color = c.surfaceInset,
                    border = BorderStroke(1.dp, if (item.isOwned) accent.copy(alpha = 0.50f) else c.divider),
                ) {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(7.dp),
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Row(
                                modifier = Modifier.weight(1f).padding(end = 6.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                AlongLineBadge(code = item.code, color = accent)
                                Text(
                                    text = displayName,
                                    color = c.textPrimary,
                                    style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                                    maxLines = policy.titleMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            if (item.isOwned) {
                                AlongStatusBadge(
                                    text = stringResource(R.string.build_owned_badge),
                                    tone = StatusTone.ON_TIME,
                                )
                            }
                        }

                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            if (!OverseasCatalogLines.isMainLine(item.key)) {
                                CompactTagPill(
                                    text = stringResource(
                                        if (item.isLightRail) R.string.build_tag_light_rail else R.string.build_tag_metro,
                                    ),
                                    color = accent,
                                )
                            }
                            if (item.isElevated) {
                                CompactTagPill(
                                    text = stringResource(R.string.build_tag_elevated),
                                    color = c.accentTeal,
                                )
                            }
                            if (item.isUnderground) {
                                CompactTagPill(
                                    text = stringResource(R.string.build_tag_underground),
                                    color = c.textSecondary,
                                )
                            }
                        }

                        Text(
                            text = stringResource(
                                R.string.build_specs_fmt,
                                item.stationCount,
                                formatTrackLengthKm(item.trackLengthMetres, locale),
                                item.initialTrains,
                                item.carsPerTrain,
                                item.defaultHeadwayMinutes,
                            ),
                            color = c.textSecondary,
                            style = AlongTheme.typography.microLabel,
                            maxLines = policy.bodyMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )

                        if (item.isOwned) {
                            if (matchingLineIndex != null) {
                                AlongActionButton(
                                    text = stringResource(R.string.build_inspect_line_action),
                                    style = CtaStyle.SECONDARY,
                                    leadingGlyph = AlongGlyph.Lines,
                                    modifier = Modifier.fillMaxWidth(),
                                    onClick = { onOpenOwnedLine(matchingLineIndex) },
                                )
                            }
                        } else {
                            AlongActionButton(
                                text = if (affordable) {
                                    stringResource(R.string.build_buy_cta_fmt, costFormatted)
                                } else {
                                    stringResource(R.string.build_insufficient_cta_fmt, costFormatted)
                                },
                                style = CtaStyle.GOLD,
                                leadingGlyph = AlongGlyph.Build,
                                enabled = affordable,
                                modifier = Modifier.fillMaxWidth(),
                                onClick = { onBuyLine(item, displayName) },
                            )
                        }
                    }
                }
            }
        }

        if (showSpecialAdvisors) {
            BuildSpecialAdvisorSection(
                catalog = catalog,
                balanceCents = balanceCents,
                unlimitedFunds = unlimitedFunds,
                airports = specialAdvisorAirports,
                routes = specialAdvisorAirRoutes,
                standCounts = specialAdvisorStandCounts,
            )
        }
    }
}

/**
 * Live interactive dispatch & fleet controls embedded inside the `LINES` detail panel.
 * Bound strictly to real `GameWorld` mutators via `GameCoreC` (Suspend/Resume,
 * Buy/Remove consist, Target Headway stepper or Real Timetable lock indicator).
 */
@Composable
fun LineDispatchControlCard(
    dispatchFlow: StateFlow<LineDispatchState?>,
    feedbackFlow: StateFlow<InteractiveActionFeedback?>,
    onSetOperating: (Boolean) -> Unit,
    onAddTrain: () -> Unit,
    onRemoveTrain: () -> Unit,
    onSetHeadway: (Int) -> Unit,
    onDismissFeedback: () -> Unit,
) {
    val dispatch by dispatchFlow.collectAsStateWithLifecycle()
    val feedback by feedbackFlow.collectAsStateWithLifecycle()
    val state = dispatch ?: return
    val c = AlongTheme.colors
    val locale = rememberPanelLocale()
    val policy = rememberPanelLayoutPolicy()

    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, c.borderSubtle),
    ) {
        Column(
            modifier = Modifier.padding(10.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            // Service operating toggle row (the toggle moves under the heading in
            // narrow cards and at large font scales, decision 1406)
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leadingModifier ->
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = leadingModifier,
                ) {
                    Text(
                        text = stringResource(R.string.dispatch_heading),
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold),
                        maxLines = policy.titleMaxLines,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                    AlongStatusBadge(
                        text = stringResource(
                            if (state.isOperating) R.string.dispatch_status_operating else R.string.dispatch_status_suspended,
                        ),
                        tone = if (state.isOperating) StatusTone.ON_TIME else StatusTone.WARNING,
                    )
                }
                },
            ) {
                val toggleColor = if (state.isOperating) c.statusOrange else c.statusGreen
                val toggleBg = if (state.isOperating) c.statusOrangeBg else c.statusGreenBg
                val interactionSource = remember { MutableInteractionSource() }
                val hovered by interactionSource.collectIsHoveredAsState()
                val shape = RoundedCornerShape(8.dp)
                // Decision 1406: compact pill drawn inside a 48 dp touch target.
                AlongTouchTargetBox(
                    onClick = { onSetOperating(!state.isOperating) },
                    interactionSource = interactionSource,
                ) {
                Row(
                    modifier = Modifier
                        .clip(shape)
                        .background(toggleBg, shape)
                        .border(if (hovered) 1.5.dp else 1.dp, toggleColor.copy(alpha = 0.65f), shape)
                        .padding(horizontal = 9.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AlongGlyphIcon(
                        glyph = if (state.isOperating) AlongGlyph.Pause else AlongGlyph.Play,
                        tint = toggleColor,
                        size = 11.dp,
                    )
                    Text(
                        text = stringResource(
                            if (state.isOperating) R.string.dispatch_action_suspend else R.string.dispatch_action_resume,
                        ),
                        color = toggleColor,
                        style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
                }
            }

            ActionFeedbackBanner(
                feedback = feedback,
                allowedKinds = DISPATCH_FEEDBACK_KINDS,
                onDismiss = onDismissFeedback,
            )

            Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))

            // Fleet add / remove row
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(R.string.dispatch_fleet_label),
                    color = c.textSecondary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = 1,
                )
                Text(
                    text = pluralStringResource(R.plurals.dispatch_fleet_count_fmt, state.assignedTrainCount, state.assignedTrainCount),
                    color = c.textPrimary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                )
            }

            val canRemove = canRemoveTrainFromLine(state)
            val canAdd = canAddTrainToLine(state)
            val removeLabel = stringResource(R.string.dispatch_remove_train)
            val addLabel = stringResource(
                R.string.dispatch_add_train_fmt,
                formatCompactMoney(state.addTrainCostCents, locale),
            )
            if (policy.stackActionButtons) {
                // Decision 1406: one full-width button per line, the primary (add) first.
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    AlongActionButton(
                        text = addLabel,
                        style = CtaStyle.GOLD,
                        enabled = canAdd,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = onAddTrain,
                    )
                    AlongActionButton(
                        text = removeLabel,
                        style = CtaStyle.SECONDARY,
                        enabled = canRemove,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = onRemoveTrain,
                    )
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    AlongActionButton(
                        text = removeLabel,
                        style = CtaStyle.SECONDARY,
                        enabled = canRemove,
                        modifier = Modifier.weight(0.95f),
                        onClick = onRemoveTrain,
                    )
                    AlongActionButton(
                        text = addLabel,
                        style = CtaStyle.GOLD,
                        enabled = canAdd,
                        modifier = Modifier.weight(1.35f),
                        onClick = onAddTrain,
                    )
                }
            }

            Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))

            // Headway stepper (headway lines) or authentic timetable lock indicator
            if (state.canAdjustHeadway) {
                val minusTarget = stepHeadwayMinutes(
                    state.targetHeadwayMinutes,
                    deltaMinutes = -1,
                    minMinutes = state.minHeadwayMinutes,
                    maxMinutes = state.maxHeadwayMinutes,
                )
                val plusTarget = stepHeadwayMinutes(
                    state.targetHeadwayMinutes,
                    deltaMinutes = +1,
                    minMinutes = state.minHeadwayMinutes,
                    maxMinutes = state.maxHeadwayMinutes,
                )
                AlongAdaptiveRow(
                    stacked = policy.stackTrailingContent,
                    leading = { leadingModifier ->
                        Text(
                            text = stringResource(R.string.dispatch_headway_label),
                            color = c.textSecondary,
                            style = AlongTheme.typography.microLabel,
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                            modifier = leadingModifier,
                        )
                    },
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        StepperButton(
                            label = "−",
                            description = stringResource(R.string.a11y_headway_shorter),
                            enabled = state.targetHeadwayMinutes > state.minHeadwayMinutes,
                            onClick = { onSetHeadway(minusTarget) },
                        )
                        Text(
                            text = stringResource(R.string.dispatch_headway_value_fmt, state.targetHeadwayMinutes),
                            color = c.accentTeal,
                            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                            maxLines = 1,
                            softWrap = false,
                        )
                        StepperButton(
                            label = "+",
                            description = stringResource(R.string.a11y_headway_longer),
                            enabled = state.targetHeadwayMinutes < state.maxHeadwayMinutes,
                            onClick = { onSetHeadway(plusTarget) },
                        )
                    }
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = stringResource(R.string.dispatch_headway_label),
                            color = c.textSecondary,
                            style = AlongTheme.typography.microLabel,
                            maxLines = policy.titleMaxLines,
                            modifier = Modifier.weight(1f, fill = false).padding(end = 6.dp),
                        )
                        CompactTagPill(
                            text = stringResource(R.string.dispatch_timetable_locked),
                            color = c.accentTeal,
                        )
                    }
                    Text(
                        text = stringResource(R.string.dispatch_timetable_hint),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = policy.bodyMaxLines,
                    )
                }
            }
        }
    }
}

/**
 * Unified Settings, 3D Tier, Save Slots & New Game panel (Decision 1253).
 * Uses clean underline tabs (`Display` | `Saves & Game` | `Sources` | `Storage`,
 * the third added by decision 1703, the fourth by decision 1717) so all
 * controls stay scannable inside tablet floating cards and portrait bottom sheets.
 *
 * Decision 1717: [saveHealth] heads the saves' tab, and [storageSnapshot]
 * fills the storage tab; both are read off the main thread by the caller,
 * `null` until they are (and for callers that give neither).
 */
@Composable
fun SettingsSavesPanelContent(
    themePreference: ThemePreference,
    renderTier: RenderTier3D,
    showDevTelemetry: Boolean,
    legacy2DEnabled: Boolean,
    showKeyboardHints: Boolean,
    saveSlotsFlow: StateFlow<List<SaveSlotSummary>>,
    feedbackFlow: StateFlow<InteractiveActionFeedback?>,
    initialTab: Int = 0,
    currentDayProvider: () -> Int = { 1 },
    onThemePreferenceChange: (ThemePreference) -> Unit,
    onRenderTierChange: (RenderTier3D) -> Unit,
    onShowDevTelemetryChange: (Boolean) -> Unit,
    onLegacy2DChange: (Boolean) -> Unit,
    onSaveCurrentGame: (slotName: String, isAutosave: Boolean) -> Unit,
    onLoadSaveSlot: (SaveSlotSummary) -> Unit,
    onDeleteSaveSlot: (SaveSlotSummary) -> Unit,
    onStartFreshDemo: (label: String) -> Unit,
    onStartTaiwanNewGame: (label: String, managementMode: Boolean) -> Unit,
    onDismissFeedback: () -> Unit,
    onClose: () -> Unit,
    /** Decision 1741: the five launch maps and what the player owns; `null` keeps the Taiwan row alone. */
    regionPicker: RegionPickerState? = null,
    onStartRegionNewGame: (label: String, regionId: String, managementMode: Boolean) -> Unit = { _, _, _ -> },
    /** Decision 1712 (YEO-4): the 3D map's clay overview, under the 3D display choices. */
    clayOverview: Boolean = CLAY_OVERVIEW_DEFAULT,
    onClayOverviewChange: (Boolean) -> Unit = {},
    /** Decision 2017: the festive decorations, under the clay overview. */
    festiveDecorations: Boolean = FESTIVE_DECORATIONS_DEFAULT,
    onFestiveDecorationsChange: (Boolean) -> Unit = {},
    /** Decision 2330: the 3D map's street traffic, under the rendering tier. */
    trafficDensity: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL,
    onTrafficDensityChange: (Map3DTrafficDensity) -> Unit = {},
    saveHealth: SaveHealthReport? = null,
    storageSnapshot: MapPackStorageSnapshot? = null,
    /** Decision 1745: the five launch maps' 2D and 3D packs; `null` keeps the 3D list alone. */
    storageCombined: CombinedMapPackStorageReport? = null,
    /** Decision 2007: the maps' downloads, shown on [storageCombined]'s rows; `null` shows none and no button. */
    packDownloads: MapPackDownloadControls? = null,
    /** The bytes the last cleanup freed, `null` before any. */
    lastCleanupFreedBytes: Long? = null,
    /** Decision 2510: full local + Play Asset Delivery summary of the last cleanup. */
    lastCleanupSummary: GlobalCleanupSummary? = null,
    onCleanupStorageRemnants: () -> Unit = {},
    /** Decision 1734: the train looks chosen (decision 1732); since decision 1842 chosen on each line's page, which [onOpenLines] leads to. */
    liveryLines: List<LineSummary> = emptyList(),
    liveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),
    onOpenLines: () -> Unit = {},
    onResetTrainLiveries: () -> Unit = {},
    /** Decision 1762: the open map's region, whose sources the sources tab lists first. */
    activeRegionId: String? = null,
    /** Decision 1769: device memory tier and previous low-memory exit count for Settings diagnostics. */
    runtimeDiagnostics: GuardSnapshot? = null,
    /** Decision 1814 (A2): 3D Compatibility Mode (OpenGL ES 3.0) toggle. */
    preferOpenGL3D: Boolean = false,
    onPreferOpenGL3DChange: (Boolean) -> Unit = {},
) {
    val c = AlongTheme.colors
    val locale = rememberPanelLocale()
    val policy = rememberPanelLayoutPolicy()
    val saveSlots by saveSlotsFlow.collectAsStateWithLifecycle()
    val feedback by feedbackFlow.collectAsStateWithLifecycle()
    var selectedTab by remember(initialTab) { mutableIntStateOf(initialTab.coerceIn(0, SETTINGS_TAB_STORAGE)) }
    var pendingDeleteId by remember { mutableStateOf<String?>(null) }
    // Decision 1419: the new game's mode is the player's choice, a managed company first.
    var newGameManaged by rememberSaveable { mutableStateOf(true) }

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Settings,
            title = stringResource(R.string.panel_settings_title),
            subtitle = stringResource(R.string.panel_settings_subtitle),
            onClose = onClose,
        )

        AlongUnderlineTabs(
            tabs = listOf(
                stringResource(R.string.settings_tab_display),
                stringResource(R.string.settings_tab_saves),
                stringResource(R.string.settings_tab_sources),
                stringResource(R.string.settings_tab_storage),
            ),
            selectedIndex = selectedTab,
            onSelect = { selectedTab = it },
        )

        if (selectedTab == 0) {
            Text(
                text = stringResource(R.string.settings_theme_heading),
                color = c.textSecondary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            )
            AdaptiveChoiceTiles(columns = policy.choiceTileColumns) { tileModifier ->
                ThemeSwatchTile(
                    title = stringResource(R.string.theme_system),
                    subtitle = stringResource(R.string.theme_system_sub),
                    swatchBg = Color(0xFFEEF1F6),
                    swatchSplitRight = Color(0xFF111F2C),
                    swatchAccent = Color(0xFF0D766A),
                    selected = themePreference == ThemePreference.SYSTEM,
                    onClick = { onThemePreferenceChange(ThemePreference.SYSTEM) },
                    modifier = tileModifier,
                )
                ThemeSwatchTile(
                    title = stringResource(R.string.theme_light),
                    subtitle = stringResource(R.string.theme_light_sub),
                    swatchBg = Color(0xFFEEF1F6),
                    swatchSplitRight = null,
                    swatchAccent = Color(0xFF0D766A),
                    selected = themePreference == ThemePreference.LIGHT,
                    onClick = { onThemePreferenceChange(ThemePreference.LIGHT) },
                    modifier = tileModifier,
                )
                ThemeSwatchTile(
                    title = stringResource(R.string.theme_dark),
                    subtitle = stringResource(R.string.theme_dark_sub),
                    swatchBg = Color(0xFF111F2C),
                    swatchSplitRight = null,
                    swatchAccent = SlateCockpitDarkColors.accentTeal,
                    selected = themePreference == ThemePreference.DARK,
                    onClick = { onThemePreferenceChange(ThemePreference.DARK) },
                    modifier = tileModifier,
                )
            }

            Text(
                text = stringResource(R.string.settings_render_tier_heading),
                color = c.textSecondary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            )
            AdaptiveChoiceTiles(columns = policy.choiceTileColumns) { tileModifier ->
                RenderTierTile(
                    title = stringResource(R.string.tier_auto),
                    subtitle = stringResource(R.string.tier_auto_sub),
                    selected = renderTier == RenderTier3D.AUTO,
                    onClick = { onRenderTierChange(RenderTier3D.AUTO) },
                    modifier = tileModifier,
                )
                RenderTierTile(
                    title = stringResource(R.string.tier_balanced),
                    subtitle = stringResource(R.string.tier_balanced_sub),
                    selected = renderTier == RenderTier3D.BALANCED,
                    onClick = { onRenderTierChange(RenderTier3D.BALANCED) },
                    modifier = tileModifier,
                )
                RenderTierTile(
                    title = stringResource(R.string.tier_low_power),
                    subtitle = stringResource(R.string.tier_low_power_sub),
                    selected = renderTier == RenderTier3D.LOW_POWER,
                    onClick = { onRenderTierChange(RenderTier3D.LOW_POWER) },
                    modifier = tileModifier,
                )
            }

            TrafficDensitySettingsSection(density = trafficDensity, onChange = onTrafficDensityChange)

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(c.surfaceInset, RoundedCornerShape(12.dp))
                    .border(1.dp, c.divider, RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                InteractiveSwitchRow(
                    title = stringResource(R.string.setting_clay_overview_title),
                    subtitle = stringResource(R.string.setting_clay_overview_sub),
                    pillText = if (clayOverview) stringResource(R.string.toggle_on) else stringResource(R.string.toggle_off),
                    isOn = clayOverview,
                    onToggle = { onClayOverviewChange(!clayOverview) },
                )
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                InteractiveSwitchRow(
                    title = stringResource(R.string.setting_festive_decorations_title),
                    subtitle = stringResource(R.string.setting_festive_decorations_sub),
                    pillText = if (festiveDecorations) stringResource(R.string.toggle_on) else stringResource(R.string.toggle_off),
                    isOn = festiveDecorations,
                    onToggle = { onFestiveDecorationsChange(!festiveDecorations) },
                )
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                InteractiveSwitchRow(
                    title = stringResource(R.string.setting_telemetry_title),
                    subtitle = stringResource(R.string.setting_telemetry_sub),
                    pillText = if (showDevTelemetry) stringResource(R.string.toggle_on) else stringResource(R.string.toggle_off),
                    isOn = showDevTelemetry,
                    onToggle = { onShowDevTelemetryChange(!showDevTelemetry) },
                )
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                InteractiveSwitchRow(
                    title = stringResource(R.string.setting_opengl_compat_title),
                    subtitle = stringResource(R.string.setting_opengl_compat_sub),
                    pillText = if (preferOpenGL3D) stringResource(R.string.toggle_on) else stringResource(R.string.toggle_off),
                    isOn = preferOpenGL3D,
                    onToggle = { onPreferOpenGL3DChange(!preferOpenGL3D) },
                )
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                InteractiveSwitchRow(
                    title = stringResource(R.string.setting_legacy_2d_title),
                    subtitle = stringResource(R.string.setting_legacy_2d_sub),
                    pillText = if (legacy2DEnabled) stringResource(R.string.mode_2d) else stringResource(R.string.mode_3d),
                    isOn = legacy2DEnabled,
                    onToggle = { onLegacy2DChange(!legacy2DEnabled) },
                )
            }

            // Decision 1868 / 1876: background music switch, volume slider and CC BY 3.0 piano sample credit.
            AudioSettingsSection()

            // Decision 1842: where each line's train look is chosen, and all of them back to automatic.
            TrainLiverySettingsSection(
                hasLines = liveryLines.isNotEmpty(),
                choices = liveryChoices,
                onOpenLines = onOpenLines,
                onReset = onResetTrainLiveries,
            )

            // Decision 1769: compact device memory tier & prior low-memory exit diagnostics.
            if (runtimeDiagnostics != null) {
                DeviceMemoryDiagnosticsCard(snapshot = runtimeDiagnostics)
            }

            if (showKeyboardHints) {
                Text(
                    text = stringResource(R.string.input_shortcuts_hint),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        } else if (selectedTab == 1) {
            if (saveHealth != null) SaveHealthBanner(report = saveHealth)

            ActionFeedbackBanner(
                feedback = feedback,
                allowedKinds = SAVE_FEEDBACK_KINDS,
                onDismiss = onDismissFeedback,
            )

            val resources = LocalResources.current
            val autosaveLabel = stringResource(R.string.saves_autosave_label)

            AdaptiveActionPair(
                stacked = policy.stackActionButtons,
                firstWeight = 1.25f,
            ) { primaryModifier, secondaryModifier ->
                AlongActionButton(
                    text = stringResource(R.string.saves_save_current_action),
                    style = CtaStyle.GOLD,
                    leadingGlyph = AlongGlyph.Check,
                    modifier = primaryModifier,
                    onClick = {
                        val liveDay = currentDayProvider().coerceAtLeast(1)
                        val resolvedName = resources.getString(R.string.saves_default_slot_name_fmt, liveDay)
                        onSaveCurrentGame(resolvedName, false)
                    },
                )
                AlongActionButton(
                    text = stringResource(R.string.saves_autosave_action),
                    style = CtaStyle.SECONDARY,
                    leadingGlyph = AlongGlyph.Timetable,
                    modifier = secondaryModifier,
                    onClick = { onSaveCurrentGame(autosaveLabel, true) },
                )
            }

            // Decision 2527: this game's money rules and deeper economy, once the game provides LocalContractsFreight.
            WorldRulesLeaf()

            Text(
                text = stringResource(R.string.saves_section_heading),
                color = c.textSecondary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            )
            val orderedSlots = remember(saveSlots) { sortSaveSlots(saveSlots) }
            if (orderedSlots.isEmpty()) {
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                    color = c.surfaceInset,
                    border = BorderStroke(1.dp, c.divider),
                ) {
                    Text(
                        text = stringResource(R.string.saves_empty_state),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        modifier = Modifier.padding(10.dp),
                    )
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    orderedSlots.forEach { slot ->
                        val isConfirmingDelete = pendingDeleteId == slot.id
                        Surface(
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(10.dp),
                            color = c.surfaceInset,
                            border = BorderStroke(1.dp, c.divider),
                        ) {
                            Column(
                                modifier = Modifier.padding(9.dp),
                                verticalArrangement = Arrangement.spacedBy(5.dp),
                            ) {
                                AlongAdaptiveRow(
                                    stacked = policy.stackTrailingContent,
                                    leading = { leadingModifier ->
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = leadingModifier,
                                    ) {
                                        Text(
                                            text = slot.name,
                                            color = c.textPrimary,
                                            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
                                            maxLines = policy.titleMaxLines,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f, fill = false),
                                        )
                                        if (slot.isAutosave && !slot.name.equals(autosaveLabel, ignoreCase = true)) {
                                            CompactTagPill(
                                                text = autosaveLabel,
                                                color = c.accentTeal,
                                            )
                                        }
                                        if (slot.isPreviousAutosave) {
                                            // Decision 1419: the autosave kept from before the current one.
                                            CompactTagPill(
                                                text = stringResource(R.string.saves_autosave_previous_label),
                                                color = c.textSecondary,
                                            )
                                        }
                                    }
                                    },
                                ) {
                                    Text(
                                        text = formatSaveTimestamp(slot.savedAtEpochMillis, locale),
                                        color = c.textTertiary,
                                        style = AlongTheme.typography.microLabel,
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }

                                Text(
                                    text = pluralStringResource(
                                        R.plurals.saves_slot_meta_fmt,
                                        slot.lineCount,
                                        slot.dayNumber,
                                        formatCompactMoney(slot.balanceCents, locale),
                                        slot.lineCount,
                                        slot.stationCount,
                                    ),
                                    color = c.textSecondary,
                                    style = AlongTheme.typography.microLabel,
                                    maxLines = policy.bodyMaxLines,
                                    overflow = TextOverflow.Ellipsis,
                                )

                                AdaptiveActionPair(stacked = policy.stackActionButtons) { loadModifier, deleteModifier ->
                                    CompactActionPill(
                                        label = stringResource(R.string.saves_load_action),
                                        accent = c.accentTealOnTint,
                                        bg = c.accentTeal.copy(alpha = 0.14f),
                                        onClick = {
                                            pendingDeleteId = null
                                            onLoadSaveSlot(slot)
                                        },
                                        modifier = loadModifier,
                                    )
                                    CompactActionPill(
                                        label = stringResource(
                                            if (isConfirmingDelete) R.string.saves_delete_confirm else R.string.saves_delete_action,
                                        ),
                                        accent = if (isConfirmingDelete) c.statusRed else c.textSecondary,
                                        bg = if (isConfirmingDelete) c.statusRedBg else c.surfaceCard,
                                        onClick = {
                                            if (isConfirmingDelete) {
                                                pendingDeleteId = null
                                                onDeleteSaveSlot(slot)
                                            } else {
                                                pendingDeleteId = slot.id
                                            }
                                        },
                                        modifier = deleteModifier,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            Text(
                text = stringResource(R.string.new_game_heading),
                color = c.textSecondary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            )
            val demoTitle = stringResource(R.string.new_game_demo_title)
            val taiwanTitle = stringResource(R.string.new_game_taiwan_title)
            NewGameLauncherRow(
                title = demoTitle,
                subtitle = stringResource(R.string.new_game_demo_sub),
                actionLabel = stringResource(R.string.new_game_start_action),
                onStart = { onStartFreshDemo(demoTitle) },
            )
            AdaptiveChoiceTiles(columns = minOf(policy.choiceTileColumns, 2)) { tileModifier ->
                RenderTierTile(
                    title = stringResource(R.string.new_game_mode_management),
                    subtitle = stringResource(R.string.new_game_mode_management_sub),
                    selected = newGameManaged,
                    onClick = { newGameManaged = true },
                    modifier = tileModifier,
                )
                RenderTierTile(
                    title = stringResource(R.string.new_game_mode_free),
                    subtitle = stringResource(R.string.new_game_mode_free_sub),
                    selected = !newGameManaged,
                    onClick = { newGameManaged = false },
                    modifier = tileModifier,
                )
            }
            // Decision 2534: the next game's money rules and deeper economy, once the game provides LocalNewGameOptions.
            NewGameOptionsLeaf(managementMode = newGameManaged)
            if (regionPicker == null) {
                NewGameLauncherRow(
                    title = taiwanTitle,
                    subtitle = stringResource(
                        if (newGameManaged) R.string.new_game_taiwan_sub else R.string.new_game_taiwan_free_sub,
                    ),
                    actionLabel = stringResource(R.string.new_game_start_action),
                    onStart = { onStartTaiwanNewGame(taiwanTitle, newGameManaged) },
                )
            } else {
                RegionPickerSection(
                    picker = regionPicker,
                    managementMode = newGameManaged,
                    onStart = onStartRegionNewGame,
                )
                // Decision 2556: nothing while the paywall is off.
                LocalMapUnlock.current?.let { MapUnlockSettingsSection(it) }
            }
        } else if (selectedTab == SETTINGS_TAB_SOURCES) {
            SourcesPrivacyTabContent(activeRegionId = activeRegionId)
        } else {
            StorageTabContent(
                snapshot = storageSnapshot,
                combined = storageCombined,
                saveBytes = saveHealth?.totalBytes,
                lastCleanupFreedBytes = lastCleanupFreedBytes,
                lastCleanupSummary = lastCleanupSummary,
                onCleanup = onCleanupStorageRemnants,
                downloads = packDownloads,
                activeRegionId = activeRegionId,
            )
        }
    }
}

/** Decision 1769: compact read-only memory tier & prior low-memory exit summary in Settings. */
@Composable
private fun DeviceMemoryDiagnosticsCard(snapshot: GuardSnapshot) {
    val c = AlongTheme.colors
    val tierLabel = stringResource(
        when (snapshot.deviceMemoryTier) {
            DeviceMemoryTier.LOW_RAM_4GB -> R.string.memory_tier_low_ram
            DeviceMemoryTier.STANDARD -> R.string.memory_tier_standard
            DeviceMemoryTier.UNKNOWN -> R.string.memory_tier_unknown
        },
    )
    val memoryLine = if (snapshot.totalMemoryBytes > 0L) {
        stringResource(R.string.memory_total_ram_fmt, tierLabel, formatStorageBytes(snapshot.totalMemoryBytes))
    } else {
        tierLabel
    }
    val lmkCount = snapshot.exitSummary.lowMemoryExitCount
    Text(
        text = stringResource(R.string.settings_device_memory_heading),
        color = c.textSecondary,
        style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        modifier = Modifier.semantics { heading() },
    )
    Box(modifier = Modifier.semantics(mergeDescendants = true) {}) {
        SourcesCard {
            Text(
                text = memoryLine,
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.SemiBold),
            )
            if (snapshot.thermalThrottled) {
                Text(
                    text = stringResource(R.string.memory_guard_throttled_thermal),
                    color = c.statusOrange,
                    style = AlongTheme.typography.bodyCompact,
                )
            } else if (snapshot.memoryDegraded) {
                Text(
                    text = stringResource(R.string.memory_guard_throttled_low_mem),
                    color = c.statusOrange,
                    style = AlongTheme.typography.bodyCompact,
                )
            }
            Text(
                text = stringResource(R.string.memory_previous_lmk_fmt, lmkCount),
                color = if (lmkCount > 0) c.statusOrange else c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
        }
    }
}

/** Decision 1703: the settings tab of sources, licences and privacy (`initialTab` 2). */
const val SETTINGS_TAB_SOURCES: Int = 2

/** Decision 1717: the settings tab of device storage and the regions' 3D maps (`initialTab` 3). */
const val SETTINGS_TAB_STORAGE: Int = 3

/** Decision 1703: the website's privacy policy and support pages, as iOS's `GameBrand` names them. */
const val PRIVACY_POLICY_URL: String = "https://www.alongthelinegame.com/privacy"
const val SUPPORT_URL: String = "https://www.alongthelinegame.com/support"

/** Opens [url] in the browser; a device with none to open it leaves things as they are. */
private fun openExternalUrl(context: Context, url: String) {
    try {
        context.startActivity(
            Intent(Intent.ACTION_VIEW, url.toUri()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    } catch (_: Exception) {
        // Nothing opens it.
    }
}

/** Decision 1867: where a problem report is sent, as the website's support page says. */
const val SUPPORT_EMAIL: String = "support@alongthelinegame.com"

/**
 * Decision 1867: an email that is written but not sent: the player's mail app
 * opens with it, and the player changes and sends it there.
 */
internal data class ProblemReportMail(val address: String, val subject: String, val body: String) {
    /** The `mailto:` address, its text percent-encoded in UTF-8 with CRLF line ends (RFC 6068). */
    fun uri(): String = "mailto:$address?subject=${encoded(subject)}&body=${encoded(body)}"

    private fun encoded(text: String): String =
        URLEncoder.encode(text.replace("\r\n", "\n").replace("\n", "\r\n"), "UTF-8").replace("+", "%20")

    companion object {
        /** "1.0.0 (12)": the version and, in brackets, the build. */
        fun versionText(name: String?, code: Long): String = "${name ?: "?"} ($code)"

        /** "Google Pixel 9"; a model that already starts with its maker's name does not say it twice. */
        fun deviceText(manufacturer: String, model: String): String =
            if (model.startsWith(manufacturer, ignoreCase = true)) model else "$manufacturer $model"
    }
}

/** Opens the player's mail app with a problem report; a device with none opens the support page instead. */
private fun openProblemReport(context: Context) {
    val opened = runCatching {
        val app = context.packageManager.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
        val version = ProblemReportMail.versionText(app.versionName, app.longVersionCode)
        val mail = ProblemReportMail(
            address = SUPPORT_EMAIL,
            subject = context.getString(R.string.report_mail_subject_fmt, context.getString(R.string.app_name), version),
            body = context.getString(
                R.string.report_mail_body_fmt,
                version,
                Build.VERSION.RELEASE,
                Build.VERSION.SDK_INT,
                ProblemReportMail.deviceText(Build.MANUFACTURER, Build.MODEL),
            ),
        )
        context.startActivity(
            Intent(Intent.ACTION_SENDTO, mail.uri().toUri()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }
    if (opened.isFailure) openExternalUrl(context, SUPPORT_URL)
}

/**
 * Decision 1703 (Google Play 1.0, P0-6): what the game collects (nothing; no
 * account, advertising or tracking, saves on the device) with the privacy
 * policy and support pages, the map data and open-source credits with their
 * licences, and that the game is an independent work tied to no operator.
 * Decision 1762: then every region's open-data sources and every bundled
 * library with its licence text ([DataSourceCreditSections]), the open map's
 * region first. Decision 1867: and a problem report by email.
 */
@Composable
private fun SourcesPrivacyTabContent(activeRegionId: String?) {
    val c = AlongTheme.colors
    val context = LocalContext.current
    val policy = rememberPanelLayoutPolicy()
    val sectionTitle = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp)

    SourcesCard {
        Text(
            text = stringResource(R.string.sources_privacy_heading),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
        )
        Text(
            text = stringResource(R.string.sources_privacy_body),
            color = c.textSecondary,
            style = AlongTheme.typography.bodyCompact,
        )
        AdaptiveActionPair(stacked = policy.stackActionButtons) { first, second ->
            AlongActionButton(
                text = stringResource(R.string.sources_privacy_policy_action),
                style = CtaStyle.SECONDARY,
                modifier = first,
                onClick = { openExternalUrl(context, PRIVACY_POLICY_URL) },
            )
            AlongActionButton(
                text = stringResource(R.string.sources_support_action),
                style = CtaStyle.SECONDARY,
                modifier = second,
                onClick = { openExternalUrl(context, SUPPORT_URL) },
            )
        }
        AlongActionButton(
            text = stringResource(R.string.report_mail_action),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = { openProblemReport(context) },
        )
        Text(
            text = stringResource(R.string.report_mail_note_fmt, SUPPORT_EMAIL),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }

    Text(
        text = stringResource(R.string.sources_credits_heading),
        color = c.textSecondary,
        style = sectionTitle,
    )
    SourcesCard {
        val credits = listOf(
            R.string.credit_osm_title to R.string.credit_osm_detail,
            R.string.credit_openmaptiles_title to R.string.credit_openmaptiles_detail,
            R.string.credit_maplibre_title to R.string.credit_maplibre_detail,
            R.string.credit_filament_title to R.string.credit_filament_detail,
            R.string.credit_swift_title to R.string.credit_swift_detail,
        )
        credits.forEachIndexed { index, (title, detail) ->
            if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = stringResource(title),
                    color = c.textPrimary,
                    // A credit is read whole: never cut short.
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                )
                Text(
                    text = stringResource(detail),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        }
    }

    Text(
        text = stringResource(R.string.sources_by_region_heading),
        color = c.textSecondary,
        style = sectionTitle,
    )
    DataSourceCreditSections(
        activeRegionId = activeRegionId,
        onOpenUrl = { url -> openExternalUrl(context, url) },
    )

    Text(
        text = stringResource(R.string.sources_disclaimer_heading),
        color = c.textSecondary,
        style = sectionTitle,
    )
    SourcesCard {
        Text(
            text = stringResource(R.string.sources_disclaimer_body),
            color = c.textSecondary,
            style = AlongTheme.typography.bodyCompact,
        )
    }
}

/**
 * Decision 1717: one line when the saves are sound; otherwise a card that
 * names each problem with its count, and for a recovery what to do.
 */
@Composable
private fun SaveHealthBanner(report: SaveHealthReport) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    if (report.grade == SaveHealthGrade.HEALTHY) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(c.statusGreenBg, RoundedCornerShape(10.dp))
                .border(1.dp, c.statusGreen.copy(alpha = 0.45f), RoundedCornerShape(10.dp))
                .padding(horizontal = 10.dp, vertical = 7.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(8.dp).background(c.statusGreen, CircleShape))
            Text(
                text = pluralStringResource(
                    R.plurals.save_health_healthy_fmt,
                    report.totalSlots,
                    report.totalSlots,
                    formatStorageBytes(report.totalBytes),
                ),
                color = c.textPrimary,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
        return
    }
    val recovery = report.grade == SaveHealthGrade.RECOVERY_NEEDED
    val accent = if (recovery) c.statusRed else c.statusOrange
    val background = if (recovery) c.statusRedBg else c.statusOrangeBg
    val issueLines = buildList {
        if (report.count(SaveHealthIssueKind.FAILED_LAUNCH) > 0) {
            add(stringResource(R.string.save_health_issue_failed_launch))
        }
        report.count(SaveHealthIssueKind.DAMAGED_SAVE).takeIf { it > 0 }?.let {
            add(stringResource(R.string.save_health_issue_damaged_fmt, it))
        }
        report.count(SaveHealthIssueKind.DAMAGED_PAUSED_LINES).takeIf { it > 0 }?.let {
            add(stringResource(R.string.save_health_issue_paused_lines_fmt, it))
        }
        report.count(SaveHealthIssueKind.INTERRUPTED_WRITE).takeIf { it > 0 }?.let {
            add(stringResource(R.string.save_health_issue_interrupted_fmt, it))
        }
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(background, RoundedCornerShape(12.dp))
            .border(1.dp, accent.copy(alpha = 0.6f), RoundedCornerShape(12.dp))
            .padding(horizontal = 10.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = stringResource(if (recovery) R.string.save_health_recovery_title else R.string.save_health_attention_title),
            color = accent,
            // A warning is read whole: never cut short.
            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
        )
        issueLines.forEach { line ->
            Text(text = "• $line", color = c.textPrimary, style = AlongTheme.typography.microLabel)
        }
        Text(
            text = stringResource(
                if (report.hasAutosaveBackup) R.string.save_health_backup_present else R.string.save_health_backup_missing,
            ),
            color = c.textSecondary,
            style = AlongTheme.typography.microLabel,
        )
        if (recovery) {
            Text(
                text = stringResource(R.string.save_health_recovery_hint),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

/**
 * Decision 1717: the device's free space with its tier, the live
 * regions' 3D maps with their status and size, and a cleanup of damaged and
 * unfinished map files when there is something to free.
 */
@Composable
private fun StorageTabContent(
    snapshot: MapPackStorageSnapshot?,
    saveBytes: Long?,
    lastCleanupFreedBytes: Long?,
    onCleanup: () -> Unit,
    combined: CombinedMapPackStorageReport? = null,
    downloads: MapPackDownloadControls? = null,
    activeRegionId: String? = null,
    lastCleanupSummary: GlobalCleanupSummary? = null,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val sectionTitle = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp)

    Text(text = stringResource(R.string.storage_device_heading), color = c.textSecondary, style = sectionTitle)
    SourcesCard {
        val tier = snapshot?.tier
        if (snapshot == null || tier == null) {
            Text(
                text = stringResource(R.string.storage_unavailable),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
        } else {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leadingModifier ->
                    Text(
                        text = stringResource(
                            R.string.storage_free_fmt,
                            formatStorageBytes(snapshot.availableBytes),
                            formatStorageBytes(snapshot.totalBytes),
                        ),
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
                        modifier = leadingModifier,
                    )
                },
            ) {
                CompactTagPill(
                    text = stringResource(
                        when (tier) {
                            StorageSpaceTier.COMFORTABLE -> R.string.storage_tier_comfortable
                            StorageSpaceTier.LOW -> R.string.storage_tier_low
                            StorageSpaceTier.CRITICAL -> R.string.storage_tier_critical
                        },
                    ),
                    color = when (tier) {
                        StorageSpaceTier.COMFORTABLE -> c.statusGreen
                        StorageSpaceTier.LOW -> c.statusOrange
                        StorageSpaceTier.CRITICAL -> c.statusRed
                    },
                )
            }
        }
        if (snapshot != null) {
            Text(
                text = stringResource(
                    R.string.storage_pack_usage_fmt,
                    formatStorageBytes(snapshot.bundledBytes),
                    formatStorageBytes(snapshot.installedPackBytes),
                ),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
        if (saveBytes != null) {
            Text(
                text = stringResource(R.string.storage_saves_fmt, formatStorageBytes(saveBytes)),
                color = c.textSecondary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }

    if (snapshot == null) return

    // Decision 1745: the five launch maps' 2D and 3D packs together, with the space warning.
    if (combined != null) {
        CombinedStorageSection(
            combined = combined,
            lastCleanupFreedBytes = lastCleanupFreedBytes,
            onCleanup = onCleanup,
            downloads = downloads,
            activeRegionId = activeRegionId,
            lastCleanupSummary = lastCleanupSummary,
        )
        return
    }

    Text(text = stringResource(R.string.storage_packs_heading), color = c.textSecondary, style = sectionTitle)
    SourcesCard {
        snapshot.entries.forEachIndexed { index, entry ->
            if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
            val (statusText, statusColor) = packStatusLabel(entry.status)
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leadingModifier ->
                    Column(modifier = leadingModifier, verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(
                            text = stringResource(regionNameRes(entry.pack)),
                            color = c.textPrimary,
                            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (entry.bytes > 0L) {
                            Text(
                                text = formatStorageBytes(entry.bytes),
                                color = c.textTertiary,
                                style = AlongTheme.typography.microLabel,
                                maxLines = 1,
                            )
                        }
                    }
                },
            ) {
                CompactTagPill(text = statusText, color = statusColor)
            }
        }
    }

    if (snapshot.reclaimableBytes > 0L) {
        AlongActionButton(
            text = stringResource(R.string.storage_cleanup_action_fmt, formatStorageBytes(snapshot.reclaimableBytes)),
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth(),
            onClick = onCleanup,
        )
        Text(
            text = stringResource(R.string.storage_cleanup_hint),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
    CleanupResultNotice(lastCleanupFreedBytes = lastCleanupFreedBytes, lastCleanupSummary = lastCleanupSummary)
}

@Composable
private fun packStatusLabel(status: RegionalPackStatus): Pair<String, Color> {
    val c = AlongTheme.colors
    return when (status) {
        RegionalPackStatus.BUNDLED -> stringResource(R.string.storage_status_bundled) to c.accentTeal
        RegionalPackStatus.INSTALLED -> stringResource(R.string.storage_status_installed) to c.statusGreen
        RegionalPackStatus.NOT_INSTALLED -> stringResource(R.string.storage_status_not_installed) to c.textSecondary
        RegionalPackStatus.DAMAGED -> stringResource(R.string.storage_status_damaged) to c.statusRed
        RegionalPackStatus.PARTIAL -> stringResource(R.string.storage_status_partial) to c.statusOrange
    }
}

/**
 * Decision 1745: the space warning, each launch map's 2D map and 3D map with
 * their status and size, the maps' total, and a cleanup of damaged and
 * unfinished files under the app's own folders. Decision 2250: a map the app
 * store brought has a button to remove it ([RegionRemovalRow]). Decision 2007: with [downloads], how each
 * map's downloads go, here alone, for they change many times a second.
 */
@Composable
private fun CombinedStorageSection(
    combined: CombinedMapPackStorageReport,
    lastCleanupFreedBytes: Long?,
    onCleanup: () -> Unit,
    downloads: MapPackDownloadControls? = null,
    activeRegionId: String? = null,
    lastCleanupSummary: GlobalCleanupSummary? = null,
) {
    val c = AlongTheme.colors
    val downloadStates = downloads?.states?.collectAsStateWithLifecycle()?.value.orEmpty()
    val isDownloading = downloadStates.values.any { it.basemap.isWriting || it.scene.isWriting }
    val removals = downloads?.removals?.collectAsStateWithLifecycle()?.value.orEmpty()
    // Decision 2250: the one map whose removal the player has been asked to confirm.
    var pendingRemoval by remember { mutableStateOf<LaunchStorageRegion?>(null) }
    val policy = rememberPanelLayoutPolicy()
    val sectionTitle = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp)

    when (combined.tier) {
        StorageSpaceTier.LOW -> Text(
            text = stringResource(R.string.storage_pressure_low),
            color = c.statusOrange,
            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
        )
        StorageSpaceTier.CRITICAL -> Text(
            text = stringResource(R.string.storage_pressure_critical),
            color = c.statusRed,
            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
        )
        else -> Unit
    }

    Text(text = stringResource(R.string.storage_maps_heading), color = c.textSecondary, style = sectionTitle)
    SourcesCard {
        combined.rows.forEachIndexed { index, row ->
            if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
            CombinedRegionRow(row = row)
            if (downloads != null) RegionDownloadRows(row.region, downloadStates[row.region] ?: RegionDownloads(), downloads)
            if (downloads != null) {
                val states = downloadStates[row.region] ?: RegionDownloads()
                RegionRemovalRow(
                    region = row.region,
                    removal = removals[row.region] ?: RegionRemovalUiState.Idle,
                    isRemovable = row.region in downloads.removable && !states.basemap.isUnderWay && !states.scene.isUnderWay,
                    isPlaying = LaunchStorageRegion.of(activeRegionId) == row.region,
                    bytes = row.totalBytes,
                    isConfirming = pendingRemoval == row.region,
                    onAsk = { pendingRemoval = row.region },
                    onKeep = { pendingRemoval = null },
                    onRemove = {
                        pendingRemoval = null
                        downloads.onRemove(row.region)
                    },
                )
            }
        }
        Text(
            text = stringResource(R.string.storage_maps_total_fmt, formatStorageBytes(combined.totalInstalledBytes)),
            color = c.textSecondary,
            style = AlongTheme.typography.microLabel,
        )
    }
    if (combined.rows.any { it.isExternallyManaged }) {
        Text(
            text = stringResource(R.string.storage_store_managed_hint),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
    val activeRegion = LaunchStorageRegion.of(activeRegionId)
    val plannedPadPacks = combined.cleanup.padPacksToRemove
        .mapNotNull(PlayRegionalAssetPack::ofStoredName)
        .distinct()
    val cleanablePadPacks = plannedPadPacks.filter { pack ->
        val region = pack.launchRegion
        val state = downloadStates[region]
        region != activeRegion &&
            state?.basemap?.isUnderWay != true &&
            state?.scene?.isUnderWay != true &&
            removals[region] != RegionRemovalUiState.Removing
    }
    val cleanablePadBytes = cleanablePadPacks.sumOf { combined.cleanup.padBytesByPack[it.packName] ?: 0L }
    val cleanupBytes = combined.totalRemnantBytes + cleanablePadBytes
    if (combined.totalRemnantBytes > 0L || cleanablePadPacks.isNotEmpty()) {
        // What is still arriving looks unfinished too: nothing to clean until it is over.
        if (!isDownloading) {
            AlongActionButton(
                text = stringResource(R.string.storage_cleanup_action_fmt, formatStorageBytes(cleanupBytes)),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth(),
                onClick = onCleanup,
            )
            Text(
                text = stringResource(R.string.storage_cleanup_hint),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
    } else if (plannedPadPacks.isNotEmpty() && !isDownloading) {
        Text(
            text = stringResource(R.string.storage_cleanup_skipped_in_use),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
    CleanupResultNotice(lastCleanupFreedBytes = lastCleanupFreedBytes, lastCleanupSummary = lastCleanupSummary)
}

/** Decision 2510: shows the result of the last global storage cleanup (success, partial, failure, or skipped). */
@Composable
private fun CleanupResultNotice(
    lastCleanupFreedBytes: Long?,
    lastCleanupSummary: GlobalCleanupSummary?,
) {
    val c = AlongTheme.colors
    if (lastCleanupSummary != null) {
        when {
            lastCleanupSummary.hasFailures && lastCleanupSummary.cleanedCount > 0 -> Text(
                text = stringResource(
                    R.string.storage_cleanup_partial_fmt,
                    formatStorageBytes(lastCleanupSummary.freedBytes),
                    lastCleanupSummary.failedCount,
                ),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            )
            lastCleanupSummary.hasFailures -> Text(
                text = stringResource(R.string.storage_cleanup_failed),
                color = c.statusRed,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            )
            lastCleanupSummary.hasSkippedOnly -> Text(
                text = stringResource(R.string.storage_cleanup_skipped_in_use),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            )
            else -> Text(
                text = stringResource(R.string.storage_cleanup_done_fmt, formatStorageBytes(lastCleanupSummary.freedBytes)),
                color = c.statusGreen,
                style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            )
        }
        if (lastCleanupSummary.skippedPadCount > 0 && !lastCleanupSummary.hasSkippedOnly) {
            Text(
                text = stringResource(R.string.storage_cleanup_skipped_in_use),
                color = c.statusOrange,
                style = AlongTheme.typography.microLabel,
            )
        }
    } else if (lastCleanupFreedBytes != null) {
        Text(
            text = stringResource(R.string.storage_cleanup_done_fmt, formatStorageBytes(lastCleanupFreedBytes)),
            color = c.statusGreen,
            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
        )
    }
}

@Composable
private fun CombinedRegionRow(row: CombinedRegionStorageRow) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val (basemapText, _) = packStatusLabel(row.basemapStatus)
    val (sceneText, _) = packStatusLabel(row.sceneStatus)
    val worst = listOf(row.basemapStatus, row.sceneStatus).firstOrNull {
        it == RegionalPackStatus.DAMAGED || it == RegionalPackStatus.PARTIAL
    }
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent,
        leading = { leadingModifier ->
            Column(modifier = leadingModifier, verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(
                    text = stringResource(launchRegionNameRes(row.region)),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = stringResource(R.string.storage_layer_2d_fmt, basemapText, formatStorageBytes(row.basemapBytes)),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = policy.bodyMaxLines,
                )
                Text(
                    text = stringResource(R.string.storage_layer_3d_fmt, sceneText, formatStorageBytes(row.sceneBytes)),
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = policy.bodyMaxLines,
                )
                if (row.isExternallyManaged) {
                    Text(
                        text = stringResource(R.string.storage_store_managed),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = 1,
                    )
                }
            }
        },
    ) {
        if (worst != null) {
            val (text, color) = packStatusLabel(worst)
            CompactTagPill(text = text, color = color)
        } else {
            CompactTagPill(
                text = stringResource(R.string.storage_region_total_fmt, formatStorageBytes(row.totalBytes)),
                color = if (row.totalBytes > 0L) c.accentTeal else c.textSecondary,
            )
        }
    }
}

/**
 * Decision 2007: under a map's row, a line for each layer being downloaded or
 * just over with, and the one button it then has: to download what is not on the
 * device, to cancel, or to try again. Nothing for a layer with none of these.
 * Decision 2250: one that waits for the player says why, with a button of its
 * own above Cancel to have their say.
 */
@Composable
private fun RegionDownloadRows(region: LaunchStorageRegion, states: RegionDownloads, downloads: MapPackDownloadControls) {
    val c = AlongTheme.colors
    val regionName = stringResource(launchRegionNameRes(region))
    for (layer in MapPackLayer.entries) {
        val state = states[layer]
        val statusText = downloadStatusText(state)
        if (statusText != null) {
            Text(
                text = stringResource(
                    if (layer == MapPackLayer.BASEMAP) R.string.storage_download_2d_fmt else R.string.storage_download_3d_fmt,
                    statusText,
                ),
                color = when (state) {
                    is RegionDownloadUiState.Failed -> c.statusRed
                    is RegionDownloadUiState.PartiallyInstalled -> c.statusOrange
                    is RegionDownloadUiState.AwaitingConfirmation -> c.statusOrange
                    RegionDownloadUiState.Installed -> c.statusGreen
                    else -> c.textSecondary
                },
                style = AlongTheme.typography.microLabel,
            )
        }
        val progress = state.progress
        if (progress != null) {
            LinearProgressIndicator(
                progress = { progress },
                modifier = Modifier.fillMaxWidth(),
                color = c.accentTeal,
                trackColor = c.divider,
            )
        }
        if (state is RegionDownloadUiState.AwaitingConfirmation) {
            val label = stringResource(
                when (state.reason) {
                    PackConfirmationReason.WAITING_FOR_WIFI -> R.string.storage_download_use_mobile_action
                    PackConfirmationReason.PLAY_PERMISSION -> R.string.storage_download_allow_action
                },
            )
            val layerName = stringResource(
                if (layer == MapPackLayer.BASEMAP) R.string.storage_download_2d_fmt else R.string.storage_download_3d_fmt,
                label,
            )
            AlongActionButton(
                text = label,
                style = CtaStyle.TEAL,
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "$regionName · $layerName" },
                onClick = { downloads.onConfirm(region, layer) },
            )
        }
        val isOffered = layer in downloads.offered[region].orEmpty()
        val action = when {
            state.isUnderWay -> R.string.action_cancel
            state.isRetryable -> R.string.action_retry
            state == RegionDownloadUiState.Idle && isOffered ->
                if (layer == MapPackLayer.BASEMAP) R.string.storage_download_2d_action else R.string.storage_download_3d_action
            else -> null
        }
        if (action != null) {
            val label = stringResource(action)
            val layerName = stringResource(
                if (layer == MapPackLayer.BASEMAP) R.string.storage_download_2d_fmt else R.string.storage_download_3d_fmt,
                label,
            )
            AlongActionButton(
                text = label,
                style = CtaStyle.SECONDARY,
                // Every map has the same buttons: read aloud, each says whose it is.
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = "$regionName · $layerName" },
                onClick = { if (state.isUnderWay) downloads.onCancel(region, layer) else downloads.onStart(region, layer) },
            )
        }
    }
}

/**
 * Decision 2250: under a map's row, the button to take off the device what the
 * app store brought of it, asked for twice, and how that went. The map being
 * played stays: the row says so instead.
 */
@Composable
private fun RegionRemovalRow(
    region: LaunchStorageRegion,
    removal: RegionRemovalUiState,
    isRemovable: Boolean,
    isPlaying: Boolean,
    bytes: Long,
    isConfirming: Boolean,
    onAsk: () -> Unit,
    onKeep: () -> Unit,
    onRemove: () -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val regionName = stringResource(launchRegionNameRes(region))
    val (statusText, statusColor) = when (removal) {
        RegionRemovalUiState.Idle -> null to c.textSecondary
        RegionRemovalUiState.Removing -> stringResource(R.string.storage_remove_running) to c.textSecondary
        is RegionRemovalUiState.Removed ->
            stringResource(R.string.storage_remove_done_fmt, formatStorageBytes(removal.freedBytes)) to c.statusGreen
        RegionRemovalUiState.Failed -> stringResource(R.string.storage_remove_failed) to c.statusRed
    }
    if (statusText != null) {
        Text(text = statusText, color = statusColor, style = AlongTheme.typography.microLabel)
    }
    if (!isRemovable || removal == RegionRemovalUiState.Removing) return
    if (isPlaying) {
        Text(
            text = stringResource(R.string.storage_remove_in_use),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    } else if (!isConfirming) {
        val label = stringResource(R.string.storage_remove_action_fmt, formatStorageBytes(bytes))
        AlongActionButton(
            text = label,
            style = CtaStyle.SECONDARY,
            modifier = Modifier.fillMaxWidth().semantics { contentDescription = "$regionName · $label" },
            onClick = onAsk,
        )
    } else {
        Text(
            text = stringResource(R.string.storage_remove_confirm_fmt, regionName),
            color = c.textPrimary,
            style = AlongTheme.typography.bodyCompact,
        )
        AdaptiveActionPair(stacked = policy.stackActionButtons) { keepModifier, removeModifier ->
            CompactActionPill(
                label = stringResource(R.string.action_cancel),
                accent = c.textSecondary,
                bg = c.surfaceCard,
                onClick = onKeep,
                modifier = keepModifier,
            )
            CompactActionPill(
                label = stringResource(R.string.storage_remove_confirm_action),
                accent = c.statusRed,
                bg = c.statusRedBg,
                onClick = onRemove,
                modifier = removeModifier,
            )
        }
    }
}

/** Decision 2007: how a download goes or how it ended, `null` when there was none. */
@Composable
private fun downloadStatusText(state: RegionDownloadUiState): String? = when (state) {
    RegionDownloadUiState.Idle -> null
    RegionDownloadUiState.CheckingSpace -> stringResource(R.string.storage_download_preparing)
    is RegionDownloadUiState.AwaitingConfirmation -> stringResource(
        when (state.reason) {
            PackConfirmationReason.WAITING_FOR_WIFI -> R.string.storage_download_wait_wifi
            PackConfirmationReason.PLAY_PERMISSION -> R.string.storage_download_wait_permission
        },
    )
    is RegionDownloadUiState.Downloading -> {
        val bytes = if (state.totalBytes > 0L) {
            stringResource(
                R.string.storage_download_progress_fmt,
                formatStorageBytes(state.bytesDownloaded),
                formatStorageBytes(state.totalBytes),
            )
        } else {
            stringResource(R.string.storage_download_progress_unknown_fmt, formatStorageBytes(state.bytesDownloaded))
        }
        if (state.totalParts > 1) {
            stringResource(R.string.storage_download_part_fmt, state.activePartIndex + 1, state.totalParts) + " · " + bytes
        } else {
            bytes
        }
    }
    is RegionDownloadUiState.Verifying -> stringResource(R.string.storage_download_verifying)
    RegionDownloadUiState.Installed -> stringResource(R.string.storage_download_done)
    is RegionDownloadUiState.PartiallyInstalled ->
        pluralStringResource(R.plurals.storage_download_partial_fmt, state.failedFolderCount, state.failedFolderCount) +
            "\n" + downloadErrorText(state.reason)
    RegionDownloadUiState.Cancelled -> stringResource(R.string.storage_download_cancelled)
    is RegionDownloadUiState.Failed -> downloadErrorText(state)
}

@Composable
private fun downloadErrorText(failed: RegionDownloadUiState.Failed): String =
    if (failed.problemKind == PackDownloadErrorKind.INSUFFICIENT_SPACE) {
        stringResource(
            failed.problemKind.messageRes,
            formatStorageBytes(failed.requiredBytes ?: 0L),
            formatStorageBytes(failed.availableBytes ?: 0L),
        )
    } else {
        stringResource(failed.problemKind.messageRes)
    }

private fun launchRegionNameRes(region: LaunchStorageRegion): Int = when (region) {
    LaunchStorageRegion.TAIWAN -> R.string.storage_region_taiwan
    LaunchStorageRegion.HONG_KONG -> R.string.storage_region_hong_kong
    LaunchStorageRegion.FUKUOKA -> R.string.storage_region_kyushu
    LaunchStorageRegion.KANSAI -> R.string.storage_region_kansai
    LaunchStorageRegion.ROVANIEMI -> R.string.storage_region_rovaniemi
}

private fun regionNameRes(pack: RegionalM3daPack): Int = when (pack) {
    RegionalM3daPack.TAIPEI -> R.string.storage_region_taipei
    RegionalM3daPack.TAIPEI_NORTH -> R.string.storage_region_taipei_north
    RegionalM3daPack.TAIWAN_SOUTH -> R.string.storage_region_taiwan_south
    RegionalM3daPack.KANSAI -> R.string.storage_region_kansai
    RegionalM3daPack.KYUSHU -> R.string.storage_region_kyushu
    RegionalM3daPack.HONG_KONG -> R.string.storage_region_hong_kong
    RegionalM3daPack.ROVANIEMI -> R.string.storage_region_rovaniemi
}

@Composable
private fun SourcesCard(content: @Composable () -> Unit) {
    val c = AlongTheme.colors
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, c.divider),
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
            verticalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            content()
        }
    }
}

/**
 * Decision 1406: two controls side by side (the first [firstWeight] times as
 * wide), or one above the other at full width when [stacked].
 */
@Composable
private fun AdaptiveActionPair(
    stacked: Boolean,
    firstWeight: Float = 1f,
    content: @Composable (first: Modifier, second: Modifier) -> Unit,
) {
    if (stacked) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            content(Modifier.fillMaxWidth(), Modifier.fillMaxWidth())
        }
    } else {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            content(Modifier.weight(firstWeight), Modifier.weight(1f))
        }
    }
}

/** Decision 1406: choice tiles in one row, or a single full-width column when [columns] is 1. */
@Composable
private fun AdaptiveChoiceTiles(
    columns: Int,
    content: @Composable (tileModifier: Modifier) -> Unit,
) {
    if (columns <= 1) {
        Column(
            modifier = Modifier.fillMaxWidth().selectableGroup(),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            content(Modifier.fillMaxWidth())
        }
    } else {
        Row(
            modifier = Modifier.fillMaxWidth().selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            content(Modifier.weight(1f))
        }
    }
}

@Composable
internal fun InteractiveFilterChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    // Decision 1406: the compact chip is drawn inside a 48 dp touch target.
    AlongTouchTargetBox(
        onClick = onClick,
        role = Role.RadioButton,
        modifier = Modifier.semantics { this.selected = selected },
    ) {
        Box(
            modifier = Modifier
                .clip(shape)
                .background(if (selected) c.accentTeal else c.surfaceInset, shape)
                .border(1.dp, if (selected) c.accentTeal else c.divider, shape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            Text(
                text = label,
                color = if (selected) c.onAccentTeal else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

@Composable
private fun CompactTagPill(text: String, color: Color) {
    val c = AlongTheme.colors
    val alpha = if (c.isDark) 0.24f else 0.14f
    val fg = remember(color, c) { c.tagInk(color, alpha, ink = if (c.isDark) lerp(color, Color.White, 0.42f) else color) }
    Box(
        modifier = Modifier
            .background(color.copy(alpha = alpha), RoundedCornerShape(6.dp))
            .border(1.dp, fg.copy(alpha = 0.45f), RoundedCornerShape(6.dp))
            .padding(horizontal = 6.dp, vertical = 2.dp),
    ) {
        Text(
            text = text,
            color = fg,
            style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = 1,
            softWrap = false,
        )
    }
}

@Composable
internal fun StepperButton(
    label: String,
    description: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(7.dp)
    // Decision 1406: was a 28 dp tap square; now a 34 dp face in a 48 dp target.
    AlongTouchTargetBox(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.semantics { contentDescription = description },
    ) {
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(shape)
                .background(if (enabled) c.surfaceCard else c.surfaceChip, shape)
                .border(1.dp, if (enabled) c.borderStrong else c.divider, shape),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = label,
                color = if (enabled) c.textPrimary else c.textTertiary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 14.sp, fontWeight = FontWeight.Bold),
                maxLines = 1,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

@Composable
private fun CompactActionPill(
    label: String,
    accent: Color,
    bg: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(8.dp)
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val labelLines = actionLabelMaxLines(LocalDensity.current.fontScale)
    Box(
        modifier = modifier
            // Decision 1406: was 32 dp tall.
            .defaultMinSize(minWidth = MIN_TOUCH_TARGET_DP, minHeight = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .background(bg, shape)
            .border(if (hovered) 1.5.dp else 1.dp, accent.copy(alpha = 0.65f), shape)
            .alongPointerHover(interactionSource)
            .clickable(interactionSource = interactionSource, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 5.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = accent,
            style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
            maxLines = labelLines,
            softWrap = labelLines > 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Decision 1741: the player-facing name of a launch map. */
internal fun regionNameRes(regionId: String): Int = when (regionId) {
    "hongKong" -> R.string.region_pick_name_hongkong
    "fukuoka" -> R.string.region_pick_name_fukuoka
    "jp-kansai" -> R.string.region_pick_name_kansai
    "rovaniemi" -> R.string.region_pick_name_rovaniemi
    else -> R.string.region_pick_name_taiwan
}

/**
 * Decision 1741: a new game on any of the five launch maps. Rovaniemi is always
 * free; with no free map chosen, the first paid map started becomes it (a second
 * tap confirms, since the choice is kept); the others then wait for Unlock All Maps.
 */
@Composable
private fun RegionPickerSection(
    picker: RegionPickerState,
    managementMode: Boolean,
    onStart: (label: String, regionId: String, managementMode: Boolean) -> Unit,
) {
    val c = AlongTheme.colors
    var confirmingFreePick by remember { mutableStateOf<String?>(null) }
    Text(
        text = stringResource(R.string.region_pick_heading),
        color = c.textSecondary,
        style = AlongTheme.typography.microLabel,
    )
    for (row in picker.rows) {
        val title = stringResource(regionNameRes(row.regionId))
        val subtitle = stringResource(
            when (row.status) {
                RegionPickStatus.ALWAYS_FREE -> R.string.region_pick_always_free
                RegionPickStatus.OWNED -> R.string.region_pick_owned
                RegionPickStatus.FREE_PICK_AVAILABLE -> R.string.region_pick_free_first
                RegionPickStatus.LOCKED -> R.string.region_pick_locked
            },
        )
        val confirming = confirmingFreePick == row.regionId
        val actionLabel = stringResource(
            when {
                row.status == RegionPickStatus.LOCKED -> R.string.region_pick_locked_action
                row.status != RegionPickStatus.FREE_PICK_AVAILABLE -> R.string.new_game_start_action
                confirming -> R.string.region_pick_confirm_free
                else -> R.string.region_pick_start_free
            },
        )
        NewGameLauncherRow(
            title = title,
            subtitle = subtitle,
            actionLabel = actionLabel,
            enabled = row.canStart,
            onShowUnlock = LocalMapUnlock.current?.onOpen,
            onStart = {
                if (row.status == RegionPickStatus.FREE_PICK_AVAILABLE && !confirming) {
                    confirmingFreePick = row.regionId
                } else {
                    confirmingFreePick = null
                    onStart(title, row.regionId, managementMode)
                }
            },
        )
    }
    val chosen = picker.chosenFreeMap
    if (picker.paywallActive && chosen != null && !picker.unlockedAll) {
        Text(
            text = stringResource(
                R.string.region_pick_unlock_note_fmt,
                stringResource(regionNameRes(LaunchRegions.regionIdOf(chosen))),
            ),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
}

@Composable
private fun NewGameLauncherRow(
    title: String,
    subtitle: String,
    actionLabel: String,
    onStart: () -> Unit,
    /** Decision 1741: a map not yet owned shows why instead of a start button. */
    enabled: Boolean = true,
    /** Decision 2556: and the way to its purchase page, where there is a store to buy it from. */
    onShowUnlock: (() -> Unit)? = null,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, c.divider),
    ) {
        // Decision 1406: the start action drops under the text in narrow cards
        // and at large font scales.
        AlongAdaptiveRow(
            stacked = policy.stackTrailingContent,
            spacing = 8.dp,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp),
            leading = { leadingModifier ->
                Column(
                    modifier = leadingModifier,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = title,
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
                        maxLines = policy.titleMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        text = subtitle,
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                        maxLines = policy.bodyMaxLines,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            },
        ) {
            if (enabled) {
                CompactActionPill(
                    label = actionLabel,
                    accent = c.accentTealOnTint,
                    bg = c.accentTeal.copy(alpha = 0.14f),
                    onClick = onStart,
                    modifier = if (policy.stackTrailingContent) Modifier.fillMaxWidth() else Modifier,
                )
            } else if (onShowUnlock != null) {
                CompactActionPill(
                    label = stringResource(R.string.unlock_see_details),
                    accent = c.textPrimary,
                    bg = c.surfaceCard,
                    onClick = onShowUnlock,
                    modifier = if (policy.stackTrailingContent) Modifier.fillMaxWidth() else Modifier,
                )
            } else {
                Text(
                    text = actionLabel,
                    color = c.textTertiary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                )
            }
        }
    }
}

@Composable
private fun RenderTierTile(
    title: String,
    subtitle: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(10.dp)
    Surface(
        modifier = modifier
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .alongPointerHover(interactionSource)
            // Decision 1955: one of a group, said as chosen or not.
            .selectable(
                selected = selected,
                interactionSource = interactionSource,
                indication = null,
                role = Role.RadioButton,
                onClick = onClick,
            ),
        shape = shape,
        color = when {
            selected -> c.surfaceChip
            hovered -> c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset)
            else -> c.surfaceInset
        },
        border = BorderStroke(
            if (selected || hovered) 1.5.dp else 1.dp,
            when {
                selected -> c.accentTeal
                hovered -> c.accentTeal.copy(alpha = 0.65f)
                else -> c.divider
            },
        ),
    ) {
        Column(
            modifier = Modifier.padding(8.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = title,
                    color = if (selected) c.accentTeal else c.textPrimary,
                    style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                    maxLines = policy.titleMaxLines,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (selected) {
                    Box(
                        modifier = Modifier
                            .size(14.dp)
                            .clip(CircleShape)
                            .background(c.accentTeal, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.onAccentTeal, size = 9.dp)
                    }
                }
            }
            Text(
                text = subtitle,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel.copy(fontSize = 9.sp, lineHeight = 11.sp),
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun ThemeSwatchTile(
    title: String,
    subtitle: String,
    swatchBg: Color,
    swatchSplitRight: Color?,
    swatchAccent: Color,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(10.dp)
    Surface(
        modifier = modifier
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .alongPointerHover(interactionSource)
            // Decision 1955: one of a group, said as chosen or not.
            .selectable(
                selected = selected,
                interactionSource = interactionSource,
                indication = null,
                role = Role.RadioButton,
                onClick = onClick,
            ),
        shape = shape,
        color = when {
            selected -> c.surfaceChip
            hovered -> c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset)
            else -> c.surfaceInset
        },
        border = BorderStroke(
            if (selected || hovered) 1.5.dp else 1.dp,
            when {
                selected -> c.accentTeal
                hovered -> c.accentTeal.copy(alpha = 0.65f)
                else -> c.divider
            },
        ),
    ) {
        Column(
            modifier = Modifier.padding(8.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(width = 32.dp, height = 16.dp)
                        .clip(RoundedCornerShape(4.dp))
                        .background(swatchBg, RoundedCornerShape(4.dp))
                        .border(1.dp, c.borderStrong, RoundedCornerShape(4.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    if (swatchSplitRight != null) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .fillMaxHeight()
                                .fillMaxWidth(0.5f)
                                .background(swatchSplitRight),
                        )
                    }
                    Box(Modifier.size(width = 14.dp, height = 4.dp).background(swatchAccent, RoundedCornerShape(2.dp)))
                }
                if (selected) {
                    Box(
                        modifier = Modifier
                            .size(14.dp)
                            .clip(CircleShape)
                            .background(c.accentTeal, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.onAccentTeal, size = 9.dp)
                    }
                }
            }
            Text(
                text = title,
                color = c.textPrimary,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel.copy(fontSize = 9.sp, lineHeight = 11.sp),
                maxLines = policy.bodyMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
internal fun InteractiveSwitchRow(
    title: String,
    /** `null` where a longer text stands under the row instead. */
    subtitle: String?,
    pillText: String,
    isOn: Boolean,
    enabled: Boolean = true,
    onToggle: () -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = MIN_TOUCH_TARGET_DP)
            .clip(shape)
            .alongPointerHover(interactionSource)
            .toggleable(
                value = isOn,
                interactionSource = interactionSource,
                indication = null,
                enabled = enabled,
                role = Role.Switch,
                onValueChange = { onToggle() },
            )
            .padding(vertical = 2.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 8.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                color = if (!enabled) c.textTertiary else if (hovered) c.accentTeal else c.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
            )
            if (subtitle != null) {
                Text(
                    text = subtitle,
                    color = c.textTertiary,
                    style = AlongTheme.typography.microLabel,
                    maxLines = policy.bodyMaxLines,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        Box(
            modifier = Modifier
                .background(if (isOn) c.accentTeal.copy(alpha = 0.20f) else c.surfaceCard, shape)
                .border(1.dp, if (isOn || hovered) c.accentTeal else c.divider, shape)
                .padding(horizontal = 9.dp, vertical = 5.dp),
        ) {
            Text(
                text = pillText,
                color = if (isOn) c.accentTealOnTint else c.textTertiary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
            )
        }
    }
}
