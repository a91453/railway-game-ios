package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2117 (Android 1:1 port of iOS decision 1239,
 * `Sources/GamePresentation/MapRenderGuard.swift`): what the flat map hands
 * the system's renderer is bounded by the view, not by the map.
 *
 * Pure Kotlin viewport-clipping and cap rules (screen points throughout):
 * - Dashed lines are clipped with Liang–Barsky to the grown viewport while
 *   preserving dash phase along the whole polyline so dashes do not crawl
 *   when panning.
 * - Rings larger than the viewport's longer side are polygonized to within
 *   [MapRenderGuard.RING_TOLERANCE] (`0.05` pt, 48–720 sides) and clipped into
 *   visible dashed arcs starting from the rightmost point.
 * - Animated map marks are filtered to the grown viewport and capped at
 *   [MapRenderGuard.MARK_LIMIT] (`64`), keeping the nearest to the center in
 *   their original index order.
 *
 * Strictly free of Android/Compose imports so every geometric invariant is
 * verified directly by JVM unit tests.
 */

/** A point on the flat map view, in screen points from its top-left corner: x right, y down. */
data class ScreenPoint(
    val x: Double,
    val y: Double,
)

/** A rectangle on the flat map view, in screen points: leading/top edges and size. */
data class ScreenFrame(
    val x: Double,
    val y: Double,
    val width: Double,
    val height: Double,
)

/**
 * What the flat map draws of lines, rings, and marks that reach past the view
 * (decision 1239 / 2117). Screen points throughout.
 */
object MapRenderGuard {
    // MARK: - Dashed lines

    /** A stretch of a dashed line that is in view. */
    data class DashedRun(
        /** Its points, the first and last cut where the line leaves the window. */
        val points: List<ScreenPoint>,
        /**
         * How far into the dash pattern it starts (a stroke's dash phase): how
         * far along the whole line its first point is, within one pattern, so
         * its dashes stay where the whole line's would be.
         */
        val phase: Double,
    )

    /**
     * A dash pattern's whole length, a stroke's dashes and gaps in turn: their
     * sum, twice over for an odd number of them (the pattern then comes round
     * with its dashes and gaps exchanged).
     */
    fun dashPeriod(dash: List<Double>): Double {
        val sum = dash.fold(0.0) { acc, value -> acc + value }
        return if (dash.size % 2 == 0) sum else sum * 2.0
    }

    /**
     * The stretches of the line through [points] that are inside [window]
     * grown by [margin] (half the stroke's width and more, so a cut is never
     * seen), each with the dash phase that keeps its dashes where drawing the
     * whole line would put them. [period] is the dash pattern's whole length
     * (`0`: not dashed, every phase `0`).
     *
     * A line that is inside whole comes back as one run of its points at phase
     * `0`, as it was drawn before. A non-finite point (NaN, infinity, or a
     * step whose squared length overflows) ends the run before it and starts
     * none: nothing of it reaches the renderer.
     */
    fun dashedRuns(
        points: List<ScreenPoint>,
        window: ScreenFrame,
        margin: Double,
        period: Double,
    ): List<DashedRun> {
        if (points.size <= 1) return emptyList()
        val grown = if (margin > 0.0) margin else 0.0
        val minX = window.x - grown
        val maxX = window.x + window.width + grown
        val minY = window.y - grown
        val maxY = window.y + window.height + grown
        if (!(minX <= maxX && minY <= maxY)) return emptyList()

        val runs = mutableListOf<DashedRun>()
        var run = mutableListOf<ScreenPoint>()
        var runPhase = 0.0
        var travelled = 0.0

        fun finish() {
            if (run.size > 1) {
                runs.add(DashedRun(points = run.toList(), phase = runPhase))
            }
            run = mutableListOf()
        }

        for (index in 1 until points.size) {
            val a = points[index - 1]
            val b = points[index]
            val dx = b.x - a.x
            val dy = b.y - a.y
            // Mirrors Swift `(dx * dx + dy * dy).squareRoot()` intentionally
            // (not `hypot`), so huge coordinates whose square overflows are
            // rejected as non-finite before reaching the renderer.
            val length = sqrt(dx * dx + dy * dy)
            if (!length.isFinite() || !a.x.isFinite() || !a.y.isFinite()) {
                finish()
                continue
            }
            // A repeated point adds no length and no dash.
            if (!(length > 0.0)) continue

            // Liang–Barsky: the part of a -> b inside the grown window.
            var t0 = 0.0
            var t1 = 1.0
            var inside = true

            fun clipEdge(p: Double, q: Double) {
                if (p == 0.0) {
                    if (q < 0.0) inside = false
                } else {
                    val t = q / p
                    if (p < 0.0) {
                        if (t > t0) t0 = t
                    } else {
                        if (t < t1) t1 = t
                    }
                }
            }

            clipEdge(-dx, a.x - minX)
            clipEdge(dx, maxX - a.x)
            clipEdge(-dy, a.y - minY)
            clipEdge(dy, maxY - a.y)

            // (A line that only touches the window's edge has nothing in it.)
            if (inside && t0 < t1) {
                if (run.isEmpty() || t0 > 0.0) {
                    finish()
                    run = mutableListOf(
                        if (t0 > 0.0) ScreenPoint(x = a.x + dx * t0, y = a.y + dy * t0) else a,
                    )
                    val along = travelled + length * t0
                    runPhase = if (period > 0.0) along % period else 0.0
                }
                run.add(if (t1 < 1.0) ScreenPoint(x = a.x + dx * t1, y = a.y + dy * t1) else b)
                if (t1 < 1.0) finish()
            } else {
                finish()
            }
            travelled += length
        }
        finish()
        return runs
    }

    // MARK: - Rings

    /**
     * Whether a ring [diameter] across is drawn whole, as a circle: it is no
     * larger than the window's longer side, so it can be in view whole. A
     * larger one is drawn as its arcs in view ([ringRuns]).
     */
    fun drawsRingWhole(diameter: Double, window: ScreenFrame): Boolean {
        val longer = if (window.height >= window.width) window.height else window.width
        return diameter <= longer
    }

    /**
     * How far a ring's drawn sides may stand from the true circle, in points:
     * a twentieth of a point, which no screen shows.
     */
    const val RING_TOLERANCE: Double = 0.05

    internal const val MIN_RING_SIDES: Int = 48
    internal const val MAX_RING_SIDES: Int = 720

    /**
     * How many straight sides stand in for a ring of [radius]: as many as keep
     * them within [RING_TOLERANCE] of the circle, between `48` and `720`.
     */
    internal fun ringSides(radius: Double): Int {
        if (!radius.isFinite() || radius <= RING_TOLERANCE) return MIN_RING_SIDES
        // The sagitta of a side that spans the angle 2a is r (1 - cos a).
        val half = sqrt(2.0 * RING_TOLERANCE / radius)
        val needed = ceil(PI / half)
        if (!needed.isFinite() || needed >= MAX_RING_SIDES.toDouble()) return MAX_RING_SIDES
        return needed.toInt().coerceIn(MIN_RING_SIDES, MAX_RING_SIDES)
    }

    /**
     * The ring of [radius] round [center] as a closed line of straight sides,
     * from its rightmost point round by the bottom (y runs down the screen)
     * and back.
     */
    internal fun ringPoints(center: ScreenPoint, radius: Double): List<ScreenPoint> {
        val sides = ringSides(radius)
        val points = ArrayList<ScreenPoint>(sides + 1)
        for (side in 0 until sides) {
            val angle = 2.0 * PI * side.toDouble() / sides.toDouble()
            points.add(ScreenPoint(x = center.x + radius * cos(angle), y = center.y + radius * sin(angle)))
        }
        points.add(points[0])
        return points
    }

    /**
     * The arcs in view of a ring too large to be drawn whole, as dashed runs
     * ([dashedRuns]); `null` for a ring that is drawn whole ([drawsRingWhole]),
     * which stays a circle. Returns an empty list for non-finite inputs.
     */
    fun ringRuns(
        center: ScreenPoint,
        radius: Double,
        window: ScreenFrame,
        margin: Double,
        period: Double,
    ): List<DashedRun>? {
        if (!radius.isFinite() || !center.x.isFinite() || !center.y.isFinite()) return emptyList()
        if (drawsRingWhole(diameter = radius * 2.0, window = window)) return null
        return dashedRuns(ringPoints(center = center, radius = radius), window = window, margin = margin, period = period)
    }

    // MARK: - Marks

    /**
     * The most marks of one kind animated over the map at once: more than a
     * screen shows apart, and few enough to lay out in a frame.
     */
    const val MARK_LIMIT: Int = 64

    /**
     * Which of the marks at [points] are drawn, as their indices in order:
     * those within [reach] (the mark's own size) of [window]; and of more than
     * [limit] of them, the nearest the window's middle.
     */
    fun shownMarks(
        points: List<ScreenPoint>,
        window: ScreenFrame,
        reach: Double,
        limit: Int = MARK_LIMIT,
    ): List<Int> {
        val grown = if (reach > 0.0) reach else 0.0
        val minX = window.x - grown
        val maxX = window.x + window.width + grown
        val minY = window.y - grown
        val maxY = window.y + window.height + grown
        val inView = points.indices.filter { index ->
            val point = points[index]
            point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
        }
        val cappedLimit = if (limit > 0) limit else 0
        if (inView.size <= cappedLimit) return inView

        val middleX = window.x + window.width / 2.0
        val middleY = window.y + window.height / 2.0
        fun distanceSq(index: Int): Double {
            val dx = points[index].x - middleX
            val dy = points[index].y - middleY
            return dx * dx + dy * dy
        }
        return inView
            .sortedWith(compareBy<Int>({ distanceSq(it) }, { it }))
            .take(cappedLimit)
            .sorted()
    }
}
