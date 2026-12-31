package io.github.a91453.railwaygame

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sqrt

// Decision 2023: the network's records, by the rules of iOS decision 2011
// (`NetworkExtremes.swift`): the stations farthest north, south, east and
// west, the longest line and the one with the most stations, yesterday's
// three busiest lines, the two stations farthest apart and the station where
// the most lines meet. Pure Kotlin, JVM-testable; nothing is stored. The span
// compares every two stations, so work it out off the main thread.

/** The records of a network; one nobody holds is `null` or left out. */
data class NetworkExtremes(
    /** Both ways of a pair or neither: none with fewer than two stations, or where they do not differ. */
    val farthest: Map<Direction, StationRecord> = emptyMap(),
    /** [LineRecord.figure] in metres. */
    val longestLine: LineRecord? = null,
    /** [LineRecord.figure] in different stations. */
    val mostStations: LineRecord? = null,
    /** Yesterday's, the most riders first; a line nobody rode is not one. */
    val busiestLines: List<LineRecord> = emptyList(),
    val span: Span? = null,
    /** `null` where no two lines meet. */
    val hub: Hub? = null,
) {
    enum class Direction { NORTH, SOUTH, EAST, WEST }

    /** Where a station is on the Earth, in degrees; made by [of] only, so always a real place. */
    @ConsistentCopyVisibility
    data class Coordinate private constructor(val latitude: Double, val longitude: Double) {
        companion object {
            /** `null` unless both are numbers that lie on the Earth. */
            fun of(latitude: Double?, longitude: Double?): Coordinate? {
                if (latitude == null || longitude == null) return null
                // NaN and the infinities are in no range.
                if (latitude !in -90.0..90.0 || longitude !in -180.0..180.0) return null
                return Coordinate(latitude, longitude)
            }
        }
    }

    data class StationRecord(
        val stationId: Long,
        val name: String,
        /** `null` on a blank map, which lies nowhere on the Earth. */
        val coordinate: Coordinate?,
    )

    /** A line and the figure it holds the record with. */
    data class LineRecord(val lineId: Long, val name: String, val figure: Long)

    /** The two stations farthest apart, the smaller ID first, and the straight line between them. */
    data class Span(val from: StationRecord, val to: StationRecord, val metres: Long)

    /** The station the most different lines call at. */
    data class Hub(val station: StationRecord, val lines: Int)

    val isEmpty: Boolean
        get() = farthest.isEmpty() && longestLine == null && mostStations == null && busiestLines.isEmpty() &&
            span == null && hub == null
}

object NetworkExtremesEngine {
    /** GameCore's world units in a metre (`WorldCoordinate.unitsPerMetre`). */
    const val WORLD_UNITS_PER_METRE = 64.0

    /** The Earth as iOS `RealStationTransfers.distanceMetres` has it. */
    const val EARTH_RADIUS_METRES = 6_371_000.0

    /** How many of the busiest lines are named. */
    const val BUSIEST_SHOWN = 3

    /** A station; [worldX] grows eastward and [worldY] southward, in GameCore's world units. */
    data class StationInput(
        val id: Long,
        val name: String,
        val worldX: Long,
        val worldY: Long,
        val latitude: Double? = null,
        val longitude: Double? = null,
        val isDepot: Boolean = false,
        val isSignal: Boolean = false,
    )

    data class LineInput(
        val id: Long,
        val name: String,
        val stopIds: List<Long>,
        /** The way its trains go, once along it. */
        val lengthMetres: Long,
        val yesterdayRiders: Long,
        val isFreight: Boolean = false,
        /** Bought, or has ever sent out a train. */
        val isOpenedOrBought: Boolean = true,
    )

    /**
     * The records of a network. Only what passengers can ride counts: the
     * passenger lines bought or opened, and the stations they call at. Of two
     * as good the one built first, by ID, holds a record, whatever the order
     * they are given in.
     */
    fun compute(stations: List<StationInput>, lines: List<LineInput>): NetworkExtremes {
        // Everything below takes the first of equals, so by ID.
        val open = lines.filter { !it.isFreight && it.isOpenedOrBought }.sortedBy { it.id }
        val calling = HashMap<Long, HashSet<Long>>()
        for (line in open) for (stop in line.stopIds) calling.getOrPut(stop) { HashSet() }.add(line.id)
        val served = stations.filter { it.id in calling && !it.isDepot && !it.isSignal }.sortedBy { it.id }
        val servedIds = served.mapTo(HashSet()) { it.id }

        return NetworkExtremes(
            farthest = farthest(served),
            longestLine = open.maxByOrNull { it.lengthMetres }?.takeIf { it.lengthMetres > 0 }
                ?.let { NetworkExtremes.LineRecord(it.id, it.name, it.lengthMetres) },
            mostStations = open
                .map { line -> NetworkExtremes.LineRecord(line.id, line.name, line.stopIds.toSet().count { it in servedIds }.toLong()) }
                .maxByOrNull { it.figure }?.takeIf { it.figure >= 2 },
            busiestLines = open.filter { it.yesterdayRiders > 0 }.sortedByDescending { it.yesterdayRiders }.take(BUSIEST_SHOWN)
                .map { NetworkExtremes.LineRecord(it.id, it.name, it.yesterdayRiders) },
            span = span(served),
            hub = served.maxByOrNull { calling.getValue(it.id).size }
                ?.let { NetworkExtremes.Hub(record(it), calling.getValue(it.id).size) }?.takeIf { it.lines >= 2 },
        )
    }

    private fun record(station: StationInput) = NetworkExtremes.StationRecord(
        station.id, station.name, NetworkExtremes.Coordinate.of(station.latitude, station.longitude),
    )

    /** By the map, up being north, on a real-world map too: north there is up as well. */
    private fun farthest(served: List<StationInput>): Map<NetworkExtremes.Direction, NetworkExtremes.StationRecord> {
        if (served.isEmpty()) return emptyMap()
        val out = LinkedHashMap<NetworkExtremes.Direction, NetworkExtremes.StationRecord>()
        val north = served.minBy { it.worldY }
        val south = served.maxBy { it.worldY }
        if (north.worldY < south.worldY) {
            out[NetworkExtremes.Direction.NORTH] = record(north)
            out[NetworkExtremes.Direction.SOUTH] = record(south)
        }
        val east = served.maxBy { it.worldX }
        val west = served.minBy { it.worldX }
        if (west.worldX < east.worldX) {
            out[NetworkExtremes.Direction.EAST] = record(east)
            out[NetworkExtremes.Direction.WEST] = record(west)
        }
        return out
    }

    /**
     * The two farthest apart, compared in the whole metres a player is told,
     * so the rounding of a sine never decides between two pairs as far.
     */
    private fun span(served: List<StationInput>): NetworkExtremes.Span? {
        val records = served.map(::record)
        var best: NetworkExtremes.Span? = null
        for (first in served.indices) {
            for (second in first + 1 until served.size) {
                val a = records[first].coordinate
                val b = records[second].coordinate
                val metres = if (a != null && b != null) {
                    greatCircleMetres(a, b)
                } else {
                    planarMetres(served[first], served[second])
                }.roundToLong()
                if (metres > (best?.metres ?: 0L)) best = NetworkExtremes.Span(records[first], records[second], metres)
            }
        }
        return best
    }

    /** Over the Earth (haversine): a real-world map is stretched the farther from its middle. */
    private fun greatCircleMetres(a: NetworkExtremes.Coordinate, b: NetworkExtremes.Coordinate): Double {
        val halfLatitude = sin(radians(b.latitude - a.latitude) / 2)
        val halfLongitude = sin(radians(b.longitude - a.longitude) / 2)
        val h = halfLatitude * halfLatitude +
            cos(radians(a.latitude)) * cos(radians(b.latitude)) * halfLongitude * halfLongitude
        // Rounding can bring two opposite ends of the Earth a hair past 1; far enough past, the arc sine is NaN.
        return 2 * EARTH_RADIUS_METRES * asin(sqrt(h.coerceAtMost(1.0)))
    }

    /** Subtracted as `Double`, which two far ends of `Long` do not overflow. */
    private fun planarMetres(a: StationInput, b: StationInput): Double =
        hypot(b.worldX.toDouble() - a.worldX.toDouble(), b.worldY.toDouble() - a.worldY.toDouble()) / WORLD_UNITS_PER_METRE

    private fun radians(degrees: Double): Double = degrees * PI / 180

    /** "25.13° N, 121.74° E", "北緯 25.13°、東經 121.74°"; `null` for a place not on the Earth. */
    fun coordinateText(latitude: Double?, longitude: Double?, language: AdvisorLanguage): String? =
        NetworkExtremes.Coordinate.of(latitude, longitude)?.let { coordinateText(it, language) }

    fun coordinateText(place: NetworkExtremes.Coordinate, language: AdvisorLanguage): String {
        val north = degreesText(place.latitude)
        val east = degreesText(place.longitude)
        val first = if (place.latitude < 0) {
            language.pick("$north° S", "南緯 $north°", "南緯$north°")
        } else {
            language.pick("$north° N", "北緯 $north°", "北緯$north°")
        }
        val second = if (place.longitude < 0) {
            language.pick("$east° W", "西經 $east°", "西経$east°")
        } else {
            language.pick("$east° E", "東經 $east°", "東経$east°")
        }
        return first + language.pick(", ", "、", "、") + second
    }

    /** Two places, rounded from the number itself as iOS's `%.2f` does; Java's own rounds its shortest decimal. */
    private fun degreesText(value: Double): String =
        BigDecimal(abs(value)).setScale(2, RoundingMode.HALF_EVEN).toPlainString()

    /** Metres in kilometres to the nearest tenth: "6.4 km", "6.4 公里"; nothing below none. */
    fun distanceText(metres: Long, language: AdvisorLanguage): String {
        val whole = metres.coerceAtLeast(0)
        // Not `(whole + 50) / 100`, which overflows at the far end of `Long`.
        val tenths = whole / 100 + if (whole % 100 >= 50) 1 else 0
        val km = "${tenths / 10}.${tenths % 10}"
        return language.pick("$km km", "$km 公里", "$km km")
    }
}
