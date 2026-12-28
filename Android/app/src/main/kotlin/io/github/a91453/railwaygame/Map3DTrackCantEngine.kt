package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2344: how far a curve's track leans into the curve (cant, or superelevation), for the
 * five regions' railways. The same rules as `Sources/GamePresentation/Map3DTrackCant.swift`,
 * operation for operation in the same order: a cant uses only + − × ÷, √ and rounding down, so both
 * give the same bits; the angles go through arcsine and agree within 1e-9. Change both files
 * together: each one's tests hold the same table.
 *
 * Pure arithmetic: nothing here draws, and nothing calls it yet.
 *
 * - Points are the game's own, seen from above: metres, x east, **y south**.
 * - A left-hand curve, as the way along the points goes, has a positive radius, cant and roll; a
 *   right-hand one, negative.
 * - Across the track, `lateral` is metres to the right of the centre line and `height` metres above
 *   the level rail heads.
 */
internal object Map3DTrackCantEngine {
    // region The systems

    /** What a railway builds its curves to. */
    data class CantProfile(
        /** Between the rails' inner faces, mm. */
        val gaugeMm: Double,
        /** Between the centres of the two rail heads, mm (Gc): what the cant is measured over. */
        val railCentreMm: Double,
        /** The most cant laid, mm (Cmax). */
        val maxCantMm: Double,
        /** The most cant a train may go short of, mm (Cd). */
        val deficiencyMm: Double,
        /** A ramp's length over the cant it gains (n): 1 mm in n mm. */
        val rampFactor: Double,
        /** Less than this is not laid, mm. */
        val minCantMm: Double = 20.0,
        /** Whether a curve tighter than [TIGHT_RADIUS_METRES] is held to (R − 50) × 0.7 mm as well. */
        val tightRadiusCap: Boolean = false,
    ) {
        companion object {
            /** The Taiwan Railway. */
            val tra = CantProfile(1_067.0, 1_120.0, 105.0, 60.0, 400.0)

            /** Taiwan's high-speed railway. */
            val thsr = CantProfile(1_435.0, 1_500.0, 180.0, 65.0, 450.0)

            /** Taiwan's metros and Hong Kong's MTR. */
            val metro = CantProfile(1_435.0, 1_500.0, 150.0, 25.0, 400.0)

            /** Hong Kong's MTR: [metro]. */
            val mtr = metro

            /** Japan's conventional and private lines of 1,067 mm. */
            val japanConventional = CantProfile(1_067.0, 1_120.0, 105.0, 60.0, 400.0)

            /** Japan's private lines of 1,435 mm: [japanConventional] over standard gauge's rail heads. */
            val japanStandardGauge = CantProfile(1_435.0, 1_500.0, 105.0, 60.0, 400.0)

            /** The Shinkansen. */
            val shinkansen = CantProfile(1_435.0, 1_500.0, 160.0, 90.0, 450.0)

            /** Finland's VR. */
            val finlandVR = CantProfile(1_524.0, 1_600.0, 150.0, 105.0, 400.0, tightRadiusCap = true)
        }
    }

    // endregion

    // region Constants

    /** A curve gentler than this is straight, metres. */
    const val STRAIGHT_RADIUS_METRES: Double = 10_000.0

    /** How far before and after a place its radius is read, metres (Ls). */
    const val SAMPLE_METRES: Double = 50.0

    /** How far apart a layout's stations are, metres. */
    const val STEP_METRES: Double = 5.0

    /** Cant is laid in steps of this, rounded down, mm. */
    const val QUANTUM_MM: Double = 5.0

    /** 3.6² × g, rounded as railways do: C = Gc × V² ÷ (127 × R). */
    const val BALANCE: Double = 127.0

    /** The radius [CantProfile.tightRadiusCap] begins below, metres. */
    const val TIGHT_RADIUS_METRES: Double = 320.0

    /** The most the track may be drawn leaning, degrees. */
    const val MAX_ROLL_DEGREES: Double = 8.0

    /** [MAX_ROLL_DEGREES] in radians. */
    const val MAX_ROLL_RADIANS: Double = MAX_ROLL_DEGREES * PI / 180

    // endregion

    // region Radius

    /** A place seen from above: metres, x east, y south. */
    data class Point(val x: Double, val y: Double)

    /**
     * The radius in metres of the circle through three points in the order a train meets them:
     * positive for a left-hand curve, negative for a right-hand one, `null` for a straight (in line,
     * two of them the same, or gentler than [STRAIGHT_RADIUS_METRES]).
     */
    fun signedRadius(p0: Point, p1: Point, p2: Point): Double? {
        val ax = p1.x - p0.x
        val ay = p1.y - p0.y
        val bx = p2.x - p1.x
        val by = p2.y - p1.y
        val cx = p2.x - p0.x
        val cy = p2.y - p0.y
        // Twice the triangle's area; y runs south, so a left turn is positive.
        val turn = ay * bx - ax * by
        val sides = sqrt(ax * ax + ay * ay) * sqrt(bx * bx + by * by) * sqrt(cx * cx + cy * cy)
        if (!sides.isFinite() || !(sides > 0) || turn == 0.0) return null
        val radius = sides / (2 * turn)
        return if (abs(radius) <= STRAIGHT_RADIUS_METRES) radius else null
    }

    // endregion

    // region Cant

    /**
     * The speed in km/h a curve of [radius] metres allows at the most cant and deficiency:
     * √(127 × (Cmax + Cd) ÷ Gc) × √R.
     */
    fun curveSpeedKmh(radius: Double, profile: CantProfile): Double {
        val k = sqrt(BALANCE * (profile.maxCantMm + profile.deficiencyMm) / profile.railCentreMm)
        return k * sqrt(abs(radius))
    }

    /**
     * The cant in mm, never negative, a curve is laid with on a line of [lineSpeedKmh]: what balances
     * a train at the line's speed (or the curve's, if lower), rounded down to 5 mm, at most the
     * system's; 0 for a straight and where it would be less than the least laid.
     *
     * The tight curve's cap is applied last and is not rounded, so Finland's R = 260 m has 147 mm.
     */
    fun designCantMm(signedRadius: Double?, lineSpeedKmh: Double, profile: CantProfile): Double {
        if (signedRadius == null || signedRadius == 0.0 || !(abs(signedRadius) <= STRAIGHT_RADIUS_METRES)) return 0.0
        if (!lineSpeedKmh.isFinite() || !(lineSpeedKmh > 0)) return 0.0
        val radius = abs(signedRadius)
        val speed = min(lineSpeedKmh, curveSpeedKmh(radius, profile))
        val equilibrium = profile.railCentreMm * speed * speed / (BALANCE * radius)
        var cant = min(profile.maxCantMm, floor(equilibrium / QUANTUM_MM) * QUANTUM_MM)
        if (profile.tightRadiusCap && radius < TIGHT_RADIUS_METRES) {
            cant = min(cant, (radius - 50) * 0.7)
        }
        return if (cant < profile.minCantMm) 0.0 else cant
    }

    // endregion

    // region Roll

    /**
     * How far the track leans, radians: positive to the left. [signedCantMm] is positive on a
     * left-hand curve; [exaggeration] multiplies the angle, and the result is never past
     * [MAX_ROLL_DEGREES].
     */
    fun rollRadians(signedCantMm: Double, profile: CantProfile, exaggeration: Double = 1.0): Double {
        if (!signedCantMm.isFinite() || signedCantMm == 0.0 || !exaggeration.isFinite() || !(exaggeration > 0)) return 0.0
        val angle = min(MAX_ROLL_RADIANS, asin(min(1.0, abs(signedCantMm) / profile.railCentreMm)) * exaggeration)
        return if (signedCantMm > 0) angle else -angle
    }

    /**
     * A place, or a direction, across the track: metres to the right of the centre line, and metres
     * above the level rail heads.
     */
    data class CrossSection(val lateral: Double, val height: Double)

    /**
     * Track leaning about the head of its inner rail, which stays where it is while the outer one
     * rises. The rails and the train on them turn as one, so a car never comes nearer the rails than
     * on the level.
     */
    data class Pose(
        /** Positive to the left. */
        val rollRadians: Double,
        /**
         * The rail head it turns about: metres to the right of the centre line, so negative on a
         * left-hand curve; 0 on the level.
         */
        val pivotLateral: Double,
        /** What was straight up: the way a car's roof points. */
        val up: CrossSection,
        /**
         * How far the centre line at rail level moves right, metres (towards the inner rail, so
         * negative on a left-hand curve).
         */
        val lateralOffset: Double,
        /** How far the centre line at rail level rises, metres. */
        val centreLiftMetres: Double,
        /** How far the outer rail's head rises, metres: the cant, unless exaggerated or held to the limit. */
        val outerRailLiftMetres: Double,
    ) {
        /** Where a place on level track goes. */
        fun placing(place: CrossSection): CrossSection {
            val arm = place.lateral - pivotLateral
            return CrossSection(
                lateral = pivotLateral + arm * up.height + place.height * up.lateral,
                height = place.height * up.height - arm * up.lateral,
            )
        }
    }

    fun pose(signedCantMm: Double, profile: CantProfile, exaggeration: Double = 1.0): Pose {
        val roll = rollRadians(signedCantMm, profile, exaggeration)
        if (roll == 0.0) return Pose(0.0, 0.0, CrossSection(0.0, 1.0), 0.0, 0.0, 0.0)
        val half = profile.railCentreMm / 2_000
        val pivot = if (roll > 0) -half else half
        val sine = sin(roll)
        val cosine = cos(roll)
        return Pose(
            rollRadians = roll,
            pivotLateral = pivot,
            up = CrossSection(-sine, cosine),
            lateralOffset = pivot * (1 - cosine),
            centreLiftMetres = -pivot * sine,
            outerRailLiftMetres = -2 * pivot * sine,
        )
    }

    // endregion

    // region Along a track

    /**
     * A stretch where the track must be level: a platform, a turnout or a diamond crossing. Metres
     * along the points; either end may come first, and it may reach past the track's ends.
     */
    class ZeroZone(start: Double, end: Double) {
        val start: Double = min(start, end)
        val end: Double = max(start, end)

        /** How far outside it a place is, metres; 0 in it and at its ends. */
        fun gap(distance: Double): Double = max(0.0, max(start - distance, distance - end))
    }

    /** The cant at one place along a track. Both cants are positive on a left-hand curve. */
    data class Station(
        /** Metres along the points. */
        val distance: Double,
        /** What the curve there is due by itself, mm. */
        val designCantMm: Double,
        /** What is laid once zones and ramps are kept, mm. */
        val cantMm: Double,
    )

    /** The cant along a track: [stations] in order, empty for a track with no length. */
    data class Layout(val profile: CantProfile, val stations: List<Station>) {
        /**
         * The cant [distance] metres along, mm: straight between stations, and past either end what
         * that end has.
         */
        fun signedCantMm(distance: Double): Double {
            if (stations.isEmpty() || distance.isNaN()) return 0.0
            val first = stations.first()
            val last = stations.last()
            if (distance <= first.distance) return first.cantMm
            if (distance >= last.distance) return last.cantMm
            var low = 0
            var high = stations.size - 1
            while (high - low > 1) {
                val middle = (low + high) / 2
                if (stations[middle].distance <= distance) low = middle else high = middle
            }
            val a = stations[low]
            val b = stations[high]
            return a.cantMm + (b.cantMm - a.cantMm) * ((distance - a.distance) / (b.distance - a.distance))
        }

        /** How the track leans [distance] metres along. */
        fun pose(distance: Double, exaggeration: Double = 1.0): Pose =
            pose(signedCantMm(distance), profile, exaggeration)
    }

    /**
     * The cant along a track through [points], on a line of [lineSpeedKmh].
     *
     * It is 0 all through every one of [zeroZones], changes by no more than 1 mm in
     * [CantProfile.rampFactor] mm anywhere, through the change of hand of an S curve too, and is
     * never more than the curve is due: a ramp lies in the curve, never on the straight before it.
     */
    fun layout(
        points: List<Point>,
        lineSpeedKmh: Double,
        profile: CantProfile,
        zeroZones: List<ZeroZone> = emptyList(),
        sample: Double = SAMPLE_METRES,
        step: Double = STEP_METRES,
    ): Layout {
        val path = Path(points)
        val length = path.length
        if (!(length > 0) || !length.isFinite() || !(sample > 0) || !(step > 0) || !step.isFinite()) {
            return Layout(profile, emptyList())
        }
        val zones = zeroZones.filter { !it.start.isNaN() && !it.end.isNaN() }

        // Every `step`, the end, and the ends of the zones, so that a zone shorter than a step is
        // not stepped over.
        val places = (0..floor(length / step).toInt()).mapTo(ArrayList()) { it.toDouble() * step }
        places.add(length)
        for (zone in zones) {
            places.add(zone.start)
            places.add(zone.end)
        }
        val distances = ArrayList<Double>(places.size)
        for (place in places.filter { it >= 0.0 && it <= length }.sorted()) {
            if (distances.isEmpty() || distances.last() < place) distances.add(place)
        }

        // What each place is due, and no more than a ramp from the nearest zone has reached.
        val gradient = 1_000 / profile.rampFactor
        val due = DoubleArray(distances.size)
        val cant = DoubleArray(distances.size)
        for (i in distances.indices) {
            val radius = path.signedRadius(distances[i], sample)
            val design = designCantMm(radius, lineSpeedKmh, profile)
            due[i] = if ((radius ?: 0.0) < 0 && design > 0) -design else design
            var most = design
            for (zone in zones) most = min(most, zone.gap(distances[i]) * gradient)
            cant[i] = most
        }
        // Where the hand changes between two places, level is half-way.
        for (i in 1 until distances.size) {
            if (!(due[i - 1] * due[i] < 0)) continue
            val most = (distances[i] - distances[i - 1]) / 2 * gradient
            cant[i - 1] = min(cant[i - 1], most)
            cant[i] = min(cant[i], most)
        }
        // The ramps, each way.
        for (i in 1 until distances.size) {
            cant[i] = min(cant[i], cant[i - 1] + (distances[i] - distances[i - 1]) * gradient)
        }
        for (i in distances.size - 2 downTo 0) {
            cant[i] = min(cant[i], cant[i + 1] + (distances[i + 1] - distances[i]) * gradient)
        }
        return Layout(
            profile,
            distances.indices.map { i ->
                Station(distances[i], due[i], if (due[i] < 0 && cant[i] > 0) -cant[i] else cant[i])
            },
        )
    }

    /**
     * Points joined by straight lines, and how far along each is. A point that repeats the one
     * before it, or is no number, is left out.
     */
    class Path(all: List<Point>) {
        private val points = ArrayList<Point>()
        private val reached = ArrayList<Double>()

        init {
            for (point in all) {
                if (!point.x.isFinite() || !point.y.isFinite()) continue
                if (points.isEmpty()) {
                    points.add(point)
                    reached.add(0.0)
                    continue
                }
                val last = points.last()
                val dx = point.x - last.x
                val dy = point.y - last.y
                val piece = sqrt(dx * dx + dy * dy)
                if (!(piece > 0)) continue
                points.add(point)
                reached.add(reached.last() + piece)
            }
        }

        val length: Double get() = if (reached.isEmpty()) 0.0 else reached.last()

        /** The point [distance] metres along, held to the ends. Needs two points or more. */
        fun point(distance: Double): Point {
            if (distance <= 0) return points.first()
            if (distance >= length) return points.last()
            var low = 0
            var high = points.size - 1
            while (high - low > 1) {
                val middle = (low + high) / 2
                if (reached[middle] <= distance) low = middle else high = middle
            }
            val share = (distance - reached[low]) / (reached[high] - reached[low])
            val a = points[low]
            val b = points[high]
            return Point(a.x + (b.x - a.x) * share, a.y + (b.y - a.y) * share)
        }

        /**
         * The radius [distance] metres along, from the points [sample] before and after it. Nearer an
         * end than that, it is the radius of the last place with both; a track shorter than two
         * samples has one radius, from its ends and middle.
         */
        fun signedRadius(distance: Double, sample: Double): Double? {
            if (points.size < 2) return null
            val reach = min(sample, length / 2)
            val centre = max(reach, min(length - reach, distance))
            return signedRadius(point(centre - reach), point(centre), point(centre + reach))
        }
    }

    // endregion
}
