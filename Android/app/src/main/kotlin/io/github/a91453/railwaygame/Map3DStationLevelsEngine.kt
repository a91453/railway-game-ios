package io.github.a91453.railwaygame

/**
 * Decision 2424, the exact port of `Map3DStationLevels.swift`: the real
 * tracks on their viaducts held level through the station landmarks they run
 * into, and led up or down to them either side.
 *
 * Worked out from the map alone (its ground as drawn before the player
 * builds, the real tracks and the stations), never from the region being
 * built or the player's track, so blocks of chunks built apart agree. The
 * same order of the same IEEE operations as the Swift, held to its digests by
 * `Map3DStationLevelsEngineTest`.
 */
internal class Map3DStationLevelsEngine(sites: List<Site>, lines: List<Entry>, ground: (Double, Double) -> Double) {
    /** A station landmark on rails, in metres on the map. */
    data class Site(
        val id: String,
        val x: Double,
        val y: Double,
        val middleX: Double,
        val middleY: Double,
        val halfX: Double,
        val halfY: Double,
        val rail: Double,
        val sink: Double,
        val base: Double,
        val ceiling: Double?,
    )

    /** What a site is made from: the station landmark as registered. */
    data class Station(
        val id: String,
        val latitude: Double,
        val longitude: Double,
        /** Its footprint, metres: east–west and north–south. */
        val sizeX: Float,
        val sizeY: Float,
        /** Its footprint's middle from its origin, metres east and north. */
        val middleEast: Float = 0f,
        val middleNorth: Float = 0f,
        val railHeight: Float,
        val sink: Float = 0f,
        val baseHeight: Float = 0f,
        val maxRailAboveGround: Float? = null,
    ) {
        /** `null` for one not built round rails on a viaduct. */
        fun site(frame: RealTrainMotionEngine.WorldFrame): Site? {
            if (!(railHeight > Map3DRealTrainsEngine.VIADUCT_HEIGHT)) return null
            val place = frame.worldPosition(latitude, longitude)
            val x = place.x / Map3DRealTrainsEngine.METRE
            val y = place.y / Map3DRealTrainsEngine.METRE
            return Site(
                id = id,
                x = x,
                y = y,
                middleX = x + middleEast.toDouble(),
                // The map's y runs south, a model's north.
                middleY = y - middleNorth.toDouble(),
                halfX = sizeX.toDouble() / 2,
                halfY = sizeY.toDouble() / 2,
                rail = railHeight.toDouble(),
                sink = sink.toDouble(),
                base = baseHeight.toDouble(),
                ceiling = maxRailAboveGround?.toDouble(),
            )
        }
    }

    data class Place(val x: Double, val y: Double)

    /** Which points of the tracks are one: the same where two meet. */
    data class Node(val latitude: Double, val longitude: Double)

    /** A real track as the rule reads it, in metres on the map. */
    class Line(val system: String, val isTunnel: Boolean, val points: List<Place>, val heights: List<Double>, val nodes: List<Node>) {
        val along: DoubleArray = DoubleArray(points.size)

        init {
            for (index in 1 until points.size) {
                val a = points[index - 1]
                val b = points[index]
                along[index] = along[index - 1] + StrictMath.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y))
            }
        }
    }

    data class Entry(val number: Int, val line: Line)

    data class Source(val along: Double, val away: Double)

    /** How a site holds one track: level over [zones], and how far from the level each of [sources] is. */
    class Hold(val zones: MutableList<Zone> = ArrayList(), val sources: MutableList<Source> = ArrayList()) {
        data class Zone(val from: Double, val to: Double)

        fun away(along: Double): Double {
            if (zones.any { along >= it.from && along <= it.to }) return 0.0
            var least = Double.POSITIVE_INFINITY
            for (source in sources) {
                val away = source.away + Math.abs(along - source.along)
                if (away < least) least = away
            }
            return least
        }
    }

    class Level(val id: String, val height: Double, val over: Double, val half: Double, val ramp: Double, val holds: Map<Int, Hold>)

    val levels: List<Level> = sites.mapNotNull { level(it, lines, ground) }

    /** Whether any level holds track [number]. */
    fun holds(number: Int): Boolean = levels.any { it.holds.containsKey(number) }

    /** The height over the drawn ground, [ground], of track [number] at [along], which is [over] it by itself. */
    fun raised(over: Double, number: Int, along: Double, ground: Double): Double {
        var whole = 1.0
        val shares = ArrayList<Double>()
        val heights = ArrayList<Double>()
        for (level in levels) {
            val hold = level.holds[number] ?: continue
            val away = hold.away(along)
            if (away == 0.0) return level.height - ground
            val share = share(away / level.ramp, level.half / level.ramp) * least(1.0, most(0.0, over / (level.over - STOREY)))
            if (!(share > 0)) continue
            shares.add(share)
            heights.add(level.height)
            whole *= 1 - share
        }
        if (shares.isEmpty()) return over
        var sum = whole
        var moved = 0.0
        for (index in shares.indices) {
            var weight = shares[index]
            for (other in shares.indices) if (other != index) weight *= 1 - shares[other]
            sum += weight
            moved += weight * (heights[index] - ground - over)
        }
        if (!(sum > 0)) return over
        return most(over + moved / sum, least(over, LEAST_CLEARANCE))
    }

    private class Sample(val along: Double, val x: Double, val y: Double, val over: Double, val wayX: Double, val wayY: Double)

    private class Read(val number: Int, val line: Line, val samples: List<Sample>)

    private class Found(val distance: Double, val height: Double, val read: Int, val sample: Sample)

    companion object {
        const val MARGIN = 24.0
        const val RAMP = 480.0
        const val HIGH_SPEED_RAMP = 640.0
        const val SHORTEST_RAMP = 80.0
        const val CLEARANCE = 6.5
        const val LEAST_CLEARANCE = 5.0
        const val STOREY = 3.0
        const val SPACING = 8.0
        const val RAILS_SHARE = 0.5
        const val STOREYS_APART = 4.0

        private fun least(a: Double, b: Double): Double = if (b < a) b else a

        private fun most(a: Double, b: Double): Double = if (b >= a) b else a

        /** How much of the level the track has [run] of the way back: all of it at 0, none from 1 on. */
        fun share(run: Double, half: Double): Double {
            if (!(run > 0)) return 1.0
            if (!(run < 1)) return 0.0
            return 1 - run * run * (2 + 3 * half - (1 + 2 * half) * run) / (run + half)
        }

        private fun samples(line: Line, site: Site, reach: Double): List<Sample> {
            val samples = ArrayList<Sample>()
            for (index in 1 until line.points.size) {
                val a = line.points[index - 1]
                val b = line.points[index]
                val length = line.along[index] - line.along[index - 1]
                if (!(length > 0) || !(most(a.x, b.x) >= site.middleX - reach) || !(least(a.x, b.x) <= site.middleX + reach) ||
                    !(most(a.y, b.y) >= site.middleY - reach) || !(least(a.y, b.y) <= site.middleY + reach)
                ) {
                    continue
                }
                val steps = maxOf(1, Math.ceil(length / SPACING).toInt())
                for (step in 0..steps) {
                    val share = step.toDouble() / steps.toDouble()
                    samples.add(
                        Sample(
                            along = line.along[index - 1] + length * share,
                            x = a.x + (b.x - a.x) * share,
                            y = a.y + (b.y - a.y) * share,
                            over = line.heights[index - 1] + (line.heights[index] - line.heights[index - 1]) * share,
                            wayX = (b.x - a.x) / length,
                            wayY = (b.y - a.y) / length,
                        ),
                    )
                }
            }
            return samples
        }

        private fun level(site: Site, lines: List<Entry>, ground: (Double, Double) -> Double): Level? {
            val reach = most(site.halfX, site.halfY)
            val corners = listOf(-1.0 to -1.0, 1.0 to -1.0, 1.0 to 1.0, -1.0 to 1.0)
                .map { ground(site.middleX + it.first * site.halfX, site.middleY + it.second * site.halfY) }
            val foot = most(if (site.sink > 0) ground(site.x, site.y) else corners.min(), site.base) - site.sink
            val lift = Map3DRealTrainsEngine.LIFTED.y.toDouble()
            val read = ArrayList<Read>()
            val found = ArrayList<Found>()
            for ((number, line) in lines) {
                if (line.isTunnel) continue
                val samples = samples(line, site, reach + MARGIN)
                if (samples.isEmpty()) continue
                read.add(Read(number, line, samples))
                for (sample in samples) {
                    if (!(sample.over > 0)) continue
                    val away = StrictMath.sqrt((sample.x - site.x) * (sample.x - site.x) + (sample.y - site.y) * (sample.y - site.y))
                    if (!(away <= reach)) continue
                    val height = ground(sample.x, sample.y) + sample.over
                    if (site.ceiling != null && height + lift > foot + site.ceiling) continue
                    found.add(Found(away, height, read.size - 1, sample))
                }
            }
            if (found.isEmpty()) return null
            var own = found.minBy { it.distance }
            val highest = found.maxOf { it.height }
            if (highest - own.height >= STOREYS_APART) {
                own = found.filter { it.height >= highest - STOREYS_APART }.minBy { it.distance }
            }
            if (!(own.sample.over > Map3DRealTrainsEngine.VIADUCT_HEIGHT.toDouble()) || !(own.height + lift - foot >= site.rail * RAILS_SHARE)) return null
            val system = read[own.read].line.system

            val holds = LinkedHashMap<Int, Hold>()
            var height = own.height
            for (entry in read) {
                if (entry.line.system != system) continue
                val zones = ArrayList<Hold.Zone>()
                var run: Hold.Zone? = null
                for (sample in entry.samples) {
                    val isIn = Math.abs(sample.x - site.middleX) <= site.halfX + MARGIN && Math.abs(sample.y - site.middleY) <= site.halfY + MARGIN &&
                        Math.abs(sample.over - own.sample.over) < STOREY &&
                        Math.abs(sample.wayX * own.sample.wayX + sample.wayY * own.sample.wayY) >= Map3DRealTrainsEngine.LANE_ALONG.toDouble()
                    val held = run
                    if (isIn && held != null && sample.along - held.to <= SPACING + 0.001) {
                        run = Hold.Zone(held.from, most(held.to, sample.along))
                    } else {
                        if (held != null) zones.add(held)
                        run = if (isIn) Hold.Zone(sample.along, sample.along) else null
                    }
                    if (isIn) height = most(height, ground(sample.x, sample.y) + least(sample.over, CLEARANCE))
                }
                run?.let { zones.add(it) }
                if (zones.isEmpty()) continue
                val sources = ArrayList<Source>()
                for (zone in zones) {
                    sources.add(Source(zone.from, 0.0))
                    sources.add(Source(zone.to, 0.0))
                }
                holds[entry.number] = Hold(zones, sources)
            }
            if (holds.isEmpty()) return null
            val wanted = if (Map3DRealTrainsEngine.ViaductKind.of(system) == Map3DRealTrainsEngine.ViaductKind.HIGH_SPEED) HIGH_SPEED_RAMP else RAMP
            val mouth = reachOut(holds, lines.filter { it.line.system == system }, wanted)
            var longest = 0.0
            for (hold in holds.values) for (zone in hold.zones) longest = most(longest, zone.to - zone.from)
            return Level(site.id, height, own.sample.over, longest / 2, most(SHORTEST_RAMP, least(wanted, mouth)), holds)
        }

        /** Follows the tracks out from the level where they meet; returns how far the nearest tunnel is. */
        private fun reachOut(holds: MutableMap<Int, Hold>, lines: List<Entry>, limit: Double): Double {
            val meeting = HashMap<Node, MutableList<IntArray>>()
            lines.forEachIndexed { at, entry ->
                entry.line.nodes.forEachIndexed { point, node -> meeting.getOrPut(node) { ArrayList() }.add(intArrayOf(at, point)) }
            }
            val away = HashMap<Node, Double>()
            val open = ArrayList<Pair<Node, Double>>()
            fun reach(node: Node, distance: Double) {
                if (!(distance <= limit) || !(distance < (away[node] ?: Double.POSITIVE_INFINITY))) return
                away[node] = distance
                open.add(node to distance)
            }
            for (entry in lines) {
                val hold = holds[entry.number] ?: continue
                entry.line.nodes.forEachIndexed { point, node ->
                    if ((meeting[node]?.size ?: 0) > 1) reach(node, hold.away(entry.line.along[point]))
                }
            }
            var mouth = Double.POSITIVE_INFINITY
            while (open.isNotEmpty()) {
                var next = 0
                for (index in open.indices) if (open[index].second < open[next].second) next = index
                val (node, distance) = open.removeAt(next)
                if (away[node] != distance) continue
                for ((at, point) in meeting[node] ?: emptyList()) {
                    val (number, line) = lines[at]
                    if (line.isTunnel) {
                        mouth = least(mouth, distance)
                        continue
                    }
                    val from = line.along[point]
                    holds.getOrPut(number) { Hold() }.sources.add(Source(from, distance))
                    line.nodes.forEachIndexed { other, met ->
                        if (other != point && (meeting[met]?.size ?: 0) > 1) reach(met, distance + Math.abs(line.along[other] - from))
                    }
                }
            }
            return mouth
        }

        /**
         * `Map3DScene.Builder.stationLevels(of:frame:boxes:landmarks:)`: the
         * levels [stations] ask of [tracks] round [region]; [mapGround] is
         * the drawn ground at a world point with none of the player's track,
         * metres.
         */
        fun around(
            region: RealTrainMotionEngine.WorldRegion,
            tracks: List<Map3DRealTrainsEngine.RailTrackEntry>,
            frame: RealTrainMotionEngine.WorldFrame,
            boxes: List<Map3DRealTrainsEngine.SharedBox>?,
            stations: List<Station>,
            mapGround: (Double, Double) -> Double,
        ): Map3DStationLevelsEngine {
            val metre = Map3DRealTrainsEngine.METRE
            val out = Map3DRealTrainsEngine.MARGIN + Map3DRealTrainsEngine.WINDOW * 1_000
            val sites = stations.mapNotNull { it.site(frame) }.filter { site ->
                val reach = out + most(site.halfX, site.halfY) + HIGH_SPEED_RAMP
                site.x >= region.minX / metre - reach && site.x <= region.maxX / metre + reach &&
                    site.y >= region.minY / metre - reach && site.y <= region.maxY / metre + reach
            }
            if (sites.isEmpty()) return Map3DStationLevelsEngine(emptyList(), emptyList()) { _, _ -> 0.0 }
            val lines = tracks.mapIndexedNotNull { number, track ->
                val points = track.points.map { frame.worldPosition(it.latitude, it.longitude) }
                val box = boxes?.get(number) ?: Map3DRealTrainsEngine.SharedBox(points.minOf { it.x }, points.minOf { it.y }, points.maxOf { it.x }, points.maxOf { it.y })
                val isNear = sites.any { site ->
                    val reach = most(site.halfX, site.halfY) + MARGIN + HIGH_SPEED_RAMP
                    box.meets((site.middleX - reach) * metre, (site.middleY - reach) * metre, (site.middleX + reach) * metre, (site.middleY + reach) * metre)
                }
                if (!isNear) return@mapIndexedNotNull null
                val isTunnel = track.kind == Map3DRealTrainsEngine.RailTrackKind.TUNNEL
                // Decision 2254: a high-speed station's track at its own height.
                val heights = if (isTunnel || track.system != HighSpeedStationHeights.system) {
                    track.heights
                } else {
                    val places = HighSpeedStationHeights.stations.map { frame.worldPosition(it.latitude, it.longitude) to it.track }
                    track.heights.mapIndexed { index, height ->
                        if (height <= 0) {
                            height
                        } else {
                            HighSpeedStationHeights.raised(
                                height,
                                places.map { (place, level) ->
                                    val dx = points[index].x - place.x
                                    val dy = points[index].y - place.y
                                    StrictMath.sqrt(dx * dx + dy * dy) / metre to level
                                },
                            )
                        }
                    }
                }
                Entry(number, Line(track.system, isTunnel, points.map { Place(it.x / metre, it.y / metre) }, heights, track.points.map { Node(it.latitude, it.longitude) }))
            }
            return Map3DStationLevelsEngine(sites, lines) { x, y -> mapGround(x * metre, y * metre) }
        }
    }
}
