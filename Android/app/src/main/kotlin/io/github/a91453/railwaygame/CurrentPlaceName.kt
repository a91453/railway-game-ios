package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import kotlin.math.hypot

// Decision 1907 (Android port of iOS decisions 1074, 1238 and 1903,
// `CurrentPlaceName.swift`): the name of the place the map's camera looks at.
// Whatever is followed and while the map is moved by hand it is a station, or
// else the township or district; never a road, a village or a ward. Pure
// Kotlin, so the JVM tests run it as it is. GameCore and saves never read it.

/** Taiwan's townships in the APK, made by `Android/places/pack_townships.py` at build time. */
const val TAIWAN_TOWNSHIPS_ASSET: String = "places/taiwan_townships.txt"

/** The station or the township the camera looks at. */
data class CurrentPlaceName(val name: String, val kind: Kind) {
    enum class Kind { STATION, TOWNSHIP }

    companion object {
        /** How near a station's name reaches, metres. */
        const val STATION_REACH_METRES = 350.0

        /** The least time between two lookups while the camera moves. */
        const val MINIMUM_INTERVAL_MILLIS = 1_000L

        /** The least the camera moves between two lookups, metres. */
        const val MINIMUM_MOVE_METRES = 500.0
    }
}

/** A township or district: its names and its outline (rings of latitude, longitude pairs in degrees, even-odd). */
class Township(val chinese: String, val english: String?, private val rings: List<DoubleArray>) {
    private val south = rings.minOf { ring -> ring.latitudes().min() }
    private val north = rings.maxOf { ring -> ring.latitudes().max() }
    private val west = rings.minOf { ring -> ring.longitudes().min() }
    private val east = rings.maxOf { ring -> ring.longitudes().max() }

    /** Its name as iOS's `PlaceNames.Name.name(in:)` gives it: the English one in Japanese too, as the data has no Japanese. */
    fun name(language: CreditLanguage): String =
        if (language == CreditLanguage.CHINESE) chinese else english ?: chinese

    fun contains(latitude: Double, longitude: Double): Boolean {
        // Written so that a coordinate that is not a number is in no township.
        if (!(latitude in south..north && longitude in west..east)) return false
        var inside = false
        for (ring in rings) {
            var j = ring.size - 2
            for (i in ring.indices step 2) {
                val aLat = ring[i]
                val bLat = ring[j]
                if ((aLat > latitude) != (bLat > latitude) &&
                    longitude < (ring[j + 1] - ring[i + 1]) * (latitude - aLat) / (bLat - aLat) + ring[i + 1]
                ) inside = !inside
                j = i
            }
        }
        return inside
    }

    private fun DoubleArray.latitudes(): List<Double> = filterIndexed { i, _ -> i % 2 == 0 }
    private fun DoubleArray.longitudes(): List<Double> = filterIndexed { i, _ -> i % 2 == 1 }
}

/** The townships of `pack_townships.py`'s file. */
object Townships {
    /** Throws [IllegalArgumentException] for a file out of shape. */
    fun parse(lines: Sequence<String>): List<Township> {
        val out = ArrayList<Township>()
        var scale = 0.0
        var names: List<String>? = null
        var rings = ArrayList<DoubleArray>()
        fun close() {
            val of = names ?: return
            require(rings.isNotEmpty()) { "${of[0]} has no outline" }
            out.add(Township(of[0], of.getOrNull(1)?.takeIf { it.isNotBlank() }, rings))
            rings = ArrayList()
        }
        for (line in lines) {
            when {
                line.isBlank() || line.startsWith("#") -> Unit
                line.startsWith("scale ") -> {
                    scale = line.substring(6).toDouble()
                    require(scale > 0.0) { "the scale is not positive" }
                }
                line.startsWith("township ") -> {
                    close()
                    names = line.substring(9).split('\t').also { require(it[0].isNotBlank()) { "a township has no name" } }
                }
                line.startsWith("ring ") -> {
                    require(scale > 0.0 && names != null) { "a ring before its scale and township" }
                    val steps = line.substring(5).split(' ')
                    require(steps.size >= 6 && steps.size % 2 == 0) { "a ring is at least three points, each two numbers" }
                    val sums = longArrayOf(0L, 0L)
                    rings.add(
                        DoubleArray(steps.size) { i ->
                            sums[i % 2] += steps[i].toLong()
                            sums[i % 2] / scale
                        },
                    )
                }
                else -> throw IllegalArgumentException("a line of no known kind")
            }
        }
        close()
        return out
    }
}

/**
 * What a map has to name places by: its [stations], where its scene lies on
 * the Earth ([geo], `null` for a blank map, which only has its stations) and
 * the [townships] there are outlines of.
 */
class CurrentPlaceFinder(
    private val stations: List<StationPlace>,
    private val geo: SceneGeoFrame?,
    private val townships: List<Township>,
    private val language: CreditLanguage,
) {
    /** The township found last, looked in first: the camera is most often still in it. */
    private var lastTownship: Township? = null

    /** The nearest station within [CurrentPlaceName.STATION_REACH_METRES] of scene ([x], [z]), else the township there, else `null`. */
    fun at(x: Double, z: Double): CurrentPlaceName? {
        nearestStation(x, z)?.let { return CurrentPlaceName(it.name, CurrentPlaceName.Kind.STATION) }
        val frame = geo ?: return null
        val latitude = frame.latitude(z)
        val longitude = frame.longitude(x)
        val township = lastTownship?.takeIf { it.contains(latitude, longitude) }
            ?: townships.firstOrNull { it.contains(latitude, longitude) }
            ?: return null
        lastTownship = township
        return CurrentPlaceName(township.name(language), CurrentPlaceName.Kind.TOWNSHIP)
    }

    /** Of two stations equally near, the one built first. */
    private fun nearestStation(x: Double, z: Double): StationPlace? {
        var best: StationPlace? = null
        var bestMetres = CurrentPlaceName.STATION_REACH_METRES
        for (station in stations) {
            if (station.name.isBlank()) continue
            val metres = hypot(station.sceneX - x, station.sceneZ - z)
            if (metres < bestMetres || (best == null && metres == bestMetres)) {
                best = station
                bestMetres = metres
            }
        }
        return best
    }
}

/**
 * [CurrentPlaceFinder] asked only when the camera has moved
 * [CurrentPlaceName.MINIMUM_MOVE_METRES] since it was last asked. Its caller
 * leaves [CurrentPlaceName.MINIMUM_INTERVAL_MILLIS] between two calls.
 */
class CurrentPlaceTracker(private val find: (Double, Double) -> CurrentPlaceName?) {
    var current: CurrentPlaceName? = null
        private set
    private var asked: MiniMapPoint? = null

    /** The name at scene [point], or the one before while the camera is still near it or [point] is no place. */
    fun update(point: MiniMapPoint): CurrentPlaceName? {
        if (!point.x.isFinite() || !point.y.isFinite()) return current
        val last = asked
        if (last != null && hypot(point.x - last.x, point.y - last.y) < CurrentPlaceName.MINIMUM_MOVE_METRES) return current
        asked = point
        current = find(point.x, point.y)
        return current
    }
}
