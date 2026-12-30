package io.github.a91453.railwaygame

import androidx.compose.runtime.staticCompositionLocalOf
import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveEngine.Lever
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirection
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirectionMode
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading

/*
 * Decision 2405: what the driving screen decides, apart from its drawing (`ManualDriveOverlay`):
 * which way the handle goes, what a finger on it means, what is felt, and what the card at a stop
 * offers. Ported from `Map3DDriveControls.swift`.
 */

/** The way to drive the followed train by hand; `null` where there is no 3D map to drive on. */
internal class ManualDriveEntry(val canDrive: (TrainFollowState?) -> Boolean, val start: () -> Unit)

internal val LocalManualDriveEntry = staticCompositionLocalOf<ManualDriveEntry?> { null }

/** The handle of the 3D map's driving screen. */
internal object ManualDriveHandle {
    /** Notches between full power and the emergency brake: a drag this many ticks long goes all the way. */
    private val STEPS = Notch.ALL.size - 1

    /** Which way it goes for power on the map of [region], by that map's own custom (decision 1964). */
    fun direction(region: WorldRegionInfo?): LeverDirection {
        val street = Map3DStreetLightEngine.region(region?.anchorLatitudeE7 ?: 0L, region?.anchorLongitudeE7 ?: 0L)
        return LeverDirectionMode.REGIONAL.resolved(ManualDriveEngine.StreetRegion.valueOf(street.name))
    }

    /** Where the handle's middle is down a track of ticks [pitch] tall. */
    fun centre(notch: Notch, direction: LeverDirection, pitch: Float): Float = pitch / 2 + Lever.tick(notch, direction) * pitch

    /** Whether a tap at [y] is on the power side of a handle whose middle is at [centre]. */
    fun tapsPower(y: Float, centre: Float, direction: LeverDirection): Boolean = (y < centre) == (direction == LeverDirection.PUSH_FOR_POWER)

    /** Whether the up key gives power (else the down key does). */
    fun upGivesPower(direction: LeverDirection): Boolean = direction == LeverDirection.PUSH_FOR_POWER

    /** The notch a finger that has moved [dragged] down since it found the handle at [start] holds it on. */
    fun dragged(start: Notch, dragged: Float, direction: LeverDirection, pitch: Float): Notch =
        Lever.notch(start, (dragged / (pitch * STEPS)).toDouble(), direction)
}

/** What a finger feels as a run goes from one reading to the next (`Map3DDriveFeedback`, `Map3DDrivePanel`). */
internal enum class ManualDriveFeel {
    /** The handle a notch on; into neutral, over it or into the emergency brake. */
    STEP, HEAVY,

    /** Onto the stopping target, or the assist taking the brake. */
    SOFT,

    /** Past the target, ATS-P braking, or the wheels slipping. */
    WARNING,

    /** The run is over: at the stop, or not. */
    ARRIVED, MISSED;

    companion object {
        /** The one that matters most; `null` for nothing to feel. */
        fun of(from: Reading, to: Reading): ManualDriveFeel? {
            val result = to.result
            if (result != null) return if (from.result != null) null else if (result.outcome == Outcome.STOPPED) ARRIVED else MISSED
            val target = ManualDriveStopBar.feel(ManualDriveStopBar.of(from)?.state, ManualDriveStopBar.of(to)?.state)
            return when {
                to.protection?.isBraking == true && from.protection?.isBraking != true -> WARNING
                target == ManualDriveStopBar.Feel.PAST || (from.slip == null && to.slip != null) -> WARNING
                target == ManualDriveStopBar.Feel.ON_TARGET || (to.isAssisting && !from.isAssisting) -> SOFT
                else -> when (Lever.detent(from.notch, to.notch)) {
                    Lever.Detent.HEAVY -> HEAVY
                    Lever.Detent.STEP -> STEP
                    null -> null
                }
            }
        }

        /** A stop of a trip just made, as any result is felt: the trip goes on without one (decision 2440). */
        fun ofStop(from: RunChallengeStop?, to: RunChallengeStop?): ManualDriveFeel? =
            if (to == null || to == from) null else if (to.isMissed) MISSED else ARRIVED
    }
}

/** What the card at the end of a run offers (`Map3DDriveResultCard`). */
internal data class ManualDriveCard(
    /** The button to the next stop, and whether the game has counted the run so that it can be pressed. */
    val offersNext: Boolean,
    val isNextReady: Boolean,
    val offersDoors: Boolean,
    /** Only with [showsReport]: a new shift. */
    val offersAgain: Boolean,
    /** The whole shift's marks, once one of more than one stop has ended; else [showsProgress], how it goes so far. */
    val showsReport: Boolean,
    val showsProgress: Boolean,
) {
    companion object {
        fun of(state: ManualDriveController.State): ManualDriveCard? {
            val result = state.reading.result ?: return null
            // Told before the game has counted the run, so that no button comes in under a finger.
            val goesOn = state.canContinue || (state.isSettling && result.outcome == Outcome.STOPPED && state.hasMoreStops)
            val isShift = state.shift.legCount > 1
            val showsReport = isShift && !goesOn
            return ManualDriveCard(
                offersNext = goesOn, isNextReady = state.canContinue, offersDoors = state.doors != Doors.NONE,
                offersAgain = showsReport && state.hasMoreStops && !state.isSettling,
                showsReport = showsReport, showsProgress = isShift && !showsReport,
            )
        }
    }
}
