package io.github.a91453.railwaygame

/*
 * Decision 2101: Android 1:1 port of iOS decision 1574
 * (`Sources/GamePresentation/HokurikuPhase5NetworkEngine.swift`): the rules
 * over [HokurikuPhase5NetworkSpec]: where a faster train may overtake a slower
 * one, which trains may run on which line and cross which supply boundary,
 * whether a station falls in the `jp-hokuriku` box, the readings a voice is
 * given, the checker that holds every row to them, and the 64-bit FNV-1a
 * digest of the rows that iOS and `hokuriku_phase5_network_audit.py --check`
 * compute the same way.
 *
 * Whole numbers only and no clock, no randomness: every answer is the same on
 * every platform.
 */

/**
 * The rows the engine reads; [standard] is the contract's, and tests change a
 * copy to see the checker catch it.
 */
internal data class HokurikuPhase5Network(
    val stations: List<HokurikuPhase5Station>,
    val lines: List<HokurikuPhase5Line>,
    val boundaries: List<HokurikuPhase5Boundary>,
    val vehicles: List<HokurikuPhase5Vehicle>,
    val services: List<HokurikuPhase5Service>,
    val depots: List<HokurikuPhase5Depot>,
    val regionBoxes: List<HokurikuPhase5RegionBox>,
    val referenceCases: List<HokurikuPhase5ReferenceCase>,
    val scenarios: List<HokurikuPhase5Scenario>,
    val pendingRows: List<HokurikuPhase5PendingItem>,
) {
    fun station(id: String): HokurikuPhase5Station? = stations.firstOrNull { it.id == id }

    fun line(id: String): HokurikuPhase5Line? = lines.firstOrNull { it.id == id }

    fun boundary(id: String): HokurikuPhase5Boundary? = boundaries.firstOrNull { it.id == id }

    fun vehicle(id: String): HokurikuPhase5Vehicle? = vehicles.firstOrNull { it.id == id }

    fun service(id: String): HokurikuPhase5Service? = services.firstOrNull { it.id == id }

    fun box(id: String): HokurikuPhase5RegionBox? = regionBoxes.firstOrNull { it.id == id }

    /** Every pending value: the listed rows, then each row marked pending. */
    val pendingAssumptions: List<HokurikuPhase5PendingItem>
        get() {
            val items = ArrayList(pendingRows)
            for (row in lines) {
                if (row.certainty == HokurikuPhase5Certainty.PENDING) {
                    items.add(HokurikuPhase5PendingItem(scope = row.id, field = "row"))
                }
            }
            for (row in boundaries) {
                if (row.certainty == HokurikuPhase5Certainty.PENDING) {
                    items.add(HokurikuPhase5PendingItem(scope = row.id, field = "row"))
                }
            }
            for (row in services) {
                if (row.certainty == HokurikuPhase5Certainty.PENDING) {
                    items.add(HokurikuPhase5PendingItem(scope = row.id, field = "stops"))
                }
            }
            return items
        }

    companion object {
        val standard: HokurikuPhase5Network = HokurikuPhase5Network(
            stations = HokurikuPhase5NetworkSpec.stations,
            lines = HokurikuPhase5NetworkSpec.lines,
            boundaries = HokurikuPhase5NetworkSpec.boundaries,
            vehicles = HokurikuPhase5NetworkSpec.vehicles,
            services = HokurikuPhase5NetworkSpec.services,
            depots = HokurikuPhase5NetworkSpec.depots,
            regionBoxes = HokurikuPhase5NetworkSpec.regionBoxes,
            referenceCases = HokurikuPhase5NetworkSpec.referenceCases,
            scenarios = HokurikuPhase5NetworkSpec.scenarios,
            pendingRows = HokurikuPhase5NetworkSpec.pendingRows,
        )
    }
}

/** Whether a faster train may overtake a slower one at a station. */
internal sealed interface HokurikuPhase5OvertakeVerdict {
    val token: String

    /** The fast train runs through on a passing track. */
    data object PassThrough : HokurikuPhase5OvertakeVerdict {
        override val token = "passThrough"
    }

    /** Both stop, on four platform tracks: a cross-platform connection. */
    data object BothStop : HokurikuPhase5OvertakeVerdict {
        override val token = "bothStop"
    }

    /** No passing track (or too few platform tracks): not to be timetabled. */
    data object NoPassingTrack : HokurikuPhase5OvertakeVerdict {
        override val token = "forbidden:noPassingTrack"
    }

    /** The end of the line. */
    data object Terminal : HokurikuPhase5OvertakeVerdict {
        override val token = "forbidden:terminal"
    }

    /** The slow train does not stop there, so it is not overtaken there. */
    data object SlowPasses : HokurikuPhase5OvertakeVerdict {
        override val token = "invalid:slowPasses"
    }

    data class Unknown(val what: String) : HokurikuPhase5OvertakeVerdict {
        override val token get() = "unknown:$what"
    }
}

/** Whether a train may run on a line or cross a boundary, and how. */
internal sealed interface HokurikuPhase5RunVerdict {
    val passes: Boolean
    val token: String

    /** It draws the line's supply. */
    data object Runs : HokurikuPhase5RunVerdict {
        override val passes = true
        override val token = "ok"
    }

    /** It carries its own power. */
    data object SelfPowered : HokurikuPhase5RunVerdict {
        override val passes = true
        override val token = "selfPowered"
    }

    /** A dead section it coasts through with its breaker open. */
    data object Coast : HokurikuPhase5RunVerdict {
        override val passes = true
        override val token = "coast"
    }

    /** A 50/60 Hz changeover the ground switches as it passes. */
    data object GroundSwitched : HokurikuPhase5RunVerdict {
        override val passes = true
        override val token = "groundSwitched"
    }

    data class BlockedGauge(val mm: Int) : HokurikuPhase5RunVerdict {
        override val passes = false
        override val token get() = "blocked:gauge-$mm"
    }

    data object BlockedNoWire : HokurikuPhase5RunVerdict {
        override val passes = false
        override val token = "blocked:noWire"
    }

    data class BlockedSystem(val system: ElectrificationSystem) : HokurikuPhase5RunVerdict {
        override val passes = false
        override val token get() = "blocked:system-${system.raw}"
    }

    data class Unknown(val what: String) : HokurikuPhase5RunVerdict {
        override val passes = false
        override val token get() = "unknown:$what"
    }
}

/** Where a point falls against a region box. */
internal sealed interface HokurikuPhase5RegionPlacement {
    val token: String

    data object Inside : HokurikuPhase5RegionPlacement {
        override val token = "inside"
    }

    /** East of the box within its latitudes, by so many metres. */
    data class BeyondEast(val metres: Int) : HokurikuPhase5RegionPlacement {
        override val token get() = "beyondEast:$metres"
    }

    data object Outside : HokurikuPhase5RegionPlacement {
        override val token = "outside"
    }
}

/** Direct current, alternating current or none for [ElectrificationSystem]. */
private enum class HokurikuCurrentKind { DC, AC, NONE }

private fun ElectrificationSystem.currentKind(): HokurikuCurrentKind = when (this) {
    ElectrificationSystem.DC1500_OVERHEAD,
    ElectrificationSystem.DC750_THIRD_RAIL,
    ElectrificationSystem.DC600_THIRD_RAIL,
    ElectrificationSystem.DC750_LIGHT_RAIL,
    ElectrificationSystem.DC600_TRAMWAY -> HokurikuCurrentKind.DC
    ElectrificationSystem.AC20K_50HZ,
    ElectrificationSystem.AC20K_60HZ,
    ElectrificationSystem.AC25K_50HZ,
    ElectrificationSystem.AC25K_60HZ -> HokurikuCurrentKind.AC
    ElectrificationSystem.NON_ELECTRIFIED -> HokurikuCurrentKind.NONE
}

/** Decision 1574 / 2101: the rules. */
internal object HokurikuPhase5NetworkEngine {
    const val FNV_OFFSET: ULong = 0xcbf2_9ce4_8422_2325uL
    const val FNV_PRIME: ULong = 0x0000_0100_0000_01b3uL

    // Overtaking

    /**
     * Whether a faster train may overtake a slower one standing at [stationID];
     * [fastStops]: the faster one stops there too.
     */
    fun overtake(
        network: HokurikuPhase5Network,
        stationID: String,
        fastStops: Boolean,
    ): HokurikuPhase5OvertakeVerdict {
        val station = network.station(stationID) ?: return HokurikuPhase5OvertakeVerdict.Unknown("station-$stationID")
        if (station.isTerminal) return HokurikuPhase5OvertakeVerdict.Terminal
        if (fastStops) {
            return if (station.tracks >= 4) HokurikuPhase5OvertakeVerdict.BothStop else HokurikuPhase5OvertakeVerdict.NoPassingTrack
        }
        return if (station.passingTracks >= 2) HokurikuPhase5OvertakeVerdict.PassThrough else HokurikuPhase5OvertakeVerdict.NoPassingTrack
    }

    /** Whether service [fastID] may overtake [slowID] at [stationID]. */
    fun plan(
        network: HokurikuPhase5Network,
        fastID: String,
        slowID: String,
        stationID: String,
    ): HokurikuPhase5OvertakeVerdict {
        val fast = network.service(fastID) ?: return HokurikuPhase5OvertakeVerdict.Unknown("service-$fastID")
        val slow = network.service(slowID) ?: return HokurikuPhase5OvertakeVerdict.Unknown("service-$slowID")
        if (network.station(stationID) == null) return HokurikuPhase5OvertakeVerdict.Unknown("station-$stationID")
        if (stationID !in slow.stops) return HokurikuPhase5OvertakeVerdict.SlowPasses
        return overtake(network, stationID = stationID, fastStops = stationID in fast.stops)
    }

    // Gauge, supply and frequency

    fun run(
        network: HokurikuPhase5Network,
        vehicleID: String,
        lineID: String,
    ): HokurikuPhase5RunVerdict {
        val vehicle = network.vehicle(vehicleID) ?: return HokurikuPhase5RunVerdict.Unknown("vehicle-$vehicleID")
        val line = network.line(lineID) ?: return HokurikuPhase5RunVerdict.Unknown("line-$lineID")
        if (vehicle.gaugeMm != line.gaugeMm) return HokurikuPhase5RunVerdict.BlockedGauge(line.gaugeMm)
        if (vehicle.selfPowered) return HokurikuPhase5RunVerdict.SelfPowered
        if (line.power == ElectrificationSystem.NON_ELECTRIFIED) return HokurikuPhase5RunVerdict.BlockedNoWire
        return if (line.power in vehicle.systems) HokurikuPhase5RunVerdict.Runs else HokurikuPhase5RunVerdict.BlockedSystem(line.power)
    }

    fun cross(
        network: HokurikuPhase5Network,
        vehicleID: String,
        boundaryID: String,
    ): HokurikuPhase5RunVerdict {
        val vehicle = network.vehicle(vehicleID) ?: return HokurikuPhase5RunVerdict.Unknown("vehicle-$vehicleID")
        val boundary = network.boundary(boundaryID) ?: return HokurikuPhase5RunVerdict.Unknown("boundary-$boundaryID")
        if (vehicle.gaugeMm != boundary.gaugeMm) return HokurikuPhase5RunVerdict.BlockedGauge(boundary.gaugeMm)
        if (vehicle.selfPowered) return HokurikuPhase5RunVerdict.SelfPowered
        for (side in listOf(boundary.sideA, boundary.sideB)) {
            if (side !in vehicle.systems) return HokurikuPhase5RunVerdict.BlockedSystem(side)
        }
        return when (boundary.kind) {
            HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION -> HokurikuPhase5RunVerdict.Coast
            HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER -> HokurikuPhase5RunVerdict.GroundSwitched
        }
    }

    /**
     * A run over `line:` and `boundary:` items in order: the first one the
     * train cannot pass, or [HokurikuPhase5RunVerdict.Runs].
     */
    fun route(
        network: HokurikuPhase5Network,
        vehicleID: String,
        items: List<String>,
    ): HokurikuPhase5RunVerdict {
        for (item in items) {
            val verdict = when {
                item.startsWith("line:") -> run(network, vehicleID = vehicleID, lineID = item.drop(5))
                item.startsWith("boundary:") -> cross(network, vehicleID = vehicleID, boundaryID = item.drop(9))
                else -> HokurikuPhase5RunVerdict.Unknown("item-$item")
            }
            if (!verdict.passes) return verdict
        }
        return HokurikuPhase5RunVerdict.Runs
    }

    // Region box

    fun placement(
        latMicroDeg: Int,
        lonMicroDeg: Int,
        box: HokurikuPhase5RegionBox,
    ): HokurikuPhase5RegionPlacement {
        val withinLatitudes = latMicroDeg >= box.southMicroDeg && latMicroDeg <= box.northMicroDeg
        if (withinLatitudes && lonMicroDeg >= box.westMicroDeg && lonMicroDeg <= box.eastMicroDeg) {
            return HokurikuPhase5RegionPlacement.Inside
        }
        if (withinLatitudes && lonMicroDeg > box.eastMicroDeg) {
            // 64-bit intermediate matches Swift's 64-bit Int (e.g. 81,400 * 89,060 = 7,249,484,000 > Int.MAX_VALUE).
            val metres = ((lonMicroDeg.toLong() - box.eastMicroDeg.toLong()) *
                HokurikuPhase5NetworkSpec.METRES_PER_DEGREE_LONGITUDE.toLong() / 1_000_000L).toInt()
            return HokurikuPhase5RegionPlacement.BeyondEast(metres = metres)
        }
        return HokurikuPhase5RegionPlacement.Outside
    }

    /** The box an east-edge mode uses. */
    fun box(network: HokurikuPhase5Network, mode: HokurikuPhase5EastEdgeMode): HokurikuPhase5RegionBox? = when (mode) {
        HokurikuPhase5EastEdgeMode.EXTENDED_BOX -> network.box("extended")
        HokurikuPhase5EastEdgeMode.EAST_PORTAL -> network.box("legacy")
    }

    fun placement(
        network: HokurikuPhase5Network,
        stationID: String,
        mode: HokurikuPhase5EastEdgeMode,
    ): HokurikuPhase5RegionPlacement {
        val station = network.station(stationID) ?: return HokurikuPhase5RegionPlacement.Outside
        val chosen = box(network, mode) ?: return HokurikuPhase5RegionPlacement.Outside
        return placement(latMicroDeg = station.latMicroDeg, lonMicroDeg = station.lonMicroDeg, box = chosen)
    }

    /** Whether a station needs the east portal under a mode: it lies east of that mode's box. */
    fun needsEastPortal(
        network: HokurikuPhase5Network,
        stationID: String,
        mode: HokurikuPhase5EastEdgeMode,
    ): Boolean = placement(network, stationID = stationID, mode = mode) is HokurikuPhase5RegionPlacement.BeyondEast

    // Readings

    fun isHiragana(text: String): Boolean =
        text.isNotEmpty() && text.all { ch -> ch.code in 0x3041..0x3096 }

    fun isPrintableASCII(text: String): Boolean =
        text.isNotEmpty() && text.all { ch -> ch.code in 0x20..0x7E }

    /** What is wrong with a station's readings, as `code:id`. */
    fun readingProblems(station: HokurikuPhase5Station): List<String> {
        val found = ArrayList<String>()
        if (!isHiragana(station.kana)) found.add("kana:${station.id}")
        val override = station.kanaOverride ?: ""
        if (station.ttsRiskJa != HokurikuPhase5TTSRisk.LOW && override.isEmpty()) {
            found.add("kanaOverride:${station.id}")
        } else if (override.isNotEmpty() && (!isHiragana(override) || override != station.kana)) {
            found.add("kanaOverride:${station.id}")
        }
        for (reading in station.misreadings) {
            if (!isHiragana(reading) || reading == station.kana) {
                found.add("misreading:${station.id}")
            }
        }
        if (!isPrintableASCII(station.enDisplay)) found.add("enDisplay:${station.id}")
        if (station.zhPending && station.ttsRiskZh != HokurikuPhase5TTSRisk.HIGH) found.add("zhPending:${station.id}")
        return found
    }

    // Cases and scenarios

    fun evaluate(network: HokurikuPhase5Network, row: HokurikuPhase5ReferenceCase): String = when (row.kind) {
        HokurikuPhase5CaseKind.OVERTAKE -> overtake(network, stationID = row.target, fastStops = row.flag).token
        HokurikuPhase5CaseKind.LINE -> run(network, vehicleID = row.subject, lineID = row.target).token
        HokurikuPhase5CaseKind.BOUNDARY -> cross(network, vehicleID = row.subject, boundaryID = row.target).token
        HokurikuPhase5CaseKind.REGION -> placement(
            network,
            stationID = row.target,
            mode = if (row.flag) HokurikuPhase5EastEdgeMode.EXTENDED_BOX else HokurikuPhase5EastEdgeMode.EAST_PORTAL,
        ).token
        HokurikuPhase5CaseKind.PLAN,
        HokurikuPhase5CaseKind.ROUTE,
        HokurikuPhase5CaseKind.REGION_SWEEP -> "unknown:kind-${row.kind.rawValue}"
    }

    fun evaluate(network: HokurikuPhase5Network, row: HokurikuPhase5Scenario): String = when (row.kind) {
        HokurikuPhase5CaseKind.PLAN -> {
            val station = row.targets.firstOrNull() ?: return "unknown:station-"
            plan(network, fastID = row.subject, slowID = row.other, stationID = station).token
        }
        HokurikuPhase5CaseKind.ROUTE -> route(network, vehicleID = row.subject, items = row.targets).token
        HokurikuPhase5CaseKind.REGION_SWEEP -> {
            val mode = if (row.flag) HokurikuPhase5EastEdgeMode.EXTENDED_BOX else HokurikuPhase5EastEdgeMode.EAST_PORTAL
            val count = network.stations.count { station ->
                placement(network, stationID = station.id, mode = mode) == HokurikuPhase5RegionPlacement.Inside
            }
            "inside:$count"
        }
        HokurikuPhase5CaseKind.OVERTAKE,
        HokurikuPhase5CaseKind.LINE,
        HokurikuPhase5CaseKind.BOUNDARY,
        HokurikuPhase5CaseKind.REGION -> "unknown:kind-${row.kind.rawValue}"
    }

    // The checker

    /**
     * Every rule the rows break, as `code:subject`, in a fixed order; empty for
     * the contract's rows. iOS and the Python audit list the same.
     */
    fun problems(network: HokurikuPhase5Network): List<String> {
        val found = ArrayList<String>()
        val spec = HokurikuPhase5NetworkSpec
        val stationIDs = network.stations.map { it.id }
        val lineIDs = network.lines.map { it.id }

        // Stations.
        if (network.stations.size != 10) found.add("stationCount:${network.stations.size}")
        val seen = HashSet<String>()
        var previous = -1
        for ((index, station) in network.stations.withIndex()) {
            if (!seen.add(station.id)) found.add("duplicateStation:${station.id}")
            val firstOK = index > 0 || station.tenthKmFromTsuruga == 0
            if (!firstOK || station.tenthKmFromTsuruga <= previous) found.add("distanceOrder:${station.id}")
            previous = station.tenthKmFromTsuruga
            if (station.tenthKmFromTsuruga + station.tenthKmFromTokyo != spec.TSURUGA_FROM_TOKYO_TENTH_KM) {
                found.add("tokyoDistance:${station.id}")
            }
            if (station.trackNumbers.size != station.tracks || station.trackNumbers.toSet().size != station.tracks) {
                found.add("trackNumbers:${station.id}")
            }
            val formTracks = if (station.form == HokurikuPhase5PlatformForm.ISLAND) station.platforms * 2 else station.platforms
            if (station.platforms < 1 || station.tracks != formTracks) found.add("platformForm:${station.id}")
            if (station.passingTracks !in listOf(0, 2) || (station.isTerminal && station.passingTracks > 0)) {
                found.add("passingTracks:${station.id}")
            }
            if (station.isTerminal != (index == 0)) found.add("terminal:${station.id}")
            if (station.hour14DownMin < 1 || station.hour14DownMin > station.hour14DownMax) {
                found.add("hour14:${station.id}")
            }
            found.addAll(readingProblems(station))
            for (line in station.interchanges) {
                if (line !in lineIDs) found.add("interchange:${station.id}")
            }
            val extended = network.box("extended")
            if (extended != null && placement(station.latMicroDeg, station.lonMicroDeg, extended) != HokurikuPhase5RegionPlacement.Inside) {
                found.add("outsideExtended:${station.id}")
            }
        }
        val tsuruga = network.station("tsuruga")
        val kanazawa = network.station("kanazawa")
        if (tsuruga != null && kanazawa != null && tsuruga.hour14DownMax != kanazawa.hour14DownMax) {
            found.add("hour14Balance:kanazawa")
        }

        // Lines.
        seen.clear()
        val lastTenthKm = network.stations.lastOrNull()?.tenthKmFromTsuruga ?: 0
        for (line in network.lines) {
            if (!seen.add(line.id)) found.add("duplicateLine:${line.id}")
            when (line.kind) {
                HokurikuPhase5LineKind.SHINKANSEN -> {
                    if (line.gaugeMm != spec.SHINKANSEN_GAUGE_MM ||
                        line.power != ElectrificationSystem.AC25K_60HZ ||
                        line.designKmh != spec.DESIGN_KMH ||
                        line.tenthKm != lastTenthKm
                    ) {
                        found.add("shinkansenLine:${line.id}")
                    }
                }
                HokurikuPhase5LineKind.JR,
                HokurikuPhase5LineKind.THIRD_SECTOR,
                HokurikuPhase5LineKind.PRIVATE_RAILWAY,
                HokurikuPhase5LineKind.TRAM -> {
                    if (line.gaugeMm != spec.CONVENTIONAL_GAUGE_MM) found.add("gauge:${line.id}")
                }
            }
            if (line.kind == HokurikuPhase5LineKind.THIRD_SECTOR && line.power != ElectrificationSystem.AC20K_60HZ) {
                found.add("thirdSectorPower:${line.id}")
            }
            if (line.kind == HokurikuPhase5LineKind.TRAM && line.power != ElectrificationSystem.DC600_TRAMWAY) {
                found.add("tramPower:${line.id}")
            }
            if (line.tenthKm <= 0) found.add("length:${line.id}")
        }

        // Boundaries.
        var chainSide = ElectrificationSystem.AC25K_50HZ
        for (boundary in network.boundaries) {
            if (boundary.sideA == boundary.sideB) found.add("sameSides:${boundary.id}")
            if (boundary.line != "hokuriku-shinkansen" && boundary.line !in lineIDs) {
                found.add("boundaryLine:${boundary.id}")
            }
            when (boundary.kind) {
                HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION -> {
                    val currents = setOf(boundary.sideA.currentKind(), boundary.sideB.currentKind())
                    if (currents != setOf(HokurikuCurrentKind.AC, HokurikuCurrentKind.DC) ||
                        boundary.gaugeMm != spec.CONVENTIONAL_GAUGE_MM
                    ) {
                        found.add("deadSectionSides:${boundary.id}")
                    }
                    if (boundary.certainty == HokurikuPhase5Certainty.SOURCED && boundary.metresFromStation == null) {
                        found.add("boundaryPlace:${boundary.id}")
                    }
                }
                HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER -> {
                    val bothAC25 = boundary.sideA.volts == 25_000 && boundary.sideB.volts == 25_000
                    if (!bothAC25 || boundary.sideA.hertz == boundary.sideB.hertz ||
                        boundary.gaugeMm != spec.SHINKANSEN_GAUGE_MM
                    ) {
                        found.add("changeoverSides:${boundary.id}")
                    }
                    if (boundary.sideA != chainSide) found.add("changeoverChain:${boundary.id}")
                    chainSide = boundary.sideB
                    val listed = network.pendingRows.any { item ->
                        item.scope == boundary.id && item.field == "tenthKmFromTokyo"
                    }
                    if (boundary.tenthKmFromTokyo == null && !listed) found.add("unlistedPending:${boundary.id}")
                }
            }
        }
        val phase5 = network.lines.firstOrNull { it.kind == HokurikuPhase5LineKind.SHINKANSEN }
        if (phase5 != null && chainSide != phase5.power) {
            found.add("changeoverChain:end")
        }

        // Vehicles.
        seen.clear()
        for (vehicle in network.vehicles) {
            if (!seen.add(vehicle.id)) found.add("duplicateVehicle:${vehicle.id}")
            if (vehicle.selfPowered != vehicle.systems.isEmpty()) found.add("vehicleSystems:${vehicle.id}")
            if (vehicle.gaugeMm !in listOf(spec.SHINKANSEN_GAUGE_MM, spec.CONVENTIONAL_GAUGE_MM) || vehicle.cars < 1) {
                found.add("gauge:${vehicle.id}")
            }
            if (ElectrificationSystem.AC25K_50HZ in vehicle.systems &&
                ElectrificationSystem.AC25K_60HZ in vehicle.systems &&
                (vehicle.cars != spec.SHINKANSEN_CARS || vehicle.maxKmh < spec.DESIGN_KMH)
            ) {
                found.add("shinkansenSet:${vehicle.id}")
            }
        }

        // Services.
        for (service in network.services) {
            val indices = service.stops.map { stop -> stationIDs.indexOf(stop) }
            val ascending = indices.zipWithNext().all { (a, b) -> a < b }
            if (-1 in indices || !ascending || service.stops.firstOrNull() != "tsuruga") {
                found.add("serviceStops:${service.id}")
            }
        }

        // Depots.
        for (depot in network.depots) {
            val station = network.station(depot.nearStation)
            if (station == null) {
                found.add("depotStation:${depot.id}")
                continue
            }
            if (depot.accessTrack != null && depot.accessTrack !in station.trackNumbers) {
                found.add("depotAccess:${depot.id}")
            }
            if (depot.fleetCars != depot.fleetSets * spec.SHINKANSEN_CARS) found.add("depotFleet:${depot.id}")
        }

        // Region boxes.
        val legacy = network.box("legacy")
        val extended = network.box("extended")
        if (legacy != null && extended != null) {
            if (legacy.southMicroDeg != extended.southMicroDeg ||
                legacy.northMicroDeg != extended.northMicroDeg ||
                legacy.westMicroDeg != extended.westMicroDeg ||
                extended.eastMicroDeg < legacy.eastMicroDeg
            ) {
                found.add("regionBox:extended")
            }
        } else {
            found.add("regionBox:missing")
        }

        // Cases and scenarios.
        if (network.referenceCases.size != 16) found.add("caseCount:${network.referenceCases.size}")
        seen.clear()
        for (row in network.referenceCases) {
            if (!seen.add(row.id)) found.add("duplicateCase:${row.id}")
            if (evaluate(network, row) != row.expected) found.add("case:${row.id}")
        }
        if (network.scenarios.size != 12) found.add("scenarioCount:${network.scenarios.size}")
        seen.clear()
        for (row in network.scenarios) {
            if (!seen.add(row.id)) found.add("duplicateScenario:${row.id}")
            if (evaluate(network, row) != row.expected) found.add("scenario:${row.id}")
        }

        // Pending rows.
        val known = (
            stationIDs + lineIDs + network.boundaries.map { it.id } +
                network.depots.map { it.id } + listOf("contract", "vehicles")
            ).toSet()
        for (item in network.pendingRows) {
            if (item.scope !in known) found.add("pendingScope:${item.scope}")
        }
        return found
    }

    // Digest

    private fun flag(value: Boolean): String = if (value) "1" else "0"

    private fun optional(value: Int?): String = value?.toString() ?: "-"

    private fun list(values: List<String>): String = values.joinToString(",")

    private fun numbers(values: List<Int>): String = list(values.map { it.toString() })

    private fun systems(values: List<ElectrificationSystem>): String = list(values.map { it.raw })

    /**
     * The rows as text, one `|`-separated record a line, in a fixed order;
     * iOS and the Python audit build the same text.
     */
    fun canonicalText(network: HokurikuPhase5Network): String {
        val spec = HokurikuPhase5NetworkSpec
        val out = ArrayList<String>()
        out.add("hokuriku-phase5|${spec.DECISION}|${spec.TASK}|${spec.REGION_ID}")
        out.add(
            listOf(
                "constants",
                spec.TSURUGA_FROM_TOKYO_TENTH_KM.toString(),
                spec.DESIGN_KMH.toString(),
                spec.SHINKANSEN_GAUGE_MM.toString(),
                spec.CONVENTIONAL_GAUGE_MM.toString(),
                spec.SHINKANSEN_CARS.toString(),
                spec.METRES_PER_DEGREE_LONGITUDE.toString(),
                spec.CHOSEN_EAST_EDGE.rawValue,
            ).joinToString("|"),
        )
        for (row in network.stations) {
            out.add(
                listOf(
                    "station", row.id, row.nameJa, row.nameZh, row.kana, row.enDisplay,
                    row.tenthKmFromTsuruga.toString(), row.tenthKmFromTokyo.toString(),
                    row.latMicroDeg.toString(), row.lonMicroDeg.toString(), row.form.rawValue,
                    row.platforms.toString(), row.tracks.toString(), row.passingTracks.toString(),
                    numbers(row.trackNumbers), flag(row.isTerminal),
                    row.hour14DownMin.toString(), row.hour14DownMax.toString(),
                    row.ttsRiskJa.rawValue, row.ttsRiskZh.rawValue, row.kanaOverride ?: "-",
                    list(row.misreadings), flag(row.zhPending), list(row.jrNumbers), list(row.stopCodes),
                    list(row.interchanges), row.platformAboveGroundM.toString(), row.buildingHeightM.toString(),
                ).joinToString("|"),
            )
        }
        for (row in network.lines) {
            out.add(
                listOf(
                    "line", row.id, row.nameJa, row.nameZh, row.kind.rawValue, row.gaugeMm.toString(),
                    row.power.raw, row.tenthKm.toString(), row.designKmh.toString(), row.certainty.rawValue,
                ).joinToString("|"),
            )
        }
        for (row in network.boundaries) {
            out.add(
                listOf(
                    "boundary", row.id, row.nameJa, row.kind.rawValue, row.line, row.sideA.raw,
                    row.sideB.raw, row.gaugeMm.toString(), optional(row.tenthKmFromTokyo),
                    optional(row.metresFromStation), optional(row.metresFromPortal), flag(row.insidePhase5),
                    row.certainty.rawValue, row.ref1501 ?: "-",
                ).joinToString("|"),
            )
        }
        for (row in network.vehicles) {
            out.add(
                listOf(
                    "vehicle", row.id, row.nameJa, row.gaugeMm.toString(), systems(row.systems),
                    flag(row.selfPowered), row.maxKmh.toString(), row.cars.toString(),
                ).joinToString("|"),
            )
        }
        for (row in network.services) {
            out.add(listOf("service", row.id, row.nameJa, list(row.stops), row.certainty.rawValue).joinToString("|"))
        }
        for (row in network.depots) {
            out.add(
                listOf(
                    "depot", row.id, row.nameJa, row.nearStation, row.tenthKmOffset.toString(), row.direction.rawValue,
                    optional(row.accessTrack), row.storageTracks.toString(), row.capacitySets.toString(),
                    row.fleetSets.toString(), row.fleetCars.toString(), row.certainty.rawValue,
                ).joinToString("|"),
            )
        }
        for (row in network.regionBoxes) {
            out.add(
                listOf(
                    "box", row.id, row.southMicroDeg.toString(), row.northMicroDeg.toString(),
                    row.westMicroDeg.toString(), row.eastMicroDeg.toString(),
                ).joinToString("|"),
            )
        }
        for (row in network.referenceCases) {
            out.add(
                listOf(
                    "case", row.id, row.kind.rawValue, row.subject, row.target, flag(row.flag), row.expected,
                ).joinToString("|"),
            )
        }
        for (row in network.scenarios) {
            out.add(
                listOf(
                    "scenario", row.id, row.titleZh, row.kind.rawValue, row.subject, row.other,
                    list(row.targets), flag(row.flag), row.expected,
                ).joinToString("|"),
            )
        }
        for (row in network.pendingRows) {
            out.add(listOf("pending", row.scope, row.field).joinToString("|"))
        }
        return out.joinToString("\n")
    }

    /** 64-bit FNV-1a over the UTF-8 bytes of [text]. */
    fun fnv1a64(text: String): ULong {
        var hash = FNV_OFFSET
        for (byte in text.encodeToByteArray()) {
            hash = hash xor byte.toUByte().toULong()
            hash *= FNV_PRIME
        }
        return hash
    }

    fun digest(network: HokurikuPhase5Network): ULong = fnv1a64(canonicalText(network))
}
