package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DrivenRun.Grade
import io.github.a91453.railwaygame.GameWorldEngine.LineID
import kotlin.math.abs
import kotlin.math.sqrt

/*
 * Decision 2440: the screens of the trip challenge: which trips can be driven, what is read on the
 * way, and the card at the end, a 1:1 port of `ManualDriveChallengeUIState.swift` (decision 1915).
 * The driving and the marks are [RunChallengeSession]'s, and what leads from one screen to the next is
 * [ManualDriveController]'s. Change iOS first (tests lock the Swift source).
 */

// region The best results

/** The best result of each trip, kept on the device beside the player's other choices, never in a save. */
internal data class ManualDriveChallengeRecords(private val bests: Map<String, Best> = emptyMap()) {
    data class Best(val grade: Grade, val score: Int) : Comparable<Best> {
        /** By the grade, then the score. */
        override fun compareTo(other: Best): Int = if (grade == other.grade) score.compareTo(other.score) else other.grade.compareTo(grade)
    }

    operator fun get(trip: String): Best? = bests[trip]

    /** With [result] kept for [trip] when it is better than what is there; else `null`. */
    fun noting(result: Best, trip: String): ManualDriveChallengeRecords? {
        val best = bests[trip]
        return if (best != null && best >= result) null else ManualDriveChallengeRecords(bests + (trip to result))
    }

    /** As iOS writes it: `{"trip":{"grade":"A","score":88}}`. */
    fun write(): String = MultiRegionJson.encode(
        JsonValue.Object(
            bests.mapValues { (_, best) ->
                MultiRegionJson.obj("grade" to MultiRegionJson.text(best.grade.rawValue), "score" to MultiRegionJson.number(best.score.toLong()))
            },
        ),
    )

    companion object {
        /** What it is kept under in the app's preferences. */
        const val KEY = "manualDriveChallenge.best.v1"

        /** What cannot be read is nothing kept. */
        fun read(text: String?): ManualDriveChallengeRecords {
            val saved = MiniJson.parseObject(text) ?: return ManualDriveChallengeRecords()
            val bests = LinkedHashMap<String, Best>()
            for (trip in saved.members.keys) {
                val best = saved.obj(trip)
                val grade = Grade.entries.firstOrNull { it.rawValue == best?.string("grade") }
                val score = best?.int("score")
                if (grade == null || score == null) return ManualDriveChallengeRecords()
                bests[trip] = Best(grade, score)
            }
            return ManualDriveChallengeRecords(bests)
        }

        /** What a trip is kept under: its map, its line, and the calls it makes first and last, by name, so another game on the same map has it too. */
        fun trip(map: String, line: String?, stops: List<String>): String =
            listOf(map, line ?: "", stops.firstOrNull() ?: "", stops.lastOrNull() ?: "", "${stops.size}").joinToString("|")

        /** `CameraSpotStore.mapKey(for:)`: a real map by where it is, a blank one by its size. */
        fun mapKey(world: GameWorldEngine.GameWorld): String =
            world.geoAnchor?.let { "geo:${it.latitude},${it.longitude}" } ?: "blank:${world.bounds.width}x${world.bounds.height}"
    }
}

// endregion

// region The trips on offer

/** How much of a trip the player asks for: a whole one is as long as it is on the real line. */
internal enum class ManualDriveChallengeLength(
    /** The most calls it makes. */
    val most: Int,
) {
    SHORT(3), MEDIUM(6), WHOLE(Int.MAX_VALUE);

    fun text(language: AdvisorLanguage): String =
        if (this == WHOLE) language.pick("Whole trip", "全程", "全区間") else language.pick("$most stops", "$most 站", "${most}駅")
}

/** A trip that can be driven now: the rest of the one a train of the line is on. */
internal data class ManualDriveChallengeOffer(
    val train: Long,
    val trainName: String,
    val line: Long?,
    /** What its best result is kept under. */
    val trip: String,
    /** The station it starts from. */
    val origin: String,
    /** The calls it makes, in order, by name; two or more. */
    val stops: List<String>,
    val metres: Int,
    /** When its timetable has it at the last of them, game seconds. */
    val arrival: Long,
    /** How long that is from now, in seconds. */
    val seconds: Long,
    /** Whether the train is on its way already, and taken over running. */
    val isUnderWay: Boolean,
    /** Whether it is the train the player follows. */
    val isFollowed: Boolean,
    val best: ManualDriveChallengeRecords.Best?,
    /** What it is driven as. */
    val start: Start,
) {
    /** The trip's [calls] out of a timetable that [begins] then, and the run it is taken over on, or the game second it is to leave at. */
    class Start(val calls: List<RunChallengeSession.Call>, val begins: Long?, val leg: ManualDriveLeg?, val leavesAt: Long?) {
        /** Two readings of one game are the same trip. */
        override fun equals(other: Any?): Boolean = other is Start && calls == other.calls && begins == other.begins
        override fun hashCode(): Int = calls.hashCode()
    }

    /** "Alpha → Gamma". */
    val routeText: String get() = "$origin → ${stops.lastOrNull() ?: ""}"

    fun stopsText(language: AdvisorLanguage): String = language.pick("${stops.size} stops", "停 ${stops.size} 站", "${stops.size}駅")

    /** "16.4 km". */
    val distanceText: String get() = ManualDriveEngine.hudDistanceText(metres.toLong())

    /** "About 12 min". */
    fun durationText(language: AdvisorLanguage): String {
        val minutes = maxOf(1L, (seconds + 30) / 60)
        return language.pick("About $minutes min", "約 $minutes 分鐘", "約${minutes}分")
    }

    /** The time to keep. */
    fun targetText(language: AdvisorLanguage): String {
        val clock = StationMasterAdviceEngine.clockText(LineJourneyEngine.minuteOfDay(GameTime(arrival)))
        val seconds = DrivenRun.EXACT_LATENESS / 1_000
        return language.pick(
            "Due $clock; within $seconds s at every stop",
            "$clock 抵達終點，每站誤差 $seconds 秒內",
            "終点に${clock}着、各駅の誤差は${seconds}秒以内",
        )
    }

    fun bestText(language: AdvisorLanguage): String {
        val best = best ?: return language.pick("Not driven yet", "還沒開過", "まだ走っていません")
        return language.pick(
            "Best ${best.grade.rawValue}, ${best.score} points",
            "最佳 ${best.grade.rawValue}，${best.score} 分",
            "最高 ${best.grade.rawValue}、${best.score}点",
        )
    }

    fun startText(language: AdvisorLanguage): String =
        if (isUnderWay) language.pick("Running now: you take over at once", "行駛中，開始後立刻接手", "走行中：開始するとすぐに運転を引き継ぎます")
        else language.pick("At $origin, waiting to leave", "停在$origin，等候發車", "${origin}で発車待ち")

    companion object {
        /** A leg this short may leave too little of it to be taken over, which would miss its stop: a trip on offer ends before one. */
        const val SHORTEST_LEG: Int = ManualDriveLeg.SHORTEST_METRES.toInt() + 20

        /** The most other trains of the line offered. */
        const val MOST_OTHERS: Int = 5
    }
}

/** The trips that can be driven by hand in one game as a save has it (`GameWorld.manualDriveChallengeOffers`). */
internal class ManualDriveChallengeOffers(
    private val world: GameWorldEngine.GameWorld,
    /** The run a train is on, for taking it over; `null` for one standing at a stop. */
    private val legOf: (Train) -> ManualDriveLeg?,
) {
    private val legs = ChallengeLegs(world)
    private val now = world.clock.now.seconds
    private val runs = HashMap<Long, ManualDriveLeg?>()

    /** Those on the line of [followed]: its own first, then those of other trains that go elsewhere, the ones standing at a stop first. */
    fun of(followed: Long, length: ManualDriveChallengeLength, records: ManualDriveChallengeRecords): List<ManualDriveChallengeOffer> {
        val offers = ArrayList<ManualDriveChallengeOffer>()
        val trips = HashSet<String>()
        fun add(id: TrainID) {
            val offer = offer(id, followed, length, records) ?: return
            if (trips.add(offer.trip)) offers += offer
        }
        add(TrainID(followed))
        val line = GameWorldEngine.assignedLine(world, TrainID(followed)) ?: return offers
        val others = world.trains.filter { it.id.rawValue != followed && GameWorldEngine.assignedLine(world, it.id) == line }
        val (standing, running) = others.partition { it.execution is ServiceDwellExecution.WaitingAtStop }
        for (train in standing + running) {
            if (offers.count { !it.isFollowed } >= ManualDriveChallengeOffer.MOST_OTHERS) break
            add(train.id)
        }
        return offers
    }

    private fun offer(id: TrainID, followed: Long, length: ManualDriveChallengeLength, records: ManualDriveChallengeRecords): ManualDriveChallengeOffer? {
        val train = GameWorldEngine.train(world, id) ?: return null
        val execution = train.execution ?: return null
        val run = if (execution is ServiceDwellExecution.TravellingToStop) runs.getOrPut(id.rawValue) { legOf(train) } else null
        val takesOver = run?.takeOver(now, assists = false, protects = true) is ManualDriveLeg.TakeOver.Taken
        val trip = RunChallengeSession.of(train, takesOver, length.most) ?: return null
        val isUnderWay = trip.calls.first().let { execution == ServiceDwellExecution.TravellingToStop(it.stop, it.cycle) }
        // The call it left, or stands at.
        val count = train.timetable.size
        val from = train.timetable[if (isUnderWay) (execution.stop + count - 1) % count else execution.stop].station
        val line = GameWorldEngine.assignedLine(world, id)
        var metres = 0
        var last = from
        val calls = ArrayList<RunChallengeSession.Call>()
        for (call in trip.calls) {
            val startsRunning = calls.isEmpty() && isUnderWay
            val leg = if (startsRunning) Map3DFollowEngine.metresToStopAhead(world, id)?.toInt() ?: 0 else legs.metres(last, call.station, line, id)
            if (leg < if (startsRunning) 0 else ManualDriveChallengeOffer.SHORTEST_LEG) break
            metres += leg
            last = call.station
            calls += call
        }
        if (calls.size < 2) return null
        val origin = GameWorldEngine.station(world, from)?.name ?: return null
        val stops = calls.map { GameWorldEngine.station(world, it.station)?.name ?: return null }
        val end = calls.last()
        val arrival = train.timetable[end.stop].arrival.seconds + end.cycle * (train.timetablePeriod ?: 0L)
        val key = ManualDriveChallengeRecords.trip(ManualDriveChallengeRecords.mapKey(world), line?.let { GameWorldEngine.line(world, it) }?.name, stops)
        return ManualDriveChallengeOffer(
            train = id.rawValue, trainName = train.name, line = line?.rawValue, trip = key, origin = origin, stops = stops, metres = metres,
            arrival = arrival, seconds = maxOf(0L, arrival - now), isUnderWay = isUnderWay, isFollowed = id.rawValue == followed, best = records[key],
            start = ManualDriveChallengeOffer.Start(
                calls, train.timetable.first().arrival.seconds, leg = if (isUnderWay) run else null,
                leavesAt = if (run != null) null else train.timetable[execution.stop].departure.seconds + execution.cycle * (train.timetablePeriod ?: 0L),
            ),
        )
    }

    companion object {
        /** What of a save's world the trips are read from, and what its track is checked against; its city is left out. */
        private val SAVED = JsonOutline.of(
            "world" to JsonOutline.of(
                *listOf(
                    "bounds", "map", "geoAnchor", "clock", "economy", "stations", "trains", "lines", "network", "nextStationID", "nextTrainID",
                    "nextLineID", "trafficControl", "keepLeft", "flexDispatch", "blockSections", "curveSpeedLimits", "realisticOperation",
                    "realTransfers", "disruptions", "ground", "terrain", "playerMelodies", "nextPlayerMelodyID",
                ).map { it to JsonOutline.WHOLE }.toTypedArray(),
            ),
        )

        /**
         * The trips on the line of train [followed] in [save], for every length; GameCore drew that train at
         * ([sceneX], [sceneZ]) at that moment. None when the save does not read.
         */
        fun read(
            save: ByteArray, followed: Long, sceneX: Double, sceneZ: Double, records: ManualDriveChallengeRecords,
        ): Map<ManualDriveChallengeLength, List<ManualDriveChallengeOffer>> = try {
            val world = partOf(save)
            val scene = ManualDriveReading.sceneOf(world, followed, sceneX, sceneZ)
            val offers = ManualDriveChallengeOffers(world) { train -> scene?.let { ManualDriveReading.legOf(train, world, it) } }
            ManualDriveChallengeLength.entries.associateWith { offers.of(followed, it, records) }
        } catch (_: MultiRegionDecodingException) {
            emptyMap()
        } catch (_: ArithmeticException) {
            emptyMap()
        } catch (_: IllegalArgumentException) {
            // A world this app's own rules do not take: nothing to drive on it, and nothing lost.
            emptyMap()
        }

        /** The world in [save] without its city. */
        internal fun partOf(save: ByteArray): GameWorldEngine.GameWorld =
            GameWorldCodableEngine.decode((SAVED.read(save) as? JsonValue.Object)?.obj("world") ?: throw MultiRegionDecodingException("A save holds a world."))
    }
}

/** How far it is from one station to the next along each service's own way, worked out once for all the trips on offer. */
private class ChallengeLegs(private val world: GameWorldEngine.GameWorld) {
    private val known = HashMap<Pair<LineID, Int?>, Map<Pair<StationID, StationID>, Int>>()
    private val journeys by lazy { ChallengeJourneys(world) }

    fun metres(from: StationID, to: StationID, id: LineID?, train: TrainID): Int {
        val line = id?.let { GameWorldEngine.line(world, it) }
        if (line != null) {
            val pattern = line.patterns.indexOfFirst { train in it.trains }.takeIf { it >= 0 }
            val service = known.getOrPut(line.id to pattern) {
                val legs = HashMap<Pair<StationID, StationID>, Int>()
                for (leg in journeys.journey(line, pattern)?.legs.orEmpty()) {
                    val pair = line.stops[leg.from] to line.stops[leg.to]
                    val metres = (leg.path.distance / WorldCoordinate.UNITS_PER_METRE).toInt()
                    legs[pair] = metres
                    // A ring's journey is one way round only.
                    legs.putIfAbsent(pair.second to pair.first, metres)
                }
                legs
            }
            service[from to to]?.let { return it }
        }
        // No line, or none that calls so: as the crow flies.
        val a = GameWorldEngine.station(world, from)?.point ?: return 0
        val b = GameWorldEngine.station(world, to)?.point ?: return 0
        val dx = (b.x - a.x).toDouble()
        val dy = (b.y - a.y).toDouble()
        return (sqrt(dx * dx + dy * dy) / WorldCoordinate.UNITS_PER_METRE).toInt()
    }
}

/** `GameWorld.lineJourney(_:pattern:)` on a decoded world, with the route rules already ported. */
private class ChallengeJourneys(world: GameWorldEngine.GameWorld) : LineJourneyEngine.JourneyOps {
    private val ways = RealLineJoiningEngine.ways(world)
    private val routed = world.lines.associate { it.id.rawValue to it.toPreferenceSnapshot() }
    private val routing = ScheduledTrafficEngine.World(ways, routed.values.toList()).routing
    private val ops = ScheduledTrafficEngine.Routing(ways, ServicePathEngine.PathMemo())
    private val snapshot = LineJourneyEngine.WorldSnapshot(
        lines = world.lines.map(::snapshot), isTrafficControlEnabled = world.isTrafficControlEnabled, realisticOperation = world.realisticOperation,
    )

    fun journey(line: GameWorldEngine.ServiceLine, pattern: Int?): LineJourneyEngine.LineJourney? =
        LineJourneyEngine.lineJourney(snapshot, line.id.rawValue, pattern, this)

    private fun snapshot(line: GameWorldEngine.ServiceLine) = LineJourneyEngine.ServiceLineSnapshot(
        id = line.id.rawValue, stops = line.stops, isRing = line.isRing, isFreight = line.isFreight,
        performance = line.performance.toRollingStockPerformance(), dwellSeconds = line.dwellSeconds, routePreferences = line.routePreferences,
        trains = line.trains,
        patterns = line.patterns.map { LineJourneyEngine.PatternSnapshot(it.calls, it.routePreferences, trains = it.trains) },
        runs = line.runs,
    )

    override fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth> = routing.network.berths(of, length)

    override fun linePath(
        line: LineJourneyEngine.ServiceLineSnapshot, from: Int, to: Int, start: TrainPosition, length: Long,
        routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
    ): EmptyRunPlatPath? = LineRoutePreferenceEngine.linePath(routing, routed.getValue(line.id), from, to, start, length, routes, ops = ops)

    override fun matchedRoutes(
        journey: LineJourneyEngine.LineJourney, routes: List<LineRoutePreferenceEngine.LineRoutePreference>, start: LineRunsEngine.TrainPlacement,
    ): Int = LineRoutePreferenceEngine.matchedRoutes(routing, journey, routes, start, ops)

    override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement = ops.turnedRound(placement)

    override fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath): LineRunsEngine.TrainPlacement =
        ops.placementAfter(placement, path)

    override fun speedLimits(from: LineRunsEngine.TrainPlacement, along: EmptyRunPlatPath, below: Long): List<TrackSpeedLimit> {
        val start = from.position as? TrainPosition.OnEdge
        if (!ways.curveSpeedLimits || start == null) return emptyList()
        return ways.speeds.speedLimits(start.traversal, start.offset, along.traversals, along.distance, trailing = from.length, below = below)
    }
}

// endregion

// region On the way

/** What the card at the top shows of the trip being driven: whole figures, so it is told only when one of them changes. */
internal data class ManualDriveChallengeHud(
    /** The call driven to, or waited to leave for, counted from 1. */
    val number: Int,
    val count: Int,
    val station: String?,
    val isDriving: Boolean,
    /** Tenths of a metre to the stopping point: whole metres until the last ten, tens of metres over a kilometre; `null` while waiting. */
    val remainingTenths: Int?,
    /** Whole seconds until the timetable's arrival (negative: late), or until its departure while waiting; `null` when there is none. */
    val seconds: Int?,
    /** km/h. */
    val limit: Int?,
    val isOverspeed: Boolean,
    val zone: Zone,
    /** The stop made last. */
    val last: RunChallengeStop?,
    val lastStation: String?,
) {
    /** Where the head is against the stopping point. */
    enum class Zone {
        AWAY,

        /** Within [ZONE_METRES] of it, either side. */
        NEAR,

        /** Within [ManualDriveEngine.EXACT_METRES]. */
        EXACT,
    }

    /** "3/8". */
    val numberText: String get() = "$number/$count"

    /** "1,240 m", "8.4 m", "1.2 m past". */
    fun distanceText(language: AdvisorLanguage): String? {
        val tenths = remainingTenths ?: return null
        if (tenths < 0) {
            val past = ManualDriveEngine.metresText(-tenths)
            return language.pick("$past past", "超過 $past", "${past}超過")
        }
        return if (tenths < 100) ManualDriveEngine.metresText(tenths) else "${AdvisorText.grouped(tenths / 10)} m"
    }

    /** "Due in 1:05", "On time", "Late 0:12"; before the train leaves, "Leaves in 0:25" or "Waiting to leave". */
    fun timeText(language: AdvisorLanguage): String {
        val seconds = seconds ?: 0
        val clock = clock(abs(seconds))
        return when {
            !isDriving && seconds > 0 -> language.pick("Leaves in $clock", "$clock 後發車", "発車まで $clock")
            !isDriving -> language.pick("Waiting to leave", "等候發車", "発車待ち")
            seconds > 0 -> language.pick("Due in $clock", "$clock 後應到站", "到着まで $clock")
            !isLate -> language.pick("On time", "準點", "定刻")
            else -> language.pick("Late $clock", "晚 $clock", "遅れ $clock")
        }
    }

    /** Past what still counts as on time. */
    val isLate: Boolean get() = isDriving && (seconds ?: 0) < -DrivenRun.EXACT_LATENESS / 1_000

    fun limitText(language: AdvisorLanguage): String? = limit?.let { language.pick("Limit $it", "限速 $it", "制限 $it") }

    /** What stands in the limit's place at the stopping point. */
    fun zoneText(language: AdvisorLanguage): String? = when (zone) {
        Zone.AWAY -> null
        Zone.NEAR -> language.pick("Stopping zone ±${ZONE_METRES.toInt()} m", "停準區 ±${ZONE_METRES.toInt()} m", "停止範囲 ±${ZONE_METRES.toInt()} m")
        Zone.EXACT -> language.pick("On the mark", "正對停車點", "停止位置ぴったり")
    }

    /** The stop made last, while the next departure is waited for. */
    fun lastText(language: AdvisorLanguage): String? {
        val last = last
        if (isDriving || last == null || lastStation == null) return null
        return "$lastStation ${ManualDriveChallengeCard.Row(last, lastStation).resultText(language)}"
    }

    fun label(language: AdvisorLanguage): String {
        val stop = station?.let { language.pick("Stop $number of $count: $it", "第 $number 站，共 $count 站：$it", "${count}駅中${number}駅目：$it") }
        return listOfNotNull(stop, lastText(language), distanceText(language), timeText(language), limitText(language), zoneText(language))
            .joinToString(language.pick(", ", "，", "、"))
    }

    companion object {
        const val ZONE_METRES: Double = 5.0

        /**
         * Of [trip], whose calls are at [stations]. [leavesIn]: the game seconds until the timetable has the
         * train leave the stop it stands at; `null` for one that stands at none.
         */
        fun of(trip: RunChallengeSession, stations: List<String>, leavesIn: Long?): ManualDriveChallengeHud {
            val reading = trip.reading
            val drive = trip.drive
            val isDriving = trip.phase == RunChallengeSession.Phase.DRIVING && drive != null
            val waiting = ManualDriveChallengeHud(
                number = reading.number, count = reading.count, station = reading.next?.let { stations.getOrNull(trip.stops.size) },
                isDriving = false, remainingTenths = null, seconds = leavesIn?.toInt(), limit = null, isOverspeed = false, zone = Zone.AWAY,
                last = reading.last, lastStation = reading.last?.let { stations.getOrNull(trip.stops.size - 1) },
            )
            if (!isDriving) return waiting
            val remaining = drive.remaining
            val tenths = ManualDriveEngine.swiftRoundedToInt(remaining * 10)
            return waiting.copy(
                isDriving = true,
                remainingTenths = when {
                    abs(tenths) < 100 -> tenths
                    remaining < 1_000 -> ManualDriveEngine.swiftRoundedToInt(remaining) * 10
                    else -> ManualDriveEngine.swiftRoundedToInt(remaining / 10) * 100
                },
                seconds = ManualDriveEngine.swiftRoundedUpToInt(-drive.lateness),
                limit = drive.reading.limit,
                isOverspeed = drive.isOverspeed,
                zone = when {
                    abs(remaining) <= ManualDriveEngine.EXACT_METRES -> Zone.EXACT
                    abs(remaining) <= ZONE_METRES -> Zone.NEAR
                    else -> Zone.AWAY
                },
            )
        }

        fun clock(seconds: Int): String = "${seconds / 60}:" + (if (seconds % 60 < 10) "0" else "") + "${seconds % 60}"
    }
}

// endregion

// region The card at the end

/** What the card says of a trip driven, stop by stop. */
internal data class ManualDriveChallengeCard(
    val line: Long?,
    val route: String,
    val score: Int,
    val grade: Grade?,
    val planned: Int,
    val rows: List<Row>,
    val end: RunChallengeSession.End,
    val limits: List<RunChallengeScorecard.Limit>,
    /** Whether it beat the best kept of the trip. */
    val isBest: Boolean,
) {
    data class Row(val stop: RunChallengeStop, val station: String) {
        /** What the seconds over a limit took off. */
        val overspeedLoss: Int
            get() {
                val run = stop.run
                if (run == null || stop.isMissed) return 0
                return minOf((run.overspeed * DrivenRun.OVERSPEED_MARKS_PER_SECOND + 500) / 1_000, DrivenRun.HANDLING_MARKS).toInt()
            }

        /** What braking hard did, and the emergency brake. */
        val brakeLoss: Int
            get() = if (stop.isMissed) 0
            else (DrivenRun.HANDLING_MARKS - stop.marks.handling).toInt() - overspeedLoss + stop.events.hardBrakes * RunChallengeStop.HARD_BRAKE_COST
        val protectionLoss: Int get() = if (stop.isMissed) 0 else stop.events.protections * RunChallengeStop.PROTECTION_COST
        val slipLoss: Int get() = if (stop.isMissed) 0 else (stop.events.spins + stop.events.slides) * RunChallengeStop.SLIP_COST

        /** "0.32 m short". */
        fun placeText(language: AdvisorLanguage): String {
            val centimetres = stop.offsetCentimetres ?: return language.pick("Missed", "沒停到", "停車できず")
            val metres = metresText(abs(centimetres))
            return when {
                centimetres == 0 -> metres
                centimetres < 0 -> language.pick("$metres short", "未到 $metres", "${metres}手前")
                else -> language.pick("$metres past", "超過 $metres", "${metres}超過")
            }
        }

        /** "On time", or by how much not. */
        fun timeText(language: AdvisorLanguage): String? = stop.latenessSeconds?.let {
            ManualDriveEngine.hudLatenessText(if (stop.punctuality == RunChallengeStop.Punctuality.ON_TIME) 0L else it.toLong(), language)
        }

        /** "0.32 m short · On time · 96 points". */
        fun resultText(language: AdvisorLanguage): String =
            listOfNotNull(placeText(language), timeText(language), ManualDriveEngine.marksText(stop.score, language)).joinToString(" · ")

        /** What was taken off, and for what; `null` for nothing. */
        fun lossText(language: AdvisorLanguage): String? =
            Loss.entries.filter { it.of(this) > 0 }.map { "${it.text(language)} −${it.of(this)}" }.takeIf { it.isNotEmpty() }?.joinToString(" · ")
    }

    /** What marks are taken off for. */
    enum class Loss {
        OVERSPEED, BRAKE, PROTECTION, SLIP;

        fun of(row: Row): Int = when (this) {
            OVERSPEED -> row.overspeedLoss
            BRAKE -> row.brakeLoss
            PROTECTION -> row.protectionLoss
            SLIP -> row.slipLoss
        }

        fun text(language: AdvisorLanguage): String = when (this) {
            OVERSPEED -> language.pick("Over the limit", "超速", "速度超過")
            BRAKE -> language.pick("Hard braking", "急煞", "急ブレーキ")
            PROTECTION -> language.pick("ATS-P braked", "ATS-P 煞車", "ATS-Pが作動")
            SLIP -> language.pick("Wheels slipped", "空轉滑走", "空転・滑走")
        }
    }

    fun loss(loss: Loss): Int = rows.sumOf(loss::of)

    fun title(language: AdvisorLanguage): String = when (end) {
        RunChallengeSession.End.COMPLETED -> language.pick("Trip Report", "運轉成績單", "運転成績表")
        RunChallengeSession.End.ABANDONED -> language.pick("Challenge Given Up", "挑戰已放棄", "チャレンジを中止")
        RunChallengeSession.End.HANDED_BACK -> language.pick("The Train Was Taken Back", "列車已由班表接回", "列車はダイヤどおりの運転に戻りました")
    }

    /** "On time at 7 of 8 stops (87%)". */
    fun punctualityText(language: AdvisorLanguage): String {
        val made = rows.count { it.stop.punctuality == RunChallengeStop.Punctuality.ON_TIME }
        val count = rows.size
        val percent = if (count == 0) 0 else made * 100 / count
        return language.pick("On time at $made of $count stops ($percent%)", "準點 $made/$count 站（$percent%）", "定時 $made/${count}駅（$percent%）")
    }

    /** How far off the stops made were, on average. */
    fun accuracyText(language: AdvisorLanguage): String? {
        val offsets = rows.mapNotNull { it.stop.offsetCentimetres }.map(::abs)
        if (offsets.isEmpty()) return null
        val metres = metresText((offsets.sum() + offsets.size / 2) / offsets.size)
        return language.pick("$metres off the mark on average", "平均差 $metres", "停止位置とのずれ 平均$metres")
    }

    /** Why it is no better, and how it ended. */
    fun notes(language: AdvisorLanguage): List<String> {
        if (end != RunChallengeSession.End.COMPLETED) {
            return listOf(
                language.pick(
                    "${rows.size} of $planned stops driven, so no grade.", "開了 ${rows.size}/$planned 站，沒有評級。",
                    "${planned}駅中${rows.size}駅まで運転、評価なし。",
                ),
            )
        }
        val notes = limits.map { limit ->
            when (limit) {
                RunChallengeScorecard.Limit.MISSED_STOP ->
                    language.pick("A stop was missed: no better than C.", "有站沒停到，最高 C。", "停車できなかった駅があるため、最高でC。")
                RunChallengeScorecard.Limit.PROTECTION ->
                    language.pick("ATS-P took the brake: no better than A.", "ATS-P 介入過，最高 A。", "ATS-Pのブレーキが動作したため、最高でA。")
                RunChallengeScorecard.Limit.UNPROTECTED ->
                    language.pick("Driven without ATS-P: no better than A.", "有一段沒開 ATS-P，最高 A。", "ATS-Pなしで走った区間があるため、最高でA。")
            }
        }
        return if (rows.any { it.stop.run?.assisted == true }) notes + assistNote(language) else notes
    }

    companion object {
        /** [card] of a trip on [line] along [route], whose calls are at [stations]. */
        fun of(card: RunChallengeScorecard, trip: ManualDriveChallengeUIState.Trip, end: RunChallengeSession.End, isBest: Boolean) = ManualDriveChallengeCard(
            line = trip.line, route = trip.route, score = card.score, grade = card.grade, planned = card.planned,
            rows = card.stops.mapIndexed { index, stop -> Row(stop, trip.stations.getOrElse(index) { "" }) },
            end = end, limits = card.limits, isBest = isBest,
        )

        private fun metresText(centimetres: Int): String = "${centimetres / 100}." + (if (centimetres % 100 < 10) "0" else "") + "${centimetres % 100} m"

        /** What the stopping assist costs, said before the trip and after it. */
        fun assistNote(language: AdvisorLanguage): String {
            val marks = DrivenRun.ASSISTED_BONUS_MARKS
            return language.pick(
                "A stop made with the stopping assist earns $marks points at most.", "用停車輔助停的站最多 $marks 分。",
                "停車アシストを使った駅は最高${marks}点です。",
            )
        }
    }
}

// endregion

// region From one screen to the next

/**
 * Where the player is in a trip challenge: choosing a trip, driving it, or reading its card. It
 * changes only between them; the figures on the way are [ManualDriveChallengeHud]'s.
 */
internal data class ManualDriveChallengeUIState(
    val stage: Stage,
    val length: ManualDriveChallengeLength = ManualDriveChallengeLength.SHORT,
    /** Whether the player is asked if the trip is to be given up. */
    val asksToGiveUp: Boolean = false,
    /** Whether the card is up: a trip driven to its end shows the train at its stop first. */
    val showsCard: Boolean = false,
    /** The speed the game ran at before it was paused for a sheet, to run on at after it; `null` when it was not. */
    val pausedFrom: Speed? = null,
    val trip: Trip? = null,
    /** Android's own: the trips on offer are being read out of the game, which iOS has at hand. */
    val isReading: Boolean = false,
) {
    /** The trip being driven, and the stations it calls at. */
    data class Trip(val key: String, val line: Long?, val route: String, val stations: List<String>)

    sealed interface Stage {
        /** The trips of every length: the one asked for is [ManualDriveChallengeUIState.offers]. */
        data class Choosing(val offers: Map<ManualDriveChallengeLength, List<ManualDriveChallengeOffer>>) : Stage
        data object Running : Stage
        data class Finished(val card: ManualDriveChallengeCard) : Stage
    }

    /** A sheet over the 3D map. */
    enum class Sheet { TRIPS, CARD }

    val isRunning: Boolean get() = stage == Stage.Running

    val card: ManualDriveChallengeCard? get() = (stage as? Stage.Finished)?.card

    val offers: List<ManualDriveChallengeOffer> get() = (stage as? Stage.Choosing)?.offers?.get(length).orEmpty()

    val sheet: Sheet?
        get() = when (stage) {
            is Stage.Choosing -> Sheet.TRIPS
            Stage.Running -> null
            is Stage.Finished -> if (showsCard) Sheet.CARD else null
        }

    companion object {
        /** How long the train is looked at before the card comes up, in seconds. */
        const val LOOK_SECONDS: Double = 2.5

        fun title(language: AdvisorLanguage): String = language.pick("Trip Challenge", "連跑挑戰", "連続運転チャレンジ")

        fun hint(language: AdvisorLanguage): String = language.pick(
            "Drive several stops in a row and get a grade for the whole trip.", "連續開好幾站，整趟給一個評級。",
            "何駅も続けて運転し、全体の評価を受けます。",
        )

        fun emptyTitle(language: AdvisorLanguage): String = language.pick("No Trip Right Now", "現在沒有班次可以挑戰", "今は走れる運用がありません")

        fun emptyText(language: AdvisorLanguage): String = language.pick(
            "This line's trains have fewer than two stops left. Try again once one has turned round.",
            "這條路線的列車剩不到兩站，等列車折返後再來。",
            "この路線の列車は残りの停車駅が2駅未満です。折り返してからもう一度お試しください。",
        )
    }
}

/** The words of the challenge's screens (`ManualDriveChallengeViews.swift`). */
internal object ManualDriveChallengeWords {
    fun cancel(language: AdvisorLanguage): String = language.pick("Cancel", "取消", "キャンセル")
    fun length(language: AdvisorLanguage): String = language.pick("Length", "長度", "長さ")
    fun briefing(language: AdvisorLanguage): String = language.pick("Trip Briefing", "行前簡報", "乗務前の確認")
    fun train(language: AdvisorLanguage): String = language.pick("Train", "列車", "列車")
    fun start(language: AdvisorLanguage): String = language.pick("Start", "起點", "開始")
    fun stops(language: AdvisorLanguage): String = language.pick("Stops", "停靠", "停車駅")
    fun distance(language: AdvisorLanguage): String = language.pick("Distance", "距離", "距離")
    fun goal(language: AdvisorLanguage): String = language.pick("Punctuality goal", "準點目標", "定時の目標")
    fun best(language: AdvisorLanguage): String = language.pick("Your best", "歷史最佳", "自己ベスト")
    fun startChallenge(language: AdvisorLanguage): String = language.pick("Start the Challenge", "開始挑戰", "チャレンジ開始")
    fun seeReport(language: AdvisorLanguage): String = language.pick("See the Trip Report", "看成績單", "成績表を見る")
    fun wholeTrip(language: AdvisorLanguage): String = language.pick("Whole Trip", "整趟", "全体")
    fun stopByStop(language: AdvisorLanguage): String = language.pick("Stop by Stop", "逐站", "駅ごと")
    fun isBest(language: AdvisorLanguage): String = language.pick("Your best on this trip", "這趟的個人最佳", "この運用の自己ベスト")
    fun grade(grade: Grade, language: AdvisorLanguage): String = language.pick("Grade ${grade.rawValue}", "評級 ${grade.rawValue}", "評価 ${grade.rawValue}")
    fun leaveCard(language: AdvisorLanguage): String = language.pick("Back to Free Driving", "返回自由駕駛", "自由運転に戻る")
    fun again(language: AdvisorLanguage): String = language.pick("Drive Another Trip", "再跑一趟", "もう一度走る")
    fun againHint(language: AdvisorLanguage): String = language.pick("Starts this train's next trip.", "從這列車的下一趟開始。", "この列車の次の運用から始めます。")
    fun giveUpTitle(language: AdvisorLanguage): String = language.pick("Give up this challenge?", "要放棄這趟挑戰嗎？", "このチャレンジをやめますか？")
    fun giveUpText(language: AdvisorLanguage): String = language.pick(
        "There is no grade, but you keep the train and can drive on.", "這趟不會有評級，列車還在你手上，可以繼續開。",
        "評価はつきませんが、列車はそのまま運転を続けられます。",
    )
    fun keep(language: AdvisorLanguage): String = language.pick("Keep Driving", "繼續挑戰", "運転を続ける")
    fun giveUp(language: AdvisorLanguage): String = language.pick("Give Up the Challenge", "放棄挑戰", "チャレンジをやめる")
}

// endregion
