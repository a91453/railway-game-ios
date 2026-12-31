package io.github.a91453.railwaygame

/**
 * Decision 2507: how many times passenger trains stopped at each station on one game day, read out of
 * GameCore's own trip log in the save it writes (`GameWorld.tripLog`, today's trips and
 * yesterday's). It is read through once and nothing of it is kept: a save is megabytes.
 */
internal object StationCallLog {
    private const val SECONDS_PER_DAY = 86_400L

    /**
     * The stops made on [day], by GameCore's station number. Empty runs, and the lines of
     * [freightLines], are left out. A stop is of the day its train arrived. A train that sets off on
     * its next trip from where the last one ended has stopped there once. `null` for no save.
     */
    fun stops(save: ByteArray?, day: Long, freightLines: Set<Long> = emptySet()): Map<Long, Long>? {
        if (save == null || day < 0) return null
        val from = day * SECONDS_PER_DAY
        val stops = HashMap<Long, Long>()
        // The log is by train, each train's trips in order.
        var lastTrain: Long? = null
        var endedAt: Long? = null
        // One trip's stations and when its train arrived at each, until it is known whose they are.
        val stations = ArrayList<Long>()
        val arrivals = ArrayList<Long>()
        fun RealRailwayJson.trip() {
            var train: Long? = null
            var line: Long? = null
            var isEmptyRun = false
            stations.clear()
            arrivals.clear()
            members { name ->
                when (name) {
                    "train" -> train = long()
                    "line" -> line = long()
                    "deadhead" -> isEmptyRun = boolean()
                    // A station, when the train arrived there, and when it left.
                    "calls" -> each {
                        var place = 0
                        each {
                            val number = long()
                            if (place == 0) stations += number else if (place == 1) arrivals += number
                            place += 1
                        }
                    }
                    else -> skip()
                }
            }
            val carries = !isEmptyRun && line !in freightLines
            if (carries) {
                val stoodThere = train == lastTrain && stations.firstOrNull() == endedAt
                for (index in arrivals.indices) {
                    if (index == 0 && stoodThere) continue
                    val station = stations.getOrNull(index) ?: continue
                    if (arrivals[index] - from in 0 until SECONDS_PER_DAY) stops[station] = (stops[station] ?: 0L) + 1
                }
            }
            lastTrain = train
            endedAt = stations.lastOrNull()?.takeIf { carries }
        }
        return try {
            RealRailwayJson.read(save) {
                members { top ->
                    if (top != "world") skip() else members { part -> if (part != "tripLog") skip() else each { trip() } }
                }
                stops
            }
        } catch (_: RealRailwayFileException) {
            null
        }
    }
}
