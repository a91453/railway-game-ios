// STATION-TRACK-SDO-GUIDE (decision 1592): a short card a player reads when
// a real station of the east coast corridor (the 臺東線 and the 南迴線) is
// selected: what kind of track the station stands on (a passing station of
// a single-track stretch, a station of a double-track stretch, a hub with
// stabling tracks), how long its platform track is, and what the usual
// formations (EMU500 4 輛, EMU800 8 輛, EMU3000 12 輛) do when they stop
// there: every door open, only the cars at the platform open (selective
// door operation), or too long to stop.
//
// Nothing here holds a fact of its own. The stations, their tracks and
// lengths are decision 1510's corridor (``TaiwanEastSouthInterlockingRegistry``);
// single or double stretches the Taitung Line's measured profile
// (``RealLineTrackProfile/taitungLine``, decision 1360) when the line's
// stops are given, otherwise decision 1510's segments; the hub the purchase
// lays with four tracks ``RealBranchLine/taitungFourTrackStations``
// (decision 1363); every door verdict is decision 1529's
// ``TraPlatformFitChecker`` itself; and the station's own building is
// decision 929's ``Map3DStudioStation``. Read-only and presentation-only:
// nothing here changes the world.

import Foundation

/// What kind of track a station of the corridor stands on (decision 1592).
public enum StationTrackKind: String, Sendable, Equatable, CaseIterable {
    /// A terminal or turn-back hub with four tracks or more and stabling
    /// (花蓮, 玉里, 臺東, 枋寮).
    case hub
    /// A station one of whose neighbouring stretches has two main tracks.
    case doubleTrack
    /// A station of a single-track stretch with a side track to pass on.
    case singleTrackPassing
    /// A station of a single-track stretch with no side track.
    case singleTrack
}

/// One formation's stop at the station, as decision 1529's engine answers
/// it (decision 1592).
public struct StationTrackSDOStop: Sendable, Equatable {
    public let formation: TraFormationID
    /// Cars with passenger doors.
    public let cars: Int
    /// The engine's own answer, unchanged.
    public let result: TraStopResult
    /// The player's line for it.
    public let hint: String

    public var verdict: TraStopVerdict { result.verdict }
    /// How many cars open their doors (0 when it may not stop).
    public var openCars: Int { result.openCars.count }
    /// The cars kept shut, by number.
    public var closedCars: [Int] { result.lockedCars }
    public var usesSelectiveDoors: Bool { result.verdict == .selectiveDoorOperation }
}

/// The card of one station (decision 1592).
public struct StationTrackSDOCard: Sendable, Equatable {
    public let stationName: String
    public let line: EastSouthLine
    public let kind: StationTrackKind
    public let mainTracks: Int
    public let sidingTracks: Int
    /// The platform track's usable length, whole metres.
    public let effectiveLengthM: Int
    /// Whether the 3D map draws the station's own building.
    public let hasStudioBuilding: Bool
    /// The train asked about; `nil` when no formation of the engine has
    /// that many cars of that length.
    public let requested: StationTrackSDOStop?
    /// The usual formations: 4, 8 and 12 cars.
    public let commonStops: [StationTrackSDOStop]
    public let title: String
    public let kindText: String
    public let trackSummary: String
    /// The line for the train asked about.
    public let sdoHint: String
    /// Empty when the station has no building of its own.
    public let studioText: String

    public var totalTracks: Int { mainTracks + sidingTracks }
}

/// The cards of a whole line, in corridor order from 花蓮 (decision 1592).
public struct StationTrackSDOCorridor: Sendable, Equatable {
    public let line: EastSouthLine
    public let title: String
    public let cards: [StationTrackSDOCard]
    /// How many stations stop the train asked about with selective doors.
    public let selectiveDoorStations: Int
    public let summary: String
}

/// Builds the cards from the existing data (decision 1592).
public enum StationTrackSDOGuide {
    public static let decision = 1592

    /// The usual formations every card shows: 4, 8 and 12 cars.
    public static let commonFormations: [TraFormationID] = [.emu500Quad, .emu800Commuter, .emu3000Express]

    /// The card of the corridor's station `name`, for a train of
    /// `trainCars` cars each `carLengthMM` long; `nil` for a name the
    /// corridor does not have or a signal post (no passengers board).
    /// `lineStops` are the line's stops in order as the game sold it
    /// (``RealLineRuns/stops``): given, the Taitung Line's measured profile
    /// says which stretches are double.
    public static func card(
        forStationName name: String, trainCars: Int = 12, carLengthMM: Int = 20_000,
        language: DisplayLanguage, lineStops: [String]? = nil
    ) -> StationTrackSDOCard? {
        let topology = EastSouthTopology.registry
        guard let node = topology.node(named: name), !node.isSignalPost else { return nil }
        let kind = kind(of: node, topology: topology, lineStops: lineStops)
        let lengthM = node.sidingEffectiveLengthMM / 1_000
        let platform = platform(forEffectiveLengthM: lengthM)
        let common = commonFormations.compactMap { id in
            TraCarriageDoorPlatformRegistry.formation(id).map { stop($0, platform: platform, lengthM: lengthM, language: language) }
        }
        let requested = formation(cars: trainCars, carLengthMM: carLengthMM)
            .map { stop($0, platform: platform, lengthM: lengthM, language: language) }
        let studio = hasStudioBuilding(stationName: name, line: node.line)
        return StationTrackSDOCard(
            stationName: name, line: node.line, kind: kind, mainTracks: node.mainTracks,
            sidingTracks: node.sidingTracks, effectiveLengthM: lengthM, hasStudioBuilding: studio,
            requested: requested, commonStops: common,
            title: language.text("\(name): tracks and doors", "\(name)站股道與開門"),
            kindText: kindText(kind, tracks: node.totalTracks, language: language),
            trackSummary: language.text(
                "\(node.mainTracks) main tracks, \(node.sidingTracks) side tracks, platform track \(lengthM) m",
                "正線 \(node.mainTracks) 股、側線 \(node.sidingTracks) 股，月台股道有效長 \(lengthM) 公尺"),
            sdoHint: requested?.hint ?? language.text(
                "This train's door layout is not known, so its stop here cannot be checked.",
                "此編組的車門配置未知，無法判斷停靠此站時如何開門。"),
            studioText: studio ? language.text("The 3D map draws this station's own building.", "3D 地圖上有此站的實景專屬站房。") : "")
    }

    /// Every passenger station of `line`, in corridor order from 花蓮.
    public static func corridorOverview(
        forLine line: EastSouthLine, trainCars: Int = 12, carLengthMM: Int = 20_000,
        language: DisplayLanguage, lineStops: [String]? = nil
    ) -> StationTrackSDOCorridor {
        let cards = EastSouthTopology.registry.nodes.filter { $0.line == line }.compactMap {
            card(forStationName: $0.name, trainCars: trainCars, carLengthMM: carLengthMM,
                 language: language, lineStops: lineStops)
        }
        let selective = cards.filter { $0.requested?.usesSelectiveDoors == true }.count
        let lineName = lineName(line, language: language)
        return StationTrackSDOCorridor(
            line: line, title: language.text("\(lineName): station tracks and doors", "\(lineName)各站股道與開門"),
            cards: cards, selectiveDoorStations: selective,
            summary: language.text(
                "\(cards.count) stations; a \(trainCars)-car train opens only some doors at \(selective) of them.",
                "共 \(cards.count) 站；\(trainCars) 輛編組在其中 \(selective) 站只開部分車門。"))
    }

    // MARK: - From the existing data

    /// The station's kind: a hub where decision 1363 lays four tracks or
    /// where decision 1510 clears ended trains to a depot or stabling with
    /// four tracks or more; otherwise by its neighbouring stretches.
    static func kind(of node: EastSouthNode, topology: EastSouthTopology, lineStops: [String]?) -> StationTrackKind {
        if RealBranchLine.taitungFourTrackStations.contains(node.name)
            || (node.isTerminalClearanceStation && node.totalTracks >= 4) {
            return .hub
        }
        if touchesDoubleTrack(node, topology: topology, lineStops: lineStops) { return .doubleTrack }
        return node.sidingTracks > 0 ? .singleTrackPassing : .singleTrack
    }

    /// Whether a stretch either side of the station has two main tracks:
    /// the Taitung Line's measured profile when its stops are given and
    /// hold the station, decision 1510's segments otherwise.
    static func touchesDoubleTrack(_ node: EastSouthNode, topology: EastSouthTopology, lineStops: [String]?) -> Bool {
        if node.line == .taitungLine, let stops = lineStops, let index = stops.firstIndex(of: node.name),
           let legs = RealLineTrackProfile.taitungLine.legs(alongEitherWay: stops) {
            return (index > 0 && legs[index - 1] >= 2) || (index < legs.count && legs[index] >= 2)
        }
        return [node.index - 1, node.index + 1].contains { neighbour in
            topology.segment(between: node.index, and: neighbour)?.kind == .doubleTrack
        }
    }

    /// The engine's platform of the class a platform of `lengthM` metres
    /// belongs to (the longest class whose least length it reaches), its
    /// ramp zone and stairs as decision 1529 has them; the stop is checked
    /// at the station's own length.
    static func platform(forEffectiveLengthM lengthM: Int) -> TraPlatform {
        let registry = TraCarriageDoorPlatformRegistry.self
        let grade = registry.grades.sorted { $0.minimumEffectiveLengthM > $1.minimumEffectiveLengthM }
            .first { lengthM >= $0.minimumEffectiveLengthM }?.grade ?? .simple
        return registry.platforms.first { $0.grade == grade } ?? registry.platforms[0]
    }

    /// The engine's formation of `cars` passenger cars, every vehicle a
    /// passenger car `carLengthMM` long; `nil` when it has none.
    static func formation(cars: Int, carLengthMM: Int) -> TraFormation? {
        let registry = TraCarriageDoorPlatformRegistry.self
        let perMetre = registry.centimetresPerMetre
        return registry.formations.first { formation in
            formation.cars.count == cars && formation.cars.allSatisfy { id in
                guard let type = registry.carType(id: id), !type.isLocomotive else { return false }
                return type.lengthCm * 1_000 / perMetre == carLengthMM
            }
        }
    }

    /// Whether the 3D map draws the station's own building: a TRA station
    /// of that name on the line in the station catalog, with a studio model.
    static func hasStudioBuilding(stationName: String, line: EastSouthLine) -> Bool {
        let network = lineNetwork(line)
        return Map3DStationKit.stations.contains { station in
            station.name == stationName && station.system == "tra_sched" && station.lines.contains(network)
                && Map3DStudioStation(rawValue: station.id) != nil
        }
    }

    static func lineNetwork(_ line: EastSouthLine) -> String {
        switch line {
        case .taitungLine: RealBranchLine.taitungNetwork
        case .southLinkLine: TaiwanSouthLinkSpec.lineName
        }
    }

    // MARK: - The player's words

    static func stop(_ formation: TraFormation, platform: TraPlatform, lengthM: Int, language: DisplayLanguage) -> StationTrackSDOStop {
        let result = TraPlatformFitChecker.check(
            formation: formation, platform: platform,
            platformLengthCm: lengthM * TraCarriageDoorPlatformRegistry.centimetresPerMetre, policy: .centered)
        let cars = result.passengerCars
        let hint: String
        switch result.verdict {
        case .allDoorsOpen:
            hint = language.text("A \(cars)-car train stopping here opens all its doors.", "\(cars) 輛編組停靠此站時全部車門開啟。")
        case .selectiveDoorOperation:
            let open = result.openCars.count
            let englishClosed = result.lockedCars.map(String.init).joined(separator: ", ")
            let chineseClosed = result.lockedCars.map(String.init).joined(separator: "、")
            hint = language.text(
                "A \(cars)-car train stopping here opens the doors of the \(open) cars at the platform; cars \(englishClosed) stay shut.",
                "\(cars) 輛編組停靠此站時將開啟靠月台之 \(open) 節車門，第 \(chineseClosed) 車不開門。")
        case .rejected:
            hint = language.text("A \(cars)-car train is too long to stop here.", "\(cars) 輛編組過長，不能停靠此站。")
        }
        return StationTrackSDOStop(formation: formation.id, cars: cars, result: result, hint: hint)
    }

    public static func kindText(_ kind: StationTrackKind, tracks: Int, language: DisplayLanguage) -> String {
        switch kind {
        case .hub: language.text("\(tracks)-track hub station with stabling tracks", "\(tracks) 股樞紐站（含留置線）")
        case .doubleTrack: language.text("Station on a double-track stretch", "雙線區間站")
        case .singleTrackPassing: language.text("Passing station on a single-track stretch", "單線區間待避站")
        case .singleTrack: language.text("Station on a single-track stretch", "單線區間站")
        }
    }

    static func lineName(_ line: EastSouthLine, language: DisplayLanguage) -> String {
        switch line {
        case .taitungLine: language.text("Taitung Line", "臺東線")
        case .southLinkLine: language.text("South-Link Line", "南迴線")
        }
    }
}
