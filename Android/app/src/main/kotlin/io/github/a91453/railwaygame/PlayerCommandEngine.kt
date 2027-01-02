package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AutoServiceEngine.AutoService
import io.github.a91453.railwaygame.AutoServiceEngine.Levels
import io.github.a91453.railwaygame.AutoServiceEngine.Platform
import io.github.a91453.railwaygame.ShinkansenThroughRunsEngine.Language

/** Decision 2212. Commands retain the Codable records of plans owned by other engines. */
internal object PlayerCommandEngine {
    /** Real line pieces include fractional distances. Keep their decimal tokens lossless. */
    data class Record(val members: Map<String, Any?>) {
        fun long(key: String) = members[key] as? Long
        fun int(key: String) = long(key)?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt()
        fun bool(key: String) = members[key] as? Boolean
        fun string(key: String) = members[key] as? String
        fun obj(key: String) = members[key] as? Record
        fun array(key: String) = members[key] as? List<*>
        fun objects(key: String) = array(key)?.map { requireNotNull(it as? Record) }
    }

    private val decimal = Regex("""-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?""")
    private fun read(value: Any?): Any? = when (value) {
        is Map<*, *> -> Record(value.entries.associate { it.key as String to read(it.value) })
        is List<*> -> value.map(::read)
        is StyleJsonNumber -> {
            require(decimal.matches(value.text) && value.text.toDouble().isFinite())
            value.text.toLongOrNull() ?: value
        }
        else -> value
    }
    private fun write(value: Any?): Any? = when (value) {
        is Record -> value.members.toSortedMap().mapValues { write(it.value) }
        is List<*> -> value.map(::write)
        else -> value
    }
    private fun obj(vararg fields: Pair<String, Any?>) = Record(fields.toMap().filterValues { it != null })

    enum class Kind {
        buildTrack, buildDoubleTrack, addPlatform, removePlatform, extendPlatform, extendPlatformLoop,
        removeTrack, buildCrossover, addPlatformTrack, addPassingLoop, buildDepotYard, edit,
        buildTrackChain, buildDoubleTrackChain, autoService, acquireRealLine, acquireRealLines,
        addRealLineDepot, rebuildRealLine, refreshRealLineTimetable, buyRealStation, buildStationLayout,
        buildStationCrossovers, rebuildStationAsIsland, buildBlueprint
    }
    class Command internal constructor(val kind: Kind, val record: Record) {
        val name get() = if (kind == Kind.edit) record.obj("edit")!!.members.keys.single() else kind.name
        fun encode() = StyleJson.write(write(record))
        override fun equals(other: Any?) = other is Command && record == other.record
        override fun hashCode() = record.hashCode()
    }
    private val structures = setOf("surface", "elevated", "bridge", "tunnel", "automatic")
    private val layouts = setOf("singleSide", "singleIsland", "doubleSide", "doubleIsland", "doubleTwoIslands")
    private val demands = setOf("residential", "office", "shopping", "scenic", "civic")
    private val edits = setOf(
        "setTrafficControl", "setSwitchInterlocking", "setDisruptions", "setPassengerRoutingMode",
        "setEconomyMode", "setFareRules", "setDayPass", "borrow",
        "repayLoan", "takeTermLoan", "repayTermLoanEarly", "setServiceDay",
        "purchaseTrain", "sellTrain", "sellTrainWhereItStands", "setTrainCars",
        "setTrainType", "refitTrain", "refitTrainCars", "purchaseTrainOfType", "assignUnplacedTrain",
        "setTrainRate", "resumeTrain", "sendTrain", "reverseTrain",
        "unplaceTrain", "setTrainPerformance", "restoreTrainFactoryPerformance", "setTrainTimetable",
        "startTrainService", "stopTrainService", "assignTrain", "unassignTrain",
        "moveTrainToLine", "shiftTrainTimetable", "placeTrain", "placeTrainOnPlatform",
        "staffLine", "reformLine", "addLineTrains", "removeLineTrains",
        "renameStation", "removeStation", "setStationDemand", "applyStationDemand",
        "setStationOperationMode", "linkTransfer", "unlinkTransfer", "buildFreightYard",
        "removeFreightYard", "buildStationRoad", "turnOnRoads", "setFreightProduct",
        "setStationDepot", "setStationChime", "setStationDepartureMelody", "addPlayerMelody",
        "editPlayerMelody", "removePlayerMelody", "setStationPlayerMelody", "createLine",
        "duplicateLine", "removeLine", "removeLineSellingTrains", "renameLine",
        "setLineColor", "setLineCode", "setLineStops", "reverseLineStops",
        "setLineRoutes", "setLineWindow", "setLineRunHours", "setLineRing",
        "setLineTrains", "setLineTargets", "setLineDispatchPattern", "addLinePattern",
        "removeLinePattern", "setLinePerformance", "setLineFreight", "setLineDepot",
        "setLineDepots", "setLineDepartureMelody", "placeBuilding", "sellBuilding",
        "demolishBuilding", "setZone", "buyMapTile", "acceptRequest",
        "declineRequest", "investInSouvenirShop", "buildStationCommerce", "upgradeStationCommerce",
        "demolishStationCommerce", "expandStation", "createBusRoute", "reviseBusRoute",
        "setBusCount", "setBusRuns", "setBusVehicle", "removeBusRoute",
        "createCityBusRoute", "buildRoad", "removeRoads", "createCableway",
        "removeCableway", "createFerryRoute", "setFerryBoats", "setFerryRuns",
        "removeFerryRoute", "buyAirRoute", "setAirRouteFrequency", "setAirRouteSize",
        "sellAirRoute", "closeTrack", "openTrack", "settleDrivenRun",
    )

    private fun Record.value(key: String) = members[key]
    private fun Record.required(key: String) = requireNotNull(value(key)) { "Missing $key" }
    private fun Record.id(key: String) = requireNotNull(int(key)) { "Invalid $key" }
    private fun Record.distance(key: String) = requireNotNull(long(key)) { "Invalid $key" }
    private fun Record.label(key: String) = requireNotNull(string(key)) { "Invalid $key" }
    private fun Record.child(key: String) = requireNotNull(obj(key)) { "Invalid $key" }
    private fun Record.children(key: String) = if (value(key) == null) emptyList() else requireNotNull(objects(key))
    private fun Record.vector(key: String): List<Long> = requireNotNull(array(key)).map { requireNotNull(it as? Long) }
    private fun Record.point(key: String) = vector(key).also { require(it.isNotEmpty() && it.size % 2 == 0) }.take(2)
    private fun Record.only(vararg fields: String) = Record(members.filter { it.key in fields && it.value != null })
    private fun Record.anchor(): Record = when (label("kind")) {
        "node" -> obj("kind" to "node", "node" to id("node").toLong())
        "point" -> obj("kind" to "point", "point" to point("point"))
        "track" -> obj("kind" to "track", "edge" to id("edge").toLong(), "distance" to distance("distance"))
        else -> throw IllegalArgumentException("unknown anchor")
    }

    private fun Record.coordinate() {
        val limit = 1L shl 29
        for (axis in listOf("x", "y", "z")) require(distance(axis) in -limit..limit)
    }
    private fun Record.siding() {
        for (key in listOf("near", "far")) {
            val end = child(key)
            end.child("position").coordinate()
            require(end.vector("leaving").size == 2)
        }
        require(children("beside").size == 2 && children("curves").size == 3 && label("structure") in structures)
        children("beside").forEach { it.coordinate() }
        for (curve in children("curves")) {
            require((curve.obj("straight") != null) xor (curve.obj("cubic") != null))
        }
    }
    private fun Record.levelling(): Record {
        id("edge")
        distance("start")
        distance("end")
        require(label("structure") in structures)
        val legs = children("legs")
        val level = id("levelLeg")
        require(level in legs.indices)
        val nodes = if (value("nodes") == null) listOfNotNull(obj("stretchStart"), obj("stretchEnd")) else children("nodes")
        require(nodes.size == legs.size - 1)
        nodes.forEach { it.coordinate() }
        for (leg in legs) {
            leg.child("from").coordinate()
            leg.child("to").coordinate()
            leg.child("curve")
            leg.required("profile")
        }
        val kept = children("kept")
        for (k in kept) {
            k.id("station")
            k.distance("start")
            require(k.id("leg") in legs.indices && k.id("leg") != level)
        }
        return Record(only("edge", "start", "end", "legs", "structure", "levelLeg").members +
            obj("nodes" to nodes, "kept" to kept.ifEmpty { null }).members)
    }

    private fun Record.validatePlan(key: String) {
        when (key) {
            "platformTrack" -> {
                val p = child("platform")
                p.id("station")
                require(p.id("edge") >= 1)
                p.distance("start")
                p.distance("end")
                siding()
            }
            "crossover" -> {
                require(requireNotNull(array("places")).size == requireNotNull(array("positions")).size)
                children("positions").forEach { it.coordinate() }
                child("middle").coordinate()
                requireNotNull(array("halves"))
            }
            "depotYard" -> {
                id("end")
                label("name")
                required("station")
                child("origin").coordinate()
                child("lead").coordinate()
                require(label("structure") in structures && array("branches") != null && array("platforms") != null)
            }
            "acquisition" -> {
                label("realLine")
                label("lineName")
                id("cars")
                distance("dailyRiders")
                for (field in listOf("pieces", "stops", "platforms", "runs", "trains")) requireNotNull(array(field))
            }
            "realDepot", "realRebuild", "realTimetable" -> {
                id("line")
                label("realLine")
                if (key == "realDepot") {
                    child("depot").label("name")
                    id("anchor")
                }
                if (key != "realTimetable") requireNotNull(array("pieces"))
                if (key != "realDepot") requireNotNull(array("runs"))
            }
            "blueprint" -> requireNotNull(array("steps"))
        }
    }

    private fun Record.loop(): AutoServiceEngine.Loop {
        require(array("stretch")?.size == 2 && array("beside")?.size == 2 && array("curves")?.size == 3)
        require(vector("station").size == 2 && label("structure") in structures)
        label("name")
        siding()
        children("stretch").forEach { it.coordinate() }
        return AutoServiceEngine.Loop(id("edge"), distance("start"), distance("end"), this)
    }

    fun decodeAutoService(r: Record): AutoService {
        val new = r.value("newLine")?.let {
            val n = r.child("newLine")
            val targets = n.value("targets")?.let {
                val t = n.child("targets")
                fun level(key: String) = if (key !in t.members) null else t.distance(key).also { require(it in 2..1440) }
                Levels(level("peak"), level("offPeak"), level("low"))
            }
            n.value("color")?.let { require(n.id("color") in 0..0xffffff) }
            val window = when (n.value("window")) {
                null -> null
                "allDay" -> AutoServiceEngine.Window.AllDay
                else -> {
                    val w = n.child("window")
                    val open = w.id("open")
                    val close = w.id("close")
                    require(open in 0..1439 && close in (open + 1)..1800)
                    AutoServiceEngine.Window.Hours(open, close)
                }
            }
            AutoServiceEngine.NewLine(n.label("name"), n.vector("stops").map { Math.toIntExact(it) }, targets,
                n.int("color"), window, n.value("isFreight")?.let { requireNotNull(n.bool("isFreight")) },
                n.value("keepsRight")?.let { requireNotNull(n.bool("keepsRight")) })
        }
        val service = r.value("service")?.let {
            val s = r.child("service")
            fun count(key: String) = s.id(key).also { require(it >= 0) }
            Levels(count("peak"), count("offPeak"), count("low"))
        }
        val language = r.child("language")
        val key = requireNotNull(language.members.keys.singleOrNull())
        language.child(key)
        r.required("loops")
        return AutoService(new, r.value("line")?.let { r.id("line") }, r.children("loops").map { it.loop() },
            r.id("trains"), r.id("cars"), Language.valueOf(key), service)
    }

    fun autoService(plan: AutoService): Command {
        val new = plan.newLine?.let { n ->
            obj("name" to n.name, "stops" to n.stops.map(Int::toLong),
                "targets" to n.targets?.let {
                    obj("peak" to it.peak, "offPeak" to it.offPeak, "low" to it.low)
                }, "color" to n.color?.toLong(), "window" to when (val w = n.window) {
                    null -> null
                    AutoServiceEngine.Window.AllDay -> "allDay"
                    is AutoServiceEngine.Window.Hours -> obj("open" to w.open.toLong(), "close" to w.close.toLong())
                }, "isFreight" to n.isFreight, "keepsRight" to n.keepsRight)
        }
        val record = obj("newLine" to new, "line" to plan.line?.toLong(),
            "loops" to plan.loops.map {
                Record(it.geometry.members + mapOf("edge" to it.edge.toLong(), "start" to it.start, "end" to it.end))
            }, "trains" to plan.trains.toLong(), "cars" to plan.cars.toLong(),
            "language" to obj(plan.language.name to obj()), "service" to plan.service?.let {
                obj("peak" to it.peak.toLong(), "offPeak" to it.offPeak.toLong(), "low" to it.low.toLong())
            })
        return Command(Kind.autoService, obj("kind" to "autoService", "autoService" to record))
    }

    fun decode(json: String) = decode(requireNotNull(read(StyleJson.parse(json)) as? Record))
    fun decode(r: Record): Command {
        val kind = Kind.valueOf(r.label("kind"))
        val fields = mutableMapOf<String, Any?>("kind" to r.required("kind"))
        fun copy(vararg keys: String) { fields.putAll(r.only(*keys).members) }
        fun integer(key: String) { fields[key] = r.id(key).toLong() }
        fun length(key: String) { fields[key] = r.distance(key) }
        fun structure() {
            require(r.label("structure") in structures)
            copy("structure")
        }
        fun station() {
            r.label("name")
            fields["point"] = r.point("point")
            val d = r.child("demand")
            require(d.label("kind") in demands)
            d.distance("dailyTrips")
            d.distance("hinterland")
            fields["demand"] = d.only("kind", "dailyTrips", "hinterland")
            copy("name")
        }
        fun track(record: Record) = decode(record).also { require(it.kind == Kind.buildTrack) }.record
        fun pieces(key: String, keepEmpty: Boolean = false): List<Record> {
            val list = r.children(key).map(::track)
            if (list.isNotEmpty() || keepEmpty) fields[key] = list
            return list
        }
        fun payload(key: String) {
            val plan = r.child(key)
            plan.validatePlan(key)
            fields[key] = plan
        }
        when (kind) {
            Kind.buildTrack, Kind.buildDoubleTrack -> {
                val controls = r.value("controls")?.let { r.vector("controls") }.orEmpty()
                require(controls.size == 4 || controls.isEmpty())
                if (controls.isNotEmpty()) copy("controls")
                require(r.vector("transitions").size == 2)
                structure()
                if (r.value("system") != null) require(TrackSystem.entries.any { it.rawValue == r.label("system") })
                if (r.value("gauge") != null) fields["gauge"] = requireNotNull(TrackGauge.fromCode(r.label("gauge"))).code
                for (key in listOf("start", "end")) fields[key] = r.child(key).anchor()
                require(r.vector("from").size == 3 && r.vector("to").size == 3 && r.vector("ground").size % 2 == 0)
                copy("from", "to", "transitions", "ground", "system")
                if (r.value("mountain") != null && requireNotNull(r.bool("mountain"))) copy("mountain")
                if (kind == Kind.buildDoubleTrack) {
                    fields["parallel"] = track(r.child("parallel"))
                    pieces("crossovers")
                }
            }
            Kind.addPlatform, Kind.removePlatform, Kind.extendPlatform, Kind.extendPlatformLoop -> {
                integer("edge")
                length("startDistance")
                length("endDistance")
                if (kind == Kind.addPlatform && r.value("station") == null) station() else integer("station")
                if (kind == Kind.addPlatform) {
                    if (r.value("levelling") != null) fields["levelling"] = r.child("levelling").levelling()
                    if (r.value("beside") != null) {
                        val b = r.child("beside")
                        b.id("edge")
                        b.distance("startDistance")
                        b.distance("endDistance")
                        fields["beside"] = Record(b.only("edge", "startDistance", "endDistance").members +
                            obj("levelling" to b.value("levelling")?.let { b.child("levelling").levelling() }).members)
                    }
                    pieces("crossovers")
                } else if (kind != Kind.removePlatform) {
                    length("newStartDistance")
                    length("newEndDistance")
                }
            }
            Kind.removeTrack -> integer("edge")
            Kind.buildCrossover -> {
                payload("crossover")
                structure()
            }
            Kind.addPlatformTrack -> payload("platformTrack")
            Kind.addPassingLoop -> {
                r.child("passingLoop").loop()
                payload("passingLoop")
            }
            Kind.buildDepotYard -> payload("depotYard")
            Kind.edit -> {
                val edit = r.child("edit")
                val key = requireNotNull(edit.members.keys.singleOrNull())
                require(key in edits)
                edit.child(key)
                payload("edit")
            }
            Kind.autoService -> return autoService(decodeAutoService(r.child("autoService")))
            Kind.acquireRealLine -> payload("acquisition")
            Kind.acquireRealLines -> {
                require(r.children("acquisitions").isNotEmpty())
                r.children("acquisitions").forEach { it.validatePlan("acquisition") }
                copy("acquisitions")
            }
            Kind.addRealLineDepot -> payload("realDepot")
            Kind.rebuildRealLine -> payload("realRebuild")
            Kind.refreshRealLineTimetable -> payload("realTimetable")
            Kind.buyRealStation -> {
                require(r.id("platformStretch") in pieces("stretches").indices)
                station()
                val second = pieces("secondStretches")
                if (r.value("secondPlatformStretch") == null) require(second.isEmpty())
                else require(r.id("secondPlatformStretch") in second.indices)
                copy("platformStretch", "secondPlatformStretch")
                for (key in listOf("platformStart", "platformLength")) if (r.value(key) != null) length(key)
            }
            Kind.buildStationLayout, Kind.rebuildStationAsIsland -> {
                val steps = r.children("steps").map { decode(it) }
                val kinds = steps.map { it.kind }
                if (kind == Kind.buildStationLayout) {
                    require(r.label("layout") in layouts && kinds.firstOrNull() == Kind.addPlatform)
                    copy("layout")
                    require(kinds.drop(1).dropWhile { it == Kind.addPlatformTrack }.all { it == Kind.removeTrack })
                } else {
                    integer("station")
                    val body = kinds.dropWhile { it == Kind.removeTrack }
                    require(body.take(2) == listOf(Kind.addPlatformTrack, Kind.removePlatform))
                    require(body.drop(2).all { it == Kind.removeTrack })
                }
                fields["steps"] = (steps.map { it.record })
                pieces("crossovers", kind == Kind.rebuildStationAsIsland)
            }
            Kind.buildStationCrossovers -> {
                integer("station")
                require(pieces("crossovers").isNotEmpty())
            }
            Kind.buildTrackChain -> require(pieces("stretches").isNotEmpty())
            Kind.buildDoubleTrackChain -> {
                require(pieces("parallelChain").isNotEmpty())
                pieces("stretches", true)
                for (p in r.children("platforms")) {
                    p.id("station")
                    p.id("piece")
                    p.distance("start")
                    p.distance("end")
                }
                if (r.children("platforms").isNotEmpty()) copy("platforms")
                pieces("crossovers")
            }
            Kind.buildBlueprint -> payload("blueprint")
        }
        return Command(kind, Record(fields))
    }

    data class Track(val edge: Int, val to: Int)
    data class Stretch(val edge: Int, val start: Long, val end: Long)
    data class Edge(val from: Int, val to: Int, val length: Long)
    data class Outcome(
        var track: Track? = null, var station: AutoServiceEngine.Station? = null, var stretch: Stretch? = null,
        var levellingCost: Long? = null, var platform: Platform? = null, var train: AutoServiceEngine.Train? = null,
        var line: AutoServiceEngine.Line? = null, var building: Record? = null, var sale: Record? = null,
        var drivenRun: Record? = null, var number: Int = 0, var highSpeed: Boolean = false,
        var placed: Pair<Int, Boolean>? = null, var held: Int = 0, var unfit: Int = 0,
        var left: List<String> = emptyList(), var parked: List<String> = emptyList()
    )

    /** Calls outside PlayerCommand.swift. The caller owns the transaction, including rollback on failure. */
    interface World : AutoServiceEngine.World {
        val management: Boolean
        val landDemand: Boolean
        fun edge(id: Int): Edge?
        fun gauge(anchor: Record): String?
        fun readGround(points: List<Long>)
        fun buildNode(coordinate: List<Long>): Int
        fun near(x: Long, y: Long, within: Long): Pair<Int, Long>?
        fun split(edge: Int, distance: Long): Int
        fun buildEdge(first: Int, last: Int, stretch: Record): Int
        fun removeEdge(id: Int)
        fun nodeEmpty(id: Int): Boolean
        fun removeNode(id: Int)
        fun level(plan: Record): Int
        fun buildStation(name: String, point: List<Long>): AutoServiceEngine.Station
        fun setDemand(station: Int, demand: Record)
        fun addPlatform(platform: Platform)
        fun removePlatform(station: Int, edge: Int, start: Long)
        fun extensionGround(platform: Platform, start: Long, end: Long): List<Long>
        fun extend(platform: Platform, start: Long, end: Long, loop: Boolean)
        fun readLand()
        fun crossover(plan: Record, structure: String): Boolean
        fun platformTrack(plan: Record): Platform
        fun depotYard(plan: Record): AutoServiceEngine.Station
        fun edit(edit: Record): Outcome
        fun doubleChain(main: List<Record>, parallel: List<Record>, platforms: List<Record>): List<Track>
        fun layLiftingTrains(stretches: List<Record>): List<String>
        fun acquire(acquisition: Record)
        fun acquiredLine(realLine: String): AutoServiceEngine.Line?
        fun addDepot(plan: Record)
        fun rebuild(plan: Record)
        fun refresh(plan: Record)
        fun buyStation(purchase: Record): AutoServiceEngine.Station
        fun island(rebuild: Record): Outcome
        fun blueprint(order: Record)
    }

    private fun fail(reason: String): Nothing = throw AutoServiceEngine.Failure(reason)
    private fun build(r: Record, world: World): Track {
        fun node(anchor: Record, at: List<Long>): Int = when (anchor.label("kind")) {
            "node" -> anchor.id("node")
            "point" -> world.buildNode(at)
            else -> {
                val edge = anchor.id("edge")
                val point = if (world.edge(edge) != null) edge to anchor.distance("distance")
                    else world.near(at[0], at[1], 16) ?: fail("unknownTrackEdge($edge)")
                world.split(point.first, point.second)
            }
        }
        world.readGround(r.vector("ground"))
        val first = node(r.child("start"), r.vector("from"))
        val last = node(r.child("end"), r.vector("to"))
        return Track(world.buildEdge(first, last, r), last)
    }

    private fun addPlatform(r: Record, world: World): Outcome {
        val result = Outcome()
        fun stretch(p: Record): Stretch {
            val plan = p.obj("levelling") ?: return Stretch(p.id("edge"), p.distance("startDistance"), p.distance("endDistance"))
            val before = world.balance
            val edge = world.level(plan)
            result.levellingCost = (result.levellingCost ?: 0) + before - world.balance
            return Stretch(edge, 0, world.edge(edge)?.length ?: 0)
        }
        val main = stretch(r)
        val id = r.int("station")
        val station = if (id != null) world.snapshot.station(id) ?: fail("unknownStation($id)")
            else world.buildStation(r.label("name"), r.point("point")).also {
                if (world.management && !world.landDemand) world.setDemand(it.id, r.child("demand"))
            }
        fun add(s: Stretch) = world.addPlatform(Platform(station.id, s.edge, s.start, s.end))
        add(main)
        result.stretch = main
        r.obj("beside")?.let { add(stretch(it)) }
        r.children("crossovers").forEach { build(it, world) }
        world.readLand()
        result.station = station
        return result
    }

    fun apply(command: Command, world: World): Outcome {
        val r = command.record
        var result = Outcome()
        val crossovers = r.children("crossovers")
        when (command.kind) {
            Kind.buildTrack, Kind.buildDoubleTrack -> {
                result.track = build(r, world)
                r.obj("parallel")?.let { build(it, world) }
                crossovers.forEach { build(it, world) }
            }
            Kind.addPlatform -> return addPlatform(r, world)
            Kind.removePlatform -> world.removePlatform(r.id("station"), r.id("edge"), r.distance("startDistance"))
            Kind.extendPlatform, Kind.extendPlatformLoop -> {
                val platform = Platform(r.id("station"), r.id("edge"), r.distance("startDistance"), r.distance("endDistance"))
                if (platform !in world.snapshot.platforms) fail("invalidPlatform")
                val start = r.distance("newStartDistance")
                val end = r.distance("newEndDistance")
                val loop = command.kind == Kind.extendPlatformLoop
                if (loop) world.readGround(world.extensionGround(platform, start, end))
                world.extend(platform, start, end, loop)
                result.platform = if (loop) world.snapshot.platforms(platform.station).firstOrNull { it.edge == platform.edge }
                    else platform.copy(start = start, end = end)
            }
            Kind.removeTrack -> {
                val id = r.id("edge")
                val edge = world.edge(id) ?: fail("unknownTrackEdge($id)")
                world.removeEdge(id)
                for (node in sortedSetOf(edge.from, edge.to)) if (world.nodeEmpty(node)) world.removeNode(node)
            }
            Kind.buildCrossover -> if (!world.crossover(r.child("crossover"), r.label("structure"))) fail("invalidTrackGeometry")
            Kind.addPlatformTrack -> result.platform = world.platformTrack(r.child("platformTrack"))
            Kind.addPassingLoop -> result.station = world.snapshotAfterLoop(r.child("passingLoop").loop())
            Kind.buildDepotYard -> result.station = world.depotYard(r.child("depotYard"))
            Kind.edit -> return world.edit(r.child("edit"))
            Kind.buildTrackChain -> {
                val pieces = r.children("stretches")
                if (pieces.isEmpty()) fail("invalidTrackGeometry")
                val gauge = if (pieces.all { it.string("gauge") == null })
                    world.gauge(pieces.first().child("start")) ?: world.gauge(pieces.last().child("end")) else null
                for (piece in pieces) {
                    val fields = piece.members.toMutableMap()
                    if (gauge != null && piece.bool("mountain") != true) fields["gauge"] = gauge
                    val previous = result.track
                    if (previous != null && piece.child("start").label("kind") != "node")
                        fields["start"] = obj("kind" to "node", "node" to previous.to.toLong())
                    result.track = build(Record(fields), world)
                }
            }
            Kind.buildDoubleTrackChain -> {
                result.track = world.doubleChain(r.children("stretches"), r.children("parallelChain"), r.children("platforms")).lastOrNull()
                result.left = world.layLiftingTrains(crossovers)
            }
            Kind.autoService -> return AutoServiceEngine.apply(decodeAutoService(r.child("autoService")), world)
            Kind.acquireRealLine, Kind.acquireRealLines -> {
                val list = r.obj("acquisition")?.let { listOf(it) } ?: r.children("acquisitions")
                list.forEachIndexed { i, acquisition ->
                    world.acquire(acquisition)
                    if (i < list.lastIndex) world.readLand()
                }
                result.line = list.firstOrNull()?.let { world.acquiredLine(it.label("realLine")) }
            }
            Kind.addRealLineDepot, Kind.rebuildRealLine, Kind.refreshRealLineTimetable -> {
                val plan = r.obj("realDepot")?.also(world::addDepot) ?: r.obj("realRebuild")?.also(world::rebuild)
                    ?: r.child("realTimetable").also(world::refresh)
                result.line = world.snapshot.line(plan.id("line"))
            }
            Kind.buyRealStation -> result.station = world.buyStation(r)
            Kind.buildStationLayout -> {
                val steps = r.children("steps")
                result = addPlatform(steps.first(), world)
                steps.drop(1).forEach { apply(decode(it), world) }
                crossovers.forEach { build(it, world) }
            }
            Kind.buildStationCrossovers -> {
                val station = r.id("station")
                if (world.snapshot.station(station) == null) fail("unknownStation($station)")
                if (crossovers.isEmpty()) fail("invalidTrackGeometry")
                result.left = world.layLiftingTrains(crossovers)
                result.number = crossovers.size
            }
            Kind.rebuildStationAsIsland -> return world.island(r)
            Kind.buildBlueprint -> world.blueprint(r.child("blueprint"))
        }
        return result
    }

    private fun World.snapshotAfterLoop(loop: AutoServiceEngine.Loop): AutoServiceEngine.Station? {
        val id = build(loop)
        return snapshot.station(id)
    }

    fun actionText(command: Command, language: Language): String? {
        val r = command.record
        return when (command.kind) {
            Kind.buildTrack, Kind.buildDoubleTrack, Kind.buildTrackChain -> language.text("lay this track", "鋪這段軌道", "この線路を敷く")
            Kind.addPlatform -> {
                val name = r.string("name")
                if (name == null) language.text("add this platform", "加這座月台", "このホームを追加")
                else language.text("build station “${name}” and its platform", "建造車站「${name}」與月台", "駅「${name}」とホームを建設")
            }
            Kind.buildDoubleTrackChain -> if (r.children("stretches").isEmpty()) language.text("make this track double", "把這段改成複線", "この線路を複線にする")
                else language.text("lay this track", "鋪這段軌道", "この線路を敷く")
            Kind.buildStationLayout -> {
                val name = r.children("steps").first().string("name")
                if (name == null) language.text("add these platforms and tracks", "加這些月台與股道", "これらのホームと線路を追加")
                else language.text("build station “${name}” and its tracks", "建造車站「${name}」與股道", "駅「${name}」と線路を建設")
            }
            Kind.autoService -> {
                val plan = r.child("autoService")
                when {
                    plan.obj("newLine") != null -> language.text("open this line with a train", "開這條線並配一列車", "列車1本でこの路線を開設")
                    plan.int("trains") == 0 -> language.text("build this passing loop", "建這條待避線", "この待避線を建設")
                    else -> language.text("add a train", "加開一列車", "列車を追加")
                }
            }
            Kind.acquireRealLine, Kind.acquireRealLines -> {
                val list = r.obj("acquisition")?.let { listOf(it) } ?: r.children("acquisitions")
                val names = list.map { it.label("lineName") }
                val name = names.joinToString(", ")
                val chinese = names.joinToString("、")
                language.text("buy ${name}", "收購${chinese}", "${name}を買収")
            }
            Kind.addRealLineDepot -> {
                val name = r.child("realDepot").child("depot").label("name")
                language.text("add ${name}", "加建${name}", "${name}を増設")
            }
            Kind.buyRealStation -> {
                val name = r.label("name")
                language.text("buy ${name} station", "收購${name}站", "${name}駅を買収")
            }
            Kind.removePlatform, Kind.removeTrack, Kind.extendPlatform -> null
            Kind.buildCrossover -> language.text("build this crossover", "建這組渡線", "この渡り線を建設")
            Kind.buildStationCrossovers -> language.text("add the station's crossovers", "加車站的渡線", "駅の渡り線を追加")
            Kind.rebuildStationAsIsland -> language.text("make it an island platform", "改成島式月台", "島式ホームにする")
            Kind.addPlatformTrack -> language.text("add this platform track", "加這條月台線", "このホーム線を追加")
            Kind.addPassingLoop -> language.text("build this passing loop", "建這條待避線", "この待避線を建設")
            Kind.buildDepotYard -> language.text("build this depot", "建這座機廠", "この車両基地を建設")
            Kind.rebuildRealLine -> language.text("rebuild the line as real", "照真實改建", "実在どおりに路線を改築")
            Kind.refreshRealLineTimetable -> language.text("update the timetable", "更新時刻表", "ダイヤを更新")
            Kind.extendPlatformLoop -> language.text("lengthen the platforms", "加長月台", "ホームを延長")
            Kind.buildBlueprint -> language.text("build this blueprint", "興建這份藍圖", "この計画案を建設する")
            Kind.edit -> when (command.name) {
                "purchaseTrain" -> language.text("buy a train", "買列車", "列車を購入")
                "setTrainCars", "refitTrainCars" -> language.text("add cars", "加掛車廂", "車両を増結")
                "setTrainType", "refitTrain" -> language.text("change the train's type", "更換車型", "車種を変更")
                "purchaseTrainOfType" -> language.text("buy a train", "買列車", "列車を購入")
                "assignUnplacedTrain" -> language.text("assign the train to a line", "配屬列車", "列車を路線に割り当て")
                "staffLine", "addLineTrains", "setLineTrains" -> language.text("add trains to the line", "為路線補列車", "路線に列車を追加")
                "reformLine" -> language.text("re-form the line's trains", "改編路線的列車", "路線の列車を組み替え")
                "placeBuilding" -> language.text("put up this building", "蓋這棟建物", "この建物を建てる")
                "demolishBuilding" -> language.text("demolish this building", "拆除這棟建物", "この建物を解体")
                "settleDrivenRun" -> language.text("count this run", "計入這一趟", "この運行を記録")
                "buyMapTile" -> language.text("buy this land", "買下這塊地", "この土地を買う")
                "buildFreightYard" -> language.text("build a freight yard", "建貨場", "貨物ヤードを建設")
                "buildStationRoad" -> language.text("build the station road", "鋪站前路", "駅前道路を建設")
                "createBusRoute", "createCityBusRoute" -> language.text("open this bus route", "開這條公車路線", "このバス路線を開設")
                "buildRoad" -> language.text("build this road", "鋪這段路", "この道路を敷く")
                "createCableway" -> language.text("build this cable car", "蓋這條纜車", "このロープウェイを建設")
                "createFerryRoute" -> language.text("open this ferry route", "開這條渡輪航線", "このフェリー航路を開設")
                "setFerryBoats" -> language.text("add boats", "加船", "船を追加")
                "buyAirRoute" -> language.text("buy this air route", "收購這條航線", "この航空路線を買収")
                "setAirRouteFrequency" -> language.text("add flights", "加班", "便を追加")
                "setAirRouteSize" -> language.text("change the aircraft", "換飛機", "機材を変更")
                "reviseBusRoute" -> language.text("change this bus route", "改這條公車路線", "このバス路線を変更")
                "setBusCount" -> language.text("add buses", "加公車", "バスを追加")
                "setBusVehicle" -> language.text("change bus model", "換公車車型", "バス車種を変更")
                "investInSouvenirShop" -> language.text("invest in the souvenir shop", "投資紀念品店", "土産物店に投資")
                "buildStationCommerce" -> language.text("build the station's shops", "蓋車站商店", "駅の店舗を建設")
                "upgradeStationCommerce" -> language.text("upgrade the station's shops", "升級車站商店", "駅の店舗を改装")
                "expandStation" -> language.text("expand the station", "擴建車站", "駅を拡張")
                "repayLoan" -> language.text("repay the loan", "還款", "借入金を返済")
                "repayTermLoanEarly" -> language.text("repay this term loan", "還這筆定期貸款", "この定期借入を返済")
                else -> null
            }
        }
    }
}
