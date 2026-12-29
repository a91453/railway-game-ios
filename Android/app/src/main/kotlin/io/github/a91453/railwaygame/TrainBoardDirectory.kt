package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrainDestination.Names
import io.github.a91453.railwaygame.Map3DTrainDestination.Service
import io.github.a91453.railwaygame.RealLineDepotEngine.Geo

/**
 * Decision 2376: where each drawn train is going, for its signs, from what GameCore says of it and of its
 * line's stops. The GameCore thread's own.
 */
internal class TrainBoardDirectory {
    private class Known(val line: Long, val says: TrainBoardSays)

    private val known = HashMap<Long, Known>()
    private val stops = HashMap<Int, IntArray>()
    private var reads = 0

    /** The world, its lines or their stops are others now. */
    fun clear() {
        known.clear()
        stops.clear()
    }

    /** What the signs of [trainIds] say; one that takes no passengers, or whose way is not known, is left out. */
    fun read(
        trainIds: IntArray,
        region: RegionalBasemapMap?,
        lines: List<LineSummary>,
        stations: List<StationPlace>,
        real: RealStationIndex?,
        trainOf: (Long) -> TrainFollowState?,
        stopsOf: (Int) -> LongArray?,
    ): Map<Long, TrainBoardSays> {
        // A line's stops change seldom, and asking for them counts its riders too.
        if (reads++ % READS_PER_LOOK == 0) stops.clear()
        val byIndex = lines.associateBy { it.index }
        val found = LinkedHashMap<Long, TrainBoardSays>()
        for (number in trainIds) {
            val id = number.toLong()
            val train = trainOf(id) ?: continue
            val line = byIndex[train.lineIndex]?.takeIf { !it.isFreight } ?: continue
            if (train.isDeadheading) {
                found[id] = TrainBoardSays(Service.EMPTY, null, region)
                continue
            }
            if (line.isRing) {
                found[id] = TrainBoardSays(Service.LOOP, null, region)
                continue
            }
            val route = stops.getOrPut(line.index) {
                val raw = stopsOf(line.index) ?: LongArray(0)
                IntArray(raw.size / GameCoreNative.LINE_STOP_STRIDE) { raw[it * GameCoreNative.LINE_STOP_STRIDE].toInt() }
            }
            val end = end(route, train.currentStationIndex, train.nextStationIndex)?.let(stations::getOrNull)
            val says = if (end != null) {
                TrainBoardSays(service(line, region), names(end, real), region)
            } else {
                // Between two answers it goes where it went.
                known[id]?.takeIf { it.line == line.id }?.says ?: continue
            }
            known[id] = Known(line.id, says)
            found[id] = says
        }
        known.keys.retainAll(found.keys)
        return found
    }

    companion object {
        private const val READS_PER_LOOK = 30

        /** The end of [route] (its stations in order) a train last at [current] and next at [next] goes to; `null` when they do not say. */
        fun end(route: IntArray, current: Int, next: Int): Int? {
            if (route.size < 2 || next < 0) return null
            val last = route.size - 1
            if (current == next || current !in route) {
                return when (next) {
                    // Turning back at an end it has reached; else on its way there.
                    route[0] -> if (current == next) route[last] else route[0]
                    route[last] -> if (current == next) route[0] else route[last]
                    else -> null
                }
            }
            // A line may call twice at one station: its neighbours first, which may go both ways.
            val isAhead = (0 until last).any { route[it] == current && route[it + 1] == next }
            val isBack = (0 until last).any { route[it] == next && route[it + 1] == current }
            if (isAhead || isBack) return if (isAhead && isBack) null else if (isAhead) route[last] else route[0]
            val to = route.indexOf(next)
            return if (to < 0) null else if (to > route.indexOf(current)) route[last] else route[0]
        }

        /** The kinds of train the C interface does not tell are left unsaid. */
        fun service(line: LineSummary, region: RegionalBasemapMap?): Service? = when {
            !line.isHighSpeed -> null
            region == RegionalBasemapMap.KYUSHU || region == RegionalBasemapMap.KANSAI -> Service.SHINKANSEN
            else -> Service.HIGH_SPEED
        }

        /** iOS's `Map3DTrainDestination.Names(own:real:)`. */
        fun names(place: StationPlace, real: RealStationIndex?): Names {
            val same = real?.named(place.name, Geo(place.latitude, place.longitude)).orEmpty()
            return Names(
                own = place.name,
                chinese = same.firstOrNull()?.chinese,
                japanese = same.firstNotNullOfOrNull { it.japanese },
                latin = same.firstNotNullOfOrNull { it.english }?.let(ExplorationBounty::shownStationName),
            )
        }
    }
}
