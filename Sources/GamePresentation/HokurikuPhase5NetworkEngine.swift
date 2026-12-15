// Decision 1574 (HOKURIKU-PHASE5-NETWORK-SPEC): the rules over
// ``HokurikuPhase5NetworkSpec``: where a faster train may overtake a slower
// one, which trains may run on which line and cross which supply boundary,
// whether a station falls in the `jp-hokuriku` box, the readings a voice is
// given, the checker that holds every row to them, and the 64-bit FNV-1a
// digest of the rows that `hokuriku_phase5_network_audit.py --check`
// computes the same way.
//
// Whole numbers only and no clock, no randomness: every answer is the same
// on every platform.

/// The rows the engine reads; ``standard`` is the contract's, and tests
/// change a copy to see the checker catch it.
public struct HokurikuPhase5Network: Hashable, Sendable {
    public var stations: [HokurikuPhase5Station]
    public var lines: [HokurikuPhase5Line]
    public var boundaries: [HokurikuPhase5Boundary]
    public var vehicles: [HokurikuPhase5Vehicle]
    public var services: [HokurikuPhase5Service]
    public var depots: [HokurikuPhase5Depot]
    public var regionBoxes: [HokurikuPhase5RegionBox]
    public var referenceCases: [HokurikuPhase5ReferenceCase]
    public var scenarios: [HokurikuPhase5Scenario]
    public var pendingRows: [HokurikuPhase5PendingItem]

    public static let standard = HokurikuPhase5Network(
        stations: HokurikuPhase5NetworkSpec.stations,
        lines: HokurikuPhase5NetworkSpec.lines,
        boundaries: HokurikuPhase5NetworkSpec.boundaries,
        vehicles: HokurikuPhase5NetworkSpec.vehicles,
        services: HokurikuPhase5NetworkSpec.services,
        depots: HokurikuPhase5NetworkSpec.depots,
        regionBoxes: HokurikuPhase5NetworkSpec.regionBoxes,
        referenceCases: HokurikuPhase5NetworkSpec.referenceCases,
        scenarios: HokurikuPhase5NetworkSpec.scenarios,
        pendingRows: HokurikuPhase5NetworkSpec.pendingRows
    )

    public func station(_ id: String) -> HokurikuPhase5Station? {
        stations.first { row in row.id == id }
    }

    public func line(_ id: String) -> HokurikuPhase5Line? {
        lines.first { row in row.id == id }
    }

    public func boundary(_ id: String) -> HokurikuPhase5Boundary? {
        boundaries.first { row in row.id == id }
    }

    public func vehicle(_ id: String) -> HokurikuPhase5Vehicle? {
        vehicles.first { row in row.id == id }
    }

    public func service(_ id: String) -> HokurikuPhase5Service? {
        services.first { row in row.id == id }
    }

    public func box(_ id: String) -> HokurikuPhase5RegionBox? {
        regionBoxes.first { row in row.id == id }
    }

    /// Every pending value: the listed rows, then each row marked pending.
    public var pendingAssumptions: [HokurikuPhase5PendingItem] {
        var items = pendingRows
        for row in lines where row.certainty == .pending {
            items.append(HokurikuPhase5PendingItem(scope: row.id, field: "row"))
        }
        for row in boundaries where row.certainty == .pending {
            items.append(HokurikuPhase5PendingItem(scope: row.id, field: "row"))
        }
        for row in services where row.certainty == .pending {
            items.append(HokurikuPhase5PendingItem(scope: row.id, field: "stops"))
        }
        return items
    }
}

/// Whether a faster train may overtake a slower one at a station.
public enum HokurikuPhase5OvertakeVerdict: Hashable, Sendable {
    /// The fast train runs through on a passing track.
    case passThrough
    /// Both stop, on four platform tracks: a cross-platform connection.
    case bothStop
    /// No passing track (or too few platform tracks): not to be timetabled.
    case noPassingTrack
    /// The end of the line.
    case terminal
    /// The slow train does not stop there, so it is not overtaken there.
    case slowPasses
    case unknown(String)

    public var token: String {
        switch self {
        case .passThrough: "passThrough"
        case .bothStop: "bothStop"
        case .noPassingTrack: "forbidden:noPassingTrack"
        case .terminal: "forbidden:terminal"
        case .slowPasses: "invalid:slowPasses"
        case let .unknown(what): "unknown:" + what
        }
    }
}

/// Whether a train may run on a line or cross a boundary, and how.
public enum HokurikuPhase5RunVerdict: Hashable, Sendable {
    /// It draws the line's supply.
    case runs
    /// It carries its own power.
    case selfPowered
    /// A dead section it coasts through with its breaker open.
    case coast
    /// A 50/60 Hz changeover the ground switches as it passes.
    case groundSwitched
    case blockedGauge(Int)
    case blockedNoWire
    case blockedSystem(ElectrificationSystem)
    case unknown(String)

    public var passes: Bool {
        switch self {
        case .runs, .selfPowered, .coast, .groundSwitched: true
        default: false
        }
    }

    public var token: String {
        switch self {
        case .runs: "ok"
        case .selfPowered: "selfPowered"
        case .coast: "coast"
        case .groundSwitched: "groundSwitched"
        case let .blockedGauge(mm): "blocked:gauge-" + String(mm)
        case .blockedNoWire: "blocked:noWire"
        case let .blockedSystem(system): "blocked:system-" + system.rawValue
        case let .unknown(what): "unknown:" + what
        }
    }
}

/// Where a point falls against a region box.
public enum HokurikuPhase5RegionPlacement: Hashable, Sendable {
    case inside
    /// East of the box within its latitudes, by so many metres.
    case beyondEast(metres: Int)
    case outside

    public var token: String {
        switch self {
        case .inside: "inside"
        case let .beyondEast(metres): "beyondEast:" + String(metres)
        case .outside: "outside"
        }
    }
}

/// Decision 1574: the rules.
public enum HokurikuPhase5NetworkEngine {
    public static let fnvOffset: UInt64 = 0xcbf2_9ce4_8422_2325
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3

    // MARK: Overtaking

    /// Whether a faster train may overtake a slower one standing at
    /// `stationID`; `fastStops`: the faster one stops there too.
    public static func overtake(_ network: HokurikuPhase5Network, at stationID: String,
                                fastStops: Bool) -> HokurikuPhase5OvertakeVerdict {
        guard let station = network.station(stationID) else { return .unknown("station-" + stationID) }
        if station.isTerminal { return .terminal }
        if fastStops { return station.tracks >= 4 ? .bothStop : .noPassingTrack }
        return station.passingTracks >= 2 ? .passThrough : .noPassingTrack
    }

    /// Whether service `fastID` may overtake `slowID` at `stationID`.
    public static func plan(_ network: HokurikuPhase5Network, fast fastID: String, slow slowID: String,
                            at stationID: String) -> HokurikuPhase5OvertakeVerdict {
        guard let fast = network.service(fastID) else { return .unknown("service-" + fastID) }
        guard let slow = network.service(slowID) else { return .unknown("service-" + slowID) }
        guard network.station(stationID) != nil else { return .unknown("station-" + stationID) }
        if !slow.stops.contains(stationID) { return .slowPasses }
        return overtake(network, at: stationID, fastStops: fast.stops.contains(stationID))
    }

    // MARK: Gauge, supply and frequency

    public static func run(_ network: HokurikuPhase5Network, vehicle vehicleID: String,
                           line lineID: String) -> HokurikuPhase5RunVerdict {
        guard let vehicle = network.vehicle(vehicleID) else { return .unknown("vehicle-" + vehicleID) }
        guard let line = network.line(lineID) else { return .unknown("line-" + lineID) }
        if vehicle.gaugeMm != line.gaugeMm { return .blockedGauge(line.gaugeMm) }
        if vehicle.selfPowered { return .selfPowered }
        if line.power == .nonElectrified { return .blockedNoWire }
        return vehicle.systems.contains(line.power) ? .runs : .blockedSystem(line.power)
    }

    public static func cross(_ network: HokurikuPhase5Network, vehicle vehicleID: String,
                             boundary boundaryID: String) -> HokurikuPhase5RunVerdict {
        guard let vehicle = network.vehicle(vehicleID) else { return .unknown("vehicle-" + vehicleID) }
        guard let boundary = network.boundary(boundaryID) else { return .unknown("boundary-" + boundaryID) }
        if vehicle.gaugeMm != boundary.gaugeMm { return .blockedGauge(boundary.gaugeMm) }
        if vehicle.selfPowered { return .selfPowered }
        for side in [boundary.sideA, boundary.sideB] where !vehicle.systems.contains(side) {
            return .blockedSystem(side)
        }
        switch boundary.kind {
        case .acDcDeadSection: return .coast
        case .frequencyChangeover: return .groundSwitched
        }
    }

    /// A run over `line:` and `boundary:` items in order: the first one the
    /// train cannot pass, or ``HokurikuPhase5RunVerdict/runs``.
    public static func route(_ network: HokurikuPhase5Network, vehicle vehicleID: String,
                             through items: [String]) -> HokurikuPhase5RunVerdict {
        for item in items {
            let verdict: HokurikuPhase5RunVerdict
            if item.hasPrefix("line:") {
                verdict = run(network, vehicle: vehicleID, line: String(item.dropFirst(5)))
            } else if item.hasPrefix("boundary:") {
                verdict = cross(network, vehicle: vehicleID, boundary: String(item.dropFirst(9)))
            } else {
                verdict = .unknown("item-" + item)
            }
            if !verdict.passes { return verdict }
        }
        return .runs
    }

    // MARK: Region box

    public static func placement(latMicroDeg: Int, lonMicroDeg: Int,
                                 in box: HokurikuPhase5RegionBox) -> HokurikuPhase5RegionPlacement {
        let withinLatitudes = latMicroDeg >= box.southMicroDeg && latMicroDeg <= box.northMicroDeg
        if withinLatitudes && lonMicroDeg >= box.westMicroDeg && lonMicroDeg <= box.eastMicroDeg {
            return .inside
        }
        if withinLatitudes && lonMicroDeg > box.eastMicroDeg {
            let metres = (lonMicroDeg - box.eastMicroDeg) * HokurikuPhase5NetworkSpec.metresPerDegreeLongitude / 1_000_000
            return .beyondEast(metres: metres)
        }
        return .outside
    }

    /// The box an east-edge mode uses.
    public static func box(_ network: HokurikuPhase5Network, for mode: HokurikuPhase5EastEdgeMode) -> HokurikuPhase5RegionBox? {
        switch mode {
        case .extendedBox: network.box("extended")
        case .eastPortal: network.box("legacy")
        }
    }

    public static func placement(_ network: HokurikuPhase5Network, station stationID: String,
                                 mode: HokurikuPhase5EastEdgeMode) -> HokurikuPhase5RegionPlacement {
        guard let station = network.station(stationID), let chosen = box(network, for: mode) else { return .outside }
        return placement(latMicroDeg: station.latMicroDeg, lonMicroDeg: station.lonMicroDeg, in: chosen)
    }

    /// Whether a station needs the east portal under a mode: it lies east
    /// of that mode's box.
    public static func needsEastPortal(_ network: HokurikuPhase5Network, station stationID: String,
                                       mode: HokurikuPhase5EastEdgeMode) -> Bool {
        if case .beyondEast = placement(network, station: stationID, mode: mode) { return true }
        return false
    }

    // MARK: Readings

    public static func isHiragana(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in scalar.value >= 0x3041 && scalar.value <= 0x3096 }
    }

    public static func isPrintableASCII(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in scalar.value >= 0x20 && scalar.value <= 0x7E }
    }

    /// What is wrong with a station's readings, as `code:id`.
    public static func readingProblems(_ station: HokurikuPhase5Station) -> [String] {
        var found: [String] = []
        if !isHiragana(station.kana) { found.append("kana:" + station.id) }
        let override = station.kanaOverride ?? ""
        if station.ttsRiskJa != .low && override.isEmpty {
            found.append("kanaOverride:" + station.id)
        } else if !override.isEmpty && (!isHiragana(override) || override != station.kana) {
            found.append("kanaOverride:" + station.id)
        }
        for reading in station.misreadings where !isHiragana(reading) || reading == station.kana {
            found.append("misreading:" + station.id)
        }
        if !isPrintableASCII(station.enDisplay) { found.append("enDisplay:" + station.id) }
        if station.zhPending && station.ttsRiskZh != .high { found.append("zhPending:" + station.id) }
        return found
    }

    // MARK: Cases and scenarios

    public static func evaluate(_ network: HokurikuPhase5Network, _ row: HokurikuPhase5ReferenceCase) -> String {
        switch row.kind {
        case .overtake: overtake(network, at: row.target, fastStops: row.flag).token
        case .line: run(network, vehicle: row.subject, line: row.target).token
        case .boundary: cross(network, vehicle: row.subject, boundary: row.target).token
        case .region: placement(network, station: row.target, mode: row.flag ? .extendedBox : .eastPortal).token
        case .plan, .route, .regionSweep: "unknown:kind-" + row.kind.rawValue
        }
    }

    public static func evaluate(_ network: HokurikuPhase5Network, _ row: HokurikuPhase5Scenario) -> String {
        switch row.kind {
        case .plan:
            guard let station = row.targets.first else { return "unknown:station-" }
            return plan(network, fast: row.subject, slow: row.other, at: station).token
        case .route:
            return route(network, vehicle: row.subject, through: row.targets).token
        case .regionSweep:
            let mode: HokurikuPhase5EastEdgeMode = row.flag ? .extendedBox : .eastPortal
            let count = network.stations.filter { station in
                placement(network, station: station.id, mode: mode) == .inside
            }.count
            return "inside:" + String(count)
        case .overtake, .line, .boundary, .region:
            return "unknown:kind-" + row.kind.rawValue
        }
    }

    // MARK: The checker

    /// Every rule the rows break, as `code:subject`, in a fixed order;
    /// empty for the contract's rows. The Python audit lists the same.
    public static func problems(_ network: HokurikuPhase5Network) -> [String] {
        var found: [String] = []
        let spec = HokurikuPhase5NetworkSpec.self
        let stationIDs = network.stations.map { row in row.id }
        let lineIDs = network.lines.map { row in row.id }

        // Stations.
        if network.stations.count != 10 { found.append("stationCount:" + String(network.stations.count)) }
        var seen: Set<String> = []
        var previous = -1
        for (index, station) in network.stations.enumerated() {
            if !seen.insert(station.id).inserted { found.append("duplicateStation:" + station.id) }
            let firstOK = index > 0 || station.tenthKmFromTsuruga == 0
            if !firstOK || station.tenthKmFromTsuruga <= previous { found.append("distanceOrder:" + station.id) }
            previous = station.tenthKmFromTsuruga
            if station.tenthKmFromTsuruga + station.tenthKmFromTokyo != spec.tsurugaFromTokyoTenthKm {
                found.append("tokyoDistance:" + station.id)
            }
            if station.trackNumbers.count != station.tracks || Set(station.trackNumbers).count != station.tracks {
                found.append("trackNumbers:" + station.id)
            }
            let formTracks = station.form == .island ? station.platforms * 2 : station.platforms
            if station.platforms < 1 || station.tracks != formTracks { found.append("platformForm:" + station.id) }
            if ![0, 2].contains(station.passingTracks) || (station.isTerminal && station.passingTracks > 0) {
                found.append("passingTracks:" + station.id)
            }
            if station.isTerminal != (index == 0) { found.append("terminal:" + station.id) }
            if station.hour14DownMin < 1 || station.hour14DownMin > station.hour14DownMax {
                found.append("hour14:" + station.id)
            }
            found += readingProblems(station)
            for line in station.interchanges where !lineIDs.contains(line) {
                found.append("interchange:" + station.id)
            }
            if let extended = network.box("extended"),
               placement(latMicroDeg: station.latMicroDeg, lonMicroDeg: station.lonMicroDeg, in: extended) != .inside {
                found.append("outsideExtended:" + station.id)
            }
        }
        if let tsuruga = network.station("tsuruga"), let kanazawa = network.station("kanazawa"),
           tsuruga.hour14DownMax != kanazawa.hour14DownMax {
            found.append("hour14Balance:kanazawa")
        }

        // Lines.
        seen = []
        let lastTenthKm = network.stations.last?.tenthKmFromTsuruga ?? 0
        for line in network.lines {
            if !seen.insert(line.id).inserted { found.append("duplicateLine:" + line.id) }
            switch line.kind {
            case .shinkansen:
                if line.gaugeMm != spec.shinkansenGaugeMm || line.power != .ac25k60Hz
                    || line.designKmh != spec.designKmh || line.tenthKm != lastTenthKm {
                    found.append("shinkansenLine:" + line.id)
                }
            case .jr, .thirdSector, .privateRailway, .tram:
                if line.gaugeMm != spec.conventionalGaugeMm { found.append("gauge:" + line.id) }
            }
            if line.kind == .thirdSector && line.power != .ac20k60Hz { found.append("thirdSectorPower:" + line.id) }
            if line.kind == .tram && line.power != .dc600Tramway { found.append("tramPower:" + line.id) }
            if line.tenthKm <= 0 { found.append("length:" + line.id) }
        }

        // Boundaries.
        var chainSide: ElectrificationSystem = .ac25k50Hz
        for boundary in network.boundaries {
            if boundary.sideA == boundary.sideB { found.append("sameSides:" + boundary.id) }
            if boundary.line != "hokuriku-shinkansen" && !lineIDs.contains(boundary.line) {
                found.append("boundaryLine:" + boundary.id)
            }
            switch boundary.kind {
            case .acDcDeadSection:
                let currents = Set([boundary.sideA.current, boundary.sideB.current])
                if currents != [.ac, .dc] || boundary.gaugeMm != spec.conventionalGaugeMm {
                    found.append("deadSectionSides:" + boundary.id)
                }
                if boundary.certainty == .sourced && boundary.metresFromStation == nil {
                    found.append("boundaryPlace:" + boundary.id)
                }
            case .frequencyChangeover:
                let bothAC25 = boundary.sideA.volts == 25_000 && boundary.sideB.volts == 25_000
                if !bothAC25 || boundary.sideA.hertz == boundary.sideB.hertz || boundary.gaugeMm != spec.shinkansenGaugeMm {
                    found.append("changeoverSides:" + boundary.id)
                }
                if boundary.sideA != chainSide { found.append("changeoverChain:" + boundary.id) }
                chainSide = boundary.sideB
                let listed = network.pendingRows.contains { item in
                    item.scope == boundary.id && item.field == "tenthKmFromTokyo"
                }
                if boundary.tenthKmFromTokyo == nil && !listed { found.append("unlistedPending:" + boundary.id) }
            }
        }
        if let phase5 = network.lines.first(where: { line in line.kind == .shinkansen }), chainSide != phase5.power {
            found.append("changeoverChain:end")
        }

        // Vehicles.
        seen = []
        for vehicle in network.vehicles {
            if !seen.insert(vehicle.id).inserted { found.append("duplicateVehicle:" + vehicle.id) }
            if vehicle.selfPowered != vehicle.systems.isEmpty { found.append("vehicleSystems:" + vehicle.id) }
            if ![spec.shinkansenGaugeMm, spec.conventionalGaugeMm].contains(vehicle.gaugeMm) || vehicle.cars < 1 {
                found.append("gauge:" + vehicle.id)
            }
            if vehicle.systems.contains(.ac25k50Hz) && vehicle.systems.contains(.ac25k60Hz)
                && (vehicle.cars != spec.shinkansenCars || vehicle.maxKmh < spec.designKmh) {
                found.append("shinkansenSet:" + vehicle.id)
            }
        }

        // Services.
        for service in network.services {
            let indices = service.stops.map { stop in stationIDs.firstIndex(of: stop) ?? -1 }
            let ascending = zip(indices, indices.dropFirst()).allSatisfy { pair in pair.0 < pair.1 }
            if indices.contains(-1) || !ascending || service.stops.first != "tsuruga" {
                found.append("serviceStops:" + service.id)
            }
        }

        // Depots.
        for depot in network.depots {
            guard let station = network.station(depot.nearStation) else {
                found.append("depotStation:" + depot.id)
                continue
            }
            if let track = depot.accessTrack, !station.trackNumbers.contains(track) {
                found.append("depotAccess:" + depot.id)
            }
            if depot.fleetCars != depot.fleetSets * spec.shinkansenCars { found.append("depotFleet:" + depot.id) }
        }

        // Region boxes.
        if let legacy = network.box("legacy"), let extended = network.box("extended") {
            if legacy.southMicroDeg != extended.southMicroDeg || legacy.northMicroDeg != extended.northMicroDeg
                || legacy.westMicroDeg != extended.westMicroDeg || extended.eastMicroDeg < legacy.eastMicroDeg {
                found.append("regionBox:extended")
            }
        } else {
            found.append("regionBox:missing")
        }

        // Cases and scenarios.
        if network.referenceCases.count != 16 { found.append("caseCount:" + String(network.referenceCases.count)) }
        seen = []
        for row in network.referenceCases {
            if !seen.insert(row.id).inserted { found.append("duplicateCase:" + row.id) }
            if evaluate(network, row) != row.expected { found.append("case:" + row.id) }
        }
        if network.scenarios.count != 12 { found.append("scenarioCount:" + String(network.scenarios.count)) }
        seen = []
        for row in network.scenarios {
            if !seen.insert(row.id).inserted { found.append("duplicateScenario:" + row.id) }
            if evaluate(network, row) != row.expected { found.append("scenario:" + row.id) }
        }

        // Pending rows.
        let known = Set(stationIDs + lineIDs + network.boundaries.map { row in row.id }
            + network.depots.map { row in row.id } + ["contract", "vehicles"])
        for item in network.pendingRows where !known.contains(item.scope) {
            found.append("pendingScope:" + item.scope)
        }
        return found
    }

    // MARK: Digest

    private static func flag(_ value: Bool) -> String { value ? "1" : "0" }

    private static func optional(_ value: Int?) -> String { value.map { number in String(number) } ?? "-" }

    private static func list(_ values: [String]) -> String { values.joined(separator: ",") }

    private static func numbers(_ values: [Int]) -> String { list(values.map { number in String(number) }) }

    private static func systems(_ values: [ElectrificationSystem]) -> String { list(values.map { system in system.rawValue }) }

    /// The rows as text, one `|`-separated record a line, in a fixed order;
    /// the audit builds the same text from the Swift source.
    public static func canonicalText(_ network: HokurikuPhase5Network) -> String {
        let spec = HokurikuPhase5NetworkSpec.self
        var out: [String] = [
            "hokuriku-phase5|" + String(spec.decision) + "|" + spec.task + "|" + spec.regionID,
            ["constants", String(spec.tsurugaFromTokyoTenthKm), String(spec.designKmh), String(spec.shinkansenGaugeMm),
             String(spec.conventionalGaugeMm), String(spec.shinkansenCars), String(spec.metresPerDegreeLongitude),
             spec.chosenEastEdge.rawValue].joined(separator: "|"),
        ]
        for row in network.stations {
            out.append(["station", row.id, row.nameJa, row.nameZh, row.kana, row.enDisplay,
                        String(row.tenthKmFromTsuruga), String(row.tenthKmFromTokyo),
                        String(row.latMicroDeg), String(row.lonMicroDeg), row.form.rawValue,
                        String(row.platforms), String(row.tracks), String(row.passingTracks),
                        numbers(row.trackNumbers), flag(row.isTerminal),
                        String(row.hour14DownMin), String(row.hour14DownMax),
                        row.ttsRiskJa.rawValue, row.ttsRiskZh.rawValue, row.kanaOverride ?? "-",
                        list(row.misreadings), flag(row.zhPending), list(row.jrNumbers), list(row.stopCodes),
                        list(row.interchanges), String(row.platformAboveGroundM), String(row.buildingHeightM)]
                .joined(separator: "|"))
        }
        for row in network.lines {
            out.append(["line", row.id, row.nameJa, row.nameZh, row.kind.rawValue, String(row.gaugeMm),
                        row.power.rawValue, String(row.tenthKm), String(row.designKmh), row.certainty.rawValue]
                .joined(separator: "|"))
        }
        for row in network.boundaries {
            out.append(["boundary", row.id, row.nameJa, row.kind.rawValue, row.line, row.sideA.rawValue,
                        row.sideB.rawValue, String(row.gaugeMm), optional(row.tenthKmFromTokyo),
                        optional(row.metresFromStation), optional(row.metresFromPortal), flag(row.insidePhase5),
                        row.certainty.rawValue, row.ref1501 ?? "-"]
                .joined(separator: "|"))
        }
        for row in network.vehicles {
            out.append(["vehicle", row.id, row.nameJa, String(row.gaugeMm), systems(row.systems),
                        flag(row.selfPowered), String(row.maxKmh), String(row.cars)]
                .joined(separator: "|"))
        }
        for row in network.services {
            out.append(["service", row.id, row.nameJa, list(row.stops), row.certainty.rawValue].joined(separator: "|"))
        }
        for row in network.depots {
            out.append(["depot", row.id, row.nameJa, row.nearStation, String(row.tenthKmOffset), row.direction.rawValue,
                        optional(row.accessTrack), String(row.storageTracks), String(row.capacitySets),
                        String(row.fleetSets), String(row.fleetCars), row.certainty.rawValue]
                .joined(separator: "|"))
        }
        for row in network.regionBoxes {
            out.append(["box", row.id, String(row.southMicroDeg), String(row.northMicroDeg),
                        String(row.westMicroDeg), String(row.eastMicroDeg)].joined(separator: "|"))
        }
        for row in network.referenceCases {
            out.append(["case", row.id, row.kind.rawValue, row.subject, row.target, flag(row.flag), row.expected]
                .joined(separator: "|"))
        }
        for row in network.scenarios {
            out.append(["scenario", row.id, row.titleZh, row.kind.rawValue, row.subject, row.other,
                        list(row.targets), flag(row.flag), row.expected].joined(separator: "|"))
        }
        for row in network.pendingRows {
            out.append(["pending", row.scope, row.field].joined(separator: "|"))
        }
        return out.joined(separator: "\n")
    }

    /// 64-bit FNV-1a over the UTF-8 bytes of `text`.
    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash = fnvOffset
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* fnvPrime
        }
        return hash
    }

    public static func digest(_ network: HokurikuPhase5Network) -> UInt64 {
        fnv1a64(canonicalText(network))
    }
}
