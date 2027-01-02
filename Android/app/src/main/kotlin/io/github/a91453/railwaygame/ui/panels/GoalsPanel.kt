package io.github.a91453.railwaygame.ui.panels

import androidx.annotation.StringRes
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AchievementCategory
import io.github.a91453.railwaygame.AchievementDefinition
import io.github.a91453.railwaygame.AchievementFacts
import io.github.a91453.railwaygame.AchievementUnlockFilter
import io.github.a91453.railwaygame.AchievementsEngine
import io.github.a91453.railwaygame.AchievementsStore
import io.github.a91453.railwaygame.GoalsAchievementsPresenter
import io.github.a91453.railwaygame.GoalsPanelTab
import io.github.a91453.railwaygame.InsolvencyBannerState
import io.github.a91453.railwaygame.InsolvencyGuard
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.LocalReduceMotion
import io.github.a91453.railwaygame.MiniMapLineStops
import io.github.a91453.railwaygame.NextStep
import io.github.a91453.railwaygame.NextStepProgress
import io.github.a91453.railwaygame.NextStepsEngine
import io.github.a91453.railwaygame.OpeningEventEngine
import io.github.a91453.railwaygame.OpeningEventRecords
import io.github.a91453.railwaygame.OpeningFestival
import io.github.a91453.railwaygame.OpeningMission
import io.github.a91453.railwaygame.OpeningNotice
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.WorldEconomySummary
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.AlongSegmentedTabs
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext

// Decision 2223: the goals: the opening festival's card while it is on by the
// device's date, and a managed game's next steps.

/** What the goals panel reads and does. */
class GoalsPanelProps internal constructor(
    internal val festival: OpeningFestival,
    internal val economyFlow: StateFlow<WorldEconomySummary?>,
    internal val linesFlow: StateFlow<List<LineSummary>>,
    internal val lineStopsFlow: StateFlow<Map<Long, MiniMapLineStops>>,
    internal val festiveDecorations: Boolean,
    internal val lowPower3D: Boolean,
    internal val clayOverview: Boolean,
    /** Reads every line's stops, which tell a station two lines share. */
    internal val onRequestLineStops: () -> Unit,
    /** Sends the opening's fireworks up over the 3D map. */
    internal val onLaunchFireworks: () -> Unit,
    internal val onOpen: () -> Unit,
    /** Decision 2314: the way to the passport; `null` leaves it out. */
    internal val passport: PassportPanelProps? = null,
    /** Decision 2485: live insolvency countdown state and direct jump to Finance -> Loans. */
    internal val insolvencyBannerFlow: StateFlow<InsolvencyBannerState?> = MutableStateFlow(null),
    internal val onOpenFinanceLoans: (() -> Unit)? = null,
    /** Decision 2584: the seasonal sightseeing specials; `null` leaves them out. */
    internal val seasonal: SeasonalSpecialsProps? = null,
)

/** Why there are no fireworks to send up. */
internal enum class FireworksRest(@param:StringRes val text: Int) {
    DECORATIONS_OFF(R.string.opening_fireworks_need_decorations),
    ANIMATIONS_OFF(R.string.opening_fireworks_need_animations),
    LOW_POWER(R.string.opening_fireworks_need_power),
    CLAY_OVERVIEW(R.string.opening_fireworks_need_colour),
    ;

    companion object {
        /** `null` when they can go up: just what the 3D map asks before it draws any. */
        fun of(festiveDecorations: Boolean, animationsOn: Boolean, lowPower3D: Boolean, clayOverview: Boolean): FireworksRest? = when {
            !animationsOn -> ANIMATIONS_OFF
            !festiveDecorations -> DECORATIONS_OFF
            lowPower3D -> LOW_POWER
            clayOverview -> CLAY_OVERVIEW
            else -> null
        }
    }
}

/** A mission's texts, by what Android has for it. */
internal enum class OpeningMissionText(@param:StringRes val title: Int, @param:StringRes val how: Int, @param:StringRes val badge: Int) {
    FIRST_RUN(R.string.opening_first_run_title, R.string.opening_first_run_how, R.string.opening_first_run_badge),
    DRIVE(R.string.opening_drive_title, R.string.opening_drive_how, R.string.opening_drive_badge),
    STAMPS(R.string.opening_stamps_title, R.string.opening_stamps_how, R.string.opening_stamps_badge),
    ;

    companion object {
        fun of(mission: OpeningMission): OpeningMissionText = when (mission) {
            OpeningMission.FIRST_RUN -> FIRST_RUN
            OpeningMission.DRIVE -> DRIVE
            OpeningMission.STAMPS -> STAMPS
        }
    }
}

@Composable
internal fun GoalsPanelLeaf(props: GoalsPanelProps, onClose: () -> Unit) {
    val economy by props.economyFlow.collectAsStateWithLifecycle()
    val lines by props.linesFlow.collectAsStateWithLifecycle()
    val stops by props.lineStopsFlow.collectAsStateWithLifecycle()
    val latestOnRequest by rememberUpdatedState(props.onRequestLineStops)
    val lineStopsKey = remember(lines) { lines.map { it.id to it.stopCount } }
    LaunchedEffect(lineStopsKey) { latestOnRequest() }

    val filesDir = LocalContext.current.applicationContext.filesDir
    val achievementsStore = remember(filesDir) { AchievementsStore(File(filesDir, AchievementsStore.FILE_NAME)) }
    val facts = remember(economy, lines, stops) {
        economy?.let { AchievementFacts.fromAndroidLive(it, lines, stops) }
    }
    var unlockedMap by remember(filesDir) { mutableStateOf<Map<String, Long>>(emptyMap()) }
    var storeNotice by remember(filesDir) { mutableStateOf<AchievementsStore.Notice?>(null) }
    var recentlyUnlocked by remember(filesDir) { mutableStateOf<List<AchievementDefinition>>(emptyList()) }

    LaunchedEffect(achievementsStore, facts) {
        if (facts == null) {
            val loaded = withContext(Dispatchers.IO) { achievementsStore.load() }
            unlockedMap = loaded.snapshot.unlocked
            storeNotice = loaded.notice
        } else {
            val nowSec = System.currentTimeMillis() / 1_000L
            val result = withContext(Dispatchers.IO) { achievementsStore.evaluateAndRecord(facts, nowSec) }
            unlockedMap = result.evaluation.mergedUnlocked
            storeNotice = result.notice
            if (result.evaluation.newlyUnlocked.isNotEmpty()) {
                recentlyUnlocked = result.evaluation.newlyUnlocked
            }
        }
    }

    var selectedTab by rememberSaveable { mutableStateOf(GoalsPanelTab.OVERVIEW) }
    var selectedCategory by rememberSaveable { mutableStateOf<AchievementCategory?>(null) }
    var unlockFilter by rememberSaveable { mutableStateOf(AchievementUnlockFilter.ALL) }

    val steps = remember(economy, lines, stops) { NextStepsEngine.steps(economy, lines, stops) }
    val careerSnapshot = remember(economy, lines) { GoalsAchievementsPresenter.buildCareerMilestones(economy, lines) }
    val achievementsView = remember(facts, unlockedMap, selectedCategory, unlockFilter) {
        GoalsAchievementsPresenter.buildAchievementsView(
            facts = facts,
            unlocked = unlockedMap,
            selectedCategory = selectedCategory,
            unlockFilter = unlockFilter,
        )
    }

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PanelHeader(
            glyph = AlongGlyph.Target,
            title = stringResource(R.string.panel_goals_title),
            subtitle = stringResource(R.string.panel_goals_subtitle),
            onClose = onClose,
        )
        AlongSegmentedTabs(
            tabs = listOf(
                stringResource(R.string.goals_tab_overview),
                stringResource(R.string.goals_tab_career),
                stringResource(R.string.goals_tab_achievements_fmt, achievementsView.unlockedCount, AchievementsEngine.TOTAL_COUNT),
            ),
            selectedIndex = selectedTab.ordinal,
            onSelect = { index ->
                GoalsPanelTab.entries.getOrNull(index)?.let { selectedTab = it }
            },
        )
        when (selectedTab) {
            GoalsPanelTab.OVERVIEW -> OverviewGoalsTab(props = props, economy = economy, steps = steps)
            GoalsPanelTab.CAREER -> CareerMilestonesSection(snapshot = careerSnapshot)
            GoalsPanelTab.ACHIEVEMENTS -> AchievementsCatalogSection(
                viewState = achievementsView,
                storeNotice = storeNotice,
                recentlyUnlocked = recentlyUnlocked,
                onSelectCategory = { selectedCategory = it },
                onSelectFilter = { unlockFilter = it },
            )
        }
    }
}

@Composable
private fun OverviewGoalsTab(
    props: GoalsPanelProps,
    economy: WorldEconomySummary?,
    steps: List<NextStepProgress>?,
) {
    val insolvencyBanner by props.insolvencyBannerFlow.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        insolvencyBanner?.let { banner ->
            GoalsInsolvencyCard(
                banner = banner,
                onOpenFinanceLoans = props.onOpenFinanceLoans,
            )
        }
        // Outside the festival there is no card, whatever was earned in it.
        if (props.festival.isOn) {
            OpeningEventCard(
                records = props.festival.records,
                rest = FireworksRest.of(props.festiveDecorations, !LocalReduceMotion.current, props.lowPower3D, props.clayOverview),
                onLaunchFireworks = props.onLaunchFireworks,
            )
        }
        if (economy != null) NextStepsCard(steps)
        props.passport?.let { PassportEntry(it) }
        props.seasonal?.let { SeasonalSpecialsSection(it) }
    }
}

/** Decision 2485: challenge insolvency warning matching iOS `GoalsPanel.swift:150-163`. */
@Composable
private fun GoalsInsolvencyCard(
    banner: InsolvencyBannerState,
    onOpenFinanceLoans: (() -> Unit)?,
) {
    val c = AlongTheme.colors
    val quantity = InsolvencyGuard.pluralQuantity(banner.daysLeft)
    val warningText = pluralStringResource(R.plurals.insolvency_countdown_fmt, quantity, banner.daysLeft) +
        stringResource(R.string.insolvency_goals_suffix)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.statusRedBg, RoundedCornerShape(12.dp))
            .border(1.dp, c.statusRed, RoundedCornerShape(12.dp))
            .padding(12.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = warningText,
            color = c.statusRed,
            style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.Bold),
        )
        if (onOpenFinanceLoans != null) {
            AlongActionButton(
                text = stringResource(R.string.insolvency_open_finance),
                style = CtaStyle.TEAL,
                modifier = Modifier.fillMaxWidth(),
                onClick = onOpenFinanceLoans,
            )
        }
    }
}

@Composable
private fun GoalsCard(title: String, content: @Composable ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    Text(
        text = title,
        color = c.textSecondary,
        style = AlongTheme.typography.chipLabel,
        modifier = Modifier.semantics { heading() },
    )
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

@Composable
private fun OpeningEventCard(records: OpeningEventRecords, rest: FireworksRest?, onLaunchFireworks: () -> Unit) {
    val c = AlongTheme.colors
    val earned = records.badges.size
    val all = OpeningMission.entries.size
    GoalsCard(stringResource(R.string.opening_header_fmt, OpeningEventEngine.PERIOD_TEXT)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
            Text(text = stringResource(R.string.opening_greeting_title), color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            Text(text = stringResource(R.string.opening_greeting_body), color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
        }
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                text = stringResource(R.string.opening_badges_fmt, earned, all),
                color = c.textPrimary,
                style = AlongTheme.typography.chipLabel,
            )
            AlongMeterBar(fraction = earned.toFloat() / all, fillColor = c.statusGreen, trackColor = c.surfaceChip)
        }
        for (mission in OpeningMission.entries) {
            val text = OpeningMissionText.of(mission)
            val isEarned = records.hasEarned(mission)
            GoalRow(
                isDone = isEarned,
                title = stringResource(text.title),
                how = stringResource(text.how),
                state = if (isEarned) {
                    stringResource(R.string.opening_done_fmt, stringResource(text.badge))
                } else {
                    stringResource(R.string.opening_not_done)
                },
            )
        }
        if (rest == null) {
            AlongActionButton(
                text = stringResource(R.string.opening_fireworks_action),
                style = CtaStyle.TEAL,
                leadingGlyph = AlongGlyph.Spark,
                modifier = Modifier.fillMaxWidth(),
                onClick = onLaunchFireworks,
            )
        } else {
            Text(text = stringResource(rest.text), color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
        }
        Text(text = stringResource(R.string.opening_footer), color = c.textTertiary, style = AlongTheme.typography.microLabel)
    }
}

/** A mission or a step: its mark, what it is, what to do for it and how far it has come. Read out as one. */
@Composable
private fun GoalRow(isDone: Boolean, title: String, how: String, state: String, fraction: Float? = null) {
    val c = AlongTheme.colors
    Row(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(28.dp)
                .background(if (isDone) c.statusGreenBg else c.surfaceChip, CircleShape)
                .border(1.dp, if (isDone) c.statusGreen else c.divider, CircleShape),
        ) {
            AlongGlyphIcon(
                glyph = if (isDone) AlongGlyph.Check else AlongGlyph.Target,
                tint = if (isDone) c.statusGreen else c.textTertiary,
                size = 14.dp,
            )
        }
        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                color = c.textPrimary,
                style = AlongTheme.typography.bodyCompact,
                fontWeight = FontWeight.SemiBold,
            )
            Text(text = how, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
            if (fraction != null && !isDone) {
                AlongMeterBar(fraction = fraction, fillColor = c.accentTeal, trackColor = c.surfaceChip)
            }
            Text(
                text = state,
                color = if (isDone) c.statusGreen else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
            )
        }
    }
}

/** [steps] is `null` for a game without goals. */
@Composable
private fun NextStepsCard(steps: List<NextStepProgress>?) {
    val c = AlongTheme.colors
    GoalsCard(stringResource(R.string.goals_next_heading)) {
        if (steps == null || steps.all { it.isMet }) {
            Text(
                text = stringResource(if (steps == null) R.string.goals_none else R.string.goals_all_done),
                color = c.textSecondary,
                style = AlongTheme.typography.bodyCompact,
            )
        }
        for (step in steps.orEmpty()) {
            GoalRow(
                isDone = step.isMet,
                title = stringResource(titleOf(step.step)),
                how = stringResource(hintOf(step.step)),
                state = if (step.isMet) {
                    stringResource(R.string.goals_done)
                } else {
                    stringResource(R.string.goals_progress_fmt, step.shown, step.target)
                },
                fraction = step.fraction,
            )
        }
    }
}

private fun titleOf(step: NextStep): Int = when (step) {
    NextStep.FIRST_LINE -> R.string.next_first_line_title
    NextStep.PROFITABLE_DAY -> R.string.next_profitable_day_title
    NextStep.SECOND_LINE -> R.string.next_second_line_title
    NextStep.SECOND_TRAIN -> R.string.next_second_train_title
    NextStep.TRANSFER_STATION -> R.string.next_transfer_station_title
}

private fun hintOf(step: NextStep): Int = when (step) {
    NextStep.FIRST_LINE -> R.string.next_first_line_hint
    NextStep.PROFITABLE_DAY -> R.string.next_profitable_day_hint
    NextStep.SECOND_LINE -> R.string.next_second_line_hint
    NextStep.SECOND_TRAIN -> R.string.next_second_train_hint
    NextStep.TRANSFER_STATION -> R.string.next_transfer_station_hint
}

/**
 * The festival's word over the map: that it has begun, which stays until it is
 * answered, or a badge just earned, which goes by itself.
 */
@Composable
internal fun OpeningNoticeCard(notice: OpeningNotice, onOpenGoals: () -> Unit, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colorsOnCardGlass
    val latestOnDismiss by rememberUpdatedState(onDismiss)
    // A new node for each, so TalkBack reads each once.
    key(notice) {
        if (notice is OpeningNotice.BadgeEarned) {
            LaunchedEffect(Unit) {
                delay(BADGE_NOTICE_MILLIS)
                latestOnDismiss()
            }
        }
        AlongFloatingCard(
            isSeeThrough = true,
            modifier = modifier.widthIn(max = 420.dp).semantics { liveRegion = LiveRegionMode.Polite },
            borderColor = c.accentTeal,
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = when (notice) {
                        OpeningNotice.Opened -> stringResource(R.string.opening_announcement)
                        is OpeningNotice.BadgeEarned ->
                            stringResource(R.string.opening_badge_earned_fmt, stringResource(OpeningMissionText.of(notice.mission).badge))
                    },
                    color = c.textPrimary,
                    style = AlongTheme.typography.bodyCompact,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AlongActionButton(
                        text = stringResource(R.string.goals_open_action),
                        style = CtaStyle.TEAL,
                        leadingGlyph = AlongGlyph.Target,
                        modifier = Modifier.weight(1f),
                        onClick = onOpenGoals,
                    )
                    AlongActionButton(
                        text = stringResource(R.string.coach_got_it),
                        style = CtaStyle.SECONDARY,
                        modifier = Modifier.weight(1f),
                        onClick = onDismiss,
                    )
                }
            }
        }
    }
}

private const val BADGE_NOTICE_MILLIS = 8_000L
