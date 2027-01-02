package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference as Preference
import io.github.a91453.railwaygame.LineRunsEngine.LineRun
import io.github.a91453.railwaygame.LineRunsEngine.RunLane
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import kotlin.math.abs
import kotlin.math.roundToInt

/*
 * Decision 2549 (iOS `RealLineQuadExpressPair.swift` and the declaration in `RealLineQuadTrack.swift`): a real line's
 * fast trains on a pair of tracks of their own outside its double track, which stays the stopping trains'. Each
 * leaves the one track out of an end station, short of where the second does, and runs into the outermost platform
 * track on its side at the other end. Change iOS first: `RealLineQuadExpressPairTest` reads the Swift source.
 */

/** A line's four-track stretch, its fast trains outside (`QuadTrackSpec`): its stations from [from] to [to], in the line's order. */
internal data class QuadTrackSpec(val line: String, val from: String, val to: String, val stations: List<Station>) {
    /** Where a station's platforms stand: two islands, each between a way's fast and stopping track, or one between the stopping two. */
    enum class Form(val second: Double, val out: Double) {
        TWIN_ISLANDS(SPACING, ISLAND),
        LOCAL_ISLAND(ISLAND, SPACING),
    }

    /** [express] whether the fast tracks have platforms; [Form.second], how far the second track stands off the first, [Form.out] each fast track off its stopping one. */
    data class Station(val name: String, val form: Form, val express: Boolean) {
        /** How far its tracks stand to either side of the line's way (`QuadCrossSection.extent`). */
        val extent get() = -(form.second + form.out)..form.out
    }

    /** The stations whose two stopping tracks stand an island apart. */
    val localIslands get() = stations.filter { it.form == Form.LOCAL_ISLAND }.map { it.name }

    /** Whether its fast tracks are laid as a pair outside the double track of a line of [stops], with a station at either end beyond them. */
    fun laysExpressPair(stops: List<String>): Boolean {
        val a = stops.indexOf(from)
        val b = stops.lastIndexOf(to)
        return a > 0 && b > a && b < stops.lastIndex && stations.map { it.name } == stops.subList(a, b + 1)
    }

    companion object {
        /** Two neighbouring tracks with no platform between, and with an island between (`QuadGeometry`). */
        const val SPACING = 5 * METRE
        const val ISLAND = 11 * METRE

        private fun closed(name: String) = Station(name, Form.TWIN_ISLANDS, false)
        private fun open(name: String) = Station(name, Form.TWIN_ISLANDS, true)
        private fun peak(name: String) = open(name)
        private fun island(name: String) = Station(name, Form.LOCAL_ISLAND, false)

        /** The JR Kyoto and Kobe Lines' four tracks between their two ends. */
        val KYOTO_KOBE = QuadTrackSpec(
            line = "jrwest:A", from = "西大路", to = "元町",
            stations = listOf(
                closed("西大路"), island("桂川"), closed("向日町"), closed("長岡京"), closed("山崎"), island("島本"), open("高槻"), closed("攝津富田"), island("JR總持寺"),
                peak("茨木"), closed("千里丘"), closed("岸邊"), closed("吹田"), closed("東淀川"), open("新大阪"), open("大阪"), closed("塚本"), open("尼崎"), closed("立花"),
                closed("甲子園口"), peak("西宮"), island("櫻夙川"), open("蘆屋"), island("甲南山手"), closed("攝津本山"), closed("住吉"), peak("六甲道"), island("摩耶"),
                closed("灘"), open("三之宮"), closed("元町"),
            ),
        )
        val DECLARED = listOf(KYOTO_KOBE)
        fun declared(line: String) = DECLARED.firstOrNull { it.line == line }
    }
}

/**
 * A stretch a line's four tracks stand [offset] metres to one side of its drawing (positive on its right going up the
 * line), [half] metres either side of the place and back onto it over [ease] more: where the fast tracks outside come
 * onto another line's real place (`QuadAside`).
 */
internal data class QuadAside(val latitude: Double, val longitude: Double, val half: Double, val ease: Double, val offset: Double) {
    /** [way], the line's, moved aside here; the points it has elsewhere. [middle] is where on the map the stretch's middle is. */
    fun moved(way: RealLineAcquisitionGeometry.Path, middle: CatalogWorldVector): RealLineAcquisitionGeometry.Path {
        val at = way.nearest(middle).along
        val reach = (half + ease) * METRE
        val low = maxOf(0.0, at - reach)
        val high = minOf(way.length, at + reach)
        val count = maxOf(2, ((high - low) / (5 * METRE)).roundToInt())
        val aside = (0..count).map { step ->
            val along = low + (high - low) * step / count
            val t = ((reach - abs(along - at)) / (ease * METRE)).coerceIn(0.0, 1.0)
            val off = offset * METRE * t * t * (3 - 2 * t)
            val on = way.point(along)
            val ahead = way.tangent(along)
            CatalogWorldVector(on.x - ahead.y * off, on.y + ahead.x * off)
        }
        val placed = way.points.zip(way.distances)
        return RealLineAcquisitionGeometry.Path(placed.filter { it.second < low }.map { it.first } + aside + placed.filter { it.second > high }.map { it.first })
    }

    companion object {
        /** By the line's id: between Nishioji and Katsuragawa, off the piers of the Tokaido Shinkansen beside the JR Kyoto Line. */
        val DECLARED = mapOf("jrwest:A" to listOf(QuadAside(latitude = 34.97815, longitude = 135.72610, half = 120.0, ease = 250.0, offset = 5.5)))
    }
}

/** Where a line's two fast tracks lie along its way. */
internal class QuadExpressPair private constructor(
    private val down: Track, private val up: Track, private val ramp: Double,
    /** The stops with a platform on each fast track. */
    val platformStops: List<Int>,
) {
    /** A stretch a fast track stands [out] off the stopping track beside it, eased over the ramp either side. */
    private class Spread(val low: Double, val high: Double, val out: Double)
    private class Track(val low: Double, val high: Double, val spreads: List<Spread>)

    /** Where a fast track runs into an end station: the end of its outermost loop on that side, and how far that stands off the first track. */
    data class Arrival(val at: Double, val offset: Double)

    /** Where the line has a node for them. */
    val forced: List<Double> get() = listOf(down.low, down.high - ramp, down.high, up.low, up.low + ramp, up.high) +
        (down.spreads + up.spreads).flatMap { listOf(it.low - ramp, it.low, it.high, it.high + ramp) }.filter { it.isFinite() }

    private fun track(up: Boolean) = if (up) this.up else down

    /** How far the fast track of the trains going [up] the way (or down it) stands outside the stopping track beside it at [distance], past the ramp it leaves the line by. */
    fun out(up: Boolean, distance: Double): Double {
        val plain = QuadTrackSpec.SPACING
        val spread = track(up).spreads.firstOrNull { distance > it.low - ramp && distance < it.high + ramp } ?: return plain
        val t = minOf((distance - spread.low + ramp) / ramp, (spread.high + ramp - distance) / ramp).coerceIn(0.0, 1.0)
        return plain + (spread.out - plain) * t * t * (3 - 2 * t)
    }

    /** The nodes of the line's first track, by their [distances], that fast track is laid by: where it leaves the line, and every one from its ramp's end to the station it runs into. */
    fun beside(distances: List<Double>, up: Boolean): List<Int>? {
        val track = track(up)
        fun node(at: Double) = distances.indexOfFirst { abs(it - at) < SAME_NODE }.takeIf { it >= 0 }
        val low = node(track.low) ?: return null
        val high = node(track.high) ?: return null
        val inner = node(if (up) track.low + ramp else track.high - ramp) ?: return null
        if (low >= inner || inner >= high) return null
        return if (up) listOf(low) + (inner..high) else (low..inner) + high
    }

    companion object {
        /** How near a node of the line another is the same one: laid as two they round to one place, which no track joins. */
        const val SAME_NODE = METRE / 2

        /** How far off the line's drawing another's track stands clear of its fast tracks. */
        const val ROOM = QuadTrackSpec.ISLAND + QuadTrackSpec.SPACING + RailwayNetworkEngine.TRACK_SPACING

        /**
         * The fast tracks of [spec] outside a double track laid from [secondA] to [secondB], into the ends at [first] and
         * [last], the stations' stretches [spans] by the index in [stops]; `null` where the stations stand too close.
         */
        fun of(
            spec: QuadTrackSpec, stops: List<String>, spans: List<ClosedRange<Double>>, secondA: Double, secondB: Double,
            first: Arrival, last: Arrival, gap: Double, ramp: Double,
        ): QuadExpressPair? {
            if (!spec.laysExpressPair(stops) || spans.size != stops.size || secondB - secondA <= 4 * (ramp + gap)) return null
            val plain = QuadTrackSpec.SPACING
            val between = spec.stations.filter { it.form.out != plain }.map { station ->
                val span = spans[stops.indexOf(station.name)]
                Spread(span.start, span.endInclusive, station.form.out)
            }
            val down = listOf(Spread(Double.NEGATIVE_INFINITY, first.at + gap, first.offset)) + between
            val up = between + Spread(last.at - gap, Double.POSITIVE_INFINITY, -last.offset - plain)
            if (first.offset <= plain || -last.offset <= 2 * plain || listOf(down, up).any { spreads ->
                    spreads.zipWithNext().any { (a, b) -> a.high + 2 * ramp + gap >= b.low }
                }) return null
            return QuadExpressPair(
                Track(first.at, secondB + gap, down), Track(secondA - gap, last.at, up), ramp,
                spec.stations.filter { it.express }.map { stops.indexOf(it.name) },
            )
        }

        /**
         * The legs of a bought line's [runs] on the fast pair of its tracks, each naming the platform its trains stop at:
         * on the track of their way ([tracks], whether its trains run up the way) between the ends, and at an end the one
         * that track runs into ([ends]). The line's stops run down the way.
         */
        fun expressLegs(
            runs: List<LineRun>, platformsOf: Map<Int, List<TrackPlatform>>, tracks: Map<TrackEdgeID, Boolean>, ends: Set<TrackEdgeID>,
        ): List<Preference> {
            val legs = linkedMapOf<Pair<Int, Int>, Preference>()
            for (run in runs) if (run.lane == RunLane.EXPRESS) for ((from, to) in run.calls.zipWithNext()) {
                if (from to to in legs) continue
                val platform = platformsOf[to]?.firstOrNull { tracks[it.edge] == (to < from) || it.edge in ends } ?: continue
                legs[from to to] = Preference(from, to, platform = platform, lane = RunLane.EXPRESS)
            }
            return legs.values.toList()
        }

        /** The stopping trains' legs, those into an end at its other platforms than the one its fast track runs into ([ends]). */
        fun keepingOff(ends: Set<TrackEdgeID>, preferences: List<Preference>, platformsOf: Map<Int, List<TrackPlatform>>) = preferences.map { own ->
            val there = platformsOf[own.to]?.takeIf { all -> all.any { it.edge in ends } } ?: return@map own
            val others = there.filter { it.edge !in ends }
            val platform = others.firstOrNull { it == own.platform } ?: others.firstOrNull() ?: return@map own
            own.copy(
                tracks = if (platform == own.platform) own.tracks else emptyList(), platform = platform,
                alternates = others.filter { it != platform }.take(LineRoutePreferenceEngine.MAXIMUM_ALTERNATES),
            )
        }
    }
}
