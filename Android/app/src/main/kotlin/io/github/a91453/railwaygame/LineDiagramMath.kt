package io.github.a91453.railwaygame

import java.util.Locale
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 1715: the train diagram (運行圖) of a line's detail, the Android
 * counterpart of iOS `TrainDiagramView`, drawn from what the screen already
 * has: the line's stops in order (their stations' scene positions in metres),
 * its headway, the time of day, and the trains on the track that run on it.
 *
 * Time runs left to right over a window of an hour (15 minutes before now,
 * 45 after), stations top to bottom by their distance along the line. The
 * lines of the diagram are the line's cadence (a train every headway from
 * each end, at a nominal speed with a short stop at each station), not a
 * timetable GameCore keeps; the live trains are where GameCore says they are
 * now. Pure Kotlin, JVM-testable; nothing here is ever NaN or infinite.
 */

enum class DiagramDirection { OUTBOUND, INBOUND }

/** A stop of the line, in the line's order: its station's name, index and scene position (metres). */
data class DiagramStopInput(
    val name: String,
    val stationIndex: Int,
    val x: Float,
    val z: Float,
)

/** A station row of the diagram: [y] in `0..1` from the first stop (0) to the last (1). */
data class DiagramStation(
    val name: String,
    val stationIndex: Int,
    val y: Float,
    /** Whether its name is written (all of them up to [LineDiagramMath.MAX_LABELS], then terminals and an even spread). */
    val labelled: Boolean,
)

/** A point of the diagram: [t] in `0..1` across the window, [y] in `0..1` down the stations. */
data class DiagramPoint(val t: Float, val y: Float)

/** One run of the cadence, cut to the window. */
data class DiagramTrip(val direction: DiagramDirection, val points: List<DiagramPoint>)

/** A time mark on the axis. */
data class DiagramTick(val t: Float, val secondsOfDay: Int) {
    val label: String get() = LineDiagramMath.formatClock(secondsOfDay)
}

/** A train on the line now, at the "now" line ([t]) and its place along the line ([y]). */
data class DiagramLiveTrain(
    val trainId: Long,
    val t: Float,
    val y: Float,
    /** Toward the last stop or the first; `null` when its heading crosses the line. */
    val direction: DiagramDirection?,
    val moving: Boolean,
)

/** A train of the line as the frame gives it ([WorldFrame.trains3d]: scene metres, yaw, moving bit). */
data class DiagramTrainInput(
    val trainId: Long,
    val x: Float,
    val z: Float,
    val yawRadians: Float,
    val moving: Boolean,
)

/**
 * The hour the diagram shows, in seconds counted from the midnight that
 * began today: [startSeconds] may be below 0 and [endSeconds] past
 * [LineDiagramMath.DAY_SECONDS] near midnight; the axis labels wrap.
 */
data class DiagramWindow(val startSeconds: Double, val endSeconds: Double, val nowSeconds: Double) {
    val span: Double get() = endSeconds - startSeconds

    /** Where second [seconds] falls across the window (outside `0..1` when outside it). */
    fun timeNorm(seconds: Double): Float {
        val s = span
        if (s <= 0.0 || !seconds.isFinite()) return 0f
        return ((seconds - startSeconds) / s).toFloat()
    }

    val nowT: Float get() = timeNorm(nowSeconds)
}

data class LineDiagram(
    val stations: List<DiagramStation>,
    val window: DiagramWindow,
    val ticks: List<DiagramTick>,
    val trips: List<DiagramTrip>,
    val liveTrains: List<DiagramLiveTrain>,
    /** Whether the stations are spaced by distance (`false`: evenly, as the stops have no length between them). */
    val proportional: Boolean,
    val headwaySeconds: Double,
) {
    /** A diagram needs two stations to have a line to run along. */
    val drawable: Boolean get() = stations.size >= 2
}

object LineDiagramMath {
    const val DAY_SECONDS = 86_400.0
    const val WINDOW_BEFORE_SECONDS = 15.0 * 60.0
    const val WINDOW_AFTER_SECONDS = 45.0 * 60.0
    const val TICK_SECONDS = 15 * 60
    /** Used when the line gives no headway. */
    const val FALLBACK_HEADWAY_MINUTES = 10L
    const val MIN_HEADWAY_SECONDS = 60.0
    const val MAX_LABELS = 8
    const val DWELL_SECONDS = 30.0
    const val MIN_SEGMENT_SECONDS = 30.0
    /** Run time of a segment when the stops have no distance between them. */
    const val FALLBACK_SEGMENT_SECONDS = 120.0
    /** Average speed between stops, stops' braking and starting included. */
    const val COMMUTER_KMH = 45.0
    const val HIGH_SPEED_KMH = 200.0
    /** Runs drawn in each direction at most, whatever the headway. */
    const val MAX_TRIPS_PER_DIRECTION = 128
    /** How far a heading must lie along the line to name its direction (cosine). */
    const val DIRECTION_COSINE = 0.2

    fun nominalSpeedKmh(isHighSpeed: Boolean): Double = if (isHighSpeed) HIGH_SPEED_KMH else COMMUTER_KMH

    /** [seconds] into `[0, DAY_SECONDS)`; 0 for a value that is not a number. */
    fun wrapSecondsOfDay(seconds: Double): Double {
        if (!seconds.isFinite()) return 0.0
        val r = seconds % DAY_SECONDS
        val wrapped = if (r < 0.0) r + DAY_SECONDS else r
        return if (wrapped >= DAY_SECONDS) 0.0 else wrapped
    }

    /** `HH:MM` of second [secondsOfDay] (any whole second; it wraps). */
    fun formatClock(secondsOfDay: Int): String {
        val s = wrapSecondsOfDay(secondsOfDay.toDouble()).toInt()
        return String.format(Locale.ROOT, "%02d:%02d", s / 3600, s / 60 % 60)
    }

    /** The hour around [timeOfDaySeconds]. */
    fun window(timeOfDaySeconds: Double): DiagramWindow {
        val now = wrapSecondsOfDay(timeOfDaySeconds)
        return DiagramWindow(now - WINDOW_BEFORE_SECONDS, now + WINDOW_AFTER_SECONDS, now)
    }

    /** A mark every [TICK_SECONDS] on the clock inside [window], labelled with the wrapped time. */
    fun ticks(window: DiagramWindow): List<DiagramTick> {
        val out = ArrayList<DiagramTick>()
        var at = ceil(window.startSeconds / TICK_SECONDS) * TICK_SECONDS
        while (at <= window.endSeconds && out.size < 64) {
            out.add(DiagramTick(window.timeNorm(at), wrapSecondsOfDay(at).toInt()))
            at += TICK_SECONDS
        }
        return out
    }

    /** The headway in seconds: the line's, else [FALLBACK_HEADWAY_MINUTES]; never below [MIN_HEADWAY_SECONDS]. */
    fun headwaySeconds(headwayMinutes: Long): Double {
        val minutes = if (headwayMinutes > 0L) headwayMinutes else FALLBACK_HEADWAY_MINUTES
        return (minutes.toDouble() * 60.0).coerceAtLeast(MIN_HEADWAY_SECONDS)
    }

    /** The distance from the first stop to each stop in metres, straight between stops; a gap that is not a number counts 0. */
    fun cumulativeDistances(stops: List<DiagramStopInput>): DoubleArray {
        val out = DoubleArray(stops.size)
        for (i in 1 until stops.size) {
            val dx = (stops[i].x - stops[i - 1].x).toDouble()
            val dz = (stops[i].z - stops[i - 1].z).toDouble()
            val d = sqrt(dx * dx + dz * dz)
            out[i] = out[i - 1] + if (d.isFinite()) d else 0.0
        }
        return out
    }

    /** Whether [cumulative] has a length to space the stations by. */
    fun isProportional(cumulative: DoubleArray): Boolean {
        val total = cumulative.lastOrNull() ?: return false
        return cumulative.size >= 2 && total.isFinite() && total > 0.0
    }

    /** Each station's `y`: by distance, evenly when there is none; a lone station in the middle. */
    fun stationPositions(cumulative: DoubleArray): FloatArray {
        val n = cumulative.size
        if (n == 0) return FloatArray(0)
        if (n == 1) return floatArrayOf(0.5f)
        if (!isProportional(cumulative)) return FloatArray(n) { it.toFloat() / (n - 1).toFloat() }
        val total = cumulative.last()
        return FloatArray(n) { i ->
            val y = (cumulative[i] / total).toFloat()
            if (y.isFinite()) y.coerceIn(0f, 1f) else 0f
        }
    }

    /** Which of [count] stations are named: all up to [max], else both terminals and an even spread between. */
    fun labelledStations(count: Int, max: Int = MAX_LABELS): BooleanArray {
        if (count <= 0) return BooleanArray(0)
        if (count <= max || max < 2) return BooleanArray(count) { count <= max || it == 0 || it == count - 1 }
        val out = BooleanArray(count)
        for (k in 0 until max) {
            val i = Math.round(k.toDouble() * (count - 1) / (max - 1)).toInt().coerceIn(0, count - 1)
            out[i] = true
        }
        return out
    }

    /** Run time of each segment in seconds at [speedKmh]; evenly [FALLBACK_SEGMENT_SECONDS] with no distance. */
    fun segmentSeconds(cumulative: DoubleArray, speedKmh: Double): DoubleArray {
        val n = cumulative.size
        if (n < 2) return DoubleArray(0)
        if (!isProportional(cumulative)) return DoubleArray(n - 1) { FALLBACK_SEGMENT_SECONDS }
        val metresPerSecond = (if (speedKmh.isFinite() && speedKmh > 0.0) speedKmh else COMMUTER_KMH) / 3.6
        return DoubleArray(n - 1) { i ->
            val run = (cumulative[i + 1] - cumulative[i]) / metresPerSecond
            if (run.isFinite()) run.coerceAtLeast(MIN_SEGMENT_SECONDS) else MIN_SEGMENT_SECONDS
        }
    }

    /**
     * One run leaving its first stop at [departure] (seconds): its arrival and
     * departure at each stop, as (seconds, y) pairs, before cutting.
     */
    fun tripPoints(departure: Double, stopY: FloatArray, segment: DoubleArray, dwellSeconds: Double): List<Pair<Double, Float>> {
        if (stopY.size < 2 || segment.size != stopY.size - 1) return emptyList()
        val out = ArrayList<Pair<Double, Float>>(stopY.size * 2)
        var at = departure
        out.add(at to stopY[0])
        for (i in segment.indices) {
            at += segment[i]
            out.add(at to stopY[i + 1])
            if (i + 1 < stopY.size - 1 && dwellSeconds > 0.0) {
                at += dwellSeconds
                out.add(at to stopY[i + 1])
            }
        }
        return out
    }

    /** [points] (seconds, y; time never going back) cut to [window], interpolating at its edges. */
    fun clip(points: List<Pair<Double, Float>>, window: DiagramWindow): List<DiagramPoint> {
        val start = window.startSeconds
        val end = window.endSeconds
        val out = ArrayList<DiagramPoint>()
        fun add(seconds: Double, y: Float) {
            val p = DiagramPoint(window.timeNorm(seconds).coerceIn(0f, 1f), y.coerceIn(0f, 1f))
            if (out.lastOrNull() != p) out.add(p)
        }
        for (i in 0 until points.size - 1) {
            val (t0, y0) = points[i]
            val (t1, y1) = points[i + 1]
            if (!t0.isFinite() || !t1.isFinite() || t1 < start || t0 > end) continue
            fun yAt(t: Double): Float {
                val span = t1 - t0
                if (span <= 0.0) return y1
                val f = ((t - t0) / span).toFloat()
                return y0 + (y1 - y0) * f.coerceIn(0f, 1f)
            }
            val a = t0.coerceAtLeast(start)
            val b = t1.coerceAtMost(end)
            add(a, yAt(a))
            add(b, yAt(b))
        }
        return if (out.size >= 2) out else emptyList()
    }

    /**
     * The cadence of both directions through [window]: outbound from the first
     * stop every [headwaySeconds] on the clock from midnight, inbound from the
     * last stop half a headway later, so the two interleave.
     */
    fun trips(
        stationY: FloatArray,
        segment: DoubleArray,
        headwaySeconds: Double,
        window: DiagramWindow,
        dwellSeconds: Double = DWELL_SECONDS,
    ): List<DiagramTrip> {
        if (stationY.size < 2 || segment.size != stationY.size - 1) return emptyList()
        val headway = if (headwaySeconds.isFinite()) headwaySeconds.coerceAtLeast(MIN_HEADWAY_SECONDS) else headwaySeconds(0L)
        val duration = segment.sum() + dwellSeconds.coerceAtLeast(0.0) * (stationY.size - 2)
        val out = ArrayList<DiagramTrip>()
        val reversedY = stationY.reversedArray()
        val reversedSegment = segment.reversedArray()
        for (direction in DiagramDirection.entries) {
            val phase = if (direction == DiagramDirection.OUTBOUND) 0.0 else headway / 2.0
            val ys = if (direction == DiagramDirection.OUTBOUND) stationY else reversedY
            val segs = if (direction == DiagramDirection.OUTBOUND) segment else reversedSegment
            val first = floor((window.startSeconds - duration - phase) / headway).toLong()
            val last = ceil((window.endSeconds - phase) / headway).toLong()
            var drawn = 0
            var k = first
            while (k <= last && drawn < MAX_TRIPS_PER_DIRECTION) {
                val clipped = clip(tripPoints(k * headway + phase, ys, segs, dwellSeconds), window)
                if (clipped.isNotEmpty()) {
                    out.add(DiagramTrip(direction, clipped))
                    drawn += 1
                }
                k += 1
            }
        }
        return out
    }

    /**
     * Train [train] on the line now: its place along the stops (the nearest
     * point of the stop-to-stop line) and its direction from its heading.
     * `null` with no stop or a position that is not a number.
     */
    fun projectTrain(
        train: DiagramTrainInput,
        stops: List<DiagramStopInput>,
        stationY: FloatArray,
        window: DiagramWindow,
    ): DiagramLiveTrain? {
        if (stops.isEmpty() || stationY.size != stops.size) return null
        if (!train.x.isFinite() || !train.z.isFinite()) return null
        val nowT = window.nowT
        if (stops.size == 1) return DiagramLiveTrain(train.trainId, nowT, stationY[0], null, train.moving)
        var bestDistance = Double.POSITIVE_INFINITY
        var bestSegment = 0
        var bestU = 0.0
        for (i in 0 until stops.size - 1) {
            val ax = stops[i].x.toDouble()
            val az = stops[i].z.toDouble()
            val dx = stops[i + 1].x - ax
            val dz = stops[i + 1].z - az
            val length2 = dx * dx + dz * dz
            val u = if (length2 > 0.0 && length2.isFinite()) {
                (((train.x - ax) * dx + (train.z - az) * dz) / length2).coerceIn(0.0, 1.0)
            } else {
                0.0
            }
            val px = ax + dx * u - train.x
            val pz = az + dz * u - train.z
            val d = px * px + pz * pz
            if (d.isFinite() && d < bestDistance) {
                bestDistance = d
                bestSegment = i
                bestU = u
            }
        }
        val y0 = stationY[bestSegment]
        val y1 = stationY[bestSegment + 1]
        val y = (y0 + (y1 - y0) * bestU.toFloat()).let { if (it.isFinite()) it.coerceIn(0f, 1f) else y0 }
        val dx = (stops[bestSegment + 1].x - stops[bestSegment].x).toDouble()
        val dz = (stops[bestSegment + 1].z - stops[bestSegment].z).toDouble()
        val length = sqrt(dx * dx + dz * dz)
        val direction = if (length > 0.0 && length.isFinite() && train.yawRadians.isFinite()) {
            val cosine = (cos(train.yawRadians.toDouble()) * dx + sin(train.yawRadians.toDouble()) * dz) / length
            when {
                cosine > DIRECTION_COSINE -> DiagramDirection.OUTBOUND
                cosine < -DIRECTION_COSINE -> DiagramDirection.INBOUND
                else -> null
            }
        } else {
            null
        }
        return DiagramLiveTrain(train.trainId, nowT, y, direction, train.moving)
    }

    /** The trains of [trains3d]'s first [count] rows that run on line [lineIndex] ([lineOf] by the train's number). */
    fun trainsOnLine(trains3d: FloatArray, count: Int, lineIndex: Int, lineOf: (Long) -> Int?): List<DiagramTrainInput> {
        val rows = FleetOverviewMath.rowCount(trains3d, count)
        val out = ArrayList<DiagramTrainInput>()
        for (row in 0 until rows) {
            val id = trainIdAt(trains3d, row)
            if (lineOf(id) != lineIndex) continue
            val base = row * GameCoreNative.TRAIN_3D_STRIDE
            out.add(
                DiagramTrainInput(
                    trainId = id,
                    x = trains3d[base + 1],
                    z = trains3d[base + 3],
                    yawRadians = trains3d[base + 4],
                    moving = (FleetOverviewMath.stateAt(trains3d, row) and 1) != 0,
                ),
            )
        }
        return out
    }

    /**
     * The whole diagram of a line. [drawCadence] `false` (a line with no
     * service) leaves the cadence out and keeps the stations and live trains.
     */
    fun build(
        stops: List<DiagramStopInput>,
        timeOfDaySeconds: Double,
        headwayMinutes: Long,
        speedKmh: Double,
        trains: List<DiagramTrainInput>,
        drawCadence: Boolean = true,
    ): LineDiagram {
        val window = window(timeOfDaySeconds)
        val cumulative = cumulativeDistances(stops)
        val stationY = stationPositions(cumulative)
        val labelled = labelledStations(stops.size)
        val stations = stops.mapIndexed { i, stop ->
            DiagramStation(stop.name, stop.stationIndex, stationY[i], labelled[i])
        }
        val headway = headwaySeconds(headwayMinutes)
        val trips = if (drawCadence && stops.size >= 2) {
            trips(stationY, segmentSeconds(cumulative, speedKmh), headway, window)
        } else {
            emptyList()
        }
        val live = trains.mapNotNull { projectTrain(it, stops, stationY, window) }
        return LineDiagram(
            stations = stations,
            window = window,
            ticks = ticks(window),
            trips = trips,
            liveTrains = live,
            proportional = isProportional(cumulative),
            headwaySeconds = headway,
        )
    }
}
