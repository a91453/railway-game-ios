package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Decision 1918: how far the 3D map leans over, as iOS's `Map3DCamera.lean`
 * (decisions 555 and 1913). [orbitPitchDeg] is the camera's own angle above the
 * horizon, set by a preset or one finger, the same at every distance.
 * [leanDeg] is what two fingers dragged up the screen lean it over beyond that:
 * all of it shows up to 1.2 km away, none from 2.4 km, so pinching out goes back
 * to the camera's own angle and pinching in again finds the lean where it was.
 * With no lean the camera is as it was before this decision, to the bit.
 *
 * Decision 1973: from 2.4 km out the camera's own angle rises to a plan of the
 * city, [PLAN_PITCH] from 3.6 km, as iOS's camera looks straight down from far
 * away ([planShare]). Nearer than that nothing changes, and pinching in again
 * finds the angle where it was.
 */
internal data class Map3DTilt(val orbitPitchDeg: Double, val leanDeg: Double = 0.0) {
    /** The camera's angle above the horizon seen from [distance] metres. */
    fun pitchDeg(distance: Double): Double {
        // An angle that is no number would leave the camera nowhere.
        if (!orbitPitchDeg.isFinite()) return UNKNOWN_ORBIT
        val plan = planShare(distance)
        // No lean shows where the plan does: the one is gone where the other starts.
        if (plan > 0.0) return orbitPitchDeg + max(PLAN_PITCH - orbitPitchDeg, 0.0) * plan
        if (!(leanDeg > 0.0)) return orbitPitchDeg
        val own = 90.0 - orbitPitchDeg
        return 90.0 - min(own + min(leanDeg, MOST_TILT) * leanShare(distance), max(own, MOST_TILT))
    }

    /** The most lean that still changes the view from [distance]: 0 where none shows. */
    private fun leanRoom(distance: Double): Double {
        val share = leanShare(distance)
        if (!(share > 0.0)) return 0.0
        return min(max(MOST_TILT - (90.0 - orbitPitchDeg), 0.0) / share, MOST_TILT)
    }

    /**
     * Two fingers dragged [downDp] down the screen since they leaned from here
     * (up, negative, leans over). Where the lean fades out, the view tilts by its
     * share and not faster to make up for it: a small drag from far out would
     * else be a whole lean once pinched in. Nothing changes where none shows.
     */
    fun leaned(downDp: Double, distance: Double): Map3DTilt {
        val room = leanRoom(distance)
        if (!downDp.isFinite() || !(room > 0.0)) return this
        return copy(leanDeg = (min(leanDeg, room) - downDp * LEAN_DEGREES_PER_DP).coerceIn(0.0, room))
    }

    /**
     * One finger turned the view [degrees] toward straight down (negative:
     * toward the horizon). With no lean, the orbit as it always was. With one,
     * down takes the lean back first, so the view follows the finger at once.
     * Decision 1973: where the plan shows, by the share that is still the
     * orbit's, and nothing over the plan itself: a turn no one saw would else
     * be there once pinched in.
     */
    fun orbited(degrees: Double, distance: Double): Map3DTilt {
        if (!degrees.isFinite()) return this
        val plan = planShare(distance)
        if (plan >= 1.0) return this
        return if (plan > 0.0) turned(degrees * (1.0 - plan), distance) else turned(degrees, distance)
    }

    private fun turned(degrees: Double, distance: Double): Map3DTilt {
        if (!(leanDeg > 0.0)) return copy(orbitPitchDeg = (orbitPitchDeg + degrees).coerceIn(LOWEST_ORBIT, HIGHEST_ORBIT))
        val share = leanShare(distance)
        if (degrees > 0.0) {
            val shown = min(leanDeg, leanRoom(distance)) * share
            if (shown >= degrees) return copy(leanDeg = (shown - degrees) / share)
            // Where none of it shows, it is kept for when the camera comes nearer.
            val left = if (share > 0.0) 0.0 else leanDeg
            return Map3DTilt((orbitPitchDeg + degrees - shown).coerceIn(LOWEST_ORBIT, HIGHEST_ORBIT), left)
        }
        // Toward the horizon: no further than the lean and the orbit together may go.
        val lowest = min(max(LOWEST_ORBIT, 90.0 - MOST_TILT + leanDeg * share), orbitPitchDeg)
        return copy(orbitPitchDeg = max(orbitPitchDeg + degrees, lowest))
    }

    /**
     * [pitchDeg], raised if it must be until the eye stands [CLEARANCE] metres
     * over the [ground] under it, so a low view does not back into a hill (iOS
     * `leanedClear(of:)`). It only takes lean away, never past the camera's own
     * angle, and keeps [leanDeg] for when the ground lets it. Ground whose
     * height is not known holds nothing back.
     */
    fun clearPitchDeg(
        targetX: Double, targetY: Double, targetZ: Double,
        yawDeg: Double, distance: Double, ground: TerrainHeights3D?,
    ): Double {
        val wanted = pitchDeg(distance)
        if (ground == null || !(wanted < orbitPitchDeg)) return wanted
        val yaw = Math.toRadians(yawDeg)
        fun isClear(pitchDeg: Double): Boolean {
            val pitch = Math.toRadians(pitchDeg)
            val back = distance * cos(pitch)
            val under = ground.heightAt(targetX - back * sin(yaw), targetZ + back * cos(yaw))
            return !under.isFinite() || targetY + distance * sin(pitch) >= under + CLEARANCE
        }
        if (isClear(wanted)) return wanted
        var blocked = wanted
        while (blocked < orbitPitchDeg) {
            var clear = min(blocked + 1.0, orbitPitchDeg)
            if (isClear(clear)) {
                // Between the two, so the view does not step by degrees.
                repeat(8) {
                    val middle = (clear + blocked) / 2
                    if (isClear(middle)) clear = middle else blocked = middle
                }
                return clear
            }
            blocked = clear
        }
        return orbitPitchDeg
    }

    /**
     * Decision 1938: this tilt with no more lean than is seen from [distance]
     * while the ground holds the view up at [seenPitchDeg] ([clearPitchDeg]).
     */
    private fun asSeen(seenPitchDeg: Double, distance: Double): Map3DTilt {
        val share = leanShare(distance)
        if (!(share > 0.0)) return this
        return copy(leanDeg = ((orbitPitchDeg - seenPitchDeg) / share).coerceIn(0.0, leanDeg))
    }

    /** Whether the ground holds the view, seen at [seenPitchDeg], higher than this tilt asks for. */
    private fun isHeld(seenPitchDeg: Double, distance: Double) = seenPitchDeg > pitchDeg(distance)

    /**
     * Decision 1938: [leaned], from the view the player sees ([seenPitchDeg]), as
     * iOS's `Map3DLeanHold` (decision 1923). Where the ground holds the lean back,
     * two fingers drawn down raise the view at once, with no slack to take up
     * first; pushed up, they add to the lean that comes back past the hill.
     */
    fun leanedFrom(seenPitchDeg: Double, downDp: Double, distance: Double): Map3DTilt {
        val from = if (downDp > 0.0 && isHeld(seenPitchDeg, distance)) asSeen(seenPitchDeg, distance) else this
        return from.leaned(downDp, distance)
    }

    /**
     * Decision 1938: [orbited], from the view the player sees ([seenPitchDeg]).
     * Where the ground holds the lean back, one finger toward straight down raises
     * the view at once; toward the horizon it does nothing, or the orbit's own
     * angle, which the ground does not hold, would sink into the hill unseen.
     */
    fun orbitedFrom(seenPitchDeg: Double, degrees: Double, distance: Double): Map3DTilt = when {
        !isHeld(seenPitchDeg, distance) -> orbited(degrees, distance)
        degrees > 0.0 -> asSeen(seenPitchDeg, distance).orbited(degrees, distance)
        else -> this
    }

    companion object {
        /** The most two fingers lean the view over, from straight down (iOS `mostLean`). */
        const val MOST_TILT = 80.0

        /** All of the lean shows up to here, none from there out, metres (iOS `leanHoldsTo`, `leanGoneFrom`). */
        const val LEAN_HOLDS_TO = 1_200.0
        const val LEAN_GONE_FROM = 2_400.0

        /**
         * Decision 1973: the camera's own angle all the way to [LEAN_GONE_FROM],
         * the plan from [PLAN_FROM] out, metres. The overview preset (2.2 km)
         * is nearer than either and keeps its own.
         */
        const val PLAN_FROM = 3_600.0

        /** The plan's angle above the horizon: as good as straight down, and the heading still turns the map. */
        const val PLAN_PITCH = 88.0

        /** What is drawn for an orbit's angle that is no number: the camera's angle as the map opens. */
        const val UNKNOWN_ORBIT = 27.0

        /** Degrees for each dp two fingers drag (iOS and MapLibre: 0.5 a point). */
        const val LEAN_DEGREES_PER_DP = 0.5

        /** One finger's range above the horizon, unchanged. */
        const val LOWEST_ORBIT = 12.0
        const val HIGHEST_ORBIT = 80.0

        /** How far over the ground a leaned camera's eye stands, metres (iOS `leanClearance`). */
        const val CLEARANCE = 10.0

        /** How much of the lean shows from [distance]: a smoothstep between the two distances (iOS `leanShare`). */
        fun leanShare(distance: Double): Double {
            // Decision 1973: nor from a distance that is none.
            if (distance.isNaN() || distance < 0.0 || distance >= LEAN_GONE_FROM) return 0.0
            if (distance <= LEAN_HOLDS_TO) return 1.0
            val t = (LEAN_GONE_FROM - distance) / (LEAN_GONE_FROM - LEAN_HOLDS_TO)
            return t * t * (3 - 2 * t)
        }

        /** Decision 1973: how much of the plan shows from [distance]: a smoothstep from [LEAN_GONE_FROM] to [PLAN_FROM]. */
        fun planShare(distance: Double): Double {
            if (distance.isNaN() || distance <= LEAN_GONE_FROM) return 0.0
            if (distance >= PLAN_FROM) return 1.0
            val t = (distance - LEAN_GONE_FROM) / (PLAN_FROM - LEAN_GONE_FROM)
            return t * t * (3 - 2 * t)
        }
    }
}

/**
 * Decision 1918: whether two fingers lean the 3D map over or move and zoom it,
 * decided once for each touch as iOS's `Map3DTiltDrag` (its rule from MapLibre
 * GL JS's two-finger pitch handler, BSD-3-Clause; the rule, not its code): the
 * fingers side by side, both going the same way up or down the screen, more so
 * than across, and no closer or farther apart than a little.
 *
 * On iOS two fingers never move the map; here they do, so the fingers must lie
 * nearer level: 20°, what MapLibre Android's gestures ask where the two are
 * also told apart (`DEFAULT_SHOVE_MAX_ANGLE`). Lengths are in dp.
 */
internal class TwoFingerTilt(private val x0: Float, private val y0: Float, private val x1: Float, private val y1: Float) {
    enum class Verdict { UNDECIDED, LEANS, OTHER }

    var verdict = Verdict.UNDECIDED
        private set

    /** The verdict with the same two fingers now here. Once decided it stays until they lift. */
    fun move(nowX0: Float, nowY0: Float, nowX1: Float, nowY1: Float): Verdict {
        if (verdict != Verdict.UNDECIDED) return verdict
        val ax = nowX0 - x0
        val ay = nowY0 - y0
        val bx = nowX1 - x1
        val by = nowY1 - y1
        if (!((hypot(ax, ay) + hypot(bx, by)) / 2 >= DECIDE_AFTER)) return verdict
        val before = hypot(x1 - x0, y1 - y0)
        val after = hypot(nowX1 - nowX0, nowY1 - nowY0)
        val leans = Math.toDegrees(atan2(abs(y1 - y0), abs(x1 - x0)).toDouble()) <= STEEPEST_PAIR &&
            ay * by > 0f &&
            abs(ay) >= UPRIGHT * abs(ax) && abs(by) >= UPRIGHT * abs(bx) &&
            before > 0f && abs(after - before) <= SPREAD * before
        verdict = if (leans) Verdict.LEANS else Verdict.OTHER
        return verdict
    }

    /** How far the fingers have gone down the screen since they touched, on average. */
    fun drop(nowY0: Float, nowY1: Float): Float = ((nowY0 - y0) + (nowY1 - y1)) / 2

    companion object {
        /** How far the fingers go, on average, before it is decided. */
        const val DECIDE_AFTER = 10f

        /** The most the line between the fingers may lie from level, degrees. */
        const val STEEPEST_PAIR = 20.0

        /** How much more up and down than across each finger goes. */
        const val UPRIGHT = 1.5f

        /** The share by which the fingers may draw apart or together. */
        const val SPREAD = 0.15f
    }
}
