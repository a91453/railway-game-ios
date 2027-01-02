package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2583: the landmarks told of a little before they come by the
 * window, as `Map3DWindowSights.swift` has them, function for function: which
 * landmarks, out of which side, when, and the line. Change that file first;
 * `Map3DWindowSightsEngineTest` locks it.
 *
 * Android's 3D map has no view out of a train's window or cab yet and is not
 * told the way a train will run, so no screen shows the line: these are the
 * rules for the day it does. Turning the view to a landmark
 * (`Map3DWindowSights.looking`) waits for those views.
 */
internal object Map3DWindowSightsEngine {
    /** How often the way ahead is looked from, metres. */
    const val STEP = 200.0

    /** A landmark this near the way is always told. */
    const val NEAR = 300.0

    /** The farthest one told; past [NEAR] only one that stands out ([Landmark.isLead], or [TALL] metres high). */
    const val FAR = 1_500.0
    const val TALL = 30.0

    /** The farthest in a city, where houses stand in between. */
    const val FAR_IN_CITY = 600.0

    /** Game seconds before it comes by that a sight is told, and the least between one told and the next. */
    const val LEAD = 180.0
    const val PAUSE = 180.0

    /** A postcard's landmark, in metres on the world's plan, whose y runs south. */
    data class Landmark(
        val id: String,
        val title: RailPassportText,
        val x: Double,
        val y: Double,
        /** Over the ground, metres. */
        val height: Double,
        /** One whose postcard is taken out of a train's window. */
        val isLead: Boolean,
    )

    /** A place on the way ahead, [along] metres from where the train is. */
    data class Spot(
        val along: Double,
        val x: Double,
        val y: Double,
        val dx: Double,
        val dy: Double,
        val inTunnel: Boolean,
        val isTurned: Boolean,
    )

    /** A landmark where the way comes nearest to it. */
    data class Sight(
        val id: String,
        val title: RailPassportText,
        /** The side of the train as it runs by. */
        val side: Map3DWindowSide,
        /** Metres along the way to there, and from there to the landmark. */
        val along: Double,
        val away: Double,
        /** The game second it comes by. */
        val passAt: Double,
    )

    /** A station's own building: the train's announcements call it already. */
    fun isStation(id: String): Boolean = "station" in id

    /** Whether a landmark [away] metres from the way is worth telling. */
    fun isWorthTelling(height: Double, isLead: Boolean, away: Double, inCity: Boolean): Boolean =
        away <= NEAR || away <= (if (inCity) FAR_IN_CITY else FAR) && (isLead || height >= TALL)

    private class Best(val spot: Spot, val along: Double, val away: Double, val forward: Double, val across: Double)

    /** The sights along [spots], the first to come by first (`sights(of:along:endsOpen:inCity:passAt:)`). */
    fun sights(
        landmarks: List<Landmark>,
        spots: List<Spot>,
        endsOpen: Boolean,
        inCity: (Spot) -> Boolean,
        passAt: (Double) -> Double,
    ): List<Sight> {
        val ahead = spots.takeWhile { !it.isTurned }
        val last = ahead.lastOrNull() ?: return emptyList()
        return landmarks.filter { !isStation(it.id) }.mapNotNull { landmark ->
            val best = nearest(landmark, ahead) ?: return@mapNotNull null
            // Not one behind already, nor one ahead where the way ends.
            val comesBy = best.forward >= 0 && abs(best.across) >= best.away / 2 && !(endsOpen && best.along > last.along - STEP)
            if (!comesBy || !isWorthTelling(landmark.height, landmark.isLead, best.away, best.away > FAR_IN_CITY && inCity(best.spot))) {
                return@mapNotNull null
            }
            Sight(
                landmark.id, landmark.title, if (best.across >= 0) Map3DWindowSide.LEFT else Map3DWindowSide.RIGHT,
                best.along, best.away, passAt(best.along),
            )
        }.sortedWith(compareBy({ it.passAt }, { it.away }, { it.id }))
    }

    private fun nearest(landmark: Landmark, ahead: List<Spot>): Best? {
        var best: Best? = null
        for ((index, spot) in ahead.withIndex()) {
            if (spot.inTunnel) continue
            // On to the next place, straight; to its own way at the last.
            var wayX = spot.dx
            var wayY = spot.dy
            var length = 0.0
            val next = ahead.getOrNull(index + 1)
            if (next != null && !next.inTunnel) {
                val long = hypot(next.x - spot.x, next.y - spot.y)
                if (long > 1) {
                    wayX = (next.x - spot.x) / long
                    wayY = (next.y - spot.y) / long
                    length = long
                }
            }
            val toX = landmark.x - spot.x
            val toY = landmark.y - spot.y
            val forward = toX * wayX + toY * wayY
            val onto = min(max(forward, 0.0), length)
            val away = hypot(toX - wayX * onto, toY - wayY * onto)
            if (best != null && best.away <= away) continue
            // The left of (dx, dy) is (dy, -dx), for y runs south.
            best = Best(spot, spot.along + onto, away, forward, toX * wayY - toY * wayX)
        }
        return best
    }

    /** One way of a train's service, from one turning back to the next. */
    data class Trip(val train: Long, val cycle: Long, val turns: Int)

    sealed interface Stage {
        /** It comes by in about so many minutes. */
        data class Ahead(val minutes: Int) : Stage
        data object Soon : Stage

        /** It is beside the train. */
        data object Beside : Stage
    }

    /** The one line shown. */
    data class Line(val id: String, val title: RailPassportText, val side: Map3DWindowSide, val stage: Stage) {
        fun text(language: DisplayLanguage): String {
            val isLeft = side == Map3DWindowSide.LEFT
            val name = title.text(language)
            return when (language) {
                DisplayLanguage.ENGLISH -> (if (isLeft) "Left" else "Right") + when (stage) {
                    is Stage.Ahead -> ", in about ${stage.minutes} min: $name"
                    Stage.Soon -> ", coming up: $name"
                    Stage.Beside -> ": $name"
                }
                DisplayLanguage.TRADITIONAL_CHINESE -> (if (isLeft) "左側" else "右側") + when (stage) {
                    is Stage.Ahead -> "，約 ${stage.minutes} 分鐘後：$name"
                    Stage.Soon -> "，快到了：$name"
                    Stage.Beside -> "：$name"
                }
                DisplayLanguage.JAPANESE -> (if (isLeft) "左側" else "右側") + when (stage) {
                    is Stage.Ahead -> "、約${stage.minutes}分後：$name"
                    Stage.Soon -> "、まもなく：$name"
                    Stage.Beside -> "：$name"
                }
            }
        }
    }

    /** What the train does now; [now] in game seconds. */
    data class Moment(val trip: Trip, val now: Double, val tenthsPerTick: Long, val inTunnel: Boolean)

    /** Chooses what is told: each landmark once a trip, and none sooner than [PAUSE] after the one before. */
    class Guide {
        private var trip: Trip? = null
        private val told = mutableSetOf<String>()
        private var toldAt: Double? = null
        private var shown: Sight? = null

        private fun reset() {
            trip = null
            told.clear()
            toldAt = null
            shown = null
        }

        /** The line shown at [moment], of the [sights] ahead; `null` for none. */
        fun line(moment: Moment, sights: List<Sight>, isEnabled: Boolean = true): Line? {
            // Another train, or the clock put back: all from the start.
            if (!isEnabled || trip?.let { it.train != moment.trip.train } == true || toldAt?.let { it > moment.now } == true) reset()
            if (!isEnabled) return null
            if (trip != moment.trip) {
                trip = moment.trip
                told.clear()
                // One the train has just come by is seen out.
                if (shown?.let { it.passAt > moment.now } == true) shown = null
            }
            val beside = beside(moment.tenthsPerTick)
            shown?.let { old ->
                val again = sights.firstOrNull { it.id == old.id }
                if (again != null && old.passAt > moment.now) {
                    shown = again
                } else if (moment.now > old.passAt + beside || old.passAt > moment.now + beside) {
                    // Gone by, or no longer on the way.
                    shown = null
                }
            }
            if (!isReadable(moment.tenthsPerTick) || moment.inTunnel) return null
            if (shown == null && toldAt?.let { moment.now - it >= PAUSE } != false) {
                sights.firstOrNull { it.passAt > moment.now && it.passAt <= moment.now + LEAD && it.id !in told }?.let {
                    shown = it
                    told += it.id
                    toldAt = moment.now
                }
            }
            return shown?.let { Line(it.id, it.title, it.side, stage(it.passAt - moment.now, moment.tenthsPerTick)) }
        }

        companion object {
            private const val TENTHS_AT_X1 = 1L
            private const val TENTHS_AT_X60 = 60L

            /** At 60× and faster a landmark is gone before its name is read. */
            fun isReadable(tenthsPerTick: Long): Boolean = tenthsPerTick < TENTHS_AT_X60

            /** How many game seconds before and after coming by a landmark is beside the train. */
            fun beside(tenthsPerTick: Long): Double = if (tenthsPerTick > TENTHS_AT_X1) 40.0 else 20.0

            /** What is said of a landmark that comes by in [seconds]. */
            fun stage(seconds: Double, tenthsPerTick: Long): Stage = when {
                seconds <= beside(tenthsPerTick) -> Stage.Beside
                // At 10× a minute is six seconds: no use counting them.
                tenthsPerTick > TENTHS_AT_X1 || seconds < 45 -> Stage.Soon
                else -> Stage.Ahead(max(1, floor(seconds / 60 + 0.5).toInt()))
            }
        }
    }
}
