package io.github.a91453.railwaygame

import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

// Decision 1842: the network overview's view of the world (zoom and pan) and
// what a finger touches on it. Pure Kotlin: no Android view, no Compose
// runtime. World units are the 3D scene's metres (x east, y south); the
// overview's own are dp.

/** How far from a station or a train a tap still means it, in dp: the reach of a 48 dp target. */
const val NETWORK_OVERVIEW_HIT_RADIUS_DP: Double = 24.0

/** The zoom at which the whole network shows, and the least there is. */
const val NETWORK_OVERVIEW_MIN_ZOOM: Double = 1.0

/** The closest look: a dp is this many metres, so one platform is a finger wide. */
const val NETWORK_OVERVIEW_CLOSEST_METRES_PER_DP: Double = 5.0

/** Even a one-station network can be looked at this much closer; and no network closer than the last. */
private const val LEAST_MAX_ZOOM: Double = 4.0
private const val GREATEST_MAX_ZOOM: Double = 512.0

/** What one press of the zoom buttons multiplies the zoom by. */
const val NETWORK_OVERVIEW_ZOOM_STEP: Double = 2.0

/**
 * The part of the world the overview shows: [region] is the whole network,
 * [zoom] times the scale at which it just fits [size], round world point
 * ([centerX], [centerY]). Made by [fit] and changed by the functions here,
 * which keep the zoom within [NETWORK_OVERVIEW_MIN_ZOOM]..[maxZoom], the view
 * over the network, and leave it as it was for an input that is not finite.
 */
data class NetworkOverviewViewport(
    val region: MiniMapBounds,
    val size: MiniMapSize,
    val zoom: Double,
    val centerX: Double,
    val centerY: Double,
) {
    /** dp per metre with the whole network in view; always finite and above 0. */
    val fitScale: Double
        get() {
            val scale = min(size.width / max(region.width, 1.0), size.height / max(region.height, 1.0))
            return if (scale.isFinite() && scale > 0.0) scale else 1.0
        }

    /** dp per metre now. */
    val scale: Double get() = fitScale * zoom

    val maxZoom: Double
        get() = (1.0 / (NETWORK_OVERVIEW_CLOSEST_METRES_PER_DP * fitScale)).coerceIn(LEAST_MAX_ZOOM, GREATEST_MAX_ZOOM)

    fun screenPoint(x: Double, y: Double): MiniMapPoint =
        MiniMapPoint(size.width / 2 + (x - centerX) * scale, size.height / 2 + (y - centerY) * scale)

    /** The world point under [point] (dp), which may lie beside the network. */
    fun worldPoint(point: MiniMapPoint): MiniMapPoint =
        MiniMapPoint(centerX + (point.x - size.width / 2) / scale, centerY + (point.y - size.height / 2) / scale)

    /** The world the overview shows now. */
    val visible: MiniMapBounds
        get() {
            val halfX = size.width / 2 / scale
            val halfY = size.height / 2 / scale
            return MiniMapBounds(centerX - halfX, centerY - halfY, centerX + halfX, centerY + halfY)
        }

    /** The drawn map follows a finger that moved ([dx], [dy]) dp. */
    fun panned(dx: Double, dy: Double): NetworkOverviewViewport {
        if (!dx.isFinite() || !dy.isFinite()) return this
        return copy(centerX = centerX - dx / scale, centerY = centerY - dy / scale).clamped()
    }

    /** [factor] times closer, the world point under [focus] (dp) staying under it. */
    fun zoomed(factor: Double, focus: MiniMapPoint = MiniMapPoint(size.width / 2, size.height / 2)): NetworkOverviewViewport {
        if (!factor.isFinite() || factor <= 0.0 || !focus.x.isFinite() || !focus.y.isFinite()) return this
        val under = worldPoint(focus)
        val next = copy(zoom = (zoom * factor).coerceIn(NETWORK_OVERVIEW_MIN_ZOOM, maxZoom))
        return next.copy(
            centerX = under.x - (focus.x - size.width / 2) / next.scale,
            centerY = under.y - (focus.y - size.height / 2) / next.scale,
        ).clamped()
    }

    /**
     * Decision 1970: as close as shows all of [bounds] with [FOCUS_MARGIN] of
     * the view round it, in the middle; as it was for bounds that are not finite.
     */
    fun showing(bounds: MiniMapBounds): NetworkOverviewViewport {
        if (!bounds.isFinite) return this
        val across = size.width * (1 - 2 * FOCUS_MARGIN) / max(bounds.width, 1.0)
        val down = size.height * (1 - 2 * FOCUS_MARGIN) / max(bounds.height, 1.0)
        return copy(
            zoom = (min(across, down) / fitScale).coerceIn(NETWORK_OVERVIEW_MIN_ZOOM, maxZoom),
            centerX = (bounds.minX + bounds.maxX) / 2,
            centerY = (bounds.minY + bounds.maxY) / 2,
        ).clamped()
    }

    /** The same place at the same zoom in a room of another size (half screen, full screen, a turned phone). */
    fun resized(newSize: MiniMapSize): NetworkOverviewViewport {
        if (newSize == size || !isUsable(newSize)) return this
        return copy(size = newSize).let { it.copy(zoom = it.zoom.coerceIn(NETWORK_OVERVIEW_MIN_ZOOM, it.maxZoom)) }.clamped()
    }

    /** The network's middle where all of a side is in view, else no further than the network's edge. */
    private fun clamped(): NetworkOverviewViewport {
        fun along(center: Double, low: Double, high: Double, extent: Double): Double {
            val half = extent / 2 / scale
            return if (high - low <= half * 2) (low + high) / 2 else center.coerceIn(low + half, high - half)
        }
        return copy(
            centerX = along(centerX, region.minX, region.maxX, size.width),
            centerY = along(centerY, region.minY, region.maxY, size.height),
        )
    }

    companion object {
        /** How much of the view is left free on each side of what [showing] shows. */
        const val FOCUS_MARGIN = 0.12

        private fun isUsable(size: MiniMapSize): Boolean =
            size.width.isFinite() && size.height.isFinite() && size.width > 0.0 && size.height > 0.0

        /** The whole of [region] in [size]. A size not known yet counts as 1 × 1 until [resized]. */
        fun fit(region: MiniMapBounds, size: MiniMapSize): NetworkOverviewViewport = NetworkOverviewViewport(
            region = region,
            size = if (isUsable(size)) size else MiniMapSize(1.0, 1.0),
            zoom = NETWORK_OVERVIEW_MIN_ZOOM,
            centerX = (region.minX + region.maxX) / 2,
            centerY = (region.minY + region.maxY) / 2,
        )
    }
}

/** A station's dot: its index in [WorldMap.stations] and its place in the scene. */
data class NetworkOverviewStation(val stationIndex: Int, val x: Double, val y: Double)

/** A train's dot: its own number and its place in the scene. */
data class NetworkOverviewTrain(val trainId: Long, val x: Double, val y: Double)

/** What a tap on the overview means. */
sealed interface NetworkOverviewHit {
    data class Station(val stationIndex: Int, val x: Double, val y: Double) : NetworkOverviewHit
    data class Train(val trainId: Long) : NetworkOverviewHit

    /** Neither: the place itself, kept within the network's bounds. */
    data class Ground(val x: Double, val y: Double) : NetworkOverviewHit
}

object NetworkOverviewHitTest {
    /**
     * What is under [tap] (dp): the nearest station within [radius], else the
     * nearest train within it, else the ground. A station comes before a
     * train however near the train is. A dot outside the view, or with a
     * place that is not finite, is not touched; of two as near, the first
     * listed. `null` for a tap that is not finite.
     */
    fun hit(
        tap: MiniMapPoint,
        viewport: NetworkOverviewViewport,
        stations: List<NetworkOverviewStation>,
        trains: List<NetworkOverviewTrain>,
        radius: Double = NETWORK_OVERVIEW_HIT_RADIUS_DP,
    ): NetworkOverviewHit? {
        if (!tap.x.isFinite() || !tap.y.isFinite()) return null
        nearest(tap, viewport, stations, radius, { it.x }, { it.y })
            ?.let { return NetworkOverviewHit.Station(it.stationIndex, it.x, it.y) }
        nearest(tap, viewport, trains, radius, { it.x }, { it.y })
            ?.let { return NetworkOverviewHit.Train(it.trainId) }
        val world = viewport.worldPoint(tap)
        val region = viewport.region
        return NetworkOverviewHit.Ground(
            world.x.coerceIn(region.minX, region.maxX),
            world.y.coerceIn(region.minY, region.maxY),
        )
    }

    private inline fun <T> nearest(
        tap: MiniMapPoint,
        viewport: NetworkOverviewViewport,
        dots: List<T>,
        radius: Double,
        x: (T) -> Double,
        y: (T) -> Double,
    ): T? {
        var best: T? = null
        var bestDistance = Double.POSITIVE_INFINITY
        for (dot in dots) {
            val at = viewport.screenPoint(x(dot), y(dot))
            if (at.x !in 0.0..viewport.size.width || at.y !in 0.0..viewport.size.height) continue
            val distance = hypot(at.x - tap.x, at.y - tap.y)
            if (distance <= radius && distance < bestDistance) {
                best = dot
                bestDistance = distance
            }
        }
        return best
    }
}

/** The dots of [stations], depots left out as on the small map, and any without a place in the scene. */
fun networkOverviewStations(stations: List<StationPlace>): List<NetworkOverviewStation> =
    stations.mapNotNull { station ->
        if (station.isDepot || !station.sceneX.isFinite() || !station.sceneZ.isFinite()) {
            null
        } else {
            NetworkOverviewStation(station.index, station.sceneX.toDouble(), station.sceneZ.toDouble())
        }
    }

/** The dots of the first [count] trains of [trains3d] ([GameCoreNative.trains3d]'s rows). */
fun networkOverviewTrains(trains3d: FloatArray, count: Int): List<NetworkOverviewTrain> {
    val rows = minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE).coerceAtLeast(0)
    val out = ArrayList<NetworkOverviewTrain>(rows)
    for (row in 0 until rows) {
        val base = row * GameCoreNative.TRAIN_3D_STRIDE
        val x = trains3d[base + 1]
        val z = trains3d[base + 3]
        if (x.isFinite() && z.isFinite()) out.add(NetworkOverviewTrain(trainIdAt(trains3d, row), x.toDouble(), z.toDouble()))
    }
    return out
}
