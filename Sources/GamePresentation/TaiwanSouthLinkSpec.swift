// TAIWAN-SOUTH-LINK-WIRING-SPEC (decision 1387): the Taiwan Railway
// South-Link Line (南迴線, 枋寮–臺東) as a value-type route profile, and the
// rules a timetable on it must keep, before the line is sold.
//
// The line is single track and electrified from end to end but for one
// double stretch between the 中央號誌 and 古莊號誌 signal posts. Fourteen
// points lie along it: the twelve of the weekday timetable (decision 1367,
// 2026-10-19, 44 trains) and the two signal posts the timetable has no
// times for. 枋野 is a signal station: trains meet there, but no passenger
// gets on or off, so every run passes it (`stop: false`). 內獅 has one
// track and no loop, so two trains never meet there.
//
// ``SouthLinkPassingValidator`` checks runs against it: the order of their
// stations, their times, no passenger stop at a signal station, no two
// opposing trains on a single-track block at once, a meet only where a
// loop or the double stretch is, the platform each consist needs, and the
// two junctions (屏東線 at 枋寮, 臺東線 at 臺東).
//
// Rules and data only: nothing here lays track, reads the world or is read
// by the purchase yet. Values come from the decision 1357 data contract
// (station order, codes, kilometres, passing tracks, the double stretch),
// the decision 1367 timetable (counts and times), the decision 1372
// long-consist contract (car pitch) and decision 1402's platform lengths
// (each station's longest platform today, the shorter official reading
// where two disagree). Native: no reference validates a single-track
// South-Link timetable.

/// Which way a South-Link train runs.
enum SouthLinkDirection: String, Hashable, Sendable {
    /// 枋寮 towards 臺東.
    case eastbound
    /// 臺東 towards 枋寮.
    case westbound
}

/// One of the fourteen points along the line, in the line's order.
struct SouthLinkLocation: Hashable, Sendable {
    /// The name the timetable uses (the signal posts by the data
    /// contract's names).
    let name: String
    /// The four-digit station code, or nil where the contract has none.
    let code: String?
    /// Distance from 枋寮 in metres, or nil where no source gives one.
    let metresFromFangliao: Int?
    /// A signal station or post: trains may stand or meet, passengers may
    /// not board or alight.
    let isSignalOnly: Bool
    /// A loop where two trains of a single-track stretch can meet.
    let hasPassingLoop: Bool
    /// The most tracks one direction can stand on, or nil (a terminal, or
    /// a signal post with no source).
    let passingTracks: Int?
    /// Whether the weekday timetable lists it.
    let inTimetable: Bool
    /// Its longest platform today in whole metres (decision 1402: the
    /// shortest official reading, else OpenStreetMap's, rounded down), or
    /// nil where decision 1402 lists none (no EMU3000 calls there).
    let plannedPlatformMetres: Int?

    /// Whether a passenger train may call here.
    var allowsPassengerStop: Bool { !isSignalOnly }
}

/// A stretch between two neighbouring points with the same main tracks.
struct SouthLinkSegment: Hashable, Sendable {
    let from: String
    let to: String
    /// Main tracks: 1 or 2.
    let tracks: Int
    let electrified: Bool

    var isDoubleTrack: Bool { tracks >= 2 }
}

/// A position in millionths of a degree.
struct SouthLinkCoordinate: Hashable, Sendable {
    let latitudeMicrodegrees: Int
    let longitudeMicrodegrees: Int

    /// Whether the other point is within `tolerance` millionths of a
    /// degree on both axes.
    func isNear(_ other: SouthLinkCoordinate, tolerance: Int) -> Bool {
        abs(latitudeMicrodegrees - other.latitudeMicrodegrees) <= tolerance
            && abs(longitudeMicrodegrees - other.longitudeMicrodegrees) <= tolerance
    }
}

/// Where the South-Link Line meets another line at one of its ends.
struct SouthLinkJunction: Hashable, Sendable {
    /// The shared station, a South-Link terminal.
    let station: String
    let otherLine: String
    /// The other line's station next to the junction.
    let otherNeighbour: String
    /// The South-Link station next to the junction.
    let southLinkNeighbour: String
    let coordinate: SouthLinkCoordinate
}

/// The consists the platform check knows, with their car counts.
enum SouthLinkConsist: String, CaseIterable, Hashable, Sendable {
    /// EMU3000 自強, 12 cars.
    case emu3000
    /// Push-pull 自強, 14 cars.
    case pushPull
    /// 區間快, 8 cars.
    case localExpress

    /// Decision 1372: a real Taiwan Railway car's pitch in world units
    /// (20.3 m at 64 units a metre, rounded).
    static let carPitchUnits = 1299
    /// World units a metre (decision 1372).
    static let unitsPerMetre = 64

    var cars: Int {
        switch self {
        case .emu3000: 12
        case .pushPull: 14
        case .localExpress: 8
        }
    }

    /// End-to-end length in whole metres, rounded up: 244, 285 and 163.
    var requiredPlatformMetres: Int {
        (cars * Self.carPitchUnits + Self.unitsPerMetre - 1) / Self.unitsPerMetre
    }
}

/// One timetable entry of a run.
struct SouthLinkStopTime: Hashable, Sendable {
    let name: String
    let arrSec: Int
    let depSec: Int
    /// Whether the train calls (true) or passes (false, its times
    /// interpolated by the source).
    let stop: Bool
}

/// A train's run along the line, its stops in running order.
struct SouthLinkRun: Hashable, Sendable {
    let train: String
    let stops: [SouthLinkStopTime]
    /// The consist checked against platforms, or nil to skip that check.
    let consist: SouthLinkConsist?

    init(train: String, stops: [SouthLinkStopTime], consist: SouthLinkConsist? = nil) {
        self.train = train
        self.stops = stops
        self.consist = consist
    }
}

/// A meet the timetable plans: two opposing trains at one point.
struct SouthLinkMeet: Hashable, Sendable {
    let station: String
    let eastbound: String
    let westbound: String
}

/// A stretch between two neighbouring meet loops of the timetable, which
/// two opposing trains may share only if it holds double track.
struct SouthLinkBlock: Hashable, Sendable {
    /// Its 枋寮 end.
    let from: String
    /// Its 臺東 end.
    let to: String
    /// The points between, in the line's order.
    let via: [String]
    let containsDoubleTrack: Bool
}

/// When a train holds a block: from leaving its entry to reaching its exit.
struct SouthLinkOccupancy: Hashable, Sendable {
    let block: SouthLinkBlock
    let train: String
    let direction: SouthLinkDirection
    let enterSec: Int
    let leaveSec: Int
    /// Whether the train calls at both ends, so both times are the
    /// source's own and not interpolated.
    let timed: Bool
}

/// What a consist finds at a point's platform.
enum SouthLinkPlatformVerdict: Hashable, Sendable {
    case fits(spareMetres: Int)
    case tooShort(shortMetres: Int)
    /// No platform length is planned there yet.
    case unmeasured
    /// A signal station: no passenger platform.
    case noPassengerPlatform
    case unknownStation
}

/// A rule a run, meet or junction breaks.
enum SouthLinkIssue: Hashable, Sendable {
    case tooFewStops(train: String)
    case unknownStation(train: String, station: String)
    case notConsecutive(train: String, after: String, station: String)
    case timeRunsBackwards(train: String, station: String)
    case passengerStopAtSignalStation(train: String, station: String)
    case singleTrackConflict(from: String, to: String, eastbound: String, westbound: String, overlapSeconds: Int)
    case unknownMeetLocation(station: String)
    case meetWithoutPassingLoop(station: String, eastbound: String, westbound: String)
    case platformTooShort(train: String, station: String, requiredMetres: Int, plannedMetres: Int)
    case junctionNotTerminal(station: String)
    case junctionMissingOnOtherLine(station: String, line: String)
    case junctionNeighbourMismatch(station: String, line: String, expected: String, found: String?)
    case junctionOverlap(line: String, station: String)
    case junctionCoordinateMismatch(station: String, line: String)
}

/// Something worth a look that is not a broken rule.
enum SouthLinkAdvisory: Hashable, Sendable {
    /// Two opposing trains share the block with the double stretch: they
    /// meet on it or at its signal posts.
    case meetInsideDoubleSection(from: String, to: String, eastbound: String, westbound: String)
    /// Two opposing trains overlap on a single block, but at least one end
    /// time is an interpolated pass, so the overlap may not be real.
    case interpolatedOverlap(from: String, to: String, eastbound: String, westbound: String, overlapSeconds: Int)
    /// A consist calls where no platform length is planned.
    case platformUnmeasured(train: String, station: String)
}

/// The checks' findings.
struct SouthLinkReport: Hashable, Sendable {
    let issues: [SouthLinkIssue]
    let advisories: [SouthLinkAdvisory]

    var isValid: Bool { issues.isEmpty }
}

/// The counts a whole day's timetable is checked against.
struct SouthLinkTimetableSummary: Hashable, Sendable {
    let trains: Int
    let eastbound: Int
    let westbound: Int
    /// Runs that cross 枋野.
    let throughFangye: Int
    /// Runs that call at 枋野: always 0.
    let fangyeStops: Int
    let firstDepartureSec: Int?
    let lastArrivalSec: Int?
}

/// The South-Link Line's points, stretches, junctions and timetable
/// contract (decision 1387).
enum TaiwanSouthLinkSpec {
    static let lineName = "南迴線"
    /// The id decision 1367's run extractor gives the line.
    static let runsID = "southlink"
    /// The signal station every run passes.
    static let fangye = "枋野"

    /// The fourteen points, 枋寮 to 臺東.
    static let locations: [SouthLinkLocation] = [
        station("枋寮", "5120", 0, loop: true, tracks: 2, platform: 300),
        station("加祿", "5130", 5_360, loop: true, tracks: 4),
        station("內獅", "5140", 8_710, loop: false, tracks: 1),
        station("枋山", "5160", 13_630, loop: true, tracks: 2),
        SouthLinkLocation(
            name: "枋野", code: "5170", metresFromFangliao: 20_590, isSignalOnly: true,
            hasPassingLoop: true, passingTracks: 3, inTimetable: true, plannedPlatformMetres: nil),
        signalPost("中央號誌"),
        signalPost("古莊號誌"),
        station("大武", "5190", 43_760, loop: true, tracks: 3, platform: 300),
        station("瀧溪", "5200", 55_450, loop: true, tracks: 3, platform: 200),
        station("金崙", "5210", 63_750, loop: true, tracks: 3, platform: 240),
        station("太麻里", "5220", 74_710, loop: true, tracks: 2, platform: 300),
        station("知本", "5230", 86_490, loop: true, tracks: 2, platform: 300),
        station("康樂", "5240", 93_510, loop: true, tracks: 2, platform: 200),
        station("臺東", "6000", 98_080, loop: true, tracks: nil, platform: 300),
    ]

    /// The thirteen stretches between neighbouring points: all electrified,
    /// single but for 中央號誌–古莊號誌.
    static let segments: [SouthLinkSegment] = zip(locations, locations.dropFirst()).map { west, east in
        let double = west.name == "中央號誌" && east.name == "古莊號誌"
        return SouthLinkSegment(from: west.name, to: east.name, tracks: double ? 2 : 1, electrified: true)
    }

    /// 屏東線 at 枋寮 and 臺東線 at 臺東.
    static let junctions: [SouthLinkJunction] = [
        SouthLinkJunction(
            station: "枋寮", otherLine: "屏東線", otherNeighbour: "東海", southLinkNeighbour: "加祿",
            coordinate: SouthLinkCoordinate(latitudeMicrodegrees: 22_368_247, longitudeMicrodegrees: 120_595_286)),
        SouthLinkJunction(
            station: "臺東", otherLine: "臺東線", otherNeighbour: "山里", southLinkNeighbour: "康樂",
            coordinate: SouthLinkCoordinate(latitudeMicrodegrees: 22_793_468, longitudeMicrodegrees: 121_122_361)),
    ]

    /// About 50 m: how far a junction's position on the other line's data
    /// may lie from this one.
    static let junctionToleranceMicrodegrees = 450

    /// Decision 1367's weekday timetable (2026-10-19).
    static let timetableDate = "20261019"
    static let timetableContract = SouthLinkTimetableSummary(
        trains: 44, eastbound: 22, westbound: 22, throughFangye: 40, fangyeStops: 0,
        firstDepartureSec: 21_120, lastArrivalSec: 85_620)
    /// The four runs that do not cross 枋野: 枋寮↔加祿 and 臺東↔知本.
    static let shortTurnTrains = ["3303", "3310", "402", "417"]

    /// Decision 1402's `south_emu3000_calls`: each station's calls by
    /// trains named 3000 in the bundled South-Link timetable.
    static let emu3000Calls: [String: Int] = [
        "臺東": 26, "康樂": 2, "知本": 23, "太麻里": 19, "金崙": 13, "瀧溪": 2, "大武": 19, "枋寮": 26,
    ]
    /// Decision 1402's `south_emu3000_short`: stations where EMU3000s call
    /// but the adopted platform cannot take twelve cars. Kept on the short
    /// side on purpose (two official plans disagree at 康樂; the official
    /// reading is shorter than OpenStreetMap's at 金崙 and 瀧溪), so the
    /// platform check flags these calls until the platforms are measured.
    static let emu3000ShortStations = ["瀧溪", "金崙", "康樂"]

    static func location(named name: String) -> SouthLinkLocation? {
        locations.first { $0.name == name }
    }

    /// The twelve points the timetable lists, in order.
    static var timetableStations: [String] {
        locations.filter { $0.inTimetable }.map { $0.name }
    }

    /// The eleven points passengers may use.
    static var passengerStations: [String] {
        locations.filter { $0.inTimetable && $0.allowsPassengerStop }.map { $0.name }
    }

    /// The points with a meet loop.
    static var passingLoopStations: [String] {
        locations.filter { $0.hasPassingLoop }.map { $0.name }
    }

    /// Whether a double stretch begins or ends at the point.
    static func bordersDoubleTrack(_ name: String) -> Bool {
        segments.contains { $0.isDoubleTrack && ($0.from == name || $0.to == name) }
    }

    /// Whether two opposing trains may meet at the point: a loop, or an end
    /// of the double stretch.
    static func allowsMeet(at name: String) -> Bool {
        guard let place = location(named: name) else { return false }
        return place.hasPassingLoop || bordersDoubleTrack(name)
    }

    /// The blocks between neighbouring timetable loops, 枋寮 to 臺東.
    static var blocks: [SouthLinkBlock] {
        let names = locations.map { $0.name }
        let ends = locations.filter { $0.inTimetable && $0.hasPassingLoop }.map { $0.name }
        return zip(ends, ends.dropFirst()).compactMap { west, east in
            guard let first = names.firstIndex(of: west), let last = names.firstIndex(of: east) else { return nil }
            let via = Array(names[(first + 1)..<last])
            let double = segments[first..<last].contains { $0.isDoubleTrack }
            return SouthLinkBlock(from: west, to: east, via: via, containsDoubleTrack: double)
        }
    }

    private static func station(
        _ name: String, _ code: String, _ metres: Int, loop: Bool, tracks: Int?, platform: Int? = nil
    ) -> SouthLinkLocation {
        SouthLinkLocation(
            name: name, code: code, metresFromFangliao: metres, isSignalOnly: false,
            hasPassingLoop: loop, passingTracks: tracks, inTimetable: true, plannedPlatformMetres: platform)
    }

    private static func signalPost(_ name: String) -> SouthLinkLocation {
        SouthLinkLocation(
            name: name, code: nil, metresFromFangliao: nil, isSignalOnly: true,
            hasPassingLoop: false, passingTracks: nil, inTimetable: false, plannedPlatformMetres: nil)
    }
}

/// The South-Link timetable rules (decision 1387).
enum SouthLinkPassingValidator {
    /// Every check over a day's runs and planned meets.
    static func validate(runs: [SouthLinkRun], meets: [SouthLinkMeet] = []) -> SouthLinkReport {
        var issues: [SouthLinkIssue] = []
        var advisories: [SouthLinkAdvisory] = []
        var wellFormed: [SouthLinkRun] = []
        for run in runs {
            let own = validate(run: run)
            issues += own
            guard own.isEmpty else { continue }
            wellFormed.append(run)
            let platform = platformFindings(of: run)
            issues += platform.issues
            advisories += platform.advisories
        }
        let blocks = blockFindings(of: wellFormed)
        issues += blocks.issues
        advisories += blocks.advisories
        issues += validate(meets: meets)
        return SouthLinkReport(issues: issues, advisories: advisories)
    }

    /// One run's own rules: known stations in consecutive line order, times
    /// that never run backwards, and no passenger stop at a signal station.
    static func validate(run: SouthLinkRun) -> [SouthLinkIssue] {
        guard run.stops.count >= 2 else { return [.tooFewStops(train: run.train)] }
        let order = TaiwanSouthLinkSpec.timetableStations
        var issues: [SouthLinkIssue] = []
        var indices: [Int] = []
        for stop in run.stops {
            guard let index = order.firstIndex(of: stop.name) else {
                issues.append(.unknownStation(train: run.train, station: stop.name))
                continue
            }
            indices.append(index)
        }
        guard issues.isEmpty else { return issues }
        let step = indices[1] > indices[0] ? 1 : -1
        for (position, index) in indices.enumerated().dropFirst() where index != indices[position - 1] + step {
            issues.append(.notConsecutive(
                train: run.train, after: run.stops[position - 1].name, station: run.stops[position].name))
        }
        for (position, stop) in run.stops.enumerated() {
            let late = position > 0 && stop.arrSec < run.stops[position - 1].depSec
            if stop.depSec < stop.arrSec || late {
                issues.append(.timeRunsBackwards(train: run.train, station: stop.name))
            }
            if stop.stop, let place = TaiwanSouthLinkSpec.location(named: stop.name), !place.allowsPassengerStop {
                issues.append(.passengerStopAtSignalStation(train: run.train, station: stop.name))
            }
        }
        return issues
    }

    /// The run's direction, from its first two stations; nil when either
    /// is not a timetable station or they are the same.
    static func direction(of run: SouthLinkRun) -> SouthLinkDirection? {
        guard run.stops.count >= 2 else { return nil }
        let order = TaiwanSouthLinkSpec.timetableStations
        guard let first = order.firstIndex(of: run.stops[0].name),
              let second = order.firstIndex(of: run.stops[1].name),
              first != second
        else { return nil }
        return second > first ? .eastbound : .westbound
    }

    /// The blocks a run holds and when.
    static func occupancies(of run: SouthLinkRun) -> [SouthLinkOccupancy] {
        guard let direction = direction(of: run) else { return [] }
        var byName: [String: SouthLinkStopTime] = [:]
        for stop in run.stops {
            byName[stop.name] = stop
        }
        return TaiwanSouthLinkSpec.blocks.compactMap { block in
            guard let west = byName[block.from], let east = byName[block.to] else { return nil }
            let entry = direction == .eastbound ? west : east
            let exit = direction == .eastbound ? east : west
            return SouthLinkOccupancy(
                block: block, train: run.train, direction: direction,
                enterSec: entry.depSec, leaveSec: exit.arrSec, timed: entry.stop && exit.stop)
        }
    }

    /// Opposing trains on one block at once: allowed on the block with the
    /// double stretch, an error on a single block when both trains' times
    /// at both ends are their own calls, and an advisory when an end time
    /// is an interpolated pass.
    static func blockFindings(of runs: [SouthLinkRun]) -> (issues: [SouthLinkIssue], advisories: [SouthLinkAdvisory]) {
        let all = runs.flatMap { occupancies(of: $0) }
        let east = all.filter { $0.direction == .eastbound }
        let west = all.filter { $0.direction == .westbound }
        var issues: [SouthLinkIssue] = []
        var advisories: [SouthLinkAdvisory] = []
        for a in east {
            for b in west where a.block == b.block && a.enterSec < b.leaveSec && b.enterSec < a.leaveSec {
                let overlap = min(a.leaveSec, b.leaveSec) - max(a.enterSec, b.enterSec)
                let block = a.block
                if block.containsDoubleTrack {
                    advisories.append(.meetInsideDoubleSection(
                        from: block.from, to: block.to, eastbound: a.train, westbound: b.train))
                } else if a.timed && b.timed {
                    issues.append(.singleTrackConflict(
                        from: block.from, to: block.to, eastbound: a.train, westbound: b.train,
                        overlapSeconds: overlap))
                } else {
                    advisories.append(.interpolatedOverlap(
                        from: block.from, to: block.to, eastbound: a.train, westbound: b.train,
                        overlapSeconds: overlap))
                }
            }
        }
        return (issues, advisories)
    }

    /// Planned meets only at a loop or an end of the double stretch.
    static func validate(meets: [SouthLinkMeet]) -> [SouthLinkIssue] {
        meets.compactMap { meet in
            guard TaiwanSouthLinkSpec.location(named: meet.station) != nil else {
                return .unknownMeetLocation(station: meet.station)
            }
            guard TaiwanSouthLinkSpec.allowsMeet(at: meet.station) else {
                return .meetWithoutPassingLoop(station: meet.station, eastbound: meet.eastbound, westbound: meet.westbound)
            }
            return nil
        }
    }

    /// Whether a consist fits a point's planned platform.
    static func platformVerdict(for consist: SouthLinkConsist, at name: String) -> SouthLinkPlatformVerdict {
        guard let place = TaiwanSouthLinkSpec.location(named: name) else { return .unknownStation }
        guard place.allowsPassengerStop else { return .noPassengerPlatform }
        guard let planned = place.plannedPlatformMetres else { return .unmeasured }
        return compare(requiredMetres: consist.requiredPlatformMetres, plannedMetres: planned)
    }

    static func compare(requiredMetres: Int, plannedMetres: Int) -> SouthLinkPlatformVerdict {
        plannedMetres >= requiredMetres
            ? .fits(spareMetres: plannedMetres - requiredMetres)
            : .tooShort(shortMetres: requiredMetres - plannedMetres)
    }

    /// Each call of a run with a consist against the planned platforms.
    static func platformFindings(of run: SouthLinkRun) -> (issues: [SouthLinkIssue], advisories: [SouthLinkAdvisory]) {
        guard let consist = run.consist else { return ([], []) }
        var issues: [SouthLinkIssue] = []
        var advisories: [SouthLinkAdvisory] = []
        for stop in run.stops where stop.stop {
            switch platformVerdict(for: consist, at: stop.name) {
            case let .tooShort(shortMetres: short):
                issues.append(.platformTooShort(
                    train: run.train, station: stop.name,
                    requiredMetres: consist.requiredPlatformMetres,
                    plannedMetres: consist.requiredPlatformMetres - short))
            case .unmeasured:
                advisories.append(.platformUnmeasured(train: run.train, station: stop.name))
            case .fits, .noPassengerPlatform, .unknownStation:
                break
            }
        }
        return (issues, advisories)
    }

    /// A junction against the other line's stations, in its own order, and
    /// its position of the shared station.
    static func validate(
        junction: SouthLinkJunction, otherLineStations other: [String], otherCoordinate: SouthLinkCoordinate
    ) -> [SouthLinkIssue] {
        var issues: [SouthLinkIssue] = []
        let own = TaiwanSouthLinkSpec.timetableStations
        let name = junction.station
        if own.first == name || own.last == name {
            let neighbour = own.first == name ? own.dropFirst().first : own.dropLast().last
            if neighbour != junction.southLinkNeighbour {
                issues.append(.junctionNeighbourMismatch(
                    station: name, line: TaiwanSouthLinkSpec.lineName,
                    expected: junction.southLinkNeighbour, found: neighbour))
            }
        } else {
            issues.append(.junctionNotTerminal(station: name))
        }
        if other.first == name || other.last == name {
            let neighbour = other.first == name ? other.dropFirst().first : other.dropLast().last
            if neighbour != junction.otherNeighbour {
                issues.append(.junctionNeighbourMismatch(
                    station: name, line: junction.otherLine, expected: junction.otherNeighbour, found: neighbour))
            }
        } else {
            issues.append(.junctionMissingOnOtherLine(station: name, line: junction.otherLine))
        }
        let ownNames = Set(TaiwanSouthLinkSpec.locations.map { $0.name })
        for station in other where station != name && ownNames.contains(station) {
            issues.append(.junctionOverlap(line: junction.otherLine, station: station))
        }
        if !junction.coordinate.isNear(otherCoordinate, tolerance: TaiwanSouthLinkSpec.junctionToleranceMicrodegrees) {
            issues.append(.junctionCoordinateMismatch(station: name, line: junction.otherLine))
        }
        return issues
    }

    /// A day's runs counted the way the timetable contract is.
    static func summarize(_ runs: [SouthLinkRun]) -> SouthLinkTimetableSummary {
        let fangye = TaiwanSouthLinkSpec.fangye
        return SouthLinkTimetableSummary(
            trains: runs.count,
            eastbound: runs.filter { direction(of: $0) == .eastbound }.count,
            westbound: runs.filter { direction(of: $0) == .westbound }.count,
            throughFangye: runs.filter { run in run.stops.contains { $0.name == fangye } }.count,
            fangyeStops: runs.filter { run in run.stops.contains { $0.name == fangye && $0.stop } }.count,
            firstDepartureSec: runs.compactMap { $0.stops.first?.depSec }.min(),
            lastArrivalSec: runs.compactMap { $0.stops.last?.arrSec }.max())
    }
}
