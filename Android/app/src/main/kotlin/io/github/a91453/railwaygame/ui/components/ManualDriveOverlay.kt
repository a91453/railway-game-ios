package io.github.a91453.railwaygame.ui.components

import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.AndroidMotionPolicy
import io.github.a91453.railwaygame.DriveShiftSummaryEngine
import io.github.a91453.railwaygame.DriverHudFacts
import io.github.a91453.railwaygame.GameSfxCue
import io.github.a91453.railwaygame.LineBadge
import io.github.a91453.railwaygame.LineSummary
import io.github.a91453.railwaygame.LocalAudioEngine
import io.github.a91453.railwaygame.LocalReduceMotion
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.ManualDriveCard
import io.github.a91453.railwaygame.ManualDriveCaution
import io.github.a91453.railwaygame.ManualDriveChallengeHud
import io.github.a91453.railwaygame.ManualDriveController
import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveDoorPrompt
import io.github.a91453.railwaygame.ManualDriveEngine
import io.github.a91453.railwaygame.ManualDriveEngine.Lever
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirection
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.ManualDriveFeel
import io.github.a91453.railwaygame.ManualDriveHandle
import io.github.a91453.railwaygame.ManualDriveStopBar
import io.github.a91453.railwaygame.ManualDriveStopBar.Prediction
import io.github.a91453.railwaygame.ManualDriveWords
import io.github.a91453.railwaygame.OSM_ATTRIBUTION_HEIGHT_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.SfxCueRouter
import io.github.a91453.railwaygame.distanceText
import io.github.a91453.railwaygame.latenessText
import io.github.a91453.railwaygame.lineCodeLabel
import io.github.a91453.railwaygame.placeLabel
import io.github.a91453.railwaygame.placeName
import io.github.a91453.railwaygame.promptText
import io.github.a91453.railwaygame.speedLabel
import io.github.a91453.railwaygame.text
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.inkOn
import io.github.a91453.railwaygame.waitingLabel
import kotlinx.coroutines.flow.StateFlow
import kotlin.math.abs

/** Under this height the alerts stand beside the heading, not under it, and the handle's ticks are closer. */
private val LOW_WINDOW = 480.dp

/** A heading at least this wide has its figures and buttons in one row. */
private val ONE_ROW = 480.dp

/** And with the way to the trip challenge beside them. */
private val ONE_ROW_WITH_ENTRY = 540.dp

private val HEADING_WIDTH = 560.dp
private val CARD_WIDTH = 520.dp
private val TRACK_WIDTH = 64.dp
private const val HANDLE_MILLIS = 120

/** How far a finger moves on the handle before it drags it. */
private val DRAG_SLOP = 6.dp

/** The handle is as tall as its track, which does not grow with the text. */
private const val HANDLE_FONT_SCALE = 1.3f

/**
 * Decision 2405: the driving screen over the 3D map while the followed train is driven by hand, as
 * iOS's `Map3DDriveHeading`, `Map3DStopBar` and `Map3DDrivePanel`: at the top the way, the stop and
 * whether it is on time, with what to look out for under it; the speed and the handle at the
 * trailing edge; the marks once it stands. Nothing is over the track ahead. The one thing that moves
 * by itself is the handle between two notches, which the system's own animation scale stills.
 * On a trip challenge (decision 2440) the trip's figures stand for the stop's; its list and its card
 * are [ManualDriveChallengeSheets]'.
 */
@Composable
internal fun ManualDriveOverlay(
    controller: ManualDriveController,
    linesFlow: StateFlow<List<LineSummary>>,
    direction: LeverDirection,
    language: AdvisorLanguage,
    railLevelView: Boolean,
    onRailLevelViewChange: (Boolean) -> Unit,
    onAssistChange: (Boolean) -> Unit,
) {
    val shown by controller.state.collectAsStateWithLifecycle()
    val challenge by controller.challenge.collectAsStateWithLifecycle()
    val hud by controller.challengeHud.collectAsStateWithLifecycle()
    val state = shown ?: return
    val reading = state.reading
    Feedback(controller)
    AlongSafeHudBox(Modifier.testTag("manualDrive")) {
        BoxWithConstraints(Modifier.fillMaxSize().semantics { isTraversalGroup = true }) {
            val isLow = maxHeight < LOW_WINDOW
            val height = maxHeight
            // The map's credit stays at the top's leading corner.
            val underCredit = 12.dp + OSM_ATTRIBUTION_HEIGHT_DP.dp + 4.dp
            if (reading.phase == Reading.Phase.OVER) {
                val modifier = Modifier.align(Alignment.BottomCenter).padding(12.dp).heightIn(max = height - 24.dp)
                val card = challenge?.card
                if (card != null) ManualDriveChallengeArrival(card, controller::showChallengeCard, language, modifier) else ResultCard(state, controller, language, modifier)
                return@BoxWithConstraints
            }
            val heading: @Composable (Modifier) -> Unit = { modifier ->
                val lines by linesFlow.collectAsStateWithLifecycle()
                Heading(
                    state = state,
                    trip = hud,
                    onChallenge = if (challenge == null) controller::openChallenges else null,
                    line = lines.firstOrNull { it.index == state.lineIndex },
                    language = language,
                    railLevelView = railLevelView,
                    onRailLevelViewChange = onRailLevelViewChange,
                    onAssistChange = onAssistChange,
                    onPause = { controller.setPaused(!state.isPaused) },
                    onEnd = controller::leave,
                    modifier = modifier,
                )
            }
            if (isLow) {
                heading(Modifier.align(Alignment.TopEnd).padding(end = 12.dp, top = 8.dp).widthIn(max = maxWidth * 0.62f))
                Alerts(state, language, Modifier.align(Alignment.TopStart).padding(start = 12.dp, top = underCredit).widthIn(max = maxWidth * 0.34f))
            } else {
                Column(
                    Modifier.align(Alignment.TopCenter).padding(start = 12.dp, end = 12.dp, top = underCredit).widthIn(max = HEADING_WIDTH),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    heading(Modifier)
                    Alerts(state, language, Modifier.widthIn(max = 420.dp))
                }
            }
            HandlePanel(state, direction, language, if (isLow) 12.dp else 18.dp, controller, Modifier.align(Alignment.BottomEnd).padding(12.dp))
        }
    }
}

/** Decision 2405's button on the followed train's card. */
@Composable
internal fun ManualDriveStartButton(language: AdvisorLanguage, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    AlongTouchTargetBox(
        onClick = onClick,
        onClickLabel = ManualDriveEngine.startHint(language),
        modifier = modifier.testTag("manualDriveStart"),
    ) {
        Text(
            text = ManualDriveEngine.startText(language),
            color = c.onAccentTeal,
            style = AlongTheme.typography.chipLabel,
            maxLines = 1,
            modifier = Modifier.clip(shape).background(c.accentTeal, shape).padding(horizontal = 9.dp, vertical = 5.dp),
        )
    }
}

// What is felt

@Composable
private fun Feedback(controller: ManualDriveController) {
    val view = LocalView.current
    val audio = LocalAudioEngine.current
    LaunchedEffect(controller, view, audio) {
        var last = controller.state.value
        controller.state.collect { state ->
            val before = last
            last = state
            if (before != null && state != null) {
                ManualDriveFeel.of(before.reading, state.reading)?.let { feel(view, it) }
                if (audio != null) {
                    for (cue in SfxCueRouter.cuesForNotchChange(before.reading.notch, state.reading.notch)) {
                        audio.playSfx(cue)
                    }
                    SfxCueRouter.cueForManualDriveDoors(before.doors, state.doors)?.let(audio::playSfx)
                    SfxCueRouter.cueForManualDriveTransition(before.reading, state.reading)?.let(audio::playSfx)
                    val settled = state.settlement
                    if (before.settlement == null && settled != null && settled.bonus.amount > 0L) {
                        audio.playSfx(GameSfxCue.COINS)
                    }
                }
            }
        }
    }
    LaunchedEffect(controller, view, audio) {
        var last = controller.challengeHud.value?.last
        controller.challengeHud.collect { hud ->
            // The last stop is felt as any result is.
            if (hud == null) return@collect
            val felt = ManualDriveFeel.ofStop(last, hud.last)
            if (felt != null) {
                feel(view, felt)
                audio?.playSfx(if (felt == ManualDriveFeel.ARRIVED) GameSfxCue.GOAL_MET else GameSfxCue.WARNING)
            }
            last = hud.last
        }
    }
}

private fun feel(view: View, feel: ManualDriveFeel) {
    view.performHapticFeedback(
        when (feel) {
            ManualDriveFeel.STEP, ManualDriveFeel.SOFT -> HapticFeedbackConstants.CLOCK_TICK
            ManualDriveFeel.HEAVY -> HapticFeedbackConstants.CONTEXT_CLICK
            ManualDriveFeel.WARNING, ManualDriveFeel.MISSED -> HapticFeedbackConstants.REJECT
            ManualDriveFeel.ARRIVED -> HapticFeedbackConstants.CONFIRM
        },
    )
}

// The heading

@Composable
private fun Heading(
    state: ManualDriveController.State,
    /** The trip being driven, which its own figures stand for; `null` for a stop at a time. */
    trip: ManualDriveChallengeHud?,
    /** Opens the list of trips; `null` while there is a challenge. */
    onChallenge: (() -> Unit)?,
    line: LineSummary?,
    language: AdvisorLanguage,
    railLevelView: Boolean,
    onRailLevelViewChange: (Boolean) -> Unit,
    onAssistChange: (Boolean) -> Unit,
    onPause: () -> Unit,
    onEnd: () -> Unit,
    modifier: Modifier,
) {
    AlongFloatingCard(modifier.testTag("manualDriveHeading"), isSeeThrough = true, contentPadding = PaddingValues(4.dp)) {
        BoxWithConstraints {
            val buttons: @Composable () -> Unit = {
                TogglePill(
                    text = stringResource(R.string.follow_rail_level),
                    label = stringResource(R.string.follow_rail_level_a11y),
                    on = railLevelView,
                    onChange = onRailLevelViewChange,
                    modifier = Modifier.testTag("manualDriveView"),
                )
                TogglePill(
                    text = ManualDriveWords.assistTitle(language),
                    label = ManualDriveWords.assistTitle(language) + ". " + ManualDriveWords.assistHint(language),
                    on = state.assists,
                    onChange = onAssistChange,
                    modifier = Modifier.testTag("manualDriveAssist"),
                )
                if (onChallenge != null) ManualDriveChallengeEntry(language, onChallenge)
            }
            val isOneRow = maxWidth >= if (onChallenge != null) ONE_ROW_WITH_ENTRY else ONE_ROW
            Column {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AlongHudIconTile(
                        glyph = AlongGlyph.Close,
                        contentDescription = ManualDriveEngine.endText(language),
                        circular = true, elevated = false, tileSize = 32.dp,
                        onClick = onEnd,
                        modifier = Modifier.testTag("manualDriveEnd"),
                    )
                    val place = Modifier.weight(1f).padding(horizontal = 4.dp)
                    if (trip != null) ManualDriveChallengeFigures(trip, language, place) else Figures(state, line, language, place)
                    if (isOneRow) buttons()
                    AlongHudIconTile(
                        glyph = if (state.isPaused) AlongGlyph.Play else AlongGlyph.Pause,
                        contentDescription = ManualDriveWords.pause(state.isPaused, language),
                        circular = true, elevated = false, tileSize = 32.dp,
                        onClick = onPause,
                        modifier = Modifier.testTag("manualDrivePause"),
                    )
                }
                // Decision 2455: what the weather makes of the rail, on this run.
                state.rail.text(language)?.let {
                    Text(
                        it, color = AlongTheme.colors.statusOrange, style = AlongTheme.typography.chipLabel, maxLines = 2,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp).testTag("manualDriveRail"),
                    )
                }
                if (!isOneRow) {
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) { buttons() }
                }
            }
        }
    }
}

/** The line, the shift's stop and how late it is, over the stop driven to and how far it is. */
@Composable
private fun Figures(state: ManualDriveController.State, line: LineSummary?, language: AdvisorLanguage, modifier: Modifier) {
    val c = AlongTheme.colors
    val reading = state.reading
    val isWaiting = reading.phase == Reading.Phase.WAITING
    val number = DriveShiftSummaryEngine.stopNumberText(state.shift.legCount, language)
    val stop = state.stop
    val waitedFor = state.waitedFor
    val waiting = waitedFor?.waitingLabel(language) ?: ManualDriveEngine.waitingText(language)
    val said = listOfNotNull(line?.name, number, if (isWaiting) waiting else reading.label(language, stop))
        .joinToString(language.pick(", ", "，", "、"))
    Column(modifier.testTag("manualDriveFigures").clearAndSetSemantics { contentDescription = said }) {
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            if (line != null) {
                AlongLineBadge(lineCodeLabel(line), Color(0xFF000000L or LineBadge.colorOf(line.id, line.colorRgb).toLong()), compact = true)
            }
            Text(
                number ?: line?.name.orEmpty(),
                color = if (number != null) c.accentTealOnTint else c.textSecondary,
                style = AlongTheme.typography.chipLabel,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            val lateness = if (isWaiting) waitedFor?.latenessText(language) else reading.latenessText(language)
            if (lateness != null) {
                Text(
                    lateness,
                    color = if ((if (isWaiting) waitedFor?.latenessSeconds ?: 0L else reading.lateness.toLong()) > 0) c.statusOrange else c.statusGreen,
                    style = AlongTheme.typography.chipLabel,
                    maxLines = 1,
                )
            }
        }
        if (isWaiting) {
            waitedFor?.placeName?.let { name ->
                StopRow(waitedFor.placeLabel(language).orEmpty(), name, waitedFor.distanceText.orEmpty())
            }
            Text(ManualDriveEngine.waitingText(language), color = c.textPrimary, style = AlongTheme.typography.cardTitle, maxLines = 2)
            return@Column
        }
        StopRow(
            if (stop == null) ManualDriveEngine.stopLabel(language) else ManualDriveEngine.nextLabel(language),
            stop.orEmpty(), reading.distanceText(language).orEmpty(),
        )
    }
}

/** A stop, in a word what it is to the train, and how far it is. */
@Composable
private fun StopRow(label: String, stop: String, distance: String) {
    val c = AlongTheme.colors
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, color = c.textSecondary, style = AlongTheme.typography.chipLabel, maxLines = 1)
        Text(stop, color = c.textPrimary, style = AlongTheme.typography.cardTitle, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        Text(distance, color = c.textPrimary, style = AlongTheme.typography.metricValue, maxLines = 1)
    }
}

@Composable
internal fun TogglePill(text: String, label: String, on: Boolean, onChange: (Boolean) -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    val state = stringResource(if (on) R.string.toggle_on else R.string.toggle_off)
    AlongTouchTargetBox(
        onClick = { onChange(!on) },
        modifier = modifier.semantics(mergeDescendants = true) {
            contentDescription = label
            selected = on
            stateDescription = state
        },
    ) {
        Text(
            text,
            color = if (on) c.onAccentTeal else c.textPrimary,
            style = AlongTheme.typography.chipLabel,
            maxLines = 2,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .clip(shape)
                .background(if (on) c.accentTeal else c.surfaceInset, shape)
                .border(1.dp, if (on) c.accentTeal else c.borderStrong, shape)
                .padding(horizontal = 9.dp, vertical = 5.dp)
                .clearAndSetSemantics {},
        )
    }
}

// What to look out for

/** The stopping bar over the last 200 m, else that the brake is due; under it ATS-P's word and the wheels'. */
@Composable
private fun Alerts(state: ManualDriveController.State, language: AdvisorLanguage, modifier: Modifier) {
    val c = AlongTheme.colors
    val reading = state.reading
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        // The heading says it to a screen reader.
        state.waitedFor?.promptText(language)?.let { Notice(it, c.textPrimary, c.surfaceInset, Modifier.testTag("manualDrivePrompt").clearAndSetSemantics {}) }
        val bar = ManualDriveStopBar.of(reading)
        if (bar != null) {
            StopBar(bar, reading.isAssisting, reading.isTooFastForAssist, language)
        } else {
            // The heading says it to a screen reader.
            reading.stopAheadText(language)?.let { Notice(it, c.statusOrange, c.statusOrangeBg, Modifier.testTag("manualDriveStopAhead").clearAndSetSemantics {}) }
        }
        // Decision 2503: the side the doors open on, by the platforms drawn.
        ManualDriveDoorPrompt.of(state.doorSides, language)?.let { prompt ->
            Notice(prompt.shown, c.accentTealOnTint, c.surfaceInset, Modifier.testTag("manualDriveDoorSide").clearAndSetSemantics { contentDescription = prompt.text })
        }
        for (caution in ManualDriveCaution.of(reading, language)) {
            val isBraking = caution.kind == ManualDriveCaution.Kind.BRAKING
            Notice(
                caution.text,
                if (isBraking) c.statusRed else c.statusOrange,
                if (isBraking) c.statusRedBg else c.statusOrangeBg,
                // The speed to keep under changes all the time: read when it is come to, not each time.
                Modifier.testTag("manualDriveCaution").semantics { if (caution.kind != ManualDriveCaution.Kind.APPROACH) liveRegion = LiveRegionMode.Polite },
            )
        }
    }
}

@Composable
private fun Notice(text: String, ink: Color, fill: Color, modifier: Modifier) {
    val shape = RoundedCornerShape(999.dp)
    Text(
        text, color = ink, style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold), textAlign = TextAlign.Center,
        modifier = modifier.clip(shape).background(fill, shape).border(1.dp, ink, shape).padding(horizontal = 12.dp, vertical = 5.dp),
    )
}

/** Short of the point, on it or past it, in a word and a figure besides the colours (decisions 710 and 1234). */
@Composable
private fun StopBar(bar: ManualDriveStopBar, isAssisting: Boolean, isTooFast: Boolean, language: AdvisorLanguage) {
    val c = AlongTheme.colorsOnHudGlass
    val isShort = bar.state == ManualDriveStopBar.State.SHORT
    val (word, ink) = when {
        isShort && isAssisting -> ManualDriveWords.assisting(language) to c.textPrimary
        isShort && isTooFast -> ManualDriveWords.tooFast(language) to c.statusOrange
        isShort -> bar.stateText(language) to c.textSecondary
        bar.state == ManualDriveStopBar.State.ON_TARGET -> bar.stateText(language) to c.statusGreen
        else -> bar.stateText(language) to c.statusRed
    }
    AlongHudPill(
        Modifier.testTag("manualDriveStopBar").clearAndSetSemantics {
            contentDescription = ManualDriveStopBar.title(language)
            stateDescription = bar.value(language, isAssisting, isTooFast)
        },
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(word, color = ink, style = AlongTheme.typography.chipLabel, maxLines = 2, modifier = Modifier.weight(1f, fill = false))
            StopTrack(bar.marker, bar.prediction.takeUnless { isAssisting }, Modifier.weight(1.6f).widthIn(min = 72.dp).height(18.dp))
            Text(bar.text(language), color = c.textPrimary, style = AlongTheme.typography.metricValue, maxLines = 1)
        }
    }
}

@Composable
private fun StopTrack(marker: Double, prediction: Prediction?, modifier: Modifier) {
    val c = AlongTheme.colors
    Canvas(modifier) {
        val thin = 6.dp.toPx()
        val target = ManualDriveStopBar.TARGET
        val middle = size.height / 2
        fun stretch(from: Double, to: Double, tall: Float, color: Color) = drawRoundRect(
            color, Offset(size.width * from.toFloat(), middle - tall / 2), Size(size.width * (to - from).toFloat(), tall), CornerRadius(tall / 4),
        )
        stretch(0.0, 1.0, thin, c.surfaceChip)
        stretch(target.endInclusive, 1.0, thin, c.statusRed.copy(alpha = 0.45f))
        stretch(target.start, target.endInclusive, thin * 2, c.statusGreen)
        if (prediction != null) {
            // Where it would come to a stand, braking as now.
            val x = size.width * prediction.marker.toFloat()
            val reach = 6.dp.toPx()
            val diamond = Path().apply {
                moveTo(x, middle - reach)
                lineTo(x + reach, middle)
                lineTo(x, middle + reach)
                lineTo(x - reach, middle)
                close()
            }
            drawPath(
                diamond,
                when (prediction.aim) {
                    Prediction.Aim.PERFECT -> c.accentTeal
                    Prediction.Aim.ON_TARGET -> c.statusGreen
                    Prediction.Aim.PAST -> c.statusRed
                    Prediction.Aim.SHORT -> c.textSecondary
                },
            )
        }
        val width = 4.dp.toPx()
        drawRoundRect(c.textPrimary, Offset(size.width * marker.toFloat() - width / 2, 0f), Size(width, size.height), CornerRadius(width / 2))
    }
}

// The speed and the handle

@Composable
private fun HandlePanel(state: ManualDriveController.State, direction: LeverDirection, language: AdvisorLanguage, pitch: Dp, controller: ManualDriveController, modifier: Modifier) {
    val density = LocalDensity.current
    val reading = state.reading
    val isReady = reading.phase == Reading.Phase.DRIVING
    CompositionLocalProvider(LocalDensity provides Density(density.density, minOf(density.fontScale, HANDLE_FONT_SCALE))) {
        AlongFloatingCard(modifier.alpha(if (isReady) 1f else 0.6f).testTag("manualDriveHandle"), isSeeThrough = true, contentPadding = PaddingValues(8.dp)) {
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SpeedFigures(reading, state.waitedFor, language)
                Column(Modifier.fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    // The emergency brake is at the track's brake end.
                    val isBrakeOnTop = direction == LeverDirection.PULL_FOR_POWER
                    if (isBrakeOnTop) EmergencyKey(isReady && !reading.notch.isEmergency, language) { controller.setNotch(Notch.EMERGENCY) } else NotchMark(reading.notch)
                    Spacer(Modifier.weight(1f))
                    if (isBrakeOnTop) NotchMark(reading.notch) else EmergencyKey(isReady && !reading.notch.isEmergency, language) { controller.setNotch(Notch.EMERGENCY) }
                }
                Track(reading.notch, direction, pitch, isReady, language, onNotch = controller::setNotch, onStep = controller::moveNotch)
            }
        }
    }
}

/** The speed, the largest figure on the screen, over the way's limit when it has one: the world's train's while it is [waitedFor]. */
@Composable
private fun SpeedFigures(reading: Reading, waitedFor: DriverHudFacts?, language: AdvisorLanguage) {
    val c = AlongTheme.colors
    Column(
        Modifier.fillMaxHeight().widthIn(min = 64.dp).testTag("manualDriveSpeed").clearAndSetSemantics {
            contentDescription = ManualDriveWords.speed(language)
            stateDescription = waitedFor?.speedLabel(language) ?: ManualDriveWords.speedValue(reading, language)
        },
        horizontalAlignment = Alignment.End,
    ) {
        Text(
            "${waitedFor?.speedKmh ?: reading.speed}",
            color = if (reading.isOverspeed) c.statusRed else c.textPrimary,
            style = AlongTheme.typography.metricValueLarge.copy(fontSize = 34.sp, lineHeight = 38.sp),
            maxLines = 1,
        )
        Text("km/h", color = c.textSecondary, style = AlongTheme.typography.chipLabel, maxLines = 1)
        Spacer(Modifier.weight(1f))
        (if (waitedFor != null) waitedFor.limitHereKmh else reading.limit)?.let { limit ->
            Box(Modifier.size(46.dp).background(c.surfaceInset, CircleShape).border(5.dp, c.statusRed, CircleShape), contentAlignment = Alignment.Center) {
                Text("$limit", color = c.textPrimary, style = AlongTheme.typography.metricValue, maxLines = 1, softWrap = false)
            }
        }
    }
}

/** Power in the app's teal, the brake in amber, the emergency brake in red. */
@Composable
private fun notchColour(notch: Notch): Color {
    val c = AlongTheme.colors
    return if (notch.isEmergency) c.statusRed else if (notch.step > 0) c.accentTeal else if (notch.step < 0) c.accentAmber else c.surfaceChip
}

/** The notch it stands on, in large; the track says it to a screen reader. */
@Composable
private fun NotchMark(notch: Notch) {
    val fill = notchColour(notch)
    Box(
        Modifier.size(width = 56.dp, height = 44.dp).background(fill, RoundedCornerShape(10.dp)).testTag("manualDriveNotch").clearAndSetSemantics {},
        contentAlignment = Alignment.Center,
    ) { Text(notch.mark, color = if (notch == Notch.NEUTRAL) AlongTheme.colors.textPrimary else inkOn(fill), style = AlongTheme.typography.metricValueLarge, maxLines = 1) }
}

@Composable
private fun EmergencyKey(isOn: Boolean, language: AdvisorLanguage, onClick: () -> Unit) {
    val c = AlongTheme.colors
    val label = ManualDriveEngine.emergencyText(language)
    AlongTouchTargetBox(onClick = onClick, enabled = isOn, modifier = Modifier.testTag("manualDriveEmergency").semantics { contentDescription = label }) {
        Box(
            Modifier.size(width = 56.dp, height = MIN_TOUCH_TARGET_DP).alpha(if (isOn) 1f else 0.5f).background(c.statusRed, RoundedCornerShape(10.dp)).clearAndSetSemantics {},
            contentAlignment = Alignment.Center,
        ) { Text(Notch.EMERGENCY.mark, color = inkOn(c.statusRed), style = AlongTheme.typography.metricValueLarge, maxLines = 1) }
    }
}

/**
 * The lever's track. A drag moves the handle from where it stood, a notch a tick, past the last one
 * into the emergency brake; a tap on either side of it moves it one notch and never that far. A
 * screen reader moves it as a slider, or with the two steps by name.
 */
@Composable
private fun Track(
    notch: Notch, direction: LeverDirection, pitch: Dp, isReady: Boolean, language: AdvisorLanguage,
    onNotch: (Notch) -> Unit, onStep: (towardsPower: Boolean) -> Unit,
) {
    val c = AlongTheme.colors
    val ticks = Lever.ticks(direction)
    val held by rememberUpdatedState(notch)
    val moveTo by rememberUpdatedState(onNotch)
    val step by rememberUpdatedState(onStep)
    val handleHeight = maxOf(pitch + 6.dp, 18.dp)
    val centre by animateDpAsState(
        ManualDriveHandle.centre(notch, direction, pitch.value).dp,
        AndroidMotionPolicy.spec(LocalReduceMotion.current, tween(HANDLE_MILLIS)), label = "handle",
    )
    Box(
        Modifier
            .size(TRACK_WIDTH, pitch * ticks.size)
            .testTag("manualDriveTrack")
            .clearAndSetSemantics {
                contentDescription = ManualDriveEngine.leverText(language) + ". " + ManualDriveEngine.leverHint(direction, language)
                stateDescription = notch.label(language)
                val lowest = Notch.FULL_BRAKE.step.toFloat()
                val highest = Notch.FULL_POWER.step.toFloat()
                progressBarRangeInfo = ProgressBarRangeInfo(notch.step.toFloat().coerceIn(lowest, highest), lowest..highest, ticks.size - 2)
                if (!isReady) {
                    disabled()
                } else {
                    setProgress { wanted ->
                        if (wanted == notch.step.toFloat()) return@setProgress false
                        onStep(wanted > notch.step)
                        true
                    }
                    customActions = listOf(true to ManualDriveEngine.powerText(language), false to ManualDriveEngine.brakeText(language)).map { (power, name) ->
                        CustomAccessibilityAction(name) {
                            onStep(power)
                            true
                        }
                    }
                }
            }
            .pointerInput(direction, pitch, isReady) {
                if (!isReady) return@pointerInput
                val tick = pitch.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    val from = held
                    var isDragging = false
                    while (true) {
                        val finger = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                        // Taken away, as when a call comes in: no tap.
                        if (finger.isConsumed) break
                        val moved = finger.position.y - down.position.y
                        if (abs(moved) > DRAG_SLOP.toPx()) isDragging = true
                        finger.consume()
                        if (isDragging) ManualDriveHandle.dragged(from, moved, direction, tick).let { if (it != held) moveTo(it) }
                        if (!finger.pressed) {
                            if (!isDragging) step(ManualDriveHandle.tapsPower(down.position.y, ManualDriveHandle.centre(held, direction, tick), direction))
                            break
                        }
                    }
                }
            }
            .background(c.surfaceChip, RoundedCornerShape(10.dp)),
    ) {
        Column {
            for (tick in ticks) {
                val isNamed = tick == Notch.FULL_POWER || tick == Notch.NEUTRAL || tick == Notch.FULL_BRAKE || tick.step == -4
                Row(Modifier.height(pitch).padding(start = 4.dp), horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        if (isNamed) tick.mark else "", color = c.textPrimary, textAlign = TextAlign.End, maxLines = 1, softWrap = false,
                        style = AlongTheme.typography.microLabel.copy(lineHeight = 10.sp, letterSpacing = 0.sp), modifier = Modifier.width(18.dp),
                    )
                    Box(
                        Modifier
                            .size(if (tick == Notch.NEUTRAL) 20.dp else if (isNamed) 16.dp else 9.dp, if (tick == Notch.NEUTRAL) 4.dp else 2.dp)
                            .background(if (tick == Notch.NEUTRAL) c.textPrimary else notchColour(tick), CircleShape),
                    )
                }
            }
        }
        Row(
            Modifier
                .offset { IntOffset(24.dp.roundToPx(), (centre - handleHeight / 2).roundToPx()) }
                .size(36.dp, handleHeight)
                .background(if (notch.isEmergency) c.statusRed else c.textPrimary, CircleShape),
            horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) { repeat(3) { Box(Modifier.size(2.dp, 8.dp).background(c.surfaceCard, CircleShape)) } }
    }
}

// The marks at a stop

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ResultCard(state: ManualDriveController.State, controller: ManualDriveController, language: AdvisorLanguage, modifier: Modifier) {
    val c = AlongTheme.colors
    val card = ManualDriveCard.of(state) ?: return
    val words = state.reading.result?.text(language, state.settlement) ?: return
    val report = if (card.showsReport) state.shift.report(language) else null
    AlongFloatingCard(modifier.widthIn(max = CARD_WIDTH).fillMaxWidth().testTag("manualDriveResult")) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                (if (report != null) report.grade else words.grade)?.let { grade ->
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(grade, color = c.accentTealOnTint, style = AlongTheme.typography.metricValueLarge.copy(fontSize = 34.sp, lineHeight = 38.sp))
                        val total = words.total
                        if (report == null && total != null) {
                            Text(ManualDriveEngine.marksText(total, language), color = c.textSecondary, style = AlongTheme.typography.chipLabel)
                        }
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(report?.title ?: words.title, color = c.textPrimary, style = AlongTheme.typography.panelTitle)
                    val lines = if (report != null) listOfNotNull(report.summary, report.grades, report.stopping, report.timing) else words.lines
                    for (line in lines) Text(line, color = c.textPrimary, style = AlongTheme.typography.bodyCompact.copy(fontSize = 13.sp, lineHeight = 18.sp))
                    if (report != null) Text(words.title, color = c.textSecondary, style = AlongTheme.typography.chipLabel)
                    if (card.showsProgress) state.shift.progressText(language)?.let { Text(it, color = c.accentTealOnTint, style = AlongTheme.typography.chipLabel) }
                    if (card.offersDoors) {
                        Text(ManualDriveWords.doors(state.doors == Doors.OPEN, state.doorSides, language), color = c.textSecondary, style = AlongTheme.typography.chipLabel)
                    }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (card.offersNext) {
                    AlongActionButton(
                        text = ManualDriveWords.nextStop(language), style = CtaStyle.TEAL, leadingGlyph = AlongGlyph.ChevronRight, enabled = card.isNextReady,
                        modifier = Modifier.testTag("manualDriveNext").semantics { onClick(label = ManualDriveWords.nextStopHint(language), action = null) },
                        onClick = controller::goOn,
                    )
                }
                if (card.offersAgain) {
                    AlongActionButton(
                        text = ManualDriveWords.driveAgain(language), style = CtaStyle.SECONDARY, leadingGlyph = AlongGlyph.Undo,
                        modifier = Modifier.testTag("manualDriveAgain").semantics { onClick(label = ManualDriveWords.driveAgainHint(language), action = null) },
                        onClick = controller::driveAgain,
                    )
                }
                if (card.offersDoors) {
                    val isOpen = state.doors == Doors.OPEN
                    AlongActionButton(
                        text = if (isOpen) ManualDriveWords.closeDoors(language) else ManualDriveWords.openDoors(language), style = CtaStyle.SECONDARY,
                        modifier = Modifier.testTag("manualDriveDoors"),
                        onClick = { controller.setDoors(!isOpen) },
                    )
                }
                AlongActionButton(
                    text = ManualDriveEngine.doneText(language), style = if (card.offersNext) CtaStyle.SECONDARY else CtaStyle.TEAL,
                    modifier = Modifier.testTag("manualDriveDone"),
                    onClick = controller::end,
                )
            }
        }
    }
}
