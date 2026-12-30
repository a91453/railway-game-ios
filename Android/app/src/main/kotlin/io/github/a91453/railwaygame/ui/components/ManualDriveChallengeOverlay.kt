package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.DrivenRun
import io.github.a91453.railwaygame.LineBadge
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.ManualDriveChallengeCard
import io.github.a91453.railwaygame.ManualDriveChallengeHud
import io.github.a91453.railwaygame.ManualDriveChallengeLength
import io.github.a91453.railwaygame.ManualDriveChallengeOffer
import io.github.a91453.railwaygame.ManualDriveChallengeUIState
import io.github.a91453.railwaygame.ManualDriveChallengeUIState.Sheet
import io.github.a91453.railwaygame.ManualDriveChallengeWords
import io.github.a91453.railwaygame.ManualDriveController
import io.github.a91453.railwaygame.ManualDriveEngine
import io.github.a91453.railwaygame.ManualDriveWords
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.lineCodeLabel
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow

/*
 * Decision 2440: the trip challenge's screens over the 3D map, as iOS's
 * `ManualDriveChallengeViews.swift`: the way in while the player drives by hand, the list of trips and
 * what one asks for, the figures on the way, and the card at the end. What they say is
 * [ManualDriveChallengeUIState]'s and when they come up [ManualDriveController]'s.
 */

private val SHEET_WIDTH = 520.dp
private val ARRIVAL_WIDTH = 340.dp

/** The way in, beside the driving card's other buttons, where iOS has it in the card's menu. */
@Composable
internal fun ManualDriveChallengeEntry(language: AdvisorLanguage, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    AlongTouchTargetBox(
        onClick = onClick,
        onClickLabel = ManualDriveChallengeUIState.hint(language),
        modifier = Modifier.testTag("manualDriveChallengeOpen"),
    ) {
        Text(
            ManualDriveChallengeUIState.title(language),
            color = c.accentTealOnTint,
            style = AlongTheme.typography.chipLabel,
            maxLines = 2,
            modifier = Modifier.clip(shape).background(c.surfaceInset, shape).border(1.dp, c.accentTeal, shape).padding(horizontal = 9.dp, vertical = 5.dp),
        )
    }
}

// On the way

/**
 * In the driving card's figures' place on a trip: which stop and how many are behind, how far, how long
 * is left, and the limit, or how near the stopping point is.
 */
@Composable
internal fun ManualDriveChallengeFigures(hud: ManualDriveChallengeHud, language: AdvisorLanguage, modifier: Modifier) {
    val c = AlongTheme.colors
    val isExact = hud.zone == ManualDriveChallengeHud.Zone.EXACT
    val said = hud.label(language)
    Column(modifier.testTag("manualDriveChallengeFigures").clearAndSetSemantics { contentDescription = said }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            val shape = RoundedCornerShape(999.dp)
            Text(
                hud.numberText, color = c.onAccentTeal, style = AlongTheme.typography.chipLabel, maxLines = 1, softWrap = false,
                modifier = Modifier.background(c.accentTeal, shape).padding(horizontal = 6.dp, vertical = 1.dp),
            )
            Text(
                hud.station.orEmpty(), color = c.textPrimary, style = AlongTheme.typography.cardTitle, maxLines = 2, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            hud.distanceText(language)?.let {
                Text(it, color = if (isExact) c.statusGreen else c.textPrimary, style = AlongTheme.typography.metricValue, maxLines = 1)
            }
        }
        // The stops behind, of all of them.
        AlongMeterBar((hud.number - 1).toFloat() / hud.count, c.accentTeal, c.surfaceChip, height = 3.dp)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                hud.timeText(language), color = if (hud.isLate) c.statusOrange else if (hud.isDriving) c.statusGreen else c.textSecondary,
                style = AlongTheme.typography.chipLabel, maxLines = 1, modifier = Modifier.weight(1f),
            )
            val zone = hud.zoneText(language)
            val limit = hud.limitText(language)
            when {
                zone != null -> Text(zone, color = if (isExact) c.statusGreen else c.textPrimary, style = AlongTheme.typography.chipLabel, maxLines = 1)
                // Over it, a sign says so too, not the colour alone.
                limit != null -> Text(
                    if (hud.isOverspeed) "⚠\uFE0E $limit" else limit, color = if (hud.isOverspeed) c.statusRed else c.textSecondary,
                    style = AlongTheme.typography.chipLabel, maxLines = 1,
                )
            }
        }
        hud.lastText(language)?.let { Text(it, color = c.textSecondary, style = AlongTheme.typography.chipLabel, maxLines = 2, overflow = TextOverflow.Ellipsis) }
    }
}

/**
 * At the last stop, in the result card's place while the train is looked at: how it was made, and the
 * way to the trip's card, which comes up by itself after a moment.
 */
@Composable
internal fun ManualDriveChallengeArrival(card: ManualDriveChallengeCard, onShow: () -> Unit, language: AdvisorLanguage, modifier: Modifier) {
    val c = AlongTheme.colors
    val show by rememberUpdatedState(onShow)
    LaunchedEffect(card) {
        delay((ManualDriveChallengeUIState.LOOK_SECONDS * 1_000).toLong())
        show()
    }
    AlongFloatingCard(modifier.widthIn(max = ARRIVAL_WIDTH).fillMaxWidth().testTag("manualDriveChallengeArrival")) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            card.rows.lastOrNull()?.let { last ->
                Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(last.station, color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                    Text(last.resultText(language), color = c.textPrimary, style = AlongTheme.typography.bodyCompact)
                }
            }
            AlongActionButton(
                text = ManualDriveChallengeWords.seeReport(language), style = CtaStyle.TEAL,
                modifier = Modifier.fillMaxWidth().testTag("manualDriveChallengeReport"), onClick = onShow,
            )
        }
    }
}

// The sheets

/**
 * The list of trips, the card at the end, and the question before a trip is given up. Beside the driving
 * screen, not in it, so that they stay up when the drive under them ends.
 */
@Composable
internal fun ManualDriveChallengeSheets(
    controller: ManualDriveController,
    linesFlow: StateFlow<List<LineSummary>>,
    language: AdvisorLanguage,
    assists: Boolean,
    onAssistChange: (Boolean) -> Unit,
    onStart: () -> Unit,
) {
    val shown by controller.challenge.collectAsStateWithLifecycle()
    val state = shown ?: return
    val lines by linesFlow.collectAsStateWithLifecycle()
    val badge: @Composable (Long?) -> Unit = { id ->
        lines.firstOrNull { it.id == id }?.let {
            AlongLineBadge(lineCodeLabel(it), Color(0xFF000000L or LineBadge.colorOf(it.id, it.colorRgb).toLong()), compact = true)
        }
    }
    when (state.sheet) {
        Sheet.TRIPS -> Trips(
            state, language, badge, assists, onAssistChange,
            onLength = controller::setChallengeLength,
            onStart = {
                onStart()
                controller.startChallenge(it, assists)
            },
            onClose = controller::closeChallenges,
        )
        Sheet.CARD -> state.card?.let { card ->
            Report(
                card, language, badge, canGoOn = !state.isReading,
                onLeave = controller::leaveChallengeCard,
                onAgain = {
                    onStart()
                    controller.repeatChallenge(assists)
                },
            )
        }
        null -> if (state.asksToGiveUp) GiveUp(language, onKeep = controller::keepChallenge, onGiveUp = controller::giveUpChallenge)
    }
}

/** A page over the map: its title stays at the top and its [actions] at the bottom, and what is between scrolls. */
@Composable
private fun ChallengePage(
    tag: String, title: String, subtitle: String, onClose: () -> Unit, actions: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit,
) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(16.dp)
    // Its buttons say where to go on to: a finger beside it does nothing.
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false, dismissOnClickOutside = false)) {
        Column(
            Modifier
                .padding(16.dp).widthIn(max = SHEET_WIDTH).fillMaxWidth()
                .clip(shape).background(c.surfaceCard).border(1.dp, c.divider, shape)
                .padding(14.dp).testTag(tag).semantics { paneTitle = title },
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            PanelHeader(glyph = AlongGlyph.Train, title = title, subtitle = subtitle, onClose = onClose)
            Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp), content = content)
            actions?.invoke()
        }
    }
}

/** The trips that can be driven now; one chosen shows what it asks for. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Trips(
    state: ManualDriveChallengeUIState, language: AdvisorLanguage, badge: @Composable (Long?) -> Unit,
    assists: Boolean, onAssistChange: (Boolean) -> Unit, onLength: (ManualDriveChallengeLength) -> Unit,
    onStart: (ManualDriveChallengeOffer) -> Unit, onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    var chosen by remember { mutableStateOf<ManualDriveChallengeOffer?>(null) }
    chosen?.let { offer ->
        return Briefing(offer, language, assists, onAssistChange, onStart = { onStart(offer) }, onBack = { chosen = null })
    }
    ChallengePage(
        "manualDriveChallengeTrips", ManualDriveChallengeUIState.title(language), ManualDriveChallengeUIState.hint(language), onClose,
        actions = {
            AlongActionButton(ManualDriveChallengeWords.cancel(language), Modifier.fillMaxWidth().testTag("manualDriveChallengeCancel"), CtaStyle.SECONDARY, onClick = onClose)
        },
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(ManualDriveChallengeWords.length(language), color = c.textSecondary, style = AlongTheme.typography.chipLabel)
            FlowRow(Modifier.weight(1f).testTag("manualDriveChallengeLength"), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (length in ManualDriveChallengeLength.entries) {
                    val text = length.text(language)
                    TogglePill(text, text, on = length == state.length, onChange = { onLength(length) })
                }
            }
        }
        when {
            state.isReading -> {
                val waiting = stringResource(R.string.network_records_waiting)
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = c.accentTeal, modifier = Modifier.semantics { contentDescription = waiting })
                }
            }
            state.offers.isEmpty() -> Column(
                Modifier.fillMaxWidth().padding(vertical = 16.dp).testTag("manualDriveChallengeEmpty").semantics(mergeDescendants = true) {},
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(ManualDriveChallengeUIState.emptyTitle(language), color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                Text(ManualDriveChallengeUIState.emptyText(language), color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
            }
            else -> for (offer in state.offers) TripRow(offer, language, badge) { chosen = offer }
        }
    }
}

@Composable
private fun TripRow(offer: ManualDriveChallengeOffer, language: AdvisorLanguage, badge: @Composable (Long?) -> Unit, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(12.dp)
    AlongTouchTargetBox(onClick, Modifier.fillMaxWidth().testTag(if (offer.isFollowed) "manualDriveChallengeOwnTrip" else "manualDriveChallengeTrip")) {
        Row(
            Modifier.fillMaxWidth().clip(shape).background(c.surfaceInset, shape).border(1.dp, c.divider, shape).padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    badge(offer.line)
                    Text(offer.routeText, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                }
                Text(
                    listOf(offer.stopsText(language), offer.distanceText, offer.durationText(language)).joinToString(" · "),
                    color = c.textPrimary, style = AlongTheme.typography.bodyCompact,
                )
                Text(offer.startText(language), color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                Text(offer.bestText(language), color = if (offer.best == null) c.textSecondary else c.accentTealOnTint, style = AlongTheme.typography.chipLabel)
            }
            AlongGlyphIcon(AlongGlyph.ChevronRight, tint = c.textSecondary, size = 16.dp)
        }
    }
}

/** What a trip asks for, and the button that starts it. */
@Composable
private fun Briefing(
    offer: ManualDriveChallengeOffer, language: AdvisorLanguage, assists: Boolean, onAssistChange: (Boolean) -> Unit, onStart: () -> Unit, onBack: () -> Unit,
) {
    val c = AlongTheme.colors
    ChallengePage(
        "manualDriveChallengeBriefing", ManualDriveChallengeWords.briefing(language), offer.routeText, onBack,
        actions = {
            AlongActionButton(
                ManualDriveChallengeWords.startChallenge(language), Modifier.fillMaxWidth().testTag("manualDriveChallengeStart"), CtaStyle.TEAL, onClick = onStart,
            )
        },
    ) {
        Fact(ManualDriveChallengeWords.train(language), offer.trainName)
        Fact(ManualDriveChallengeWords.start(language), offer.startText(language))
        Fact(ManualDriveChallengeWords.stops(language), "${offer.stopsText(language)}\n${offer.stops.joinToString(" → ")}")
        Fact(ManualDriveChallengeWords.distance(language), "${offer.distanceText} · ${offer.durationText(language)}")
        Fact(ManualDriveChallengeWords.goal(language), offer.targetText(language))
        Fact(ManualDriveChallengeWords.best(language), offer.bestText(language))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            val title = ManualDriveWords.assistTitle(language)
            val note = ManualDriveChallengeCard.assistNote(language)
            TogglePill(title, "$title. $note", assists, onAssistChange, Modifier.testTag("manualDriveChallengeAssist"))
            Text(note, color = c.textSecondary, style = AlongTheme.typography.bodyCompact, modifier = Modifier.weight(1f).clearAndSetSemantics {})
        }
    }
}

@Composable
private fun Fact(title: String, value: String) {
    val c = AlongTheme.colors
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(title, color = c.textSecondary, style = AlongTheme.typography.chipLabel)
        Text(value, color = c.textPrimary, style = AlongTheme.typography.bodyCompact)
    }
}

// The trip's card

/** Its grade and score, what was taken off, and every stop. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Report(
    card: ManualDriveChallengeCard, language: AdvisorLanguage, badge: @Composable (Long?) -> Unit, canGoOn: Boolean, onLeave: () -> Unit, onAgain: () -> Unit,
) {
    val c = AlongTheme.colors
    ChallengePage(
        "manualDriveChallengeCard", card.title(language), card.route, onLeave,
        actions = {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                AlongActionButton(
                    ManualDriveChallengeWords.again(language), style = CtaStyle.TEAL, enabled = canGoOn,
                    modifier = Modifier.testTag("manualDriveChallengeAgain").semantics { onClick(label = ManualDriveChallengeWords.againHint(language), action = null) },
                    onClick = onAgain,
                )
                AlongActionButton(
                    ManualDriveChallengeWords.leaveCard(language), Modifier.testTag("manualDriveChallengeLeave"), CtaStyle.SECONDARY, onClick = onLeave,
                )
            }
        },
    ) {
        Grade(card, language, badge)
        Heading(ManualDriveChallengeWords.wholeTrip(language))
        Text(card.punctualityText(language), color = c.textPrimary, style = AlongTheme.typography.bodyCompact)
        card.accuracyText(language)?.let { Text(it, color = c.textPrimary, style = AlongTheme.typography.bodyCompact) }
        for (loss in ManualDriveChallengeCard.Loss.entries) {
            val lost = card.loss(loss)
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}) {
                Text(loss.text(language), color = c.textPrimary, style = AlongTheme.typography.bodyCompact, modifier = Modifier.weight(1f))
                Text(if (lost == 0) "0" else "−$lost", color = if (lost == 0) c.textSecondary else c.statusRed, style = AlongTheme.typography.metricValue)
            }
        }
        Heading(ManualDriveChallengeWords.stopByStop(language))
        for (row in card.rows) {
            Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(row.station, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                Text(row.resultText(language), color = if (row.stop.isMissed) c.statusRed else c.textPrimary, style = AlongTheme.typography.bodyCompact)
                row.lossText(language)?.let { Text(it, color = c.statusOrange, style = AlongTheme.typography.chipLabel) }
            }
        }
    }
}

@Composable
private fun Heading(text: String) {
    val c = AlongTheme.colors
    Column {
        Spacer(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
        Text(text, color = c.textSecondary, style = AlongTheme.typography.cardTitle, modifier = Modifier.padding(top = 8.dp).semantics { heading() })
    }
}

@Composable
private fun Grade(card: ManualDriveChallengeCard, language: AdvisorLanguage, badge: @Composable (Long?) -> Unit) {
    val c = AlongTheme.colors
    Row(Modifier.fillMaxWidth().testTag("manualDriveChallengeGrade").semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        card.grade?.let { grade ->
            val (ink, fill) = when (grade) {
                DrivenRun.Grade.S -> c.onAccentTeal to c.accentTeal
                DrivenRun.Grade.A -> c.accentTealOnTint to c.surfaceInset
                else -> c.textPrimary to c.surfaceChip
            }
            Box(
                Modifier.sizeIn(minWidth = 64.dp, minHeight = 64.dp).background(fill, RoundedCornerShape(14.dp))
                    .clearAndSetSemantics { contentDescription = ManualDriveChallengeWords.grade(grade, language) },
                contentAlignment = Alignment.Center,
            ) { Text(grade.rawValue, color = ink, style = AlongTheme.typography.metricValueLarge.copy(fontSize = 34.sp, lineHeight = 38.sp, fontWeight = FontWeight.Black)) }
            Spacer(Modifier.width(14.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(ManualDriveEngine.marksText(card.score, language), color = c.textPrimary, style = AlongTheme.typography.metricValueLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                badge(card.line)
                Text(card.route, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
            }
            if (card.isBest) {
                Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                    AlongGlyphIcon(AlongGlyph.Star, tint = c.accentTealOnTint, size = 14.dp)
                    Text(ManualDriveChallengeWords.isBest(language), color = c.accentTealOnTint, style = AlongTheme.typography.chipLabel)
                }
            }
            for (note in card.notes(language)) Text(note, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
        }
    }
}

/** Before a trip is given up. The back key keeps it. */
@Composable
private fun GiveUp(language: AdvisorLanguage, onKeep: () -> Unit, onGiveUp: () -> Unit) {
    val c = AlongTheme.colors
    Dialog(onDismissRequest = onKeep) {
        AlongFloatingCard(Modifier.widthIn(max = 420.dp).testTag("manualDriveChallengeGiveUp"), borderColor = c.statusOrange) {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(ManualDriveChallengeWords.giveUpTitle(language), color = c.textPrimary, style = AlongTheme.typography.cardTitle, modifier = Modifier.semantics { heading() })
                Text(ManualDriveChallengeWords.giveUpText(language), color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                AlongActionButton(ManualDriveChallengeWords.keep(language), Modifier.fillMaxWidth().testTag("manualDriveChallengeKeep"), CtaStyle.TEAL, onClick = onKeep)
                AlongActionButton(
                    ManualDriveChallengeWords.giveUp(language), Modifier.fillMaxWidth().testTag("manualDriveChallengeGiveUpConfirm"), CtaStyle.SECONDARY, onClick = onGiveUp,
                )
            }
        }
    }
}
