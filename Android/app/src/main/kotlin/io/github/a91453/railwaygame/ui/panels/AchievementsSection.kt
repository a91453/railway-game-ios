package io.github.a91453.railwaygame.ui.panels

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AchievementCategory
import io.github.a91453.railwaygame.AchievementDefinition
import io.github.a91453.railwaygame.AchievementEvaluationSource
import io.github.a91453.railwaygame.AchievementIneligibilityReason
import io.github.a91453.railwaygame.AchievementRowState
import io.github.a91453.railwaygame.AchievementUnlockFilter
import io.github.a91453.railwaygame.AchievementsStore
import io.github.a91453.railwaygame.AchievementsViewState
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.CareerGoalKind
import io.github.a91453.railwaygame.CareerMilestoneCardState
import io.github.a91453.railwaygame.CareerMilestoneDataSource
import io.github.a91453.railwaygame.CareerMilestonesSnapshot
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme

// Decision 2480: Career milestones and permanent 41-achievement browser
// embedded inside GoalsPanel.kt (no nested vertical scroller — the HUD sheet
// container scrolls vertically).

/** String resources for one achievement entry, keyed exhaustively by canonical iOS ID. */
internal data class AchievementTextRes(
    @param:StringRes val title: Int,
    @param:StringRes val detail: Int,
    @param:StringRes val how: Int,
)

internal object AchievementTextCatalog {
    private val map: Map<String, AchievementTextRes> = mapOf(
        "firstFare" to AchievementTextRes(R.string.ach_first_fare_title, R.string.ach_first_fare_detail, R.string.ach_first_fare_how),
        "riders1k" to AchievementTextRes(R.string.ach_riders_1k_title, R.string.ach_riders_1k_detail, R.string.ach_riders_1k_how),
        "riders10k" to AchievementTextRes(R.string.ach_riders_10k_title, R.string.ach_riders_10k_detail, R.string.ach_riders_10k_how),
        "riders100k" to AchievementTextRes(R.string.ach_riders_100k_title, R.string.ach_riders_100k_detail, R.string.ach_riders_100k_how),
        "riders1m" to AchievementTextRes(R.string.ach_riders_1m_title, R.string.ach_riders_1m_detail, R.string.ach_riders_1m_how),
        "track10" to AchievementTextRes(R.string.ach_track_10_title, R.string.ach_track_10_detail, R.string.ach_track_10_how),
        "track50" to AchievementTextRes(R.string.ach_track_50_title, R.string.ach_track_50_detail, R.string.ach_track_50_how),
        "track200" to AchievementTextRes(R.string.ach_track_200_title, R.string.ach_track_200_detail, R.string.ach_track_200_how),
        "track1000" to AchievementTextRes(R.string.ach_track_1000_title, R.string.ach_track_1000_detail, R.string.ach_track_1000_how),
        "longLine" to AchievementTextRes(R.string.ach_long_line_title, R.string.ach_long_line_detail, R.string.ach_long_line_how),
        "stoppingLine" to AchievementTextRes(R.string.ach_stopping_line_title, R.string.ach_stopping_line_detail, R.string.ach_stopping_line_how),
        "earlyBird" to AchievementTextRes(R.string.ach_early_bird_title, R.string.ach_early_bird_detail, R.string.ach_early_bird_how),
        "nightOwl" to AchievementTextRes(R.string.ach_night_owl_title, R.string.ach_night_owl_detail, R.string.ach_night_owl_how),
        "ringLine" to AchievementTextRes(R.string.ach_ring_line_title, R.string.ach_ring_line_detail, R.string.ach_ring_line_how),
        "hub" to AchievementTextRes(R.string.ach_hub_title, R.string.ach_hub_detail, R.string.ach_hub_how),
        "highSpeed" to AchievementTextRes(R.string.ach_high_speed_title, R.string.ach_high_speed_detail, R.string.ach_high_speed_how),
        "fleet20" to AchievementTextRes(R.string.ach_fleet_20_title, R.string.ach_fleet_20_detail, R.string.ach_fleet_20_how),
        "stations25" to AchievementTextRes(R.string.ach_stations_25_title, R.string.ach_stations_25_detail, R.string.ach_stations_25_how),
        "stations50" to AchievementTextRes(R.string.ach_stations_50_title, R.string.ach_stations_50_detail, R.string.ach_stations_50_how),
        "stations100" to AchievementTextRes(R.string.ach_stations_100_title, R.string.ach_stations_100_detail, R.string.ach_stations_100_how),
        "firstBuilding" to AchievementTextRes(R.string.ach_first_building_title, R.string.ach_first_building_detail, R.string.ach_first_building_how),
        "firstFreight" to AchievementTextRes(R.string.ach_first_freight_title, R.string.ach_first_freight_detail, R.string.ach_first_freight_how),
        "cityPlanner" to AchievementTextRes(R.string.ach_city_planner_title, R.string.ach_city_planner_detail, R.string.ach_city_planner_how),
        "firstTile" to AchievementTextRes(R.string.ach_first_tile_title, R.string.ach_first_tile_detail, R.string.ach_first_tile_how),
        "tower" to AchievementTextRes(R.string.ach_tower_title, R.string.ach_tower_detail, R.string.ach_tower_how),
        "typhoonSeason" to AchievementTextRes(R.string.ach_typhoon_season_title, R.string.ach_typhoon_season_detail, R.string.ach_typhoon_season_how),
        "challengeGold" to AchievementTextRes(R.string.ach_challenge_gold_title, R.string.ach_challenge_gold_detail, R.string.ach_challenge_gold_how),
        "pingxi" to AchievementTextRes(R.string.ach_pingxi_title, R.string.ach_pingxi_detail, R.string.ach_pingxi_how),
        "liuMingchuan" to AchievementTextRes(R.string.ach_liu_mingchuan_title, R.string.ach_liu_mingchuan_detail, R.string.ach_liu_mingchuan_how),
        "firstTourists" to AchievementTextRes(R.string.ach_first_tourists_title, R.string.ach_first_tourists_detail, R.string.ach_first_tourists_how),
        "tourists100k" to AchievementTextRes(R.string.ach_tourists_100k_title, R.string.ach_tourists_100k_detail, R.string.ach_tourists_100k_how),
        "souvenirShop" to AchievementTextRes(R.string.ach_souvenir_shop_title, R.string.ach_souvenir_shop_detail, R.string.ach_souvenir_shop_how),
        "fiveStars" to AchievementTextRes(R.string.ach_five_stars_title, R.string.ach_five_stars_detail, R.string.ach_five_stars_how),
        "firstSubsidiary" to AchievementTextRes(R.string.ach_first_subsidiary_title, R.string.ach_first_subsidiary_detail, R.string.ach_first_subsidiary_how),
        "allBusinesses" to AchievementTextRes(R.string.ach_all_businesses_title, R.string.ach_all_businesses_detail, R.string.ach_all_businesses_how),
        "businessProfit" to AchievementTextRes(R.string.ach_business_profit_title, R.string.ach_business_profit_detail, R.string.ach_business_profit_how),
        "mixedFleet" to AchievementTextRes(R.string.ach_mixed_fleet_title, R.string.ach_mixed_fleet_detail, R.string.ach_mixed_fleet_how),
        "longTrain" to AchievementTextRes(R.string.ach_long_train_title, R.string.ach_long_train_detail, R.string.ach_long_train_how),
        "fleetInvestment" to AchievementTextRes(R.string.ach_fleet_investment_title, R.string.ach_fleet_investment_detail, R.string.ach_fleet_investment_how),
        "yearEndAllA" to AchievementTextRes(R.string.ach_year_end_all_a_title, R.string.ach_year_end_all_a_detail, R.string.ach_year_end_all_a_how),
        "profitGrowth3" to AchievementTextRes(R.string.ach_profit_growth_3_title, R.string.ach_profit_growth_3_detail, R.string.ach_profit_growth_3_how),
    )

    fun of(id: String): AchievementTextRes? = map[id]

    fun allMappedIds(): Set<String> = map.keys

    @StringRes
    fun categoryLabel(category: AchievementCategory): Int = when (category) {
        AchievementCategory.RIDERSHIP -> R.string.ach_cat_ridership
        AchievementCategory.NETWORK -> R.string.ach_cat_network
        AchievementCategory.COMPANY_CITY -> R.string.ach_cat_company_city
        AchievementCategory.CHALLENGES -> R.string.ach_cat_challenges
        AchievementCategory.TOURISM -> R.string.ach_cat_tourism
        AchievementCategory.ENTERPRISE_FINANCE -> R.string.ach_cat_enterprise_finance
    }

    @StringRes
    fun ineligibilityText(reason: AchievementIneligibilityReason): Int = when (reason) {
        AchievementIneligibilityReason.UNLIMITED_FUNDS -> R.string.ach_note_unlimited_funds
        AchievementIneligibilityReason.EASED_RULES -> R.string.ach_note_eased_rules
        AchievementIneligibilityReason.WHOLE_TAIWAN -> R.string.ach_note_whole_taiwan
        AchievementIneligibilityReason.WHOLE_MAP_OPEN -> R.string.ach_note_whole_map
        AchievementIneligibilityReason.DEMO_GAME -> R.string.ach_note_demo
        AchievementIneligibilityReason.TUTORIAL_OR_LESSON -> R.string.ach_note_tutorial
    }

    @StringRes
    fun storeNoticeText(notice: AchievementsStore.Notice): Int = when (notice) {
        AchievementsStore.Notice.NEWER_VERSION -> R.string.ach_notice_newer_version
        AchievementsStore.Notice.DAMAGED_RESET -> R.string.ach_notice_damaged_reset
        AchievementsStore.Notice.UNREADABLE -> R.string.ach_notice_unreadable
        AchievementsStore.Notice.WRITE_FAILED -> R.string.ach_notice_write_failed
    }
}

@Composable
internal fun CareerMilestonesSection(snapshot: CareerMilestonesSnapshot) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = stringResource(R.string.career_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.semantics { heading() },
        )
        SectionCard {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
                Text(
                    text = stringResource(R.string.career_summary_fmt, snapshot.achievedCount, snapshot.totalCount),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                )
                AlongMeterBar(
                    fraction = snapshot.overallFraction,
                    fillColor = c.statusGreen,
                    trackColor = c.surfaceChip,
                )
                Text(
                    text = stringResource(
                        if (snapshot.isManagedCompany && !snapshot.unlimitedFunds) {
                            R.string.career_subtitle_managed
                        } else {
                            R.string.career_subtitle_free
                        },
                    ),
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            }
        }
        SectionCard {
            for (milestone in snapshot.milestones) {
                CareerMilestoneRow(milestone = milestone)
            }
        }
    }
}

@Composable
private fun CareerMilestoneRow(milestone: CareerMilestoneCardState) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val titleRes = when (milestone.kind) {
        CareerGoalKind.POPULATION -> R.string.career_population_title
        CareerGoalKind.EQUITY -> R.string.career_equity_title
        CareerGoalKind.FULL_MUSEUM -> R.string.career_museum_title
        CareerGoalKind.ALL_LINES_PROFITABLE -> R.string.career_profitable_title
        CareerGoalKind.ACQUIRE_ALL_REAL_LINES -> R.string.career_real_lines_title
    }
    val detailRes = when (milestone.kind) {
        CareerGoalKind.POPULATION -> R.string.career_population_detail
        CareerGoalKind.EQUITY -> R.string.career_equity_detail
        CareerGoalKind.FULL_MUSEUM -> R.string.career_museum_detail
        CareerGoalKind.ALL_LINES_PROFITABLE -> R.string.career_profitable_detail
        CareerGoalKind.ACQUIRE_ALL_REAL_LINES -> R.string.career_real_lines_detail
    }
    val progressText = when (milestone.kind) {
        CareerGoalKind.POPULATION -> stringResource(
            R.string.career_population_progress_fmt,
            AdvisorText.grouped(milestone.current),
            AdvisorText.grouped(milestone.target),
        )
        CareerGoalKind.EQUITY -> stringResource(
            R.string.career_equity_progress_fmt,
            AdvisorText.moneyText(milestone.current),
            AdvisorText.moneyText(milestone.target),
        )
        CareerGoalKind.FULL_MUSEUM -> stringResource(
            R.string.career_museum_progress_fmt,
            milestone.current.toInt(),
            milestone.target.toInt(),
        )
        CareerGoalKind.ALL_LINES_PROFITABLE -> stringResource(
            R.string.career_profitable_progress_fmt,
            milestone.profitablePassengerLines,
            milestone.target.toInt(),
        )
        CareerGoalKind.ACQUIRE_ALL_REAL_LINES -> {
            val total = milestone.totalRealLines
            if (total != null && total > 0) {
                stringResource(R.string.career_real_lines_progress_fmt, milestone.acquiredRealLines, total)
            } else {
                stringResource(R.string.career_real_lines_count_fmt, milestone.acquiredRealLines)
            }
        }
    }

    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
        modifier = Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) {},
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(28.dp)
                .background(if (milestone.isAchieved) c.statusGreenBg else c.surfaceChip, CircleShape)
                .border(1.dp, if (milestone.isAchieved) c.statusGreen else c.divider, CircleShape),
        ) {
            AlongGlyphIcon(
                glyph = if (milestone.isAchieved) AlongGlyph.Check else AlongGlyph.Target,
                tint = if (milestone.isAchieved) c.statusGreen else c.textTertiary,
                size = 14.dp,
            )
        }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.weight(1f)) {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leading ->
                    Text(
                        text = stringResource(titleRes),
                        color = c.textPrimary,
                        style = AlongTheme.typography.bodyCompact,
                        fontWeight = FontWeight.SemiBold,
                        modifier = leading,
                    )
                },
                trailing = {
                    if (milestone.isAchieved) {
                        AlongStatusBadge(
                            text = stringResource(R.string.career_status_reached),
                            tone = StatusTone.ON_TIME,
                        )
                    } else {
                        Text(
                            text = stringResource(R.string.career_status_in_progress),
                            color = c.textTertiary,
                            style = AlongTheme.typography.chipLabel,
                        )
                    }
                },
            )
            Text(
                text = stringResource(detailRes),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
            AlongMeterBar(
                fraction = milestone.fraction,
                fillColor = if (milestone.isAchieved) c.statusGreen else c.accentTeal,
                trackColor = c.surfaceChip,
            )
            Text(
                text = progressText,
                color = if (milestone.isAchieved) c.statusGreen else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
            when (milestone.dataSource) {
                CareerMilestoneDataSource.ESTIMATED_CASH_EQUITY -> {
                    Text(
                        text = stringResource(R.string.career_source_cash_estimate),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
                CareerMilestoneDataSource.PENDING_C_ABI -> {
                    Text(
                        text = stringResource(R.string.career_source_pending),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
                CareerMilestoneDataSource.LIVE_ANDROID -> Unit
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AchievementsCatalogSection(
    viewState: AchievementsViewState,
    storeNotice: AchievementsStore.Notice?,
    recentlyUnlocked: List<AchievementDefinition>,
    onSelectCategory: (AchievementCategory?) -> Unit,
    onSelectFilter: (AchievementUnlockFilter) -> Unit,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = stringResource(R.string.ach_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier.semantics { heading() },
        )

        // Summary card
        SectionCard {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leading ->
                    Text(
                        text = stringResource(R.string.ach_summary_count_fmt, viewState.unlockedCount, viewState.totalCount),
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle,
                        modifier = leading,
                    )
                },
                trailing = {
                    Text(
                        text = stringResource(R.string.ach_summary_points_fmt, viewState.earnedPoints, viewState.totalPoints),
                        color = c.accentGoldText,
                        style = AlongTheme.typography.chipLabel,
                    )
                },
            )
            AlongMeterBar(
                fraction = viewState.overallFraction,
                fillColor = c.statusGreen,
                trackColor = c.surfaceChip,
            )
            viewState.ineligibilityReason?.let { reason ->
                NoticeStrip(
                    text = stringResource(AchievementTextCatalog.ineligibilityText(reason)),
                    fg = c.statusOrange,
                    bg = c.statusOrangeBg,
                )
            }
            storeNotice?.let { notice ->
                NoticeStrip(
                    text = stringResource(AchievementTextCatalog.storeNoticeText(notice)),
                    fg = c.statusOrange,
                    bg = c.statusOrangeBg,
                )
            }
            if (recentlyUnlocked.isNotEmpty()) {
                val firstRes = AchievementTextCatalog.of(recentlyUnlocked[0].id)
                val firstTitle = firstRes?.let { stringResource(it.title) } ?: recentlyUnlocked[0].id
                val bannerText = if (recentlyUnlocked.size == 1) {
                    stringResource(R.string.ach_newly_unlocked_fmt, firstTitle)
                } else {
                    stringResource(R.string.ach_newly_unlocked_many_fmt, firstTitle, recentlyUnlocked.size - 1)
                }
                NoticeStrip(
                    text = bannerText,
                    fg = c.statusGreen,
                    bg = c.statusGreenBg,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )
            }
        }

        // Status filter chips (48 dp minimum touch targets)
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            for (filter in AchievementUnlockFilter.entries) {
                val label = stringResource(
                    when (filter) {
                        AchievementUnlockFilter.ALL -> R.string.ach_filter_all
                        AchievementUnlockFilter.UNLOCKED -> R.string.ach_filter_unlocked
                        AchievementUnlockFilter.LOCKED -> R.string.ach_filter_locked
                    },
                )
                AchievementFilterChip(
                    label = label,
                    selected = viewState.unlockFilter == filter,
                    onClick = { onSelectFilter(filter) },
                )
            }
        }

        // Category filter chips (48 dp minimum touch targets)
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            AchievementFilterChip(
                label = stringResource(R.string.ach_cat_all_fmt, viewState.unlockedCount, viewState.totalCount),
                selected = viewState.selectedCategory == null,
                onClick = { onSelectCategory(null) },
            )
            for (cat in viewState.categories) {
                val catName = stringResource(AchievementTextCatalog.categoryLabel(cat.category))
                AchievementFilterChip(
                    label = stringResource(R.string.ach_cat_count_fmt, catName, cat.unlockedCount, cat.totalCount),
                    selected = viewState.selectedCategory == cat.category,
                    onClick = { onSelectCategory(cat.category) },
                )
            }
        }

        // Achievement rows (plain Column — the host HUD sheet scrolls vertically)
        SectionCard {
            if (viewState.items.isEmpty()) {
                Text(
                    text = stringResource(R.string.ach_empty_filtered),
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            } else {
                for (row in viewState.items) {
                    AchievementItemRow(row = row)
                }
            }
            Text(
                text = stringResource(R.string.ach_footer),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
    }
}

@Composable
private fun AchievementItemRow(row: AchievementRowState) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val res = AchievementTextCatalog.of(row.definition.id)
    val titleText = res?.let { stringResource(it.title) } ?: row.definition.id
    val detailText = res?.let { stringResource(it.detail) } ?: ""
    val howText = res?.let { stringResource(it.how) } ?: ""
    val pointsText = stringResource(R.string.ach_points_badge_fmt, row.definition.points)

    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
        modifier = Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) {},
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(28.dp)
                .background(if (row.isUnlocked) c.statusGreenBg else c.surfaceChip, CircleShape)
                .border(1.dp, if (row.isUnlocked) c.statusGreen else c.divider, CircleShape),
        ) {
            AlongGlyphIcon(
                glyph = if (row.isUnlocked) AlongGlyph.Check else AlongGlyph.Star,
                tint = if (row.isUnlocked) c.statusGreen else c.textTertiary,
                size = 14.dp,
            )
        }
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.weight(1f)) {
            AlongAdaptiveRow(
                stacked = policy.stackTrailingContent,
                leading = { leading ->
                    Text(
                        text = titleText,
                        color = c.textPrimary,
                        style = AlongTheme.typography.bodyCompact,
                        fontWeight = FontWeight.SemiBold,
                        modifier = leading,
                    )
                },
                trailing = {
                    Text(
                        text = pointsText,
                        color = if (row.isUnlocked) c.statusGreen else c.accentGoldText,
                        style = AlongTheme.typography.chipLabel,
                        maxLines = 1,
                        softWrap = false,
                    )
                },
            )
            if (detailText.isNotEmpty()) {
                Text(
                    text = detailText,
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                )
            }
            if (row.isUnlocked) {
                val dateText = row.unlockedDateText
                Text(
                    text = if (dateText != null) {
                        stringResource(R.string.ach_unlocked_date_fmt, dateText)
                    } else {
                        stringResource(R.string.ach_unlocked_label)
                    },
                    color = c.statusGreen,
                    style = AlongTheme.typography.chipLabel,
                )
            } else {
                val progress = row.progress
                val progressText = row.progressText
                if (row.definition.evaluationSource == AchievementEvaluationSource.LIVE_ANDROID &&
                    progress != null &&
                    progressText != null
                ) {
                    AlongMeterBar(
                        fraction = progress.fraction,
                        fillColor = c.accentTeal,
                        trackColor = c.surfaceChip,
                    )
                    Text(
                        text = progressText,
                        color = c.textSecondary,
                        style = AlongTheme.typography.chipLabel,
                    )
                } else if (row.definition.evaluationSource == AchievementEvaluationSource.PENDING_C_ABI) {
                    Text(
                        text = stringResource(R.string.ach_pending_tracking_note),
                        color = c.textTertiary,
                        style = AlongTheme.typography.microLabel,
                    )
                } else {
                    Text(
                        text = stringResource(R.string.ach_locked_label),
                        color = c.textTertiary,
                        style = AlongTheme.typography.chipLabel,
                    )
                }
            }
            if (howText.isNotEmpty()) {
                Text(
                    text = howText,
                    color = c.textSecondary,
                    style = AlongTheme.typography.microLabel,
                )
            }
        }
    }
}

@Composable
private fun AchievementFilterChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(999.dp)
    val bg = if (selected) {
        c.accentTeal.copy(alpha = 0.16f).compositeOver(c.surfaceInset)
    } else {
        c.surfaceChip
    }
    val fg = if (selected) c.accentTealOnTint else c.textSecondary
    val border = if (selected) c.accentTeal else c.divider
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .sizeIn(minWidth = MIN_TOUCH_TARGET_DP, minHeight = MIN_TOUCH_TARGET_DP)
            .selectable(
                selected = selected,
                role = Role.Button,
                onClick = onClick,
            ),
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .clip(shape)
                .background(bg, shape)
                .border(1.dp, border, shape)
                .padding(horizontal = 12.dp, vertical = 6.dp),
        ) {
            Text(
                text = label,
                color = fg,
                style = AlongTheme.typography.chipLabel,
            )
        }
    }
}

@Composable
private fun NoticeStrip(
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
private fun SectionCard(content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}
