package io.github.a91453.railwaygame

/*
 * Decision 2197 (Android 1:1 port of the Codable & invariant rules in
 * `Sources/GameCore/World/GameWorld.swift`): full 91-key JSON encoding and
 * decoding (`init(from:madeBeforeSpacing:)`, `encode(to:)`), pre-version-6
 * `LegacyMap` (both `"occupied"` and `"tiles"` forms), version-compatibility
 * cleanups, decision 1101 unserved-passenger auto-heal, `ServiceLine` /
 * `ServiceDay` / `ServiceWindow` / `LinePattern` / `SavedSwitchLie` /
 * `SavedSpacingAllowance` codecs, and complete `invariantViolation()`,
 * `trafficProblem()`, `networkRuleProblem()` and `serviceProblem(of:)`.
 *
 * All new declarations live inside [GameWorldCodableEngine] to guarantee zero
 * top-level symbol collisions. Pure 64-bit integer arithmetic only (zero
 * Float/Double, zero java.time or BreakIterator). GameCore stays the sole
 * authority for a running game; change iOS first (tests lock the Swift source
 * SHA-256).
 */

internal object GameWorldCodableEngine {
    // region Saved switch lies & spacing allowances codecs

    /** Wire representation of a saved switch lie (`SavedSwitchLie`). */
    data class WireSwitchLie(
        val node: Long,
        val edges: List<Long>,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "node" to MultiRegionJson.number(node),
            "edges" to MultiRegionJson.numbers(edges),
        )

        companion object {
            fun fromJson(json: JsonValue): WireSwitchLie {
                val obj = MultiRegionJsonObject(json)
                return WireSwitchLie(node = obj.long("node"), edges = obj.longs("edges"))
            }
        }
    }

    /** Wire representation of a saved spacing allowance (`SavedSpacingAllowance`). */
    data class WireSpacingAllowance(
        val train: TrainID,
        val left: Long?,
        val stop: Int,
        val cycle: Long,
    ) : MultiRegionEncodable {
        val allowance: DepotEngine.SpacingAllowance
            get() = DepotEngine.SpacingAllowance(left = left ?: Long.MAX_VALUE, stop = stop, cycle = cycle)

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "train" to train.toJson(),
            "left" to left?.let(MultiRegionJson::number),
            "stop" to MultiRegionJson.number(stop.toLong()),
            "cycle" to MultiRegionJson.number(cycle),
        )

        companion object {
            fun of(train: TrainID, allowance: DepotEngine.SpacingAllowance): WireSpacingAllowance =
                WireSpacingAllowance(
                    train = train,
                    left = allowance.left.takeIf { it != Long.MAX_VALUE },
                    stop = allowance.stop,
                    cycle = allowance.cycle,
                )

            fun fromJson(json: JsonValue): WireSpacingAllowance {
                val obj = MultiRegionJsonObject(json)
                return WireSpacingAllowance(
                    train = TrainID.fromJson(obj.value("train")),
                    left = obj.optional("left")?.let(MultiRegionJson::asLong),
                    stop = obj.int("stop"),
                    cycle = obj.long("cycle"),
                )
            }
        }
    }

    /** Converts wire switch lies to map, returning `null` if unsorted or malformed (`GameWorld.switchLies(of:)`). */
    fun switchLiesOf(saved: List<WireSwitchLie>): MutableMap<TrackNodeID, SwitchLie>? {
        for (i in 0 until saved.size - 1) {
            if (saved[i].node >= saved[i + 1].node) return null
        }
        val lies = LinkedHashMap<TrackNodeID, SwitchLie>(saved.size)
        for (lie in saved) {
            if (lie.node < 1L || lie.edges.size != 2 || lie.edges[0] < 1L || lie.edges[0] >= lie.edges[1]) return null
            lies[TrackNodeID.node(lie.node)] = SwitchLie(lie.edges[0], lie.edges[1])
        }
        return lies
    }

    /** Converts world switch lies to sorted wire form (`GameWorld.savedSwitchLies`). */
    fun savedSwitchLies(lies: Map<TrackNodeID, SwitchLie>): List<WireSwitchLie> =
        lies.entries
            .sortedBy { it.key }
            .map { (node, lie) -> WireSwitchLie(node = node.number, edges = listOf(lie.low, lie.high)) }

    // endregion

    // region ServiceLine & schedule codecs

    fun serviceWindowToJson(window: GameWorldEngine.ServiceWindow): JsonValue = when (window) {
        GameWorldEngine.ServiceWindow.AllDay -> MultiRegionJson.text("allDay")
        is GameWorldEngine.ServiceWindow.Hours -> MultiRegionJson.obj(
            "open" to MultiRegionJson.number(window.open.toLong()),
            "close" to MultiRegionJson.number(window.close.toLong()),
        )
    }

    fun serviceWindowFromJson(json: JsonValue): GameWorldEngine.ServiceWindow {
        if (json is JsonValue.Text) {
            if (json.value != "allDay") throw MultiRegionDecodingException("Unknown service window \"${json.value}\".")
            return GameWorldEngine.ServiceWindow.AllDay
        }
        val obj = MultiRegionJsonObject(json)
        val window = GameWorldEngine.ServiceWindow.Hours(open = obj.int("open"), close = obj.int("close"))
        if (!window.isValid) {
            throw MultiRegionDecodingException("A service window opens in 0...1439 and closes after it, by 1800.")
        }
        return window
    }

    fun trainsInServiceToJson(trains: GameWorldEngine.TrainsInService): JsonValue = MultiRegionJson.obj(
        "peak" to MultiRegionJson.number(trains.peak.toLong()),
        "offPeak" to MultiRegionJson.number(trains.offPeak.toLong()),
        "low" to MultiRegionJson.number(trains.low.toLong()),
    )

    fun trainsInServiceFromJson(json: JsonValue): GameWorldEngine.TrainsInService {
        val obj = MultiRegionJsonObject(json)
        val result = GameWorldEngine.TrainsInService(
            peak = obj.int("peak"),
            offPeak = obj.int("offPeak"),
            low = obj.int("low"),
        )
        if (!result.isValid) throw MultiRegionDecodingException("Trains in service cannot be negative.")
        return result
    }

    fun targetHeadwaysToJson(headways: GameWorldEngine.TargetHeadways): JsonValue = MultiRegionJson.obj(
        "peak" to headways.peak?.let(MultiRegionJson::number),
        "offPeak" to headways.offPeak?.let(MultiRegionJson::number),
        "low" to headways.low?.let(MultiRegionJson::number),
    )

    fun targetHeadwaysFromJson(json: JsonValue): GameWorldEngine.TargetHeadways {
        val obj = MultiRegionJsonObject(json)
        fun target(key: String): Long? = if (key in obj.keys) obj.long(key) else null
        val result = GameWorldEngine.TargetHeadways(
            peak = target("peak"),
            offPeak = target("offPeak"),
            low = target("low"),
        )
        if (!result.isValid) throw MultiRegionDecodingException("A target headway is 2 to 1440 minutes.")
        return result
    }

    fun serviceDayToJson(day: GameWorldEngine.ServiceDay): JsonValue = JsonValue.Array(
        day.bands.map { band ->
            MultiRegionJson.obj(
                "start" to MultiRegionJson.number(band.start.toLong()),
                "level" to band.level.toJson(),
            )
        },
    )

    fun serviceDayFromJson(json: JsonValue): GameWorldEngine.ServiceDay {
        val bands = MultiRegionJson.list(json) { item ->
            val obj = MultiRegionJsonObject(item)
            GameWorldEngine.ServiceDay.Band(
                start = obj.int("start"),
                level = obj.enum("level"),
            )
        }
        val day = GameWorldEngine.ServiceDay(bands)
        if (!day.isValid) {
            throw MultiRegionDecodingException("A service day's bands start at minute 0 and strictly increase within the day.")
        }
        return day
    }

    fun lineColorToJson(color: GameWorldEngine.LineColor): JsonValue = MultiRegionJson.number(color.rgb.toLong())

    fun lineColorFromJson(json: JsonValue): GameWorldEngine.LineColor {
        val rgb = MultiRegionJson.asLong(json)
        if (rgb !in 0L..0xFF_FFFFL) throw MultiRegionDecodingException("A line colour is 0 to 0xFFFFFF.")
        return GameWorldEngine.LineColor.of(rgb.toInt())
            ?: throw MultiRegionDecodingException("A line colour is 0 to 0xFFFFFF.")
    }

    fun lineCodeToJson(code: GameWorldEngine.LineCode): JsonValue = MultiRegionJson.text(code.text)

    fun lineCodeFromJson(json: JsonValue): GameWorldEngine.LineCode =
        GameWorldEngine.LineCode.of(MultiRegionJson.asText(json))
            ?: throw MultiRegionDecodingException(
                "A line code is one to ${GameWorldEngine.LINE_CODE_MAXIMUM_LENGTH} capital letters A to Z and digits.",
            )

    fun linePatternToJson(pattern: GameWorldEngine.LinePattern): JsonValue = MultiRegionJson.obj(
        "calls" to MultiRegionJson.numbers(pattern.calls.map { it.toLong() }),
        "routePreferences" to if (pattern.routePreferences.isNotEmpty()) MultiRegionJson.array(pattern.routePreferences) else null,
        "trainsInService" to trainsInServiceToJson(pattern.trainsInService),
        "targetHeadways" to if (pattern.targetHeadways != GameWorldEngine.TargetHeadways.NONE) {
            targetHeadwaysToJson(pattern.targetHeadways)
        } else {
            null
        },
        "trains" to if (pattern.trains.isNotEmpty()) MultiRegionJson.array(pattern.trains) else null,
        "lastDispatch" to pattern.lastDispatch?.toJson(),
    )

    fun linePatternFromJson(json: JsonValue): GameWorldEngine.LinePattern {
        val obj = MultiRegionJsonObject(json)
        val calls = obj.list("calls") {
            val v = MultiRegionJson.asLong(it)
            if (v !in Int.MIN_VALUE..Int.MAX_VALUE) throw MultiRegionDecodingException("Call index out of range.")
            v.toInt()
        }
        val routePreferences = if ("routePreferences" in obj.keys) {
            obj.list("routePreferences", LineRoutePreferenceEngine.LineRoutePreference::fromJson)
        } else {
            emptyList()
        }
        val trainsInService = trainsInServiceFromJson(obj.value("trainsInService"))
        val targetHeadways = if ("targetHeadways" in obj.keys) {
            targetHeadwaysFromJson(obj.value("targetHeadways"))
        } else {
            GameWorldEngine.TargetHeadways.NONE
        }
        val trains = if ("trains" in obj.keys) obj.list("trains", TrainID::fromJson) else emptyList()
        val lastDispatch = if ("lastDispatch" in obj.keys) GameTime.fromJson(obj.value("lastDispatch")) else null

        if (!GameWorldEngine.LinePattern.isCallList(calls, stopCount = Int.MAX_VALUE)) {
            throw MultiRegionDecodingException("A pattern calls at two stops or more, in strictly increasing order.")
        }
        val routeKeys = routePreferences.map { it.from to it.to }
        val adjacentPairs = calls.zipWithNext()
        val routesOk = routeKeys.toSet().size == routeKeys.size && routePreferences.all { route ->
            route.lane == null && adjacentPairs.any { (a, b) ->
                (a == route.from && b == route.to) || (b == route.from && a == route.to)
            }
        }
        if (!routesOk) {
            throw MultiRegionDecodingException("Pattern preferences must name distinct directed adjacent calls, with no lane.")
        }
        if (!trains.zipWithNext().all { (a, b) -> a < b }) {
            throw MultiRegionDecodingException("A pattern's trains must be listed once each, in ascending order.")
        }
        if ((lastDispatch?.seconds ?: 0L) < 0L) {
            throw MultiRegionDecodingException("A pattern cannot have sent a train out before second 0.")
        }
        return GameWorldEngine.LinePattern(
            calls = calls,
            routePreferences = routePreferences,
            trainsInService = trainsInService,
            targetHeadways = targetHeadways,
            trains = trains,
            lastDispatch = lastDispatch,
        )
    }

    fun serviceLineToJson(line: GameWorldEngine.ServiceLine): JsonValue = MultiRegionJson.obj(
        "id" to line.id.toJson(),
        "name" to MultiRegionJson.text(line.name),
        "stops" to MultiRegionJson.array(line.stops),
        "routePreferences" to if (line.routePreferences.isNotEmpty()) MultiRegionJson.array(line.routePreferences) else null,
        "performance" to if (line.performance != TrainPerformance.STANDARD) line.performance.toJson() else null,
        "window" to serviceWindowToJson(line.window),
        "trainsInService" to trainsInServiceToJson(line.trainsInService),
        "targetHeadways" to if (line.targetHeadways != GameWorldEngine.TargetHeadways.NONE) {
            targetHeadwaysToJson(line.targetHeadways)
        } else {
            null
        },
        "trains" to if (line.trains.isNotEmpty()) MultiRegionJson.array(line.trains) else null,
        "lastDispatch" to line.lastDispatch?.toJson(),
        "patterns" to if (line.patterns.isNotEmpty()) JsonValue.Array(line.patterns.map(::linePatternToJson)) else null,
        "ring" to if (line.isRing) JsonValue.Bool(true) else null,
        "outerLastDispatch" to line.outerLastDispatch?.toJson(),
        "color" to line.color?.let(::lineColorToJson),
        "code" to line.code?.let(::lineCodeToJson),
        "freight" to if (line.isFreight) JsonValue.Bool(true) else null,
        "keepsRight" to if (line.keepsRight) JsonValue.Bool(true) else null,
        "deadheadDistance" to if (line.deadheadDistance > 0L) MultiRegionJson.number(line.deadheadDistance) else null,
        "dwellSeconds" to line.dwellSeconds?.let(MultiRegionJson::number),
        "depot" to if (line.depots.size == 1) line.depots[0].toJson() else null,
        "depots" to if (line.depots.size > 1) MultiRegionJson.array(line.depots) else null,
        "dispatchPattern" to if (line.dispatchPattern != DispatchPattern.Even) line.dispatchPattern.toJson() else null,
        "endLastDispatch" to line.endLastDispatch?.toJson(),
        "opensPair" to if (line.opensPair) JsonValue.Bool(true) else null,
        "runs" to if (line.hasRuns) MultiRegionJson.array(line.runs) else null,
        "runDays" to if (line.hasRuns && line.runDays.any { it != null }) {
            JsonValue.Array(line.runDays.map { day -> day?.let(MultiRegionJson::number) ?: JsonValue.Null })
        } else {
            null
        },
        "runHours" to if (line.hasRuns) line.runHours?.toJson() else null,
        "outboundMelody" to line.outboundMelody?.toJson(),
        "inboundMelody" to line.inboundMelody?.toJson(),
    )

    fun serviceLineFromJson(json: JsonValue): GameWorldEngine.ServiceLine {
        val obj = MultiRegionJsonObject(json)
        val id = GameWorldEngine.LineID.fromJson(obj.value("id"))
        val name = obj.text("name")
        val stops = obj.list("stops", StationID::fromJson)
        val routePreferences = if ("routePreferences" in obj.keys) {
            obj.list("routePreferences", LineRoutePreferenceEngine.LineRoutePreference::fromJson)
        } else {
            emptyList()
        }
        val performance = if ("performance" in obj.keys) {
            TrainPerformance.fromJson(obj.value("performance"))
        } else {
            TrainPerformance.STANDARD
        }
        val window = serviceWindowFromJson(obj.value("window"))
        val trainsInService = trainsInServiceFromJson(obj.value("trainsInService"))
        val targetHeadways = if ("targetHeadways" in obj.keys) {
            targetHeadwaysFromJson(obj.value("targetHeadways"))
        } else {
            GameWorldEngine.TargetHeadways.NONE
        }
        val trains = if ("trains" in obj.keys) obj.list("trains", TrainID::fromJson) else emptyList()
        val lastDispatch = if ("lastDispatch" in obj.keys) GameTime.fromJson(obj.value("lastDispatch")) else null
        val patterns = if ("patterns" in obj.keys) obj.list("patterns", ::linePatternFromJson) else emptyList()
        val isRing = if ("ring" in obj.keys) obj.bool("ring") else false
        val outerLastDispatch = if ("outerLastDispatch" in obj.keys) GameTime.fromJson(obj.value("outerLastDispatch")) else null
        val color = if ("color" in obj.keys) lineColorFromJson(obj.value("color")) else null
        val code = if ("code" in obj.keys) lineCodeFromJson(obj.value("code")) else null
        val runs = if ("runs" in obj.keys) obj.list("runs", LineRunsEngine.LineRun::fromJson) else emptyList()
        val runDays = if ("runDays" in obj.keys) {
            obj.list("runDays") { item -> if (item == JsonValue.Null) null else MultiRegionJson.asLong(item) }
        } else {
            List(runs.size) { null }
        }
        val runHours = obj.optional("runHours")?.let(LineRunsEngine.LineRunHours::fromJson)
        val outboundMelody = if ("outboundMelody" in obj.keys) AssignedDepartureMelody.fromJson(obj.value("outboundMelody")) else null
        val inboundMelody = if ("inboundMelody" in obj.keys) AssignedDepartureMelody.fromJson(obj.value("inboundMelody")) else null
        if (runHours != null && (runs.isEmpty() || !runHours.isValid)) {
            throw MultiRegionDecodingException(
                "Line ${id.rawValue}: run hours only on a line with runs, the first departure from 0 to the last, before the second midnight.",
            )
        }
        val isFreight = obj.optional("freight")?.let(::asBool) ?: false
        val keepsRight = obj.optional("keepsRight")?.let(::asBool) ?: false
        if ("keepsRight" in obj.keys && !keepsRight) {
            throw MultiRegionDecodingException("Line ${id.rawValue}: \"keepsRight\" is written only as true.")
        }
        val deadheadDistance = obj.optional("deadheadDistance")?.let(MultiRegionJson::asLong) ?: 0L
        if (deadheadDistance < 0L || ("deadheadDistance" in obj.keys && deadheadDistance <= 0L)) {
            throw MultiRegionDecodingException("Line ${id.rawValue}'s empty running is a positive distance, or not written.")
        }
        val dwellSeconds = if ("dwellSeconds" in obj.keys) obj.long("dwellSeconds") else null
        if (dwellSeconds != null && dwellSeconds !in GameWorldEngine.LINE_DWELL_RANGE) {
            throw MultiRegionDecodingException(
                "Line ${id.rawValue}'s dwell must be ${GameWorldEngine.LINE_DWELL_RANGE.first} to ${GameWorldEngine.LINE_DWELL_RANGE.last} seconds.",
            )
        }
        val depots: List<StationID> = when {
            "depot" in obj.keys -> {
                val depot = StationID.fromJson(obj.value("depot"))
                if ("depots" in obj.keys) {
                    throw MultiRegionDecodingException("Line ${id.rawValue} has both \"depot\" and \"depots\".")
                }
                listOf(depot)
            }
            "depots" in obj.keys -> {
                val list = obj.list("depots", StationID::fromJson)
                if (list.size <= 1 || list.toSet().size != list.size) {
                    throw MultiRegionDecodingException("Line ${id.rawValue}'s \"depots\" are two or more, none twice.")
                }
                list
            }
            else -> emptyList()
        }
        if (!GameWorldEngine.ServiceLine.isStopList(stops)) {
            throw MultiRegionDecodingException("Line ${id.rawValue} needs two stops or more, none twice in a row.")
        }
        var dispatchPattern = obj.optional("dispatchPattern")?.let(DispatchPattern::fromJson) ?: DispatchPattern.Even
        var endLastDispatch = obj.optional("endLastDispatch")?.let(GameTime::fromJson)
        var opensPair = obj.optional("opensPair")?.let(::asBool) ?: false
        if (!dispatchPattern.isValid || ("dispatchPattern" in obj.keys && dispatchPattern == DispatchPattern.Even)) {
            throw MultiRegionDecodingException("Line ${id.rawValue}'s dispatch pattern is not one a line can have, or is written though even.")
        }
        if ((endLastDispatch != null && dispatchPattern != DispatchPattern.FromBothEnds) ||
            (endLastDispatch?.seconds ?: 0L) < 0L
        ) {
            throw MultiRegionDecodingException("Line ${id.rawValue}: only a line sending trains from both ends has a last stop's dispatch, never before second 0.")
        }
        if (("opensPair" in obj.keys && !opensPair) || (opensPair && dispatchPattern.staggerMinutes == null)) {
            throw MultiRegionDecodingException("Line ${id.rawValue}: only a staggered line has an open pair, written as true.")
        }
        if ((isRing || runs.isNotEmpty()) && dispatchPattern != DispatchPattern.Even) {
            dispatchPattern = DispatchPattern.Even
            endLastDispatch = null
            opensPair = false
        }
        if (!trains.zipWithNext().all { (a, b) -> a < b }) {
            throw MultiRegionDecodingException("Line ${id.rawValue}'s trains must be listed once each, in ascending order.")
        }
        if ((lastDispatch?.seconds ?: 0L) < 0L) {
            throw MultiRegionDecodingException("Line ${id.rawValue} cannot have sent a train out before second 0.")
        }
        if (!patterns.all { GameWorldEngine.LinePattern.isCallList(it.calls, stopCount = stops.size) }) {
            throw MultiRegionDecodingException("Line ${id.rawValue} has a pattern calling at a stop it does not have.")
        }
        val line = GameWorldEngine.ServiceLine(
            id = id,
            name = name,
            stops = stops,
            routePreferences = routePreferences,
            performance = performance,
            window = window,
            trainsInService = trainsInService,
            targetHeadways = targetHeadways,
            trains = trains,
            lastDispatch = lastDispatch,
            patterns = patterns,
            isRing = isRing,
            outerLastDispatch = outerLastDispatch,
            color = color,
            code = code,
            runs = runs,
            runDays = runDays,
            isFreight = isFreight,
            keepsRight = keepsRight,
            deadheadDistance = deadheadDistance,
            dwellSeconds = dwellSeconds,
            depots = depots,
            dispatchPattern = dispatchPattern,
            endLastDispatch = endLastDispatch,
            opensPair = opensPair,
            runHours = runHours,
            outboundMelody = outboundMelody,
            inboundMelody = inboundMelody,
        )
        if (!line.validRoutePreferences) {
            throw MultiRegionDecodingException("Route preferences must name distinct directed legs of their service and its destination station.")
        }
        if (isRing) {
            val allEven = GameWorldEngine.ServiceLevel.entries.all { trainsInService[it] % 2 == 0 }
            if (!GameWorldEngine.ServiceLine.isRingStopList(stops) || patterns.isNotEmpty() || dispatchPattern != DispatchPattern.Even || !allEven) {
                throw MultiRegionDecodingException("Ring ${id.rawValue} needs three stops or more, not the same first and last, no patterns and even train counts.")
            }
        } else if ("ring" in obj.keys) {
            throw MultiRegionDecodingException("Only a ring has \"ring\".")
        }
        if ((!isRing && outerLastDispatch != null) || (outerLastDispatch?.seconds ?: 0L) < 0L) {
            throw MultiRegionDecodingException("Line ${id.rawValue}: only a ring sends trains out the outer way, never before second 0.")
        }
        val runsPresent = "runs" in obj.keys
        val runsOk = (if (runsPresent) runs.isNotEmpty() else "runDays" !in obj.keys) &&
            line.canHave(runs) &&
            runDays.size == runs.size &&
            runDays.all { (it ?: 0L) >= 0L }
        if (!runsOk) {
            throw MultiRegionDecodingException(
                "Line ${id.rawValue}'s runs must be its own, going one way round on a ring and with no way on any other line, on a line with no patterns that calls at no station twice, each with the day it last ran.",
            )
        }
        return line
    }

    // endregion

    // region Pre-version-6 LegacyMap decoder

    /**
     * Decodes a pre-version-6 `"map"` object into its [CatalogWorldBounds]
     * (`GameWorld.LegacyMap`, decisions 48, 51, 54).
     */
    fun decodeLegacyMap(json: JsonValue): CatalogWorldBounds {
        val obj = MultiRegionJsonObject(json)
        val width = obj.int("width")
        val height = obj.int("height")
        val sides = 1..GameWorldEngine.LEGACY_MAXIMUM_TILES
        if (width !in sides || height !in sides) {
            throw MultiRegionDecodingException("${width}x$height is not a size a map can have.")
        }
        fun decodeTile(tileJson: JsonValue) {
            val tileObj = MultiRegionJsonObject(tileJson)
            if (tileObj.keys.size != 1) throw MultiRegionDecodingException("A tile is exactly one kind.")
            when (val kind = tileObj.keys.first()) {
                "empty" -> MultiRegionJsonObject(tileObj.value(kind))
                "track", "turnout", "crossing", "station" -> throw MultiRegionDecodingException(
                    "A map with grid track or a station on a tile (\"$kind\") is no longer supported: the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
                else -> throw MultiRegionDecodingException("$kind is not a kind of tile.")
            }
        }
        val hasOccupied = "occupied" in obj.keys
        val hasTiles = "tiles" in obj.keys
        when {
            hasOccupied && !hasTiles -> {
                val occupied = obj.list("occupied") { entryJson ->
                    val entry = MultiRegionJsonObject(entryJson)
                    val x = entry.int("x")
                    val y = entry.int("y")
                    decodeTile(entry.value("tile"))
                    x to y
                }
                occupied.firstOrNull()?.let { (x, y) ->
                    if (x !in 0 until width || y !in 0 until height) {
                        throw MultiRegionDecodingException("Tile ($x, $y) lies off the ${width}x$height map.")
                    }
                    throw MultiRegionDecodingException("Tile ($x, $y) is listed as occupied but empty.")
                }
            }
            !hasOccupied && hasTiles -> {
                val tiles = obj.list("tiles") { tileJson ->
                    decodeTile(tileJson)
                    Unit
                }
                if (tiles.size != width * height) {
                    throw MultiRegionDecodingException("Tile count ${tiles.size} does not match a valid ${width}x$height map.")
                }
            }
            hasOccupied && hasTiles -> throw MultiRegionDecodingException("A map has its occupied tiles or every tile, not both.")
            else -> throw MultiRegionDecodingException("A map needs its occupied tiles.")
        }
        val w = Math.multiplyExact(width.toLong(), GameWorldEngine.LEGACY_TILE_LENGTH)
        val h = Math.multiplyExact(height.toLong(), GameWorldEngine.LEGACY_TILE_LENGTH)
        return when (val b = WorldBoundsEngine.create(w, h)) {
            is GameErrorOutcome.Done -> b.value
            is GameErrorOutcome.Refused -> throw MultiRegionDecodingException("Legacy map bounds out of range.")
        }
    }

    // endregion

    // region GameWorld decode & encode

    /**
     * Decodes a [GameWorldEngine.GameWorld] from JSON text, mirroring
     * `GameWorld.init(from:madeBeforeSpacing:)` across all 91 CodingKeys.
     */
    fun decode(
        text: String,
        madeBeforeSpacing: Boolean = false,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameWorldEngine.GameWorld = decode(MultiRegionJson.parse(text), madeBeforeSpacing = madeBeforeSpacing, ops = ops)

    /** Decodes a [GameWorldEngine.GameWorld] from [JsonValue] (`GameWorld.init(from:madeBeforeSpacing:)`). */
    fun decode(
        json: JsonValue,
        madeBeforeSpacing: Boolean = false,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): GameWorldEngine.GameWorld {
        val obj = MultiRegionJsonObject(json)
        val hasBounds = "bounds" in obj.keys
        val hasMap = "map" in obj.keys
        val bounds: CatalogWorldBounds = when {
            hasBounds && !hasMap -> WorldBoundsEngine.fromJson(obj.value("bounds"))
            !hasBounds && hasMap -> decodeLegacyMap(obj.value("map"))
            else -> throw MultiRegionDecodingException(
                "A world has its bounds (\"bounds\"), or, in a save before version 6, its map (\"map\"): exactly one of them.",
            )
        }
        val stations = obj.list("stations", Station::fromJson).toMutableList()
        val trains = obj.list("trains") { Train.fromJson(it, ops::canBuildRunCurve) }.toMutableList()
        val clock = GameClock.fromJson(obj.value("clock"))
        val economy = GameEconomy.fromJson(obj.value("economy"))
        val nextStationID = obj.long("nextStationID")
        val nextTrainID = obj.long("nextTrainID")
        val lines = if ("lines" in obj.keys) obj.list("lines", ::serviceLineFromJson).toMutableList() else mutableListOf()
        val nextLineID = if ("nextLineID" in obj.keys) obj.long("nextLineID") else 1L
        val serviceDay = if ("serviceDay" in obj.keys) serviceDayFromJson(obj.value("serviceDay")) else GameWorldEngine.ServiceDay.STANDARD
        val network = if ("network" in obj.keys) {
            RailwayNetworkEngine.RailwayNetwork.fromJson(obj.value("network"))
        } else {
            RailwayNetworkEngine.RailwayNetwork()
        }
        val isTrafficControlEnabled = if ("trafficControl" in obj.keys) obj.bool("trafficControl") else false
        val passengers = if ("passengers" in obj.keys) {
            obj.list("passengers", StationPassengers::fromJson).toMutableList()
        } else {
            mutableListOf()
        }
        val riders = if ("riders" in obj.keys) {
            obj.list("riders", BoardingEngine.TrainRiders::fromJson).toMutableList()
        } else {
            mutableListOf()
        }
        val passengerRoutingMode = if ("passengerRoutingMode" in obj.keys) {
            MultiRegionJson.asEnum<PaxJourneyRoutingMode>(obj.value("passengerRoutingMode"))
        } else {
            PaxJourneyRoutingMode.DIRECT
        }
        val weeklyDemand = if ("weeklyDemand" in obj.keys) obj.bool("weeklyDemand") else false
        val busSubsidies = if ("busSubsidies" in obj.keys) obj.bool("busSubsidies") else false
        val busSatisfactionFeedback = if ("busSatisfactionFeedback" in obj.keys) obj.bool("busSatisfactionFeedback") else false
        val transitDisruptions = if ("transitDisruptions" in obj.keys) obj.bool("transitDisruptions") else false
        val tidalDemand = obj.optional("tidalDemand")?.let(::asBool) ?: false
        val passengerPatience = obj.optional("passengerPatience")?.let(::asBool) ?: false
        val annualTaxes = obj.optional("annualTaxes")?.let(::asBool) ?: false
        val modeShift = obj.optional("modeShift")?.let(ModeShift::fromJson)
        val demandEvents = if ("demandEvents" in obj.keys) DemandEventSchedule.fromJson(obj.value("demandEvents")) else null
        val disruptions = obj.optional("disruptions")?.let(HolidayDisruptions::fromJson)
        val townGrowth = if ("townGrowth" in obj.keys) TownGrowth.fromJson(obj.value("townGrowth")) else null
        val passengerRouteBalances = if ("passengerRouteBalances" in obj.keys) {
            obj.list("passengerRouteBalances", PaxJourneyRouteBalance::fromJson).toMutableList()
        } else {
            mutableListOf()
        }
        // Pre-#366 compatibility: drop balances listing a journey twice.
        passengerRouteBalances.removeAll { it.journeys.toSet().size != it.journeys.size }

        var accounts = if ("accounts" in obj.keys) CompanyAccounts.fromJson(obj.value("accounts")) else CompanyAccounts()
        // Decision 315 compatibility: drop orphan acquiredLine assets whose line is gone.
        val lineIDs = lines.mapTo(HashSet()) { it.id.rawValue }
        if (accounts.assets.any { it.kind == BuildingSaleAssetKind.ACQUIRED_LINE && it.owner !in lineIDs }) {
            accounts = accounts.copy(
                assets = accounts.assets.filterNot { it.kind == BuildingSaleAssetKind.ACQUIRED_LINE && it.owner !in lineIDs },
            )
        }
        val geoAnchor = if ("geoAnchor" in obj.keys) GeoAnchorEngine.fromJson(obj.value("geoAnchor")) else null
        val geoAnchorBounds = obj.optional("geoAnchorBounds")?.let(WorldBoundsEngine::fromJson)
        val land = if ("land" in obj.keys) CityLand.fromJson(obj.value("land")) else CityLand()
        val landBlocks: MutableList<LandBlock>? = if ("landBlocks" in obj.keys) {
            val runs = obj.list("landBlocks", LandBlockRun::fromJson)
            val maxBlocks = Math.multiplyExact(LandBlocksEngine.blockRows(bounds), LandBlocksEngine.blockColumns(bounds))
            if (!LandBlockRun.holdsAtMost(runs, maxBlocks)) {
                throw MultiRegionDecodingException("The land blocks are more blocks than the world has.")
            }
            val blocks = LandBlockRun.blocks(runs)
                ?: throw MultiRegionDecodingException("A run of land blocks is empty or too long.")
            blocks.toMutableList()
        } else {
            null
        }
        val landDemand = if ("landDemand" in obj.keys) obj.bool("landDemand") else false
        val distanceDemand = obj.optional("distanceDemand")?.let(::asBool) ?: false
        val farDemand = obj.optional("farDemand")?.let(::asBool) ?: false
        val doorCrowding = obj.optional("doorCrowding")?.let(::asBool) ?: false
        val keepLeft = obj.optional("keepLeft")?.let(::asBool) ?: false
        val switchInterlocking = obj.optional("switchInterlocking")?.let(::asBool) ?: false
        val switchLies: MutableMap<TrackNodeID, SwitchLie> = obj.optional("switchLies")?.let { rawLies ->
            val saved = MultiRegionJson.list(rawLies, WireSwitchLie::fromJson)
            val parsed = if (switchInterlocking) switchLiesOf(saved) else null
            parsed ?: throw MultiRegionDecodingException(
                "Switch lies are kept only with switch interlocking on, ordered by node, one each, with two ascending edges.",
            )
        } ?: LinkedHashMap()
        val realisticOperation = if ("realisticOperation" in obj.keys) obj.bool("realisticOperation") else false
        val blockSections = if ("blockSections" in obj.keys) obj.bool("blockSections") else false
        val curveSpeedLimits = if ("curveSpeedLimits" in obj.keys) obj.bool("curveSpeedLimits") else false
        val realCarLengths = obj.optional("realCarLengths")?.let(::asBool) ?: false
        val spacingAllowances: MutableMap<TrainID, DepotEngine.SpacingAllowance> = obj.optional("spacingAllowances")?.let { rawAllowances ->
            val saved = MultiRegionJson.list(rawAllowances, WireSpacingAllowance::fromJson)
            if (!saved.zipWithNext().all { (a, b) -> a.train < b.train }) {
                throw MultiRegionDecodingException("Spacing allowances must be ordered by train, one each.")
            }
            val map = LinkedHashMap<TrainID, DepotEngine.SpacingAllowance>(saved.size)
            for (item in saved) map[item.train] = item.allowance
            map
        } ?: LinkedHashMap()
        val flexDispatch = obj.optional("flexDispatch")?.let(::asBool) ?: false
        val rollingStockEconomics = obj.optional("rollingStockEconomics")?.let(::asBool) ?: false
        val lineAccounts = obj.optional("lineAccounts")?.let(LineAccounts::fromJson)
        val tripLog = if ("tripLog" in obj.keys) obj.list("tripLog", TrainTrip::fromJson).toMutableList() else mutableListOf()
        val acquisitions = obj.optional("acquisitions")
            ?.let { MultiRegionJson.list(it, LineAcquisitionEngine.LineAcquisition::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        if ("acquisitions" in obj.keys && acquisitions.isEmpty()) {
            throw MultiRegionDecodingException("A world is written with \"acquisitions\" only when it bought a line.")
        }
        val leftTrack = obj.optional("leftTrack")
            ?.let { MultiRegionJson.list(it, LineAcquisitionEngine.LeftTrack::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        if ("leftTrack" in obj.keys && leftTrack.isEmpty()) {
            throw MultiRegionDecodingException("A world is written with \"leftTrack\" only when a line bought left some.")
        }
        val quadTrackBindings = obj.optional("quadTrackBindings")
            ?.let { MultiRegionJson.list(it, QuadTrackBindingEngine.QuadTrackBinding::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        if ("quadTrackBindings" in obj.keys && quadTrackBindings.isEmpty()) {
            throw MultiRegionDecodingException("A world is written with \"quadTrackBindings\" only when it has some.")
        }
        val tourism = obj.optional("tourism")?.let(Tourism::fromJson)
        val driving = obj.optional("driving")?.let(DrivingRecord::fromJson)
        val cityRequests = obj.optional("cityRequests")?.let(CityRequests::fromJson)
        val decodedEconomyDepth = obj.optional("economyDepth")?.let(EconomyDepth::fromJson)
        val outsideConnections = obj.optional("outsideConnections")?.let(::asBool) ?: false
        val realTransfers = if ("realTransfers" in obj.keys) obj.bool("realTransfers") else false
        if ("realTransfers" in obj.keys && !realTransfers) {
            throw MultiRegionDecodingException("A world is written with \"realTransfers\" only when they are on.")
        }
        if (!realTransfers) {
            stations.firstOrNull { it.transferPoints > 0L }?.let { st ->
                throw MultiRegionDecodingException("Station ${st.id.rawValue} has transfer points, but real transfers are off.")
            }
        }
        val cityDemand = obj.optional("cityDemand")?.let(CityDemand::fromJson)
        val cityFootprints = obj.optional("cityFootprints")?.let(::asBool) ?: false
        val areaBuyOut = obj.optional("areaBuyOut")?.let(::asBool) ?: false
        val cityBuildings = if ("cityBuildings" in obj.keys) obj.bool("cityBuildings") else false
        val buildings = if ("buildings" in obj.keys) CityBuildings.fromJson(obj.value("buildings")) else CityBuildings.EMPTY
        val transferGroups = if ("transferGroups" in obj.keys) {
            obj.list("transferGroups", TransferGroup::fromJson).toMutableList()
        } else {
            mutableListOf()
        }
        val nextTransferGroupID = if ("nextTransferGroupID" in obj.keys) obj.long("nextTransferGroupID") else 1L
        val scenario = obj.optional("scenario")?.let(GameGoalScenarioState::fromJson)
        val careerGoal = obj.optional("careerGoal")?.let(CareerGoalState::fromJson)
        val placedBuildings = if ("placedBuildings" in obj.keys) {
            obj.list("placedBuildings", PlacedBldg::fromJson).toMutableList()
        } else {
            mutableListOf()
        }
        val nextPlacedBuildingID = if ("nextPlacedBuildingID" in obj.keys) obj.long("nextPlacedBuildingID") else 1L
        val zones = if ("zones" in obj.keys) Zoning.fromJson(obj.value("zones")) else Zoning()
        val terrain = if ("terrain" in obj.keys) TerrainEngine.fromJson(obj.value("terrain")) else LandBlockTerrain()
        val landLocations = if ("landLocations" in obj.keys) LandLocations.fromJson(obj.value("landLocations")) else LandLocations.EMPTY
        val ground = if ("ground" in obj.keys) Ground.fromJson(obj.value("ground")) else Ground.FLAT
        val freight = obj.optional("freight")?.let(FreightEngine.State::fromJson)
        val mapExpansion = obj.optional("mapExpansion")?.let(MapExpansion::fromJson)
        val wholeMapOpen = obj.optional("wholeMapOpen")?.let(::asBool) ?: false
        val decodedRuleModifiers = obj.optional("ruleModifiers")?.let(WorldRuleModifiers::fromJson) ?: WorldRuleModifiers.STANDARD
        // Decision 1854 (save version 132): written only when there is some.
        val decodedUnderground = obj.optional("underground")?.let(UndergroundLedger::fromJson) ?: UndergroundLedger.EMPTY
        if ("underground" in obj.keys && decodedUnderground == UndergroundLedger.EMPTY) {
            throw MultiRegionDecodingException("A world is written with \"underground\" only when it built something there.")
        }
        val worldExtrasBox = GameWorldEngine.WorldExtrasBox.make(
            economyDepth = decodedEconomyDepth,
            ruleModifiers = decodedRuleModifiers,
            underground = decodedUnderground,
        )
        val misbuildRefundLedger = obj.optional("misbuildRefundLedger")?.let(MisbuildRefundLedger::fromJson) ?: MisbuildRefundLedger()
        val roads = obj.optional("roads")?.let { rawRoads ->
            RoadGrid.fromJson(
                json = rawRoads,
                cellLimit = Math.multiplyExact(LandBlocksEngine.rows(bounds), LandBlocksEngine.columns(bounds)),
                blockLimit = Math.multiplyExact(LandBlocksEngine.blockRows(bounds), LandBlocksEngine.blockColumns(bounds)),
            )
        }
        val busRoutes = obj.optional("busRoutes")
            ?.let { MultiRegionJson.list(it, GameWorldEngine.BusRouteRecord::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val nextBusRouteID = obj.optional("nextBusRouteID")?.let(MultiRegionJson::asLong) ?: 1L
        val cableways = obj.optional("cableways")
            ?.let { MultiRegionJson.list(it, GameWorldEngine.CablewayRecord::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val nextCablewayID = obj.optional("nextCablewayID")?.let(MultiRegionJson::asLong) ?: 1L
        val ferryRoutes = obj.optional("ferryRoutes")
            ?.let { MultiRegionJson.list(it, GameWorldEngine.FerryRouteRecord::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val nextFerryRouteID = obj.optional("nextFerryRouteID")?.let(MultiRegionJson::asLong) ?: 1L
        val airports = obj.optional("airports")
            ?.let { MultiRegionJson.list(it, AirportEngine.Airport::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val airRoutes = obj.optional("airRoutes")
            ?.let { MultiRegionJson.list(it, GameWorldEngine.AirRouteRecord::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val nextAirRouteID = obj.optional("nextAirRouteID")?.let(MultiRegionJson::asLong) ?: 1L
        val coachStops = obj.optional("coachStops")
            ?.let { MultiRegionJson.list(it, CoachEngine.Stop::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val playerMelodies = obj.optional("playerMelodies")
            ?.let { MultiRegionJson.list(it, PlayerMelMelody::fromJson) }
            ?.toMutableList()
            ?: mutableListOf()
        val nextPlayerMelodyID = obj.optional("nextPlayerMelodyID")?.let(MultiRegionJson::asLong) ?: 1L

        // Decision 528 compatibility: drop acquisitions of previously deleted lines / bus routes.
        val busRouteIDs = busRoutes.mapTo(HashSet()) { it.id }
        acquisitions.removeAll { bought ->
            when {
                bought.line != null -> bought.line < nextLineID && bought.line !in lineIDs
                bought.busRoute != null -> bought.busRoute < nextBusRouteID && bought.busRoute !in busRouteIDs
                else -> false
            }
        }
        if (madeBeforeSpacing) {
            if (network.spacingExemptions.isNotEmpty()) {
                throw MultiRegionDecodingException("A save made before Stage F2 has no spacing exemptions.")
            }
            val pairs = GameWorldEngine.toSpacingNetwork(network).tooClosePairs()
            network.exemptFromSpacing(pairs)
        }

        val world = GameWorldEngine.GameWorld(
            bounds = bounds,
            economy = economy,
            clock = clock,
            stations = stations,
            trains = trains,
            lines = lines,
            serviceDay = serviceDay,
            network = network,
            isTrafficControlEnabled = isTrafficControlEnabled,
            passengers = passengers,
            riders = riders,
            passengerRoutingMode = passengerRoutingMode,
            weeklyDemand = weeklyDemand,
            busSubsidies = busSubsidies,
            busSatisfactionFeedback = busSatisfactionFeedback,
            transitDisruptions = transitDisruptions,
            tidalDemand = tidalDemand,
            passengerPatience = passengerPatience,
            annualTaxes = annualTaxes,
            modeShift = modeShift,
            demandEvents = demandEvents,
            disruptions = disruptions,
            townGrowth = townGrowth,
            passengerRouteBalances = passengerRouteBalances,
            accounts = accounts,
            geoAnchor = geoAnchor,
            geoAnchorBounds = geoAnchorBounds,
            land = land,
            landBlocks = landBlocks,
            landDemand = landDemand,
            distanceDemand = distanceDemand,
            farDemand = farDemand,
            doorCrowding = doorCrowding,
            keepLeft = keepLeft,
            switchInterlocking = switchInterlocking,
            switchLies = switchLies,
            realisticOperation = realisticOperation,
            blockSections = blockSections,
            curveSpeedLimits = curveSpeedLimits,
            realCarLengths = realCarLengths,
            spacingAllowances = spacingAllowances,
            flexDispatch = flexDispatch,
            rollingStockEconomics = rollingStockEconomics,
            lineAccounts = lineAccounts,
            tripLog = tripLog,
            tourism = tourism,
            driving = driving,
            cityRequests = cityRequests,
            worldExtrasBox = worldExtrasBox,
            outsideConnections = outsideConnections,
            realTransfers = realTransfers,
            acquisitions = acquisitions,
            leftTrack = leftTrack,
            quadTrackBindings = quadTrackBindings,
            roads = roads,
            busRoutes = busRoutes,
            nextBusRouteID = nextBusRouteID,
            cableways = cableways,
            nextCablewayID = nextCablewayID,
            ferryRoutes = ferryRoutes,
            nextFerryRouteID = nextFerryRouteID,
            airports = airports,
            airRoutes = airRoutes,
            nextAirRouteID = nextAirRouteID,
            coachStops = coachStops,
            playerMelodies = playerMelodies,
            nextPlayerMelodyID = nextPlayerMelodyID,
            cityDemand = cityDemand,
            freight = freight,
            cityFootprints = cityFootprints,
            areaBuyOut = areaBuyOut,
            cityBuildings = cityBuildings,
            buildings = buildings,
            transferGroups = transferGroups,
            placedBuildings = placedBuildings,
            zones = zones,
            terrain = terrain,
            landLocations = landLocations,
            ground = ground,
            scenario = scenario,
            careerGoal = careerGoal,
            mapExpansion = mapExpansion,
            wholeMapOpen = wholeMapOpen,
            misbuildRefundLedger = misbuildRefundLedger,
            nextStationID = nextStationID,
            nextTrainID = nextTrainID,
            nextLineID = nextLineID,
            nextTransferGroupID = nextTransferGroupID,
            nextPlacedBuildingID = nextPlacedBuildingID,
        )

        var problem = invariantViolation(world, ops)
        if (problem != null && problem.endsWith(GameWorldEngine.WAITING_FOR_NO_TRIP)) {
            ops.sendAwayPassengersWaitingForNoTrip(world)
            problem = invariantViolation(world, ops)
        }
        if (problem != null) throw MultiRegionDecodingException(problem)
        return world
    }

    /** Encodes [world] in exact iOS `GameWorld.encode(to:)` canonical form. */
    fun encodeToJson(world: GameWorldEngine.GameWorld): JsonValue {
        val spacing = if (world.spacingAllowances.isNotEmpty()) {
            MultiRegionJson.array(
                world.spacingAllowances.entries
                    .sortedBy { it.key }
                    .map { (train, allowance) -> WireSpacingAllowance.of(train, allowance) },
            )
        } else {
            null
        }
        return MultiRegionJson.obj(
            "bounds" to WorldBoundsEngine.toJson(world.bounds),
            "stations" to MultiRegionJson.array(world.stations),
            "trains" to MultiRegionJson.array(world.trains),
            "lines" to if (world.lines.isNotEmpty()) JsonValue.Array(world.lines.map(::serviceLineToJson)) else null,
            "serviceDay" to if (world.serviceDay != GameWorldEngine.ServiceDay.STANDARD) serviceDayToJson(world.serviceDay) else null,
            "clock" to world.clock.toJson(),
            "economy" to world.economy.toJson(),
            "nextStationID" to MultiRegionJson.number(world.nextStationID),
            "nextTrainID" to MultiRegionJson.number(world.nextTrainID),
            "nextLineID" to if (world.nextLineID != 1L) MultiRegionJson.number(world.nextLineID) else null,
            "network" to if (!world.network.isPristine) world.network.toJson() else null,
            "trafficControl" to if (world.isTrafficControlEnabled) JsonValue.Bool(true) else null,
            "passengers" to if (world.passengers.isNotEmpty()) MultiRegionJson.array(world.passengers) else null,
            "riders" to if (world.riders.isNotEmpty()) MultiRegionJson.array(world.riders) else null,
            "weeklyDemand" to if (world.weeklyDemand) JsonValue.Bool(true) else null,
            "busSubsidies" to if (world.busSubsidies) JsonValue.Bool(true) else null,
            "busSatisfactionFeedback" to if (world.busSatisfactionFeedback) JsonValue.Bool(true) else null,
            "transitDisruptions" to if (world.transitDisruptions) JsonValue.Bool(true) else null,
            "tidalDemand" to if (world.tidalDemand) JsonValue.Bool(true) else null,
            "passengerPatience" to if (world.passengerPatience) JsonValue.Bool(true) else null,
            "annualTaxes" to if (world.annualTaxes) JsonValue.Bool(true) else null,
            "modeShift" to world.modeShift?.toJson(),
            "demandEvents" to world.demandEvents?.toJson(),
            "disruptions" to world.disruptions?.toJson(),
            "townGrowth" to world.townGrowth?.toJson(),
            "passengerRoutingMode" to if (world.passengerRoutingMode != PaxJourneyRoutingMode.DIRECT) {
                world.passengerRoutingMode.toJson()
            } else {
                null
            },
            "passengerRouteBalances" to if (world.passengerRouteBalances.isNotEmpty()) {
                MultiRegionJson.array(world.passengerRouteBalances)
            } else {
                null
            },
            "accounts" to if (!world.accounts.isPristine) world.accounts.toJson() else null,
            "geoAnchor" to world.geoAnchor?.let(GeoAnchorEngine::toJson),
            "geoAnchorBounds" to world.geoAnchorBounds?.let(WorldBoundsEngine::toJson),
            "land" to if (!world.land.isEmpty) world.land.toJson() else null,
            "landBlocks" to world.landBlocks?.let { MultiRegionJson.array(LandBlockRun.runs(it)) },
            "landDemand" to if (world.landDemand) JsonValue.Bool(true) else null,
            "distanceDemand" to if (world.distanceDemand) JsonValue.Bool(true) else null,
            "farDemand" to if (world.farDemand) JsonValue.Bool(true) else null,
            "doorCrowding" to if (world.doorCrowding) JsonValue.Bool(true) else null,
            "keepLeft" to if (world.keepLeft) JsonValue.Bool(true) else null,
            "switchInterlocking" to if (world.switchInterlocking) JsonValue.Bool(true) else null,
            "switchLies" to if (world.switchLies.isNotEmpty()) MultiRegionJson.array(savedSwitchLies(world.switchLies)) else null,
            "realisticOperation" to if (world.realisticOperation) JsonValue.Bool(true) else null,
            "blockSections" to if (world.blockSections) JsonValue.Bool(true) else null,
            "curveSpeedLimits" to if (world.curveSpeedLimits) JsonValue.Bool(true) else null,
            "realCarLengths" to if (world.realCarLengths) JsonValue.Bool(true) else null,
            "spacingAllowances" to spacing,
            "flexDispatch" to if (world.flexDispatch) JsonValue.Bool(true) else null,
            "rollingStockEconomics" to if (world.rollingStockEconomics) JsonValue.Bool(true) else null,
            "lineAccounts" to world.lineAccounts?.toJson(),
            "tripLog" to if (world.tripLog.isNotEmpty()) MultiRegionJson.array(world.tripLog) else null,
            "leftTrack" to if (world.leftTrack.isNotEmpty()) MultiRegionJson.array(world.leftTrack) else null,
            "quadTrackBindings" to if (world.quadTrackBindings.isNotEmpty()) MultiRegionJson.array(world.quadTrackBindings) else null,
            "acquisitions" to if (world.acquisitions.isNotEmpty()) MultiRegionJson.array(world.acquisitions) else null,
            "tourism" to world.tourism?.toJson(),
            "driving" to world.driving?.toJson(),
            "cityRequests" to world.cityRequests?.toJson(),
            "economyDepth" to world.economyDepthState?.toJson(),
            "underground" to if (world.underground != UndergroundLedger.EMPTY) world.underground.toJson() else null,
            "outsideConnections" to if (world.outsideConnections) JsonValue.Bool(true) else null,
            "realTransfers" to if (world.realTransfers) JsonValue.Bool(true) else null,
            "cityDemand" to world.cityDemand?.toJson(),
            "freight" to world.freight?.toJson(),
            "mapExpansion" to world.mapExpansion?.toJson(),
            "wholeMapOpen" to if (world.wholeMapOpen) JsonValue.Bool(true) else null,
            "ruleModifiers" to if (world.ruleModifiers != WorldRuleModifiers.STANDARD) world.ruleModifiers.toJson() else null,
            "misbuildRefundLedger" to if (!world.misbuildRefundLedger.isEmpty) world.misbuildRefundLedger.toJson() else null,
            "roads" to world.roads?.toJson(),
            "busRoutes" to if (world.busRoutes.isNotEmpty()) MultiRegionJson.array(world.busRoutes) else null,
            "nextBusRouteID" to if (world.nextBusRouteID != 1L) MultiRegionJson.number(world.nextBusRouteID) else null,
            "airports" to if (world.airports.isNotEmpty()) MultiRegionJson.array(world.airports) else null,
            "coachStops" to if (world.coachStops.isNotEmpty()) MultiRegionJson.array(world.coachStops) else null,
            "playerMelodies" to if (world.playerMelodies.isNotEmpty()) MultiRegionJson.array(world.playerMelodies) else null,
            "nextPlayerMelodyID" to if (world.nextPlayerMelodyID != 1L) MultiRegionJson.number(world.nextPlayerMelodyID) else null,
            "cableways" to if (world.cableways.isNotEmpty()) MultiRegionJson.array(world.cableways) else null,
            "nextCablewayID" to if (world.nextCablewayID != 1L) MultiRegionJson.number(world.nextCablewayID) else null,
            "ferryRoutes" to if (world.ferryRoutes.isNotEmpty()) MultiRegionJson.array(world.ferryRoutes) else null,
            "nextFerryRouteID" to if (world.nextFerryRouteID != 1L) MultiRegionJson.number(world.nextFerryRouteID) else null,
            "airRoutes" to if (world.airRoutes.isNotEmpty()) MultiRegionJson.array(world.airRoutes) else null,
            "nextAirRouteID" to if (world.nextAirRouteID != 1L) MultiRegionJson.number(world.nextAirRouteID) else null,
            "cityFootprints" to if (world.cityFootprints) JsonValue.Bool(true) else null,
            "areaBuyOut" to if (world.areaBuyOut) JsonValue.Bool(true) else null,
            "cityBuildings" to if (world.cityBuildings) JsonValue.Bool(true) else null,
            "buildings" to if (!world.buildings.isEmpty) world.buildings.toJson() else null,
            "transferGroups" to if (world.transferGroups.isNotEmpty()) MultiRegionJson.array(world.transferGroups) else null,
            "nextTransferGroupID" to if (world.nextTransferGroupID != 1L) MultiRegionJson.number(world.nextTransferGroupID) else null,
            "scenario" to world.scenario?.toJson(),
            "careerGoal" to world.careerGoal?.toJson(),
            "placedBuildings" to if (world.placedBuildings.isNotEmpty()) MultiRegionJson.array(world.placedBuildings) else null,
            "nextPlacedBuildingID" to if (world.nextPlacedBuildingID != 1L) MultiRegionJson.number(world.nextPlacedBuildingID) else null,
            "zones" to if (!world.zones.isEmpty) world.zones.toJson() else null,
            "terrain" to if (!world.terrain.isEmpty) TerrainEngine.toJson(world.terrain) else null,
            "landLocations" to if (!world.landLocations.isEmpty) world.landLocations.toJson() else null,
            "ground" to if (world.ground.isMapped) world.ground.toJson() else null,
        )
    }

    /** Encodes [world] to canonical sorted-key JSON text (`GameWorld.encode(to:)`). */
    fun encode(world: GameWorldEngine.GameWorld): String =
        MultiRegionJson.encode(encodeToJson(world)).replace("\\/", "/")

    // endregion

    // region Invariant validation (`invariantViolation`, `trafficProblem`, `networkRuleProblem`, `serviceProblem`)

    /**
     * Checks cross-object invariants of [world] in exact Swift order
     * (`GameWorld.invariantViolation()`). Returns the first violation message,
     * or `null` when valid.
     */
    fun invariantViolation(
        world: GameWorldEngine.GameWorld,
        ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): String? {
        val stationIDs = world.stations.map { it.id.rawValue }
        if (!GameWorldEngine.isStrictlyIncreasing(stationIDs, below = world.nextStationID)) {
            return "Station IDs must be unique, ascending and below nextStationID."
        }
        if (!world.accounts.highSpeedFares.all { it.from >= 1L && it.to < world.nextStationID }) {
            return "High-speed fares must be between stations below nextStationID."
        }
        if (!GameWorldEngine.isStrictlyIncreasing(world.trains.map { it.id.rawValue }, below = world.nextTrainID)) {
            return "Train IDs must be unique, ascending and below nextTrainID."
        }
        if (!GameWorldEngine.isStrictlyIncreasing(world.lines.map { it.id.rawValue }, below = world.nextLineID)) {
            return "Line IDs must be unique, ascending and below nextLineID."
        }
        val book = world.lineAccounts
        if (book != null && !book.isValid(world.lines.mapTo(HashSet()) { it.id.rawValue }, stationIDs.toHashSet())) {
            return "The line accounts must be well formed, for lines and stations that exist."
        }
        ops.tripLogProblem(world)?.let { return it }
        ops.acquisitionsProblem(world)?.let { return it }
        GameWorldFourTrackEngine.quadTrackBindingsProblem(world)?.let { return it }
        if (!world.spacingAllowances.all { (t, a) -> t.rawValue < world.nextTrainID && a.isValid }) {
            return "Every spacing allowance must be well formed, of a train ID handed out."
        }
        ops.transferGroupProblem(world)?.let { return it }
        ops.placedBuildingProblem(world)?.let { return it }
        ops.misbuildRefundProblem(world)?.let { return it }
        ops.freightProblem(world)?.let { return it }
        ops.tourismProblem(world)?.let { return it }
        ops.drivingProblem(world)?.let { return it }
        ops.cityRequestsProblem(world)?.let { return it }
        ops.economyDepthProblem(world)?.let { return it }
        UndergroundLedgerEngine.problem(world)?.let { return it }

        val assigned = HashSet<TrainID>()
        for (line in world.lines) {
            if (!GameWorldEngine.isValidName(line.name)) return "Line ${line.id.rawValue} has an invalid name."
            line.stops.firstOrNull { GameWorldEngine.station(world, it) == null }?.let { missing ->
                return "Line ${line.id.rawValue} calls at station ${missing.rawValue}, which does not exist."
            }
            line.stops.firstOrNull { GameWorldEngine.station(world, it)?.isDepot == true }?.let { depot ->
                return "Line ${line.id.rawValue} calls at station ${depot.rawValue}, which is a depot."
            }
            line.depots.firstOrNull { GameWorldEngine.station(world, it)?.isDepot != true }?.let { depot ->
                return "Line ${line.id.rawValue}'s depot ${depot.rawValue} must be a depot station."
            }
            if (line.depots.toSet().size != line.depots.size) {
                return "Line ${line.id.rawValue} has a depot twice."
            }
            for (service in 0 until line.serviceCount) {
                for (id in line.trainsOfService(service)) {
                    val train = GameWorldEngine.train(world, id)
                        ?: return "Line ${line.id.rawValue} has train ${id.rawValue}, which does not exist."
                    if (!assigned.add(id)) return "Train ${id.rawValue} is assigned to two lines or services."
                    if (train.execution != null && train.timetablePeriod != null) {
                        return "Line ${line.id.rawValue}'s train ${id.rawValue} runs a repeating timetable."
                    }
                }
                val last = line.lastDispatchOfService(service)
                if (last != null && last > world.clock.now) {
                    return "Line ${line.id.rawValue} sent a train out after the current minute."
                }
            }
            if (line.endLastDispatch != null && line.endLastDispatch!! > world.clock.now) {
                return "Line ${line.id.rawValue} sent a train out from its last stop after the current minute."
            }
            if (line.outerLastDispatch != null && line.outerLastDispatch!! > world.clock.now) {
                return "Line ${line.id.rawValue} sent a train out the outer way after the current minute."
            }
            val (ahead, past) = addReportingOverflow(world.clock.now.seconds, LineRunsEngine.EARLIEST_DISPATCH)
            val latestRunDay = line.runDays.filterNotNull().maxOrNull()
            if (latestRunDay != null && latestRunDay > GameTime.floorDivide(if (past) Long.MAX_VALUE else ahead, GameTime.SECONDS_PER_DAY)) {
                return "Line ${line.id.rawValue} ran a run on a day that has not come."
            }
        }
        for (station in world.stations) {
            if (!GameWorldEngine.isValidName(station.name)) return "Station ${station.id.rawValue} has an invalid name."
            if (!WorldBoundsEngine.contains(world.bounds, station.point)) {
                return "Station ${station.id.rawValue} stands outside the world's bounds."
            }
        }
        if (!world.trains.all { GameWorldEngine.isValidName(it.name) }) {
            return "A train has an invalid name."
        }
        if (!world.network.nodes.all { GameWorldEngine.isInWorld(world, it.position) }) {
            return "A track node lies outside the world's bounds or beyond the heights track may have."
        }
        if (!world.network.edges.all { e -> e.curve.controlPoints.all { WorldBoundsEngine.contains(world.bounds, it) } }) {
            return "A track edge's curve leaves the world's bounds."
        }
        networkRuleProblem(world)?.let { return it }

        val trainsNet = GameWorldEngine.toRailwayTrainsNetwork(world.network)
        for (train in world.trains) {
            val badVisit = train.trafficVisits.any { visit ->
                GameWorldEngine.station(world, StationID(visit.station)) == null ||
                    visit.arrival > world.clock.now ||
                    (visit.departure != null && (visit.departure > world.clock.now || visit.departure < visit.arrival))
            }
            if (badVisit) return "Traffic visit is invalid or after the clock."
            val position = train.position
            if (position != null && !GameWorldEngine.isOnTrack(world, position)) {
                return "Train ${train.id.rawValue} is not on this map's track."
            }
            if (position != null) {
                val okTrail = trainsNet.isTrail(
                    trail = train.trailEdges.map { it.number },
                    traversal = GameWorldEngine.toInterlockingTraversal(position.traversal),
                    offset = position.offset,
                    length = train.length,
                )
                if (!okTrail) return "Train ${train.id.rawValue}'s body is not on track it could have come along."
            }
            if (!train.movement.edges.all { it.number < world.network.nextEdgeNumber }) {
                return "Train ${train.id.rawValue}'s path names an edge that was never built."
            }
            val end = train.movement.end
            if (end != null && position != null) {
                val last = world.network.edge(train.movement.edges.lastOrNull() ?: position.traversal.edge)
                if (last != null && end >= last.length) {
                    return "Train ${train.id.rawValue}'s path stops beyond the end of its last edge."
                }
            }
            train.timetable.firstOrNull { GameWorldEngine.station(world, it.station) == null }?.let { stop ->
                return "Train ${train.id.rawValue}'s timetable names station ${stop.station.rawValue}, which does not exist."
            }
            serviceProblem(world, train)?.let { return it }
            val times = train.times
            if (times != null) {
                val doorOpenAfter = times.exchangeEnd != null &&
                    GameWorldEngine.saturatingPlus(times.arrival, ServiceDwellEngine.DOOR_OPENING) > world.clock.now
                if (times.latest(throwing = GameWorldEngine.SWITCH_THROW_SECONDS) > world.clock.now || doorOpenAfter) {
                    return "Train ${train.id.rawValue}'s service times are after the clock."
                }
            }
        }
        (
            trafficProblem(world, ops)
                ?: ops.passengerProblem(world)
                ?: ops.riderProblem(world)
                ?: ops.accountsProblem(world)
                ?: ops.scenarioProblem(world)
                ?: ops.careerGoalProblem(world)
                ?: ops.demandEventProblem(world)
                ?: ops.townGrowthProblem(world)
            )?.let { return it }
        (
            ops.mapGrowthProblem(world)
                ?: ops.landProblem(world)
                ?: ops.landBlocksProblem(world)
                ?: ops.buildingProblem(world)
                ?: ops.zonesProblem(world)
                ?: ops.landLocationsProblem(world)
                ?: ops.terrainProblem(world)
                ?: ops.groundProblem(world)
                ?: ops.mapExpansionProblem(world)
                ?: ops.roadsProblem(world)
            )?.let { return it }
        return ops.busRoutesProblem(world)
            ?: ops.cablewaysProblem(world)
            ?: ops.ferryRoutesProblem(world)
            ?: ops.airportsProblem(world)
            ?: ops.airRoutesProblem(world)
            ?: ops.coachStopsProblem(world)
            ?: ops.playerMelodiesProblem(world)
    }

    /** Traffic control reservation invariant check (`GameWorld.trafficProblem()`). */
    fun trafficProblem(
        world: GameWorldEngine.GameWorld,
        @Suppress("UNUSED_PARAMETER") ops: GameWorldEngine.ExternalOps = GameWorldEngine.DefaultOps.INSTANCE,
    ): String? {
        if (!world.isTrafficControlEnabled) {
            return if (world.trains.all { it.reservation.isEmpty() }) null else "A train has a reservation while traffic control is off."
        }
        val rnWorld = GameWorldEngine.toRouteNeedsWorld(world)
        val held = mutableListOf<Pair<TrainID, Set<TrackResource>>>()
        for (train in world.trains) {
            if (train.position == null) continue
            val id = train.id.rawValue
            val envelope = RouteNeedsEngine.routeEnvelope(world.network, train)
            if (envelope.moves == train.reservation.isEmpty()) {
                return if (envelope.moves) {
                    "Train $id has a way left to go under traffic control but no reservation."
                } else {
                    "Train $id stands but keeps a reservation."
                }
            }
            val resSet = train.reservation.toHashSet()
            if (envelope.moves && !resSet.containsAll(envelope.resources)) {
                val following = RouteFollowingEngine.isFollowing(rnWorld, train)
                val authZero = if (following) RouteFollowingEngine.authorityEnvelope(rnWorld, train, distance = 0L) else emptySet()
                if (!following || !resSet.containsAll(authZero)) {
                    return "Train $id's reservation does not hold the rest of its route."
                }
            }
            for (resource in train.reservation) {
                if (!resourceExists(world, resource) && resource !in envelope.resources) {
                    return "Train $id has reserved $resource, which is not track of this world."
                }
            }
            val resources = RouteNeedsEngine.held(world.network, train)
            val other = held.firstOrNull { (_, otherRes) -> otherRes.any { it in resources } }
            if (other != null) {
                return "Trains ${other.first.rawValue} and $id hold the same track under traffic control."
            }
            held.add(train.id to resources)
        }
        return null
    }

    private fun resourceExists(world: GameWorldEngine.GameWorld, resource: TrackResource): Boolean = when (resource) {
        is TrackResource.Node -> world.network.node(resource.node) != null
        is TrackResource.Span -> {
            val edge = world.network.edge(resource.span.edge)
            edge != null && resource.span in world.network.spans(edge.id, edge.length)
        }
    }

    /** Stage S4 / F2 network rule check (`GameWorld.networkRuleProblem()`). */
    fun networkRuleProblem(world: GameWorldEngine.GameWorld): String? {
        val sectionsWorld = GameWorldEngine.toTrackSectionsWorld(world)
        for (edge in world.network.edges) {
            val geometry = world.network.geometry(edge.id) ?: return "Track edge ${edge.id} has no geometry."
            if (!geometry.steepestGrade.isNoSteeper(edge.maximumGrade)) {
                return "Track edge ${edge.id} is steeper than the maximum grade."
            }
            val secEdge = TrackSectionsEdge(
                id = edge.id,
                from = edge.from,
                to = edge.to,
                length = edge.length,
                structure = edge.structure,
                sections = edge.sections,
                system = GameWorldEngine.toRollingStockTrackSystem(edge.system),
                geometry = geometry,
            )
            TrackSectionsEngine.structureProblem(sectionsWorld, secEdge, geometry)?.let { return it }
        }
        val clearanceNet = GameWorldEngine.toClearanceNetwork(world.network)
        TrackClearanceEngine.firstConflictingPair(clearanceNet)?.let { (a, b) ->
            return "Track edges $a and $b meet without clearance."
        }
        val spacingNet = TrackSpacingNetwork(clearanceNet, world.network.spacingExemptions)
        val tooClose = spacingNet.tooClosePairs()
        if (tooClose != world.network.spacingExemptions) {
            val missing = tooClose.firstOrNull { it !in world.network.spacingExemptions }
            if (missing != null) {
                return "Track edges ${missing.first} and ${missing.second} are closer than the track spacing."
            }
            return "A spacing exemption lists two edges that keep the track spacing."
        }
        for (platform in world.network.platforms) {
            if (GameWorldEngine.station(world, StationID(platform.station)) == null) {
                return "A platform belongs to station ${platform.station}, which does not exist."
            }
            if (!GameWorldEngine.isValidPlatform(world, platform)) {
                return "Station ${platform.station} has a platform that does not fit its edge."
            }
        }
        return null
    }

    /** Train timetable service invariant check (`GameWorld.serviceProblem(of:)`). */
    fun serviceProblem(world: GameWorldEngine.GameWorld, train: Train): String? {
        val execution = train.execution ?: return null
        if (train.position == null) return null
        val station = GameWorldEngine.station(world, train.timetable[execution.stop].station) ?: return null
        when (execution) {
            is ServiceDwellExecution.WaitingAtStop -> {
                if (!RouteFollowingEngine.isStopped(world.network, train, station.id)) {
                    return "Train ${train.id.rawValue}'s service waits at a station the train is not stopped at."
                }
            }
            is ServiceDwellExecution.TravellingToStop -> {
                if (RouteFollowingEngine.standingPoint(world.network, train) != null) {
                    val atOtherBerth = !RouteFollowingEngine.isStopped(world.network, train, station.id) &&
                        world.stations.any { standsAtBerth(world, train, it.id) }
                    if (!atOtherBerth) {
                        return "Train ${train.id.rawValue}'s service travels, but its path is spent."
                    }
                } else {
                    val endsAtTarget = GameWorldOperationsEngine.pathEndsAtBerth(world, train, station.id) ||
                        world.stations.any { GameWorldOperationsEngine.pathEndsAtBerth(world, train, it.id) }
                    if (!endsAtTarget) {
                        return "Train ${train.id.rawValue}'s service travels on a path that does not end at its next stop."
                    }
                }
            }
        }
        return null
    }

    private fun standsAtBerth(world: GameWorldEngine.GameWorld, train: Train, id: StationID): Boolean {
        val pos = train.position ?: return false
        return RouteFollowingEngine.Berth(traversal = pos.traversal, offset = pos.offset) in
            RouteFollowingEngine.berths(world.network, id, train.length)
    }

    private fun asBool(json: JsonValue): Boolean =
        (json as? JsonValue.Bool)?.value ?: throw MultiRegionDecodingException("A boolean was expected.")

    private fun addReportingOverflow(a: Long, b: Long): Pair<Long, Boolean> {
        val sum = a + b
        val overflow = ((a xor sum) and (b xor sum)) < 0L
        return sum to overflow
    }

    // endregion
}
