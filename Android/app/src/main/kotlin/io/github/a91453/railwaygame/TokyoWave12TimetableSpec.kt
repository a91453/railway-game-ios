package io.github.a91453.railwaygame

import java.math.BigDecimal

/*
 * Decision 2125: the Android 1:1 port of iOS decision 1484
 * (`Sources/GamePresentation/TokyoWave12TimetableSpec.swift`,
 * TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC): how Tokyo's Wave 1 and Wave 2 lines
 * run, as data: each line's service patterns at the peak, in the standard
 * daytime hour and late at night, their headways, turnarounds and the trains
 * each needs in service; the Yamanote Line both ways round with its two
 * directions staggered; the Keikyu Airport Line's through trains and the
 * airport's busy hours; and the Tokaido Shinkansen at Tokyo and Shinagawa, its
 * turnaround and the walk to every other line there, joined to
 * `portal-tokaido-east`.
 *
 * Planning values, not an official timetable: the peak and daytime headways are
 * decision 1425's `service`, everything else is the game's own planning figure,
 * and every official figure nobody has checked yet is in
 * [TokyoWave12TimetableSpec.PENDING]. Data and checks only: nothing here runs a
 * train, sells a line, changes a save or GameCore.
 *
 * Whole numbers only: Swift writes a line's headway as `Double` minutes (2.5);
 * here it is in thousandths of a minute (2_500), so that no headway is ever
 * compared or multiplied in floating point.
 *
 * What the checks read of decision 1478's wiring (`TokyoWave12WiringSpec.swift`)
 * and GameCore's `ServicePeriod` and `PortalHeadway` is copied below under
 * `TokyoWave12Timetable…` names, which leaves the plain names to a later port
 * of those files. The portals are [ShinkansenCorridorBorderPortalCatalog].
 *
 * Change iOS first: `ShinkansenCorridorAndTokyoTimetableSpecTest` holds every
 * table to `tools/tokyo-map/tokyo_wave12_timetable_spec.json`, the Swift source
 * and the wiring.
 */

// Parts of the day

/** GameCore's `ServicePeriod`: a part of the day a line's service is counted in. */
internal enum class TokyoWave12TimetableServicePeriod(val rawValue: String) {
    MORNING_PEAK("morningPeak"),
    OFF_PEAK("offPeak"),
    EVENING_PEAK("eveningPeak"),
    LATE_NIGHT("lateNight"),
}

/**
 * GameCore's `RegionStatisticalSnapshot.PortalHeadway`: seconds between the
 * trains through a portal each way in one part of the day, 0 when none runs.
 */
internal data class TokyoWave12TimetablePortalHeadway(
    val period: TokyoWave12TimetableServicePeriod,
    val outboundHeadwaySeconds: Long,
    val inboundHeadwaySeconds: Long,
) {
    companion object {
        /** The headways, or `null` when one is below zero. */
        fun orNull(
            period: TokyoWave12TimetableServicePeriod,
            outboundHeadwaySeconds: Long,
            inboundHeadwaySeconds: Long,
        ): TokyoWave12TimetablePortalHeadway? =
            if (outboundHeadwaySeconds >= 0 && inboundHeadwaySeconds >= 0) {
                TokyoWave12TimetablePortalHeadway(period, outboundHeadwaySeconds, inboundHeadwaySeconds)
            } else {
                null
            }
    }
}

/** The three parts of the day the timetable is written for. */
internal enum class TokyoWave12TimetablePeriod(
    val rawValue: String,
    /** The parts of GameCore's day it stands for. */
    val servicePeriods: List<TokyoWave12TimetableServicePeriod>,
) {
    PEAK("peak", listOf(TokyoWave12TimetableServicePeriod.MORNING_PEAK, TokyoWave12TimetableServicePeriod.EVENING_PEAK)),

    /** The standard daytime hour. */
    OFFPEAK("offpeak", listOf(TokyoWave12TimetableServicePeriod.OFF_PEAK)),
    LATE_NIGHT("lateNight", listOf(TokyoWave12TimetableServicePeriod.LATE_NIGHT)),
    ;

    companion object {
        fun fromRaw(raw: String): TokyoWave12TimetablePeriod? = entries.firstOrNull { it.rawValue == raw }

        /** The part of the timetable's day a part of GameCore's falls in. */
        fun of(period: TokyoWave12TimetableServicePeriod): TokyoWave12TimetablePeriod = when (period) {
            TokyoWave12TimetableServicePeriod.MORNING_PEAK, TokyoWave12TimetableServicePeriod.EVENING_PEAK -> PEAK
            TokyoWave12TimetableServicePeriod.OFF_PEAK -> OFFPEAK
            TokyoWave12TimetableServicePeriod.LATE_NIGHT -> LATE_NIGHT
        }
    }
}

/**
 * A line's headway in each part of the day, in thousandths of a minute: decision
 * 1425's 2.5 minutes is 2,500.
 */
internal data class TokyoWave12LineHeadways(
    val peak: Int,
    val offpeak: Int,
    val lateNight: Int,
) {
    operator fun get(period: TokyoWave12TimetablePeriod): Int = when (period) {
        TokyoWave12TimetablePeriod.PEAK -> peak
        TokyoWave12TimetablePeriod.OFFPEAK -> offpeak
        TokyoWave12TimetablePeriod.LATE_NIGHT -> lateNight
    }
}

/** Whole seconds in each part of the day. */
internal data class TokyoWave12PeriodSeconds(
    val peak: Int,
    val offpeak: Int,
    val lateNight: Int,
) {
    operator fun get(period: TokyoWave12TimetablePeriod): Int = when (period) {
        TokyoWave12TimetablePeriod.PEAK -> peak
        TokyoWave12TimetablePeriod.OFFPEAK -> offpeak
        TokyoWave12TimetablePeriod.LATE_NIGHT -> lateNight
    }
}

// Service patterns

/**
 * The Yamanote Line's two ways round. The station numbers run counter-clockwise
 * (Tokyo JY01, Kanda JY02, north to Ueno).
 */
internal enum class TokyoWave12LoopDirection(val rawValue: String) {
    /** 外回り: Tokyo, Shinagawa, Shibuya, Shinjuku, Ikebukuro, Ueno. */
    CLOCKWISE("clockwise"),

    /** 内回り: Tokyo, Ueno, Ikebukuro, Shinjuku, Shibuya, Shinagawa. */
    COUNTER_CLOCKWISE("counterClockwise"),
    ;

    companion object {
        fun fromRaw(raw: String): TokyoWave12LoopDirection? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What a service pattern is. */
internal enum class TokyoWave12PatternKind(val rawValue: String) {
    /** Stops at every station of its route. */
    LOCAL("local"),

    /** Stops at some: both ends and a strict subset between. */
    EXPRESS("express"),

    /**
     * A short line of its own (the Marunouchi Line's Honancho branch), every
     * station, outside the line's trunk frequency.
     */
    SHUTTLE("shuttle"),

    /** Runs through onto the Airport Line from the main line, stopping at some stations. */
    AIRPORT_THROUGH("airportThrough"),
    ;

    /** Whether it must stop at every station of its route. */
    val stopsEverywhere: Boolean get() = this == LOCAL || this == SHUTTLE

    companion object {
        fun fromRaw(raw: String): TokyoWave12PatternKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * Part of a route: the stations of one line of the wiring from [from] to [to],
 * in the wiring's order.
 */
internal data class TokyoWave12RouteSegment(
    val lineID: String,
    val from: String,
    val to: String,
)

/** A pattern's trains in one part of the day. */
internal data class TokyoWave12PeriodService(
    val headwaySeconds: Int,
    /** The trains it needs in service at once: [TokyoWave12TimetableSpec.requiredActiveConsists]. */
    val activeConsists: Int,
)

/** One service pattern of a line: where it runs, where it stops, and how often. */
internal data class TokyoWave12ServicePattern(
    /** `<line>|<pattern>`. */
    val id: String,
    val lineID: String,
    val jaName: String,
    val kind: TokyoWave12PatternKind,
    /** The Yamanote Line's way round; `null` on a line with two ends. */
    val direction: TokyoWave12LoopDirection?,
    /** Whether its trains count toward the line's own headway. */
    val trunk: Boolean,
    /**
     * Its route, one segment a line; empty on the loop, whose route is the
     * loop's order ([TokyoWave12LoopRule]).
     */
    val segments: List<TokyoWave12RouteSegment>,
    /** Station codes in the order it calls at them. */
    val stops: List<String>,
    /** Where the line's locals wait for it to pass. */
    val overtakeAt: List<String>,
    /** Minutes from one end to the other; round the whole loop on the Yamanote Line. */
    val planningRunMinutes: Int,
    /** The shortest stand at each end before it runs back; `null` on the loop, which has no end. */
    val minTurnaroundSeconds: Int?,
    val peak: TokyoWave12PeriodService?,
    val offpeak: TokyoWave12PeriodService?,
    val lateNight: TokyoWave12PeriodService?,
) {
    /** Its trains in [period], `null` when it does not run then. */
    fun service(period: TokyoWave12TimetablePeriod): TokyoWave12PeriodService? = when (period) {
        TokyoWave12TimetablePeriod.PEAK -> peak
        TokyoWave12TimetablePeriod.OFFPEAK -> offpeak
        TokyoWave12TimetablePeriod.LATE_NIGHT -> lateNight
    }

    /**
     * Minutes a train takes to come back where it started, stands at the ends
     * left out: there and back, or once round the loop.
     */
    val roundTripMinutes: Int
        get() = if (direction == null) Math.multiplyExact(2, planningRunMinutes) else planningRunMinutes

    /** Its trains an hour in [period] (each way), 0 when it does not run. */
    fun trainsPerHour(period: TokyoWave12TimetablePeriod): Int {
        val headway = service(period)?.headwaySeconds ?: return 0
        return if (headway > 0) TokyoWave12TimetableSpec.SECONDS_PER_HOUR / headway else 0
    }
}

/** One line's timetable. */
internal data class TokyoWave12LineTimetable(
    val lineID: String,
    /** [TokyoWave12TimetableTopology]'s raw value. */
    val topology: String,
    /**
     * Decision 1425's peak and daytime headways, and a late-night one, in
     * thousandths of a minute (the JSON's `headwayMinutes`).
     */
    val headwayMilliMinutes: TokyoWave12LineHeadways,
    val patterns: List<TokyoWave12ServicePattern>,
)

// The Yamanote Line

/** Where the Yamanote Line's trains go into and come out of service. */
internal data class TokyoWave12DepotNode(
    val code: String,
    val jaName: String,
    /** `depot` or `stabling`. */
    val role: String,
    /** Its siding tracks; `null` until the Tokyo map pack lays them. */
    val sidingTracks: Int?,
)

/** The Yamanote Line both ways round. */
internal data class TokyoWave12LoopRule(
    val lineID: String,
    /** Where both ways are timed from. */
    val referenceStation: String,
    val circuitMinutes: Int,
    val clockwiseJaName: String,
    val counterClockwiseJaName: String,
    /** From the reference station round to it again. */
    val clockwiseOrder: List<String>,
    val counterClockwiseOrder: List<String>,
    /**
     * How long after a clockwise train a counter-clockwise one leaves the
     * reference station: half a headway.
     */
    val counterClockwiseOffsetSeconds: TokyoWave12PeriodSeconds,
    val depotNodes: List<TokyoWave12DepotNode>,
) {
    fun order(direction: TokyoWave12LoopDirection): List<String> =
        if (direction == TokyoWave12LoopDirection.CLOCKWISE) clockwiseOrder else counterClockwiseOrder

    fun jaName(direction: TokyoWave12LoopDirection): String =
        if (direction == TokyoWave12LoopDirection.CLOCKWISE) clockwiseJaName else counterClockwiseJaName
}

// Haneda

internal enum class TokyoWave12AirportDirection(val rawValue: String) {
    TO_AIRPORT("toAirport"),
    FROM_AIRPORT("fromAirport"),
    ;

    companion object {
        fun fromRaw(raw: String): TokyoWave12AirportDirection? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** A part of the day the airport's trains are busiest one way. */
internal data class TokyoWave12AirportWindow(
    val id: String,
    val direction: TokyoWave12AirportDirection,
    val period: TokyoWave12TimetablePeriod,
    /** Minutes after midnight, [fromMinute] included, [toMinute] not. */
    val fromMinute: Int,
    val toMinute: Int,
    /** Trains an hour that must call at Terminal 1 and 2. */
    val minTrainsPerHour: Int,
)

/** The Airport Line's trains to Haneda. */
internal data class TokyoWave12AirportRule(
    val airportKey: String,
    val hub: String,
    val lineID: String,
    /** The main-line station the Airport Line leaves. */
    val junction: String,
    /** Terminal 3, then Terminal 1 and 2. */
    val terminals: List<String>,
    /** The interchange where the through trains come onto Keikyu. */
    val throughFromHub: String,
    val throughPatterns: List<String>,
    val peakWindows: List<TokyoWave12AirportWindow>,
)

// The Tokaido Shinkansen

internal enum class TokyoWave12ShinkansenRole(val rawValue: String) {
    /** Trains start and end here. */
    TERMINAL("terminal"),

    /** Trains call and run on. */
    THROUGH("through"),
    ;

    companion object {
        fun fromRaw(raw: String): TokyoWave12ShinkansenRole? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The Shinkansen at one interchange. */
internal data class TokyoWave12ShinkansenHub(
    val hub: String,
    val jaName: String,
    val role: TokyoWave12ShinkansenRole,
    /** The shortest stand of a train that runs back from here, cleaning included. */
    val minTurnaroundSeconds: Int,
    /** The shortest call of a train running through; `null` at the terminal. */
    val minDwellSeconds: Int?,
)

/** The Tokaido Shinkansen inside the Tokyo region and its way west. */
internal data class TokyoWave12ShinkansenLink(
    /** The [ShinkansenCorridorBorderPortal.systemIDs] name. */
    val system: String,
    /** [ShinkansenCorridorBorderPortal.id]. */
    val portal: String,
    val region: Map3DCorridorRegion,
    /** The region a westbound train goes on into. */
    val westboundRegion: Map3DCorridorRegion,
    /** The interchanges a westbound train calls at, in order. */
    val westboundCalls: List<String>,
    val tokyoToShinagawaMinutes: Int,
    /** The cleaning turnaround every Shinkansen stand is at least. */
    val cleaningTurnaroundSeconds: Int,
    val hubs: List<TokyoWave12ShinkansenHub>,
    /** Seconds between westbound trains through the portal (and eastbound). */
    val portalHeadwaySeconds: TokyoWave12PeriodSeconds,
)

// Transfers and pending

/** The walk between two lines at one interchange, the same both ways. */
internal data class TokyoWave12TransferWalk(
    val hub: String,
    /** Two line IDs, or the Shinkansen's system name. */
    val lines: List<String>,
    val seconds: Int,
)

/** Something the timetable does not settle yet. */
internal data class TokyoWave12TimetablePending(
    val scope: String,
    val field: String,
    val resolveWhen: String,
)

/** The whole contract, as the JSON holds it. */
internal data class TokyoWave12TimetableDocument(
    val version: Int,
    val decision: Int,
    val task: String,
    val basis: String,
    val lines: List<TokyoWave12LineTimetable>,
    val loop: TokyoWave12LoopRule,
    val airport: TokyoWave12AirportRule,
    val shinkansen: TokyoWave12ShinkansenLink,
    val transfers: List<TokyoWave12TransferWalk>,
    val pendingItems: List<TokyoWave12TimetablePending>,
) {
    /**
     * The contract's JSON, key for key as
     * `tools/tokyo-map/tokyo_wave12_timetable_spec.json` writes it: a line
     * with two ends has no `direction`, any other absent value is `null`.
     */
    fun encodeToJson(): String = StyleJson.write(
        linkedMapOf(
            "version" to version,
            "decision" to decision,
            "task" to task,
            "basis" to basis,
            "lines" to lines.map { line ->
                linkedMapOf(
                    "lineID" to line.lineID,
                    "topology" to line.topology,
                    "headwayMinutes" to linkedMapOf(
                        "peak" to minutes(line.headwayMilliMinutes.peak),
                        "offpeak" to minutes(line.headwayMilliMinutes.offpeak),
                        "lateNight" to minutes(line.headwayMilliMinutes.lateNight),
                    ),
                    "patterns" to line.patterns.map(::patternMap),
                )
            },
            "loop" to linkedMapOf(
                "lineID" to loop.lineID,
                "referenceStation" to loop.referenceStation,
                "circuitMinutes" to loop.circuitMinutes,
                "clockwiseJaName" to loop.clockwiseJaName,
                "counterClockwiseJaName" to loop.counterClockwiseJaName,
                "clockwiseOrder" to loop.clockwiseOrder,
                "counterClockwiseOrder" to loop.counterClockwiseOrder,
                "counterClockwiseOffsetSeconds" to secondsMap(loop.counterClockwiseOffsetSeconds),
                "depotNodes" to loop.depotNodes.map {
                    linkedMapOf(
                        "code" to it.code,
                        "jaName" to it.jaName,
                        "role" to it.role,
                        "sidingTracks" to it.sidingTracks,
                    )
                },
            ),
            "airport" to linkedMapOf(
                "airportKey" to airport.airportKey,
                "hub" to airport.hub,
                "lineID" to airport.lineID,
                "junction" to airport.junction,
                "terminals" to airport.terminals,
                "throughFromHub" to airport.throughFromHub,
                "throughPatterns" to airport.throughPatterns,
                "peakWindows" to airport.peakWindows.map {
                    linkedMapOf(
                        "id" to it.id,
                        "direction" to it.direction.rawValue,
                        "period" to it.period.rawValue,
                        "fromMinute" to it.fromMinute,
                        "toMinute" to it.toMinute,
                        "minTrainsPerHour" to it.minTrainsPerHour,
                    )
                },
            ),
            "shinkansen" to linkedMapOf(
                "system" to shinkansen.system,
                "portal" to shinkansen.portal,
                "region" to shinkansen.region.rawValue,
                "westboundRegion" to shinkansen.westboundRegion.rawValue,
                "westboundCalls" to shinkansen.westboundCalls,
                "tokyoToShinagawaMinutes" to shinkansen.tokyoToShinagawaMinutes,
                "cleaningTurnaroundSeconds" to shinkansen.cleaningTurnaroundSeconds,
                "hubs" to shinkansen.hubs.map {
                    linkedMapOf(
                        "hub" to it.hub,
                        "jaName" to it.jaName,
                        "role" to it.role.rawValue,
                        "minTurnaroundSeconds" to it.minTurnaroundSeconds,
                        "minDwellSeconds" to it.minDwellSeconds,
                    )
                },
                "portalHeadwaySeconds" to secondsMap(shinkansen.portalHeadwaySeconds),
            ),
            "transfers" to transfers.map {
                linkedMapOf("hub" to it.hub, "lines" to it.lines, "seconds" to it.seconds)
            },
            "pendingItems" to pendingItems.map {
                linkedMapOf("scope" to it.scope, "field" to it.field, "resolveWhen" to it.resolveWhen)
            },
        ),
    )

    companion object {
        /**
         * Reads the contract's JSON. Throws [IllegalArgumentException] for a
         * missing field, an unknown name, or a headway finer than a thousandth
         * of a minute.
         */
        fun decodeFromJson(json: String): TokyoWave12TimetableDocument {
            val root = timetableObj(StyleJson.parse(json), "TokyoWave12TimetableDocument")
            return TokyoWave12TimetableDocument(
                version = timetableInt(root, "version"),
                decision = timetableInt(root, "decision"),
                task = timetableStr(root, "task"),
                basis = timetableStr(root, "basis"),
                lines = timetableObjs(root, "lines").map { line ->
                    val headways = timetableObj(line["headwayMinutes"], "headwayMinutes")
                    TokyoWave12LineTimetable(
                        lineID = timetableStr(line, "lineID"),
                        topology = timetableStr(line, "topology"),
                        headwayMilliMinutes = TokyoWave12LineHeadways(
                            peak = timetableMilli(headways, "peak"),
                            offpeak = timetableMilli(headways, "offpeak"),
                            lateNight = timetableMilli(headways, "lateNight"),
                        ),
                        patterns = timetableObjs(line, "patterns").map(::decodePattern),
                    )
                },
                loop = decodeLoop(timetableObj(root["loop"], "loop")),
                airport = decodeAirport(timetableObj(root["airport"], "airport")),
                shinkansen = decodeShinkansen(timetableObj(root["shinkansen"], "shinkansen")),
                transfers = timetableObjs(root, "transfers").map {
                    TokyoWave12TransferWalk(timetableStr(it, "hub"), timetableStrs(it, "lines"), timetableInt(it, "seconds"))
                },
                pendingItems = timetableObjs(root, "pendingItems").map {
                    TokyoWave12TimetablePending(
                        scope = timetableStr(it, "scope"),
                        field = timetableStr(it, "field"),
                        resolveWhen = timetableStr(it, "resolveWhen"),
                    )
                },
            )
        }

        /** Thousandths of a minute as the JSON's minutes: 2,500 is `2.5`, 5,000 is `5`. */
        private fun minutes(milliMinutes: Int): StyleJsonNumber =
            StyleJsonNumber(BigDecimal.valueOf(milliMinutes.toLong(), 3).stripTrailingZeros().toPlainString())

        private fun secondsMap(seconds: TokyoWave12PeriodSeconds): Map<String, Any?> = linkedMapOf(
            "peak" to seconds.peak,
            "offpeak" to seconds.offpeak,
            "lateNight" to seconds.lateNight,
        )

        private fun serviceMap(service: TokyoWave12PeriodService?): Map<String, Any?>? = service?.let {
            linkedMapOf("headwaySeconds" to it.headwaySeconds, "activeConsists" to it.activeConsists)
        }

        private fun patternMap(pattern: TokyoWave12ServicePattern): Map<String, Any?> = buildMap {
            put("id", pattern.id)
            put("lineID", pattern.lineID)
            put("jaName", pattern.jaName)
            put("kind", pattern.kind.rawValue)
            if (pattern.direction != null) put("direction", pattern.direction.rawValue)
            put("trunk", pattern.trunk)
            put("segments", pattern.segments.map { linkedMapOf("lineID" to it.lineID, "from" to it.from, "to" to it.to) })
            put("stops", pattern.stops)
            put("overtakeAt", pattern.overtakeAt)
            put("planningRunMinutes", pattern.planningRunMinutes)
            put("minTurnaroundSeconds", pattern.minTurnaroundSeconds)
            put("peak", serviceMap(pattern.peak))
            put("offpeak", serviceMap(pattern.offpeak))
            put("lateNight", serviceMap(pattern.lateNight))
        }

        private fun decodePattern(map: Map<String, Any?>): TokyoWave12ServicePattern {
            fun service(key: String): TokyoWave12PeriodService? = map[key]?.let {
                val row = timetableObj(it, key)
                TokyoWave12PeriodService(timetableInt(row, "headwaySeconds"), timetableInt(row, "activeConsists"))
            }
            return TokyoWave12ServicePattern(
                id = timetableStr(map, "id"),
                lineID = timetableStr(map, "lineID"),
                jaName = timetableStr(map, "jaName"),
                kind = timetableEnum(map, "kind", TokyoWave12PatternKind::fromRaw),
                direction = map["direction"]?.let { timetableEnum(map, "direction", TokyoWave12LoopDirection::fromRaw) },
                trunk = map["trunk"] as? Boolean ?: throw IllegalArgumentException("Expected JSON boolean for trunk"),
                segments = timetableObjs(map, "segments").map {
                    TokyoWave12RouteSegment(timetableStr(it, "lineID"), timetableStr(it, "from"), timetableStr(it, "to"))
                },
                stops = timetableStrs(map, "stops"),
                overtakeAt = timetableStrs(map, "overtakeAt"),
                planningRunMinutes = timetableInt(map, "planningRunMinutes"),
                minTurnaroundSeconds = timetableOptInt(map, "minTurnaroundSeconds"),
                peak = service("peak"),
                offpeak = service("offpeak"),
                lateNight = service("lateNight"),
            )
        }

        private fun decodeSeconds(map: Map<String, Any?>, key: String): TokyoWave12PeriodSeconds {
            val row = timetableObj(map[key], key)
            return TokyoWave12PeriodSeconds(
                peak = timetableInt(row, "peak"),
                offpeak = timetableInt(row, "offpeak"),
                lateNight = timetableInt(row, "lateNight"),
            )
        }

        private fun decodeLoop(map: Map<String, Any?>) = TokyoWave12LoopRule(
            lineID = timetableStr(map, "lineID"),
            referenceStation = timetableStr(map, "referenceStation"),
            circuitMinutes = timetableInt(map, "circuitMinutes"),
            clockwiseJaName = timetableStr(map, "clockwiseJaName"),
            counterClockwiseJaName = timetableStr(map, "counterClockwiseJaName"),
            clockwiseOrder = timetableStrs(map, "clockwiseOrder"),
            counterClockwiseOrder = timetableStrs(map, "counterClockwiseOrder"),
            counterClockwiseOffsetSeconds = decodeSeconds(map, "counterClockwiseOffsetSeconds"),
            depotNodes = timetableObjs(map, "depotNodes").map {
                TokyoWave12DepotNode(
                    code = timetableStr(it, "code"),
                    jaName = timetableStr(it, "jaName"),
                    role = timetableStr(it, "role"),
                    sidingTracks = timetableOptInt(it, "sidingTracks"),
                )
            },
        )

        private fun decodeAirport(map: Map<String, Any?>) = TokyoWave12AirportRule(
            airportKey = timetableStr(map, "airportKey"),
            hub = timetableStr(map, "hub"),
            lineID = timetableStr(map, "lineID"),
            junction = timetableStr(map, "junction"),
            terminals = timetableStrs(map, "terminals"),
            throughFromHub = timetableStr(map, "throughFromHub"),
            throughPatterns = timetableStrs(map, "throughPatterns"),
            peakWindows = timetableObjs(map, "peakWindows").map {
                TokyoWave12AirportWindow(
                    id = timetableStr(it, "id"),
                    direction = timetableEnum(it, "direction", TokyoWave12AirportDirection::fromRaw),
                    period = timetableEnum(it, "period", TokyoWave12TimetablePeriod::fromRaw),
                    fromMinute = timetableInt(it, "fromMinute"),
                    toMinute = timetableInt(it, "toMinute"),
                    minTrainsPerHour = timetableInt(it, "minTrainsPerHour"),
                )
            },
        )

        private fun decodeShinkansen(map: Map<String, Any?>) = TokyoWave12ShinkansenLink(
            system = timetableStr(map, "system"),
            portal = timetableStr(map, "portal"),
            region = timetableEnum(map, "region", ::shinkansenRegionFromRaw),
            westboundRegion = timetableEnum(map, "westboundRegion", ::shinkansenRegionFromRaw),
            westboundCalls = timetableStrs(map, "westboundCalls"),
            tokyoToShinagawaMinutes = timetableInt(map, "tokyoToShinagawaMinutes"),
            cleaningTurnaroundSeconds = timetableInt(map, "cleaningTurnaroundSeconds"),
            hubs = timetableObjs(map, "hubs").map {
                TokyoWave12ShinkansenHub(
                    hub = timetableStr(it, "hub"),
                    jaName = timetableStr(it, "jaName"),
                    role = timetableEnum(it, "role", TokyoWave12ShinkansenRole::fromRaw),
                    minTurnaroundSeconds = timetableInt(it, "minTurnaroundSeconds"),
                    minDwellSeconds = timetableOptInt(it, "minDwellSeconds"),
                )
            },
            portalHeadwaySeconds = decodeSeconds(map, "portalHeadwaySeconds"),
        )
    }
}

// What the checks read of decision 1478's wiring

/** Swift's `TokyoWave12Topology`. */
internal enum class TokyoWave12TimetableTopology(val rawValue: String) {
    LOOP("loop"),
    LINEAR("linear"),
}

/** A station of the wiring, its code (case as written) and Japanese name. */
internal data class TokyoWave12TimetableWiringStation(
    val code: String,
    val jaName: String,
)

/** A line of the wiring (Swift's `TokyoWave12Line`), as much of it as the timetable is held to. */
internal data class TokyoWave12TimetableWiringLine(
    val id: String,
    val topology: TokyoWave12TimetableTopology,
    val stations: List<TokyoWave12TimetableWiringStation>,
    /** The Marunouchi Line's Honancho branch. */
    val branch: List<TokyoWave12TimetableWiringStation> = emptyList(),
    /** The main line's station a spur leaves (the Airport Line's Keikyu Kamata). */
    val joins: String? = null,
    /** Decision 1425's headways, in thousandths of a minute. */
    val peakHeadwayMilliMinutes: Int,
    val offpeakHeadwayMilliMinutes: Int,
) {
    /** The main line's stations and the branch's. */
    val allStations: List<TokyoWave12TimetableWiringStation> get() = stations + branch
}

/** Swift's `TokyoWave12Interchange`: rows of one name, of different lines. */
internal data class TokyoWave12TimetableInterchange(
    val id: String,
    val jaName: String,
    /** Station codes, in the contract's order. */
    val members: List<String>,
)

/** Swift's `TokyoWave12ThroughRun`: a line's end where its trains run on onto another line. */
internal data class TokyoWave12TimetableThroughRun(
    val node: String,
    val peer: String,
    val hub: String,
)

/** Swift's `TokyoWave12Haneda`. */
internal object TokyoWave12TimetableHaneda {
    const val AIRPORT_KEY: String = "hnd"
    const val LINE: String = "keikyu:KK-airport"
    const val HUB: String = "haneda"
    const val TERMINAL_1_AND_2: String = "KK17"
    const val TERMINAL_3: String = "KK16"
}

/** Decision 1478's tables, as much of them as the timetable is held to. */
internal object TokyoWave12TimetableWiring {
    /** The eleven lines in the contract's order. */
    val LINES: List<TokyoWave12TimetableWiringLine> = listOf(
        TokyoWave12TimetableWiringLine(
            id = "jreast:JY",
            topology = TokyoWave12TimetableTopology.LOOP,
            stations = stations(
                "JY01", "東京", "JY02", "神田", "JY03", "秋葉原", "JY04", "御徒町",
                "JY05", "上野", "JY06", "鶯谷", "JY07", "日暮里", "JY08", "西日暮里",
                "JY09", "田端", "JY10", "駒込", "JY11", "巣鴨", "JY12", "大塚",
                "JY13", "池袋", "JY14", "目白", "JY15", "高田馬場", "JY16", "新大久保",
                "JY17", "新宿", "JY18", "代々木", "JY19", "原宿", "JY20", "渋谷",
                "JY21", "恵比寿", "JY22", "目黒", "JY23", "五反田", "JY24", "大崎",
                "JY25", "品川", "JY26", "高輪ゲートウェイ", "JY27", "田町", "JY28", "浜松町",
                "JY29", "新橋", "JY30", "有楽町",
            ),
            peakHeadwayMilliMinutes = 2_500,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "jreast:JK",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "JK01", "大船", "JK02", "本郷台", "JK03", "港南台", "JK04", "洋光台",
                "JK05", "新杉田", "JK06", "磯子", "JK07", "根岸", "JK08", "山手",
                "JK09", "石川町", "JK10", "関内", "JK11", "桜木町", "JK12", "横浜",
                "JK13", "東神奈川", "JK14", "新子安", "JK15", "鶴見", "JK16", "川崎",
                "JK17", "蒲田", "JK18", "大森", "JK19", "大井町", "JK20", "品川",
                "JK21", "高輪ゲートウェイ", "JK22", "田町", "JK23", "浜松町", "JK24", "新橋",
                "JK25", "有楽町", "JK26", "東京", "JK27", "神田", "JK28", "秋葉原",
                "JK29", "御徒町", "JK30", "上野", "JK31", "鶯谷", "JK32", "日暮里",
                "JK33", "西日暮里", "JK34", "田端", "JK35", "上中里", "JK36", "王子",
                "JK37", "東十条", "JK38", "赤羽", "JK39", "川口", "JK40", "西川口",
                "JK41", "蕨", "JK42", "南浦和", "JK43", "浦和", "JK44", "北浦和",
                "JK45", "与野", "JK46", "さいたま新都心", "JK47", "大宮",
            ),
            peakHeadwayMilliMinutes = 3_000,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "jreast:JC",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "JC01", "東京", "JC02", "神田", "JC03", "御茶ノ水", "JC04", "四ツ谷",
                "JC05", "新宿", "JC06", "中野", "JC07", "高円寺", "JC08", "阿佐ケ谷",
                "JC09", "荻窪", "JC10", "西荻窪", "JC11", "吉祥寺", "JC12", "三鷹",
                "JC13", "武蔵境", "JC14", "東小金井", "JC15", "武蔵小金井", "JC16", "国分寺",
                "JC17", "西国分寺", "JC18", "国立", "JC19", "立川", "JC20", "日野",
                "JC21", "豊田", "JC22", "八王子", "JC23", "西八王子", "JC24", "高尾",
            ),
            peakHeadwayMilliMinutes = 2_500,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "jreast:JT",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "JT01", "東京", "JT02", "新橋", "JT03", "品川", "JT04", "川崎",
                "JT05", "横浜",
            ),
            peakHeadwayMilliMinutes = 4_000,
            offpeakHeadwayMilliMinutes = 10_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "metro:G",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "G01", "渋谷", "G02", "表参道", "G03", "外苑前", "G04", "青山一丁目",
                "G05", "赤坂見附", "G06", "溜池山王", "G07", "虎ノ門", "G08", "新橋",
                "G09", "銀座", "G10", "京橋", "G11", "日本橋", "G12", "三越前",
                "G13", "神田", "G14", "末広町", "G15", "上野広小路", "G16", "上野",
                "G17", "稲荷町", "G18", "田原町", "G19", "浅草",
            ),
            peakHeadwayMilliMinutes = 2_000,
            offpeakHeadwayMilliMinutes = 3_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "metro:M",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "M01", "荻窪", "M02", "南阿佐ケ谷", "M03", "新高円寺", "M04", "東高円寺",
                "M05", "新中野", "M06", "中野坂上", "M07", "西新宿", "M08", "新宿",
                "M09", "新宿三丁目", "M10", "新宿御苑前", "M11", "四谷三丁目", "M12", "四ツ谷",
                "M13", "赤坂見附", "M14", "国会議事堂前", "M15", "霞ケ関", "M16", "銀座",
                "M17", "東京", "M18", "大手町", "M19", "淡路町", "M20", "御茶ノ水",
                "M21", "本郷三丁目", "M22", "後楽園", "M23", "茗荷谷", "M24", "新大塚",
                "M25", "池袋",
            ),
            branch = stations(
                "m03", "方南町", "m04", "中野富士見町", "m05", "中野新橋", "m06", "中野坂上",
            ),
            peakHeadwayMilliMinutes = 2_000,
            offpeakHeadwayMilliMinutes = 4_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "toei:A",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "A01", "西馬込", "A02", "馬込", "A03", "中延", "A04", "戸越",
                "A05", "五反田", "A06", "高輪台", "A07", "泉岳寺", "A08", "三田",
                "A09", "大門", "A10", "新橋", "A11", "東銀座", "A12", "宝町",
                "A13", "日本橋", "A14", "人形町", "A15", "東日本橋", "A16", "浅草橋",
                "A17", "蔵前", "A18", "浅草", "A19", "本所吾妻橋", "A20", "押上",
            ),
            peakHeadwayMilliMinutes = 3_000,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "keikyu:KK",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "KK00", "泉岳寺", "KK01", "品川", "KK02", "北品川", "KK03", "新馬場",
                "KK04", "青物横丁", "KK05", "鮫洲", "KK06", "立会川", "KK07", "大森海岸",
                "KK08", "平和島", "KK09", "大森町", "KK10", "梅屋敷", "KK11", "京急蒲田",
                "KK18", "雑色", "KK19", "六郷土手", "KK20", "京急川崎", "KK27", "八丁畷",
                "KK28", "鶴見市場", "KK29", "京急鶴見", "KK30", "花月総持寺", "KK31", "生麦",
                "KK32", "京急新子安", "KK33", "子安", "KK34", "神奈川新町", "KK35", "京急東神奈川",
                "KK36", "神奈川", "KK37", "横浜",
            ),
            peakHeadwayMilliMinutes = 3_000,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "keikyu:KK-airport",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "KK12", "糀谷", "KK13", "大鳥居", "KK14", "穴守稲荷", "KK15", "天空橋",
                "KK16", "羽田空港第3ターミナル", "KK17", "羽田空港第1・第2ターミナル",
            ),
            joins = "KK11",
            peakHeadwayMilliMinutes = 5_000,
            offpeakHeadwayMilliMinutes = 10_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "jreast:JO",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "JO19", "東京", "JO18", "新橋", "JO17", "品川", "JO16", "西大井",
                "JO15", "武蔵小杉", "JO14", "新川崎", "JO13", "横浜", "JO12", "保土ケ谷",
                "JO11", "東戸塚", "JO10", "戸塚", "JO09", "大船",
            ),
            peakHeadwayMilliMinutes = 6_000,
            offpeakHeadwayMilliMinutes = 15_000,
        ),
        TokyoWave12TimetableWiringLine(
            id = "tokyu:TY",
            topology = TokyoWave12TimetableTopology.LINEAR,
            stations = stations(
                "TY01", "渋谷", "TY02", "代官山", "TY03", "中目黒", "TY04", "祐天寺",
                "TY05", "学芸大学", "TY06", "都立大学", "TY07", "自由が丘", "TY08", "田園調布",
                "TY09", "多摩川", "TY10", "新丸子", "TY11", "武蔵小杉", "TY12", "元住吉",
                "TY13", "日吉", "TY14", "綱島", "TY15", "大倉山", "TY16", "菊名",
                "TY17", "妙蓮寺", "TY18", "白楽", "TY19", "東白楽", "TY20", "反町",
                "TY21", "横浜",
            ),
            peakHeadwayMilliMinutes = 3_000,
            offpeakHeadwayMilliMinutes = 5_000,
        ),
    )

    val INTERCHANGES: List<TokyoWave12TimetableInterchange> = listOf(
        TokyoWave12TimetableInterchange("tokyo", "東京", listOf("JY01", "JK26", "JC01", "JT01", "M17", "JO19")),
        TokyoWave12TimetableInterchange("shinagawa", "品川", listOf("JY25", "JK20", "JT03", "KK01", "JO17")),
        TokyoWave12TimetableInterchange("shimbashi", "新橋", listOf("JY29", "JK24", "JT02", "G08", "A10", "JO18")),
        TokyoWave12TimetableInterchange("shibuya", "渋谷", listOf("JY20", "G01", "TY01")),
        TokyoWave12TimetableInterchange("shinjuku", "新宿", listOf("JY17", "JC05", "M08")),
        TokyoWave12TimetableInterchange("ikebukuro", "池袋", listOf("JY13", "M25")),
        TokyoWave12TimetableInterchange("yokohama", "横浜", listOf("JK12", "JT05", "KK37", "JO13", "TY21")),
        TokyoWave12TimetableInterchange("yotsuya", "四ツ谷", listOf("JC04", "M12")),
        TokyoWave12TimetableInterchange("sengakuji", "泉岳寺", listOf("A07", "KK00")),
        TokyoWave12TimetableInterchange("oshiage", "押上", listOf("A20")),
        TokyoWave12TimetableInterchange("haneda", "羽田空港第1・第2ターミナル", listOf("KK17")),
    )

    val THROUGH_RUNS: List<TokyoWave12TimetableThroughRun> = listOf(
        TokyoWave12TimetableThroughRun(node = "KK00", peer = "A07", hub = "sengakuji"),
        TokyoWave12TimetableThroughRun(node = "A20", peer = "keisei:KS45", hub = "oshiage"),
        TokyoWave12TimetableThroughRun(node = "TY01", peer = "metro:F16", hub = "shibuya"),
        TokyoWave12TimetableThroughRun(node = "TY21", peer = "mm:MM01", hub = "yokohama"),
    )

    /** `JY01` and its name, one after another. */
    private fun stations(vararg codesAndNames: String): List<TokyoWave12TimetableWiringStation> =
        codesAndNames.toList().chunked(2).map { (code, jaName) -> TokyoWave12TimetableWiringStation(code, jaName) }
}

// The tables

internal object TokyoWave12TimetableSpec {
    const val DECISION: Int = 1484
    const val VERSION: Int = 1
    const val TASK: String = "TOKYO-WAVE12-TIMETABLE-OPERATIONS-SPEC"
    const val BASIS: String =
        "規劃值：班距的尖峰與日間沿用決策 1425 的 service，其餘時間與秒數是遊戲的規劃值，官方秒表見 pendingItems"

    /** The shortest turnaround any line's end may have. */
    const val MINIMUM_TURNAROUND_SECONDS: Int = 120
    const val SECONDS_PER_HOUR: Int = 3_600
    private const val SECONDS_PER_DAY: Int = 86_400
    private const val MINUTES_PER_DAY: Int = 1_440

    /** The eleven lines in the wiring's order. */
    val LINES: List<TokyoWave12LineTimetable> = listOf(
        TokyoWave12LineTimetable(
            lineID = "jreast:JY",
            topology = "loop",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 2_500, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "jreast:JY|outer",
                    lineID = "jreast:JY",
                    jaName = "山手線外回り",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = TokyoWave12LoopDirection.CLOCKWISE,
                    trunk = true,
                    segments = emptyList(),
                    stops = listOf(
                        "JY24", "JY23", "JY22", "JY21", "JY20", "JY19", "JY18", "JY17", "JY16", "JY15", "JY14", "JY13",
                        "JY12", "JY11", "JY10", "JY09", "JY08", "JY07", "JY06", "JY05", "JY04", "JY03", "JY02", "JY01",
                        "JY30", "JY29", "JY28", "JY27", "JY26", "JY25",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 60,
                    minTurnaroundSeconds = null,
                    peak = TokyoWave12PeriodService(headwaySeconds = 150, activeConsists = 24),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 12),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 6),
                ),
                TokyoWave12ServicePattern(
                    id = "jreast:JY|inner",
                    lineID = "jreast:JY",
                    jaName = "山手線内回り",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = TokyoWave12LoopDirection.COUNTER_CLOCKWISE,
                    trunk = true,
                    segments = emptyList(),
                    stops = listOf(
                        "JY24", "JY25", "JY26", "JY27", "JY28", "JY29", "JY30", "JY01", "JY02", "JY03", "JY04", "JY05",
                        "JY06", "JY07", "JY08", "JY09", "JY10", "JY11", "JY12", "JY13", "JY14", "JY15", "JY16", "JY17",
                        "JY18", "JY19", "JY20", "JY21", "JY22", "JY23",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 60,
                    minTurnaroundSeconds = null,
                    peak = TokyoWave12PeriodService(headwaySeconds = 150, activeConsists = 24),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 12),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 6),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "jreast:JK",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 3_000, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "jreast:JK|local",
                    lineID = "jreast:JK",
                    jaName = "各駅停車",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("jreast:JK", from = "JK01", to = "JK47")),
                    stops = listOf(
                        "JK01", "JK02", "JK03", "JK04", "JK05", "JK06", "JK07", "JK08", "JK09", "JK10", "JK11", "JK12",
                        "JK13", "JK14", "JK15", "JK16", "JK17", "JK18", "JK19", "JK20", "JK21", "JK22", "JK23", "JK24",
                        "JK25", "JK26", "JK27", "JK28", "JK29", "JK30", "JK31", "JK32", "JK33", "JK34", "JK35", "JK36",
                        "JK37", "JK38", "JK39", "JK40", "JK41", "JK42", "JK43", "JK44", "JK45", "JK46", "JK47",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 112,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 180, activeConsists = 78),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 47),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 24),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "jreast:JC",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 2_500, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "jreast:JC|rapid",
                    lineID = "jreast:JC",
                    jaName = "快速",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("jreast:JC", from = "JC01", to = "JC24")),
                    stops = listOf(
                        "JC01", "JC02", "JC03", "JC04", "JC05", "JC06", "JC07", "JC08", "JC09", "JC10", "JC11", "JC12",
                        "JC13", "JC14", "JC15", "JC16", "JC17", "JC18", "JC19", "JC20", "JC21", "JC22", "JC23", "JC24",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 70,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 200, activeConsists = 45),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 15),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 15),
                ),
                TokyoWave12ServicePattern(
                    id = "jreast:JC|specialRapid",
                    lineID = "jreast:JC",
                    jaName = "中央特快",
                    kind = TokyoWave12PatternKind.EXPRESS,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("jreast:JC", from = "JC01", to = "JC24")),
                    stops = listOf("JC01", "JC02", "JC03", "JC04", "JC05", "JC06", "JC12", "JC16", "JC19", "JC22", "JC23", "JC24"),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 58,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 13),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 13),
                    lateNight = null,
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "jreast:JT",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 4_000, offpeak = 10_000, lateNight = 15_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "jreast:JT|local",
                    lineID = "jreast:JT",
                    jaName = "普通",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("jreast:JT", from = "JT01", to = "JT05")),
                    stops = listOf("JT01", "JT02", "JT03", "JT04", "JT05"),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 25,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 240, activeConsists = 15),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 6),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 900, activeConsists = 4),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "metro:G",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 2_000, offpeak = 3_000, lateNight = 5_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "metro:G|local",
                    lineID = "metro:G",
                    jaName = "各駅停車",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("metro:G", from = "G01", to = "G19")),
                    stops = listOf(
                        "G01", "G02", "G03", "G04", "G05", "G06", "G07", "G08", "G09", "G10", "G11", "G12",
                        "G13", "G14", "G15", "G16", "G17", "G18", "G19",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 32,
                    minTurnaroundSeconds = 180,
                    peak = TokyoWave12PeriodService(headwaySeconds = 120, activeConsists = 35),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 180, activeConsists = 24),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 14),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "metro:M",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 2_000, offpeak = 4_000, lateNight = 6_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "metro:M|local",
                    lineID = "metro:M",
                    jaName = "各駅停車",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("metro:M", from = "M01", to = "M25")),
                    stops = listOf(
                        "M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08", "M09", "M10", "M11", "M12",
                        "M13", "M14", "M15", "M16", "M17", "M18", "M19", "M20", "M21", "M22", "M23", "M24",
                        "M25",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 47,
                    minTurnaroundSeconds = 180,
                    peak = TokyoWave12PeriodService(headwaySeconds = 120, activeConsists = 50),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 240, activeConsists = 25),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 360, activeConsists = 17),
                ),
                TokyoWave12ServicePattern(
                    id = "metro:M|branchShuttle",
                    lineID = "metro:M",
                    jaName = "方南町支線",
                    kind = TokyoWave12PatternKind.SHUTTLE,
                    direction = null,
                    trunk = false,
                    segments = listOf(TokyoWave12RouteSegment("metro:M", from = "m03", to = "m06")),
                    stops = listOf("m03", "m04", "m05", "m06"),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 7,
                    minTurnaroundSeconds = 120,
                    peak = TokyoWave12PeriodService(headwaySeconds = 240, activeConsists = 5),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 360, activeConsists = 3),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 2),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "toei:A",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 3_000, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "toei:A|local",
                    lineID = "toei:A",
                    jaName = "普通",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("toei:A", from = "A01", to = "A20")),
                    stops = listOf(
                        "A01", "A02", "A03", "A04", "A05", "A06", "A07", "A08", "A09", "A10", "A11", "A12",
                        "A13", "A14", "A15", "A16", "A17", "A18", "A19", "A20",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 36,
                    minTurnaroundSeconds = 240,
                    peak = TokyoWave12PeriodService(headwaySeconds = 180, activeConsists = 27),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 16),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 8),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "keikyu:KK",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 3_000, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "keikyu:KK|local",
                    lineID = "keikyu:KK",
                    jaName = "普通",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("keikyu:KK", from = "KK01", to = "KK37")),
                    stops = listOf(
                        "KK01", "KK02", "KK03", "KK04", "KK05", "KK06", "KK07", "KK08", "KK09", "KK10", "KK11", "KK18",
                        "KK19", "KK20", "KK27", "KK28", "KK29", "KK30", "KK31", "KK32", "KK33", "KK34", "KK35", "KK36",
                        "KK37",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 40,
                    minTurnaroundSeconds = 240,
                    peak = TokyoWave12PeriodService(headwaySeconds = 360, activeConsists = 15),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 9),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 9),
                ),
                TokyoWave12ServicePattern(
                    id = "keikyu:KK|kaitoku",
                    lineID = "keikyu:KK",
                    jaName = "快特",
                    kind = TokyoWave12PatternKind.EXPRESS,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("keikyu:KK", from = "KK00", to = "KK37")),
                    stops = listOf("KK00", "KK01", "KK11", "KK20", "KK37"),
                    overtakeAt = listOf("KK08", "KK11", "KK34"),
                    planningRunMinutes = 20,
                    minTurnaroundSeconds = 240,
                    peak = TokyoWave12PeriodService(headwaySeconds = 360, activeConsists = 8),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 5),
                    lateNight = null,
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "keikyu:KK-airport",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 5_000, offpeak = 10_000, lateNight = 20_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "keikyu:KK-airport|airportRapid",
                    lineID = "keikyu:KK-airport",
                    jaName = "エアポート快特",
                    kind = TokyoWave12PatternKind.AIRPORT_THROUGH,
                    direction = null,
                    trunk = true,
                    segments = listOf(
                        TokyoWave12RouteSegment("keikyu:KK", from = "KK00", to = "KK11"),
                        TokyoWave12RouteSegment("keikyu:KK-airport", from = "KK12", to = "KK17"),
                    ),
                    stops = listOf("KK00", "KK01", "KK16", "KK17"),
                    overtakeAt = listOf("KK08"),
                    planningRunMinutes = 16,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 5),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 1_200, activeConsists = 3),
                    lateNight = null,
                ),
                TokyoWave12ServicePattern(
                    id = "keikyu:KK-airport|local",
                    lineID = "keikyu:KK-airport",
                    jaName = "普通",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(
                        TokyoWave12RouteSegment("keikyu:KK", from = "KK11", to = "KK11"),
                        TokyoWave12RouteSegment("keikyu:KK-airport", from = "KK12", to = "KK17"),
                    ),
                    stops = listOf("KK11", "KK12", "KK13", "KK14", "KK15", "KK16", "KK17"),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 11,
                    minTurnaroundSeconds = 180,
                    peak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 3),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 1_200, activeConsists = 2),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 1_200, activeConsists = 2),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "jreast:JO",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 6_000, offpeak = 15_000, lateNight = 20_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "jreast:JO|local",
                    lineID = "jreast:JO",
                    jaName = "普通",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("jreast:JO", from = "JO19", to = "JO09")),
                    stops = listOf("JO19", "JO18", "JO17", "JO16", "JO15", "JO14", "JO13", "JO12", "JO11", "JO10", "JO09"),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 48,
                    minTurnaroundSeconds = 300,
                    peak = TokyoWave12PeriodService(headwaySeconds = 360, activeConsists = 18),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 900, activeConsists = 8),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 1_200, activeConsists = 6),
                ),
            ),
        ),
        TokyoWave12LineTimetable(
            lineID = "tokyu:TY",
            topology = "linear",
            headwayMilliMinutes = TokyoWave12LineHeadways(peak = 3_000, offpeak = 5_000, lateNight = 10_000),
            patterns = listOf(
                TokyoWave12ServicePattern(
                    id = "tokyu:TY|local",
                    lineID = "tokyu:TY",
                    jaName = "各駅停車",
                    kind = TokyoWave12PatternKind.LOCAL,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("tokyu:TY", from = "TY01", to = "TY21")),
                    stops = listOf(
                        "TY01", "TY02", "TY03", "TY04", "TY05", "TY06", "TY07", "TY08", "TY09", "TY10", "TY11", "TY12",
                        "TY13", "TY14", "TY15", "TY16", "TY17", "TY18", "TY19", "TY20", "TY21",
                    ),
                    overtakeAt = emptyList(),
                    planningRunMinutes = 44,
                    minTurnaroundSeconds = 180,
                    peak = TokyoWave12PeriodService(headwaySeconds = 300, activeConsists = 19),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 10),
                    lateNight = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 10),
                ),
                TokyoWave12ServicePattern(
                    id = "tokyu:TY|limitedExpress",
                    lineID = "tokyu:TY",
                    jaName = "特急",
                    kind = TokyoWave12PatternKind.EXPRESS,
                    direction = null,
                    trunk = true,
                    segments = listOf(TokyoWave12RouteSegment("tokyu:TY", from = "TY01", to = "TY21")),
                    stops = listOf("TY01", "TY03", "TY07", "TY11", "TY16", "TY21"),
                    overtakeAt = listOf("TY07", "TY12"),
                    planningRunMinutes = 27,
                    minTurnaroundSeconds = 180,
                    peak = TokyoWave12PeriodService(headwaySeconds = 450, activeConsists = 8),
                    offpeak = TokyoWave12PeriodService(headwaySeconds = 600, activeConsists = 6),
                    lateNight = null,
                ),
            ),
        ),
    )

    /** The Yamanote Line both ways round, timed from Osaki, where its depot is. */
    val LOOP: TokyoWave12LoopRule = TokyoWave12LoopRule(
        lineID = "jreast:JY",
        referenceStation = "JY24",
        circuitMinutes = 60,
        clockwiseJaName = "外回り",
        counterClockwiseJaName = "内回り",
        clockwiseOrder = listOf(
            "JY24", "JY23", "JY22", "JY21", "JY20", "JY19", "JY18", "JY17", "JY16", "JY15", "JY14", "JY13",
            "JY12", "JY11", "JY10", "JY09", "JY08", "JY07", "JY06", "JY05", "JY04", "JY03", "JY02", "JY01",
            "JY30", "JY29", "JY28", "JY27", "JY26", "JY25", "JY24",
        ),
        counterClockwiseOrder = listOf(
            "JY24", "JY25", "JY26", "JY27", "JY28", "JY29", "JY30", "JY01", "JY02", "JY03", "JY04", "JY05",
            "JY06", "JY07", "JY08", "JY09", "JY10", "JY11", "JY12", "JY13", "JY14", "JY15", "JY16", "JY17",
            "JY18", "JY19", "JY20", "JY21", "JY22", "JY23", "JY24",
        ),
        counterClockwiseOffsetSeconds = TokyoWave12PeriodSeconds(peak = 75, offpeak = 150, lateNight = 300),
        depotNodes = listOf(
            TokyoWave12DepotNode("JY24", "大崎", role = "depot", sidingTracks = null),
            TokyoWave12DepotNode("JY25", "品川", role = "stabling", sidingTracks = null),
            TokyoWave12DepotNode("JY13", "池袋", role = "stabling", sidingTracks = null),
            TokyoWave12DepotNode("JY09", "田端", role = "stabling", sidingTracks = null),
        ),
    )

    /** Haneda by the Keikyu Airport Line. */
    val AIRPORT: TokyoWave12AirportRule = TokyoWave12AirportRule(
        airportKey = "hnd",
        hub = "haneda",
        lineID = "keikyu:KK-airport",
        junction = "KK11",
        terminals = listOf("KK16", "KK17"),
        throughFromHub = "sengakuji",
        throughPatterns = listOf("keikyu:KK-airport|airportRapid"),
        peakWindows = listOf(
            TokyoWave12AirportWindow(
                id = "morningToAirport",
                direction = TokyoWave12AirportDirection.TO_AIRPORT,
                period = TokyoWave12TimetablePeriod.PEAK,
                fromMinute = 330,
                toMinute = 540,
                minTrainsPerHour = 12,
            ),
            TokyoWave12AirportWindow(
                id = "eveningFromAirport",
                direction = TokyoWave12AirportDirection.FROM_AIRPORT,
                period = TokyoWave12TimetablePeriod.PEAK,
                fromMinute = 1_080,
                toMinute = 1_320,
                minTrainsPerHour = 12,
            ),
        ),
    )

    /** The Tokaido Shinkansen at Tokyo and Shinagawa. */
    val SHINKANSEN: TokyoWave12ShinkansenLink = TokyoWave12ShinkansenLink(
        system = "tokaidoshinkansen",
        portal = "portal-tokaido-east",
        region = Map3DCorridorRegion.JP_TOKYO,
        westboundRegion = Map3DCorridorRegion.JP_NAGOYA,
        westboundCalls = listOf("tokyo", "shinagawa"),
        tokyoToShinagawaMinutes = 7,
        cleaningTurnaroundSeconds = 720,
        hubs = listOf(
            TokyoWave12ShinkansenHub(
                hub = "tokyo",
                jaName = "東京",
                role = TokyoWave12ShinkansenRole.TERMINAL,
                minTurnaroundSeconds = 720,
                minDwellSeconds = null,
            ),
            TokyoWave12ShinkansenHub(
                hub = "shinagawa",
                jaName = "品川",
                role = TokyoWave12ShinkansenRole.THROUGH,
                minTurnaroundSeconds = 720,
                minDwellSeconds = 60,
            ),
        ),
        portalHeadwaySeconds = TokyoWave12PeriodSeconds(peak = 300, offpeak = 360, lateNight = 1_200),
    )

    /** Walks at Tokyo and Shinagawa, every pair of their lines once. */
    val TRANSFERS: List<TokyoWave12TransferWalk> = listOf(
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "jreast:JK"), seconds = 60),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "jreast:JC"), seconds = 180),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "jreast:JT"), seconds = 120),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "metro:M"), seconds = 300),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "jreast:JO"), seconds = 420),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JY", "tokaidoshinkansen"), seconds = 240),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JK", "jreast:JC"), seconds = 180),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JK", "jreast:JT"), seconds = 120),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JK", "metro:M"), seconds = 300),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JK", "jreast:JO"), seconds = 420),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JK", "tokaidoshinkansen"), seconds = 240),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JC", "jreast:JT"), seconds = 210),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JC", "metro:M"), seconds = 330),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JC", "jreast:JO"), seconds = 480),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JC", "tokaidoshinkansen"), seconds = 300),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JT", "metro:M"), seconds = 300),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JT", "jreast:JO"), seconds = 420),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JT", "tokaidoshinkansen"), seconds = 240),
        TokyoWave12TransferWalk("tokyo", listOf("metro:M", "jreast:JO"), seconds = 420),
        TokyoWave12TransferWalk("tokyo", listOf("metro:M", "tokaidoshinkansen"), seconds = 420),
        TokyoWave12TransferWalk("tokyo", listOf("jreast:JO", "tokaidoshinkansen"), seconds = 540),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JY", "jreast:JK"), seconds = 60),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JY", "jreast:JT"), seconds = 180),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JY", "keikyu:KK"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JY", "jreast:JO"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JY", "tokaidoshinkansen"), seconds = 300),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JK", "jreast:JT"), seconds = 180),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JK", "keikyu:KK"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JK", "jreast:JO"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JK", "tokaidoshinkansen"), seconds = 300),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JT", "keikyu:KK"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JT", "jreast:JO"), seconds = 180),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JT", "tokaidoshinkansen"), seconds = 240),
        TokyoWave12TransferWalk("shinagawa", listOf("keikyu:KK", "jreast:JO"), seconds = 300),
        TokyoWave12TransferWalk("shinagawa", listOf("keikyu:KK", "tokaidoshinkansen"), seconds = 360),
        TokyoWave12TransferWalk("shinagawa", listOf("jreast:JO", "tokaidoshinkansen"), seconds = 240),
    )

    /** What the timetable does not settle yet. */
    val PENDING: List<TokyoWave12TimetablePending> = listOf(
        TokyoWave12TimetablePending(
            scope = "timetable",
            field = "officialStationSeconds",
            resolveWhen = "各線逐站到發秒數取自營運者公開時刻表或 GTFS 後，以實測秒表取代本表的規劃值",
        ),
        TokyoWave12TimetablePending(
            scope = "timetable",
            field = "planningRunMinutes",
            resolveWhen = "取得官方所要時分後逐班型改寫，並重算在線編成數",
        ),
        TokyoWave12TimetablePending(
            scope = "timetable",
            field = "lateNight",
            resolveWhen = "深夜班距以各線末班前一小時的官方時刻表核對",
        ),
        TokyoWave12TimetablePending(
            scope = "timetable",
            field = "patternNamesZhEn",
            resolveWhen = "班型的中文與英文名稱由東京地圖包的站名表一併補上",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JY",
            field = "circuitMinutes",
            resolveWhen = "以官方時刻表核對內外回り一圈所要時分",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JY",
            field = "depotTracks",
            resolveWhen = "大崎、品川、池袋、田端四處出入庫線與留置線股數待東京地圖包鋪軌時定案",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JK",
            field = "rapidStops",
            resolveWhen = "日中快速（田端～浜松町）的停車站以 JR 東日本停車站表核對後另立班型",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JK",
            field = "shortTurns",
            resolveWhen = "南浦和、蒲田等區間折返班次待官方時刻表",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JC",
            field = "specialRapidStops",
            resolveWhen = "中央特快停車站以 JR 東日本停車站表核對；通勤特快等其他種別待補",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JT",
            field = "beyondYokohama",
            resolveWhen = "實際列車續行橫濱以西；在橫濱折返是地圖範圍內的簡化，範圍擴大時改寫",
        ),
        TokyoWave12TimetablePending(
            scope = "jreast:JO",
            field = "sobuThrough",
            resolveWhen = "實際列車經東京續行總武快速線；在東京折返是地圖範圍內的簡化",
        ),
        TokyoWave12TimetablePending(
            scope = "metro:M",
            field = "branchThrough",
            resolveWhen = "方南町直通池袋的班次待官方時刻表",
        ),
        TokyoWave12TimetablePending(
            scope = "toei:A",
            field = "throughPatterns",
            resolveWhen = "淺草線往京成、京急的直通種別與停車站（含淺草線內的エアポート快特）待官方停車站表",
        ),
        TokyoWave12TimetablePending(
            scope = "keikyu:KK",
            field = "expressStops",
            resolveWhen = "快特、特急、急行停車站以京急停車站表核對",
        ),
        TokyoWave12TimetablePending(
            scope = "keikyu:KK",
            field = "overtakeStations",
            resolveWhen = "待避站與待避線數以京急配線核對",
        ),
        TokyoWave12TimetablePending(
            scope = "keikyu:KK-airport",
            field = "airportPatterns",
            resolveWhen = "エアポート急行等其他機場種別待官方停車站表",
        ),
        TokyoWave12TimetablePending(
            scope = "airport:HND",
            field = "peakWindows",
            resolveWhen = "機場尖峰窗口以羽田航班時刻的出發、到達高峰核對",
        ),
        TokyoWave12TimetablePending(
            scope = "airport:HND",
            field = "tokyoMonorail",
            resolveWhen = "東京モノレール不在 Wave 1＋2，排進範圍時另立路線與班型",
        ),
        TokyoWave12TimetablePending(
            scope = "airport:NRT",
            field = "scope",
            resolveWhen = "成田機場在京成押上（keisei:KS45）以遠，不在 Wave 1＋2；排進範圍時另立直通班型",
        ),
        TokyoWave12TimetablePending(
            scope = "tokyu:TY",
            field = "throughRunning",
            resolveWhen = "實際列車在渋谷直通副都心線、在橫濱直通港未來線；兩端折返是地圖範圍內的簡化",
        ),
        TokyoWave12TimetablePending(
            scope = "tokyu:TY",
            field = "limitedExpressStops",
            resolveWhen = "特急停車站以東急停車站表核對；急行、通勤特急待補",
        ),
        TokyoWave12TimetablePending(
            scope = "shinkansen:tokyo",
            field = "minTurnaroundSeconds",
            resolveWhen = "東京站東海道新幹線折返與清掃時間以 JR 東海公開資料核對",
        ),
        TokyoWave12TimetablePending(
            scope = "shinkansen:tokyo",
            field = "platformTracks",
            resolveWhen = "東海道新幹線使用的月台股數待東京地圖包鋪站時定案",
        ),
        TokyoWave12TimetablePending(
            scope = "shinkansen:shinagawa",
            field = "minTurnaroundSeconds",
            resolveWhen = "品川站始發、折返的實際運用待官方時刻表",
        ),
        TokyoWave12TimetablePending(
            scope = "shinkansen",
            field = "portalRun",
            resolveWhen = "新橫濱、小田原、熱海停站與到 portal-tokaido-east 的所要時分待東京地圖包排進新幹線時補",
        ),
        TokyoWave12TimetablePending(
            scope = "shinkansen",
            field = "portalHeadwaySeconds",
            resolveWhen = "西行每小時班次以官方時刻表核對",
        ),
        TokyoWave12TimetablePending(
            scope = "transfers",
            field = "walkSeconds",
            resolveWhen = "東京、品川步行秒數以站內圖或實測核對",
        ),
        TokyoWave12TimetablePending(
            scope = "transfers",
            field = "otherHubs",
            resolveWhen = "新橋、渋谷、新宿、池袋、横浜、四ツ谷、泉岳寺的轉乘步行秒數待補",
        ),
    )

    /** The whole contract, as the JSON holds it. */
    val document: TokyoWave12TimetableDocument
        get() = TokyoWave12TimetableDocument(
            version = VERSION,
            decision = DECISION,
            task = TASK,
            basis = BASIS,
            lines = LINES,
            loop = LOOP,
            airport = AIRPORT,
            shinkansen = SHINKANSEN,
            transfers = TRANSFERS,
            pendingItems = PENDING,
        )

    // Lookups

    /** A line's patterns in the contract's order; empty for a line it does not have. */
    fun servicePatterns(forLineID: String): List<TokyoWave12ServicePattern> =
        LINES.firstOrNull { it.lineID == forLineID }?.patterns.orEmpty()

    /** The pattern named [id]. */
    fun pattern(id: String): TokyoWave12ServicePattern? = LINES.flatMap { it.patterns }.firstOrNull { it.id == id }

    /**
     * [milliMinutes] thousandths of a minute as whole seconds, `null` when it is
     * not a whole number of seconds above zero and at most a day: 2,500 is 150
     * seconds, 2,501 is none.
     */
    fun wholeSeconds(milliMinutes: Int): Int? {
        val milliSeconds = milliMinutes * 60L
        if (milliSeconds <= 0 || milliSeconds > SECONDS_PER_DAY * 1_000L || milliSeconds % 1_000L != 0L) return null
        return (milliSeconds / 1_000L).toInt()
    }

    /**
     * The trains a pattern needs in service at once: a round trip of
     * [roundTripSeconds], [turnaroundSeconds] at each of its two ends (0 on the
     * loop), one train every [headwaySeconds], rounded up. `null` for a round
     * trip or headway not above zero or a turnaround below zero, or any over a
     * day.
     */
    fun requiredActiveConsists(roundTripSeconds: Int, headwaySeconds: Int, turnaroundSeconds: Int): Int? {
        if (roundTripSeconds !in 1..SECONDS_PER_DAY || headwaySeconds !in 1..SECONDS_PER_DAY ||
            turnaroundSeconds !in 0..SECONDS_PER_DAY
        ) {
            return null
        }
        val cycle = roundTripSeconds + 2 * turnaroundSeconds
        return (cycle + headwaySeconds - 1) / headwaySeconds
    }

    /**
     * The same, with the round trip in minutes and the headway in thousandths of
     * a minute; `null` when the headway is not a whole number of seconds.
     */
    fun requiredActiveConsistsByMinutes(roundTripMinutes: Int, headwayMilliMinutes: Int, minTurnaroundSeconds: Int): Int? {
        if (roundTripMinutes !in 1..MINUTES_PER_DAY) return null
        val headway = wholeSeconds(headwayMilliMinutes) ?: return null
        return requiredActiveConsists(roundTripMinutes * 60, headway, minTurnaroundSeconds)
    }

    /** The trains [pattern] needs in service in [period], `null` when it does not run then. */
    fun requiredActiveConsists(pattern: TokyoWave12ServicePattern, period: TokyoWave12TimetablePeriod): Int? {
        val service = pattern.service(period) ?: return null
        val minutes = pattern.roundTripMinutes
        // Past a day the seconds would be refused, and may not fit an Int.
        if (minutes !in 1..MINUTES_PER_DAY) return null
        return requiredActiveConsists(minutes * 60, service.headwaySeconds, pattern.minTurnaroundSeconds ?: 0)
    }

    /**
     * Departures every [headwaySeconds] from [offsetSeconds] on, in seconds past
     * the hour; empty when the headway is not above zero.
     */
    fun dispatchSchedule(headwaySeconds: Int, offsetSeconds: Int): List<Int> {
        if (headwaySeconds <= 0 || offsetSeconds !in 0 until SECONDS_PER_HOUR) return emptyList()
        return (offsetSeconds until SECONDS_PER_HOUR step headwaySeconds).toList()
    }

    /**
     * The Yamanote Line's departures one way round from the reference station
     * (Osaki) in an hour of [period], in seconds past the hour: clockwise on the
     * headway, counter-clockwise half a headway later, so the two ways never
     * leave together. Divide by 60 for the minute.
     */
    fun loopDispatchSchedule(direction: TokyoWave12LoopDirection, period: TokyoWave12TimetablePeriod): List<Int> {
        val pattern = servicePatterns(LOOP.lineID).firstOrNull { it.direction == direction && it.trunk }
        val headway = pattern?.service(period)?.headwaySeconds ?: return emptyList()
        val offset =
            if (direction == TokyoWave12LoopDirection.CLOCKWISE) 0 else LOOP.counterClockwiseOffsetSeconds[period]
        return dispatchSchedule(headway, offset)
    }

    /**
     * The walk between [fromLine] and [toLine] at [atHub], the same either way;
     * `null` for one line to itself or a pair the table does not have.
     */
    fun transferWalkSeconds(atHub: String, fromLine: String, toLine: String): Int? {
        if (fromLine == toLine) return null
        return TRANSFERS.firstOrNull { it.hub == atHub && it.lines.toSet() == setOf(fromLine, toLine) }?.seconds
    }

    /**
     * The Shinkansen platforms a hub needs in [period]: a terminal's turnaround
     * (a through station's call) over the headway, rounded up, at least one;
     * `null` for a hub without the Shinkansen.
     */
    fun shinkansenPlatformsNeeded(atHub: String, period: TokyoWave12TimetablePeriod): Int? {
        val station = SHINKANSEN.hubs.firstOrNull { it.hub == atHub } ?: return null
        val headway = SHINKANSEN.portalHeadwaySeconds[period]
        if (headway <= 0) return null
        val occupied =
            if (station.role == TokyoWave12ShinkansenRole.TERMINAL) station.minTurnaroundSeconds else station.minDwellSeconds ?: 0
        return maxOf(1, (occupied + headway - 1) / headway)
    }

    /**
     * The Shinkansen's headways through `portal-tokaido-east` in each part of
     * GameCore's day, as a region's record keeps them.
     */
    fun tokaidoPortalHeadways(): List<TokyoWave12TimetablePortalHeadway> =
        TokyoWave12TimetableServicePeriod.entries.mapNotNull { period ->
            val seconds = SHINKANSEN.portalHeadwaySeconds[TokyoWave12TimetablePeriod.of(period)].toLong()
            TokyoWave12TimetablePortalHeadway.orNull(period, outboundHeadwaySeconds = seconds, inboundHeadwaySeconds = seconds)
        }

    /**
     * Everything wrong with the tables, against themselves, decision 1478's
     * wiring ([TokyoWave12TimetableWiring], [TokyoWave12TimetableHaneda]) and
     * `BorderPortalCatalog`; empty when nothing is.
     */
    fun validateAgainstWiringSpec(): List<TokyoWave12TimetableProblem> = TokyoWave12TimetableChecker().problems()
}

// Checker

/** What the checker finds wrong. */
internal sealed interface TokyoWave12TimetableProblem {
    val detail: String

    data class Header(override val detail: String) : TokyoWave12TimetableProblem

    /** The lines are not the wiring's, in its order, with its topology. */
    data class LineMismatch(override val detail: String) : TokyoWave12TimetableProblem

    /** A headway is not decision 1425's, not whole seconds, or not a divisor of the hour. */
    data class HeadwayMismatch(override val detail: String) : TokyoWave12TimetableProblem
    data class PatternBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class RouteBroken(override val detail: String) : TokyoWave12TimetableProblem

    /**
     * The stops are not the route's (a local's), or not a strict subset with
     * both ends (an express's).
     */
    data class StopsNotSubset(override val detail: String) : TokyoWave12TimetableProblem
    data class StopsOutOfOrder(override val detail: String) : TokyoWave12TimetableProblem
    data class TurnaroundTooShort(override val detail: String) : TokyoWave12TimetableProblem
    data class ConsistsMismatch(override val detail: String) : TokyoWave12TimetableProblem

    /** The trunk patterns' trains an hour are not the line's. */
    data class FrequencyMismatch(override val detail: String) : TokyoWave12TimetableProblem
    data class LoopBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class OffsetBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class DepotBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class AirportBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class ShinkansenBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class PortalBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class TransferBroken(override val detail: String) : TokyoWave12TimetableProblem
    data class PendingBroken(override val detail: String) : TokyoWave12TimetableProblem
}

internal data class TokyoWave12TimetableChecker(
    val document: TokyoWave12TimetableDocument = TokyoWave12TimetableSpec.document,
    val wiringLines: List<TokyoWave12TimetableWiringLine> = TokyoWave12TimetableWiring.LINES,
    val interchanges: List<TokyoWave12TimetableInterchange> = TokyoWave12TimetableWiring.INTERCHANGES,
    val throughRuns: List<TokyoWave12TimetableThroughRun> = TokyoWave12TimetableWiring.THROUGH_RUNS,
    val portals: List<ShinkansenCorridorBorderPortal> = ShinkansenCorridorBorderPortalCatalog.ALL,
) {
    /** Everything wrong, each problem once. */
    fun problems(): List<TokyoWave12TimetableProblem> = (
        headerProblems() + lineProblems() + patternProblems() + frequencyProblems() + loopProblems() +
            airportProblems() + shinkansenProblems() + transferProblems() + pendingProblems()
        ).distinct()

    /**
     * The stations [pattern] runs past, in its order: the loop's order on the
     * Yamanote Line, otherwise its segments one after another, each in the
     * wiring's order and each after the first starting the spur that leaves
     * where the one before ends. `null` when it does not resolve.
     */
    fun route(pattern: TokyoWave12ServicePattern): List<String>? {
        if (pattern.direction != null) {
            val order = document.loop.order(pattern.direction)
            return if (order.size > 1) order.dropLast(1) else null
        }
        if (pattern.segments.isEmpty()) return null
        val codes = ArrayList<String>()
        var previousEnd: String? = null
        for (segment in pattern.segments) {
            val line = wiringLines.firstOrNull { it.id == segment.lineID } ?: return null
            val main = line.stations.map { it.code }
            val list = if (segment.from in main && segment.to in main) main else line.branch.map { it.code }
            val start = list.indexOf(segment.from)
            val end = list.indexOf(segment.to)
            if (start < 0 || end < 0 || start > end) return null
            if (previousEnd != null && (line.joins != previousEnd || start != 0)) return null
            codes += list.subList(start, end + 1)
            previousEnd = segment.to
        }
        return codes
    }

    /**
     * The lines with a station at [hub], in the wiring's order, and the
     * Shinkansen where it calls.
     */
    fun linesAtHub(hub: String): List<String> {
        val members = interchanges.firstOrNull { it.id == hub }?.members.orEmpty()
        val ids = wiringLines.filter { line -> line.allStations.any { it.code in members } }.map { it.id }
        return if (document.shinkansen.hubs.any { it.hub == hub }) ids + document.shinkansen.system else ids
    }

    private fun headerProblems(): List<TokyoWave12TimetableProblem> = buildList {
        if (document.decision != TokyoWave12TimetableSpec.DECISION) add(TokyoWave12TimetableProblem.Header("decision"))
        if (document.version != TokyoWave12TimetableSpec.VERSION) add(TokyoWave12TimetableProblem.Header("version"))
        if (document.task != TokyoWave12TimetableSpec.TASK) add(TokyoWave12TimetableProblem.Header("task"))
        if (document.basis.isBlank()) add(TokyoWave12TimetableProblem.Header("basis"))
    }

    /**
     * The wiring's lines in its order, its topology, decision 1425's headways,
     * and a late-night headway no shorter than the daytime one.
     */
    private fun lineProblems(): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        fun headway(detail: String) = found.add(TokyoWave12TimetableProblem.HeadwayMismatch(detail))
        if (document.lines.map { it.lineID } != wiringLines.map { it.id }) {
            found.add(TokyoWave12TimetableProblem.LineMismatch("lines"))
        }
        for (line in document.lines) {
            val wiring = wiringLines.firstOrNull { it.id == line.lineID }
            if (wiring == null) {
                found.add(TokyoWave12TimetableProblem.LineMismatch(line.lineID))
                continue
            }
            if (line.topology != wiring.topology.rawValue) {
                found.add(TokyoWave12TimetableProblem.LineMismatch("${line.lineID}|topology"))
            }
            val headways = line.headwayMilliMinutes
            if (headways.peak != wiring.peakHeadwayMilliMinutes) headway("${line.lineID}|peak")
            if (headways.offpeak != wiring.offpeakHeadwayMilliMinutes) headway("${line.lineID}|offpeak")
            if (headways.lateNight < headways.offpeak || headways.lateNight > LONGEST_HEADWAY_MILLI_MINUTES) {
                headway("${line.lineID}|lateNight")
            }
            for (period in TokyoWave12TimetablePeriod.entries) {
                val seconds = TokyoWave12TimetableSpec.wholeSeconds(headways[period])
                if (seconds == null || TokyoWave12TimetableSpec.SECONDS_PER_HOUR % seconds != 0) {
                    headway("${line.lineID}|${period.rawValue}")
                }
            }
            if (line.patterns.isEmpty()) found.add(TokyoWave12TimetableProblem.PatternBroken(line.lineID))
        }
        return found
    }

    /**
     * Each pattern: its name, route, stops, overtaking stations, turnaround and
     * trains in service.
     */
    private fun patternProblems(): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        val ids = HashSet<String>()
        for (line in document.lines) {
            val isLoop = line.topology == TokyoWave12TimetableTopology.LOOP.rawValue
            for (pattern in line.patterns) {
                val id = pattern.id
                val isNew = ids.add(id)
                if (!isNew || pattern.lineID != line.lineID || !id.startsWith("${line.lineID}|") || pattern.jaName.isEmpty()) {
                    found.add(TokyoWave12TimetableProblem.PatternBroken(id))
                }
                if ((pattern.direction != null) != isLoop ||
                    (!pattern.trunk && pattern.kind != TokyoWave12PatternKind.SHUTTLE) || pattern.peak == null
                ) {
                    found.add(TokyoWave12TimetableProblem.PatternBroken(id))
                }
                if (pattern.planningRunMinutes <= 0) {
                    found.add(TokyoWave12TimetableProblem.PatternBroken("$id|planningRunMinutes"))
                }
                val route = route(pattern)
                if (route == null) {
                    found.add(TokyoWave12TimetableProblem.RouteBroken(id))
                    continue
                }
                found += stopProblems(pattern, route)
                val turnaround = pattern.minTurnaroundSeconds
                val turnaroundRight =
                    if (isLoop) turnaround == null else (turnaround ?: 0) >= TokyoWave12TimetableSpec.MINIMUM_TURNAROUND_SECONDS
                if (!turnaroundRight) found.add(TokyoWave12TimetableProblem.TurnaroundTooShort(id))
                for (period in TokyoWave12TimetablePeriod.entries) {
                    val service = pattern.service(period) ?: continue
                    if (service.headwaySeconds <= 0 || TokyoWave12TimetableSpec.SECONDS_PER_HOUR % service.headwaySeconds != 0) {
                        found.add(TokyoWave12TimetableProblem.HeadwayMismatch("$id|${period.rawValue}"))
                        continue
                    }
                    if (TokyoWave12TimetableSpec.requiredActiveConsists(pattern, period) != service.activeConsists) {
                        found.add(TokyoWave12TimetableProblem.ConsistsMismatch("$id|${period.rawValue}"))
                    }
                }
            }
        }
        return found
    }

    /**
     * Stops in the route's order; a local's every station, an express's a strict
     * subset with both ends; overtaking at stations between the ends.
     */
    private fun stopProblems(pattern: TokyoWave12ServicePattern, route: List<String>): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        val id = pattern.id
        val positions = pattern.stops.map { route.indexOf(it) }
        if (positions.any { it < 0 } || pattern.stops.isEmpty()) found.add(TokyoWave12TimetableProblem.StopsNotSubset(id))
        val known = positions.filter { it >= 0 }
        if (known.zipWithNext().any { (a, b) -> a >= b }) found.add(TokyoWave12TimetableProblem.StopsOutOfOrder(id))
        val stopsRight = if (pattern.kind.stopsEverywhere) {
            pattern.stops == route
        } else {
            pattern.stops.size < route.size && pattern.stops.firstOrNull() == route.firstOrNull() &&
                pattern.stops.lastOrNull() == route.lastOrNull()
        }
        if (!stopsRight) found.add(TokyoWave12TimetableProblem.StopsNotSubset(id))
        val inner = route.drop(1).dropLast(1).toSet()
        if (pattern.overtakeAt.toSet().size != pattern.overtakeAt.size || pattern.overtakeAt.any { it !in inner }) {
            found.add(TokyoWave12TimetableProblem.StopsNotSubset("$id|overtakeAt"))
        }
        return found
    }

    /**
     * In each part of the day the trunk patterns' trains an hour add up to the
     * line's (each way round on the loop).
     */
    private fun frequencyProblems(): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        val hour = TokyoWave12TimetableSpec.SECONDS_PER_HOUR
        for (line in document.lines) {
            val trunk = line.patterns.filter { it.trunk }
            val streams = if (line.topology == TokyoWave12TimetableTopology.LOOP.rawValue) {
                TokyoWave12LoopDirection.entries.map { direction -> trunk.filter { it.direction == direction } }
            } else {
                listOf(trunk)
            }
            for (period in TokyoWave12TimetablePeriod.entries) {
                val headway = TokyoWave12TimetableSpec.wholeSeconds(line.headwayMilliMinutes[period]) ?: continue
                if (hour % headway != 0) continue
                if (streams.any { stream -> stream.sumOf { it.trainsPerHour(period) } != hour / headway }) {
                    found.add(TokyoWave12TimetableProblem.FrequencyMismatch("${line.lineID}|${period.rawValue}"))
                }
            }
        }
        return found
    }

    /**
     * The loop: the wiring's only loop line, both ways round closed from the
     * reference station, one trunk pattern each way round the whole circuit, the
     * two ways half a headway apart, and its depots on it.
     */
    private fun loopProblems(): List<TokyoWave12TimetableProblem> {
        val loop = document.loop
        val line = wiringLines.filter { it.topology == TokyoWave12TimetableTopology.LOOP }.singleOrNull()
        if (line == null || line.id != loop.lineID) return listOf(TokyoWave12TimetableProblem.LoopBroken(loop.lineID))
        val found = ArrayList<TokyoWave12TimetableProblem>()
        fun broken(detail: String) = found.add(TokyoWave12TimetableProblem.LoopBroken(detail))
        val codes = line.stations.map { it.code }
        if (loop.referenceStation !in codes) return listOf(TokyoWave12TimetableProblem.LoopBroken(loop.referenceStation))
        fun closedFromReference(order: List<String>): List<String> {
            val start = order.indexOf(loop.referenceStation)
            return order.drop(start) + order.take(start) + loop.referenceStation
        }
        if (loop.counterClockwiseOrder != closedFromReference(codes)) broken("counterClockwiseOrder")
        if (loop.clockwiseOrder != closedFromReference(codes.reversed())) broken("clockwiseOrder")
        if (loop.clockwiseJaName != "外回り" || loop.counterClockwiseJaName != "内回り") broken("jaName")
        val patterns = document.lines.firstOrNull { it.lineID == loop.lineID }?.patterns.orEmpty()
        val services = HashMap<TokyoWave12LoopDirection, TokyoWave12ServicePattern>()
        for (direction in TokyoWave12LoopDirection.entries) {
            val way = patterns.filter { it.direction == direction && it.trunk }.singleOrNull()
            if (way == null) {
                broken(direction.rawValue)
                continue
            }
            if (way.planningRunMinutes != loop.circuitMinutes) broken("${way.id}|circuitMinutes")
            services[direction] = way
        }
        val outer = services[TokyoWave12LoopDirection.CLOCKWISE]
        val inner = services[TokyoWave12LoopDirection.COUNTER_CLOCKWISE]
        if (outer != null && inner != null) {
            for (period in TokyoWave12TimetablePeriod.entries) {
                val offset = loop.counterClockwiseOffsetSeconds[period]
                val headway = outer.service(period)?.headwaySeconds
                if (headway == null || headway != inner.service(period)?.headwaySeconds || headway % 2 != 0 || offset != headway / 2) {
                    found.add(TokyoWave12TimetableProblem.OffsetBroken(period.rawValue))
                    continue
                }
                val both = TokyoWave12TimetableSpec.dispatchSchedule(headway, 0)
                    .intersect(TokyoWave12TimetableSpec.dispatchSchedule(headway, offset).toSet())
                if (both.isNotEmpty()) found.add(TokyoWave12TimetableProblem.OffsetBroken(period.rawValue))
            }
        }
        val depots = HashSet<String>()
        for (node in loop.depotNodes) {
            val station = line.stations.firstOrNull { it.code == node.code }
            val isNew = depots.add(node.code)
            if (!isNew || station?.jaName != node.jaName || node.role !in DEPOT_ROLES || (node.sidingTracks ?: 1) <= 0) {
                found.add(TokyoWave12TimetableProblem.DepotBroken(node.code))
            }
        }
        if (loop.depotNodes.filter { it.role == "depot" }.map { it.code } != listOf(loop.referenceStation)) {
            found.add(TokyoWave12TimetableProblem.DepotBroken(loop.referenceStation))
        }
        return found
    }

    /**
     * Haneda: decision 1478's airport, line, junction and terminals; the through
     * patterns coming onto Keikyu at the through-running interchange and calling
     * at both terminals; and enough trains in the airport's busy hours.
     */
    private fun airportProblems(): List<TokyoWave12TimetableProblem> {
        val airport = document.airport
        val haneda = TokyoWave12TimetableHaneda
        val line = wiringLines.firstOrNull { it.id == airport.lineID }
        if (airport.lineID != haneda.LINE || line == null) {
            return listOf(TokyoWave12TimetableProblem.AirportBroken(airport.lineID))
        }
        val found = ArrayList<TokyoWave12TimetableProblem>()
        fun broken(detail: String) = found.add(TokyoWave12TimetableProblem.AirportBroken(detail))
        if (airport.airportKey != haneda.AIRPORT_KEY) broken("airportKey")
        val members = interchanges.firstOrNull { it.id == airport.hub }?.members.orEmpty()
        if (airport.hub != haneda.HUB || haneda.TERMINAL_1_AND_2 !in members) broken("hub")
        if (airport.junction != line.joins) broken("junction")
        if (airport.terminals != listOf(haneda.TERMINAL_3, haneda.TERMINAL_1_AND_2) ||
            line.stations.takeLast(2).map { it.code } != airport.terminals
        ) {
            broken("terminals")
        }
        val patterns = document.lines.firstOrNull { it.lineID == airport.lineID }?.patterns.orEmpty()
        val listed = patterns.filter { it.kind == TokyoWave12PatternKind.AIRPORT_THROUGH }.map { it.id }
        if (airport.throughPatterns.isEmpty() || airport.throughPatterns != listed) broken("throughPatterns")
        for (id in airport.throughPatterns) {
            val pattern = patterns.firstOrNull { it.id == id }
            val route = pattern?.let(::route)
            if (pattern == null || route == null) {
                broken(id)
                continue
            }
            val entersAtHub = throughRuns.any { it.hub == airport.throughFromHub && it.node == route.firstOrNull() }
            val callsAtBoth = pattern.stops.containsAll(airport.terminals)
            if (!entersAtHub || !callsAtBoth || airport.junction !in route) broken(id)
        }
        val windows = HashSet<String>()
        for (window in airport.peakWindows) {
            val trains = patterns.filter { haneda.TERMINAL_1_AND_2 in it.stops }.sumOf { it.trainsPerHour(window.period) }
            val isNew = windows.add(window.id)
            if (!isNew || window.fromMinute < 0 || window.fromMinute >= window.toMinute || window.toMinute > 1_440 ||
                window.minTrainsPerHour <= 0 || trains < window.minTrainsPerHour
            ) {
                broken(window.id)
            }
        }
        if (!airport.peakWindows.map { it.direction }.containsAll(TokyoWave12AirportDirection.entries)) broken("peakWindows")
        return found
    }

    /**
     * The Shinkansen: its portal in `BorderPortalCatalog` joining Tokyo to the
     * region west, its system through it, the terminal then the through
     * stations, every stand at least the cleaning turnaround.
     */
    private fun shinkansenProblems(): List<TokyoWave12TimetableProblem> {
        val link = document.shinkansen
        val found = ArrayList<TokyoWave12TimetableProblem>()
        fun broken(detail: String) = found.add(TokyoWave12TimetableProblem.ShinkansenBroken(detail))
        val portal = portals.firstOrNull { it.id == link.portal }
        if (portal == null || !portal.connects(link.region, link.westboundRegion) || link.system !in portal.systemIDs ||
            link.region != Map3DCorridorRegion.JP_TOKYO
        ) {
            found.add(TokyoWave12TimetableProblem.PortalBroken(link.portal))
        }
        if (link.westboundCalls != link.hubs.map { it.hub } || link.westboundCalls.isEmpty()) broken("westboundCalls")
        if (link.cleaningTurnaroundSeconds < TokyoWave12TimetableSpec.MINIMUM_TURNAROUND_SECONDS ||
            link.tokyoToShinagawaMinutes <= 0
        ) {
            broken("cleaningTurnaroundSeconds")
        }
        for ((index, station) in link.hubs.withIndex()) {
            val role = if (index == 0) TokyoWave12ShinkansenRole.TERMINAL else TokyoWave12ShinkansenRole.THROUGH
            val dwell = station.minDwellSeconds
            val dwellRight = if (role == TokyoWave12ShinkansenRole.TERMINAL) dwell == null else (dwell ?: 0) > 0
            if (station.role != role || !dwellRight || station.minTurnaroundSeconds < link.cleaningTurnaroundSeconds ||
                interchanges.firstOrNull { it.id == station.hub }?.jaName != station.jaName
            ) {
                broken(station.hub)
            }
        }
        val headways = link.portalHeadwaySeconds
        val ordered = headways.peak <= headways.offpeak && headways.offpeak <= headways.lateNight
        val divides = TokyoWave12TimetablePeriod.entries.all {
            headways[it] > 0 && TokyoWave12TimetableSpec.SECONDS_PER_HOUR % headways[it] == 0
        }
        if (!ordered || !divides) broken("portalHeadwaySeconds")
        return found
    }

    /**
     * Walks: two different lines of the hub, each pair once, between 30 and 900
     * seconds, and every pair at each Shinkansen hub.
     */
    private fun transferProblems(): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        val pairs = HashSet<String>()
        for (walk in document.transfers) {
            val broken = TokyoWave12TimetableProblem.TransferBroken("${walk.hub}|${walk.lines.joinToString("~")}")
            if (walk.lines.size != 2 || walk.lines[0] == walk.lines[1]) {
                found.add(broken)
                continue
            }
            val here = linesAtHub(walk.hub)
            val isNew = pairs.add("${walk.hub}|${walk.lines.sorted().joinToString("~")}")
            if (!isNew || walk.seconds !in WALK_SECONDS || walk.lines.any { it !in here }) found.add(broken)
        }
        for (station in document.shinkansen.hubs) {
            val here = linesAtHub(station.hub)
            for ((index, a) in here.withIndex()) {
                for (b in here.drop(index + 1)) {
                    if ("${station.hub}|${listOf(a, b).sorted().joinToString("~")}" !in pairs) {
                        found.add(TokyoWave12TimetableProblem.TransferBroken("${station.hub}|$a~$b"))
                    }
                }
            }
        }
        return found
    }

    /**
     * Pending: each scope and field once, nothing blank, and the items the
     * tables still owe: the official seconds, the depot tracks while any is
     * unknown, and the other interchanges' walks while they have none.
     */
    private fun pendingProblems(): List<TokyoWave12TimetableProblem> {
        val found = ArrayList<TokyoWave12TimetableProblem>()
        val fields = HashSet<String>()
        for (item in document.pendingItems) {
            val key = "${item.scope}|${item.field}"
            val isNew = fields.add(key)
            if (!isNew || item.scope.isBlank() || item.field.isBlank() || item.resolveWhen.isBlank()) {
                found.add(TokyoWave12TimetableProblem.PendingBroken(key))
            }
        }
        val owed = arrayListOf("timetable|officialStationSeconds", "shinkansen|portalRun")
        if (document.loop.depotNodes.any { it.sidingTracks == null }) owed.add("${document.loop.lineID}|depotTracks")
        val walked = document.transfers.map { it.hub }.toSet()
        if (interchanges.any { linesAtHub(it.id).size > 1 && it.id !in walked }) owed.add("transfers|otherHubs")
        for (key in owed) {
            if (key !in fields) found.add(TokyoWave12TimetableProblem.PendingBroken(key))
        }
        return found
    }

    companion object {
        /** Walks are between this and this many seconds. */
        val WALK_SECONDS: IntRange = 30..900

        /** Late-night headways are at most 30 minutes, in thousandths of a minute. */
        const val LONGEST_HEADWAY_MILLI_MINUTES: Int = 30_000

        private val DEPOT_ROLES = listOf("depot", "stabling")
    }
}

// StyleJson helpers (private to this file).

@Suppress("UNCHECKED_CAST")
private fun timetableObj(value: Any?, label: String): Map<String, Any?> =
    value as? Map<String, Any?> ?: throw IllegalArgumentException("Expected JSON object for $label")

private fun timetableList(map: Map<String, Any?>, key: String): List<Any?> =
    map[key] as? List<*> ?: throw IllegalArgumentException("Expected JSON array for $key")

private fun timetableObjs(map: Map<String, Any?>, key: String): List<Map<String, Any?>> =
    timetableList(map, key).map { timetableObj(it, key) }

private fun timetableStr(map: Map<String, Any?>, key: String): String =
    map[key] as? String ?: throw IllegalArgumentException("Expected JSON string for $key")

private fun timetableStrs(map: Map<String, Any?>, key: String): List<String> =
    timetableList(map, key).map { it as? String ?: throw IllegalArgumentException("Expected strings in $key") }

private fun timetableOptInt(map: Map<String, Any?>, key: String): Int? = map[key]?.let { value ->
    (value as? StyleJsonNumber)?.text?.toIntOrNull() ?: throw IllegalArgumentException("Expected whole number for $key")
}

private fun timetableInt(map: Map<String, Any?>, key: String): Int =
    timetableOptInt(map, key) ?: throw IllegalArgumentException("Expected whole number for $key")

/** Minutes as thousandths of a minute, exactly. */
private fun timetableMilli(map: Map<String, Any?>, key: String): Int {
    val number = map[key] as? StyleJsonNumber ?: throw IllegalArgumentException("Expected JSON number for $key")
    return try {
        BigDecimal(number.text).movePointRight(3).intValueExact()
    } catch (error: ArithmeticException) {
        throw IllegalArgumentException("$key is finer than a thousandth of a minute: ${number.text}", error)
    }
}

private fun <T : Any> timetableEnum(map: Map<String, Any?>, key: String, fromRaw: (String) -> T?): T {
    val raw = timetableStr(map, key)
    return fromRaw(raw) ?: throw IllegalArgumentException("Unknown $key: $raw")
}
