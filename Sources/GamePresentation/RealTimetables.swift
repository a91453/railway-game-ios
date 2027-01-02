import Foundation
import GameCore

// The real timetables of the `Railway/` site (`site_archive_clean/data/`),
// typed. Two formats, both read as the site reads them:
//
// - `<system>_times.json` (metro and light rail, the site's `freq` systems):
//   for each line, its timetable sets ("平日", "週六", …), each a list of
//   trips; a trip is a flat list `[station index, second of the day,
//   station index, second, …]` along the line's stations in
//   `<system>.json`. Seconds run past 86,400 for trips after midnight.
//   `days` names the set of each weekday (Sunday first), `holiday` the set
//   for public holidays, `dates` a set for particular days, and `kinds` (the
//   Airport MRT) one character per trip of a set: its kind, `0` for none.
//   The site picks the set of a service day in `index.html`
//   `prepFreqTimes` (ported in ``RealLineTimetable/setName(forServiceDay:)``).
// - `api/thsr-schedule.json` (the High Speed Rail, a `sched` system): one
//   day's trains, each with its stops' arrival and departure seconds.
//
// Not bundled: the site's `tra_schedule_dense.json` (TRA's every train,
// 7.6 MB, more than the rest of the data together), which nothing in the
// game uses yet; TRA's lines keep the headways of `tra.json`.
//
// Nothing here reaches GameCore: a save keeps none of it.

/// Why a file of real railway data could not be read, for the debug list
/// of load problems (``RealRailways/loadIssues``). A problem drops only the
/// file (or the part of it) it names.
public struct RealDataLoadIssue: Hashable, Sendable, CustomStringConvertible {
    /// The file, as the app bundles it (`tra.json`).
    public let file: String
    public let reason: String

    public init(file: String, reason: String) {
        self.file = file
        self.reason = reason
    }

    public init(file: String, error: any Error) {
        self.init(file: file, reason: String(describing: error))
    }

    public var description: String { "\(file): \(reason)" }
}

/// One trip of a metro or light rail timetable: the stations it calls at,
/// in order, each with its second of the service day.
public struct RealTimetableTrip: Hashable, Sendable {
    public struct Call: Hashable, Sendable {
        /// Index into the line's stations (`<system>.json`).
        public let stationIndex: Int
        /// Second of the service day; past 86,400 after midnight.
        public let second: Int

        public init(stationIndex: Int, second: Int) {
            self.stationIndex = stationIndex
            self.second = second
        }
    }

    public let calls: [Call]
    /// The trip's kind from the set's `kinds` (the Airport MRT: `1` all
    /// stops, `2` express), or `nil` where there is none (`0`).
    public let kind: Character?
    /// FINLAND-TRAINS-2: the train's own name from the set's `trains`
    /// (`PYO 265`, `IC 24`), where the file has one for each trip; the 3D
    /// map draws a night train as its own formation.
    public internal(set) var name: String?

    public init(calls: [Call], kind: Character? = nil) {
        self.calls = calls
        self.kind = kind
    }

    /// The trip as the file has it, `[index, second, index, second, …]`;
    /// `nil` for an odd count or fewer than two calls.
    init?(flat: [Int], kind: Character?) {
        guard flat.count >= 4, flat.count.isMultiple(of: 2) else { return nil }
        calls = stride(from: 0, to: flat.count, by: 2).map { Call(stationIndex: flat[$0], second: flat[$0 + 1]) }
        self.kind = kind
    }

    /// The site's `freqTrainTime`: second `secondOfDay` (0 ..< 86,400) on
    /// the trip's own clock (a trip that runs past midnight sees the small
    /// hours as the day before's), or `nil` while it does not run.
    public func time(at secondOfDay: Int) -> Int? {
        guard let first = calls.first?.second, let last = calls.last?.second else { return nil }
        var t = secondOfDay
        if t < first, t + 86_400 <= last { t += 86_400 }
        return t < first || t > last ? nil : t
    }
}

/// One line's timetable sets (`<system>_times.json` `lines[id]`).
public struct RealLineTimetable: Hashable, Sendable {
    /// The set of each weekday, Sunday first (the site's `days`).
    public let days: [String]
    /// The set for public holidays.
    public let holiday: String?
    /// Each set's trips, by its name.
    public let sets: [String: [RealTimetableTrip]]
    /// The set for particular service days (`YYYY-MM-DD`).
    public let dates: [String: String]
    /// Whether the trips are worked out from the official headway and
    /// first and last trains rather than published (the site's
    /// `estimated`).
    public let isEstimated: Bool

    /// The site's `prepFreqTimes`: the set a service day (`YYYY-MM-DD`)
    /// runs. A public holiday (``RealTimetables/publicHolidays``) runs the
    /// holiday set (or the first day's), any other day its weekday's; a
    /// day the file names runs its own set.
    public func setName(forServiceDay day: String) -> String? {
        var name: String?
        switch RealTimetables.publicHolidays[day] {
        case 1: name = holiday ?? days.first
        case 2: name = days.count > 1 ? days[1] : nil
        default: name = RealTimetables.weekday(of: day).flatMap { days.indices.contains($0) ? days[$0] : nil }
        }
        if let special = dates[day], sets[special] != nil { name = special }
        return name
    }

    /// The trips of the set a service day runs; none for an unknown set.
    public func trips(forServiceDay day: String) -> [RealTimetableTrip] {
        setName(forServiceDay: day).flatMap { sets[$0] } ?? []
    }
}

/// A system's timetables (`<system>_times.json`).
public struct RealSystemTimetable: Hashable, Sendable {
    public let system: String
    public let sourceNotes: String?
    public let isEstimated: Bool
    /// Each line's, by the line's ID in `<system>.json`.
    public let lines: [String: RealLineTimetable]

    public init(data: Data) throws {
        struct RawLine: Decodable {
            let days: [String]?
            let holiday: String?
            let sets: [String: [[Int]]]
            let dates: [String: String]?
            let kinds: [String: String]?
            let trains: [String: [String]]?
            let estimated: Bool?
        }
        struct RawFile: Decodable {
            let system: String
            let source_notes: String?
            let estimated: Bool?
            let lines: [String: RawLine]
        }
        let raw = try JSONDecoder().decode(RawFile.self, from: data)
        var lines: [String: RealLineTimetable] = [:]
        for (id, line) in raw.lines {
            var sets: [String: [RealTimetableTrip]] = [:]
            for (name, flat) in line.sets {
                // The site applies a set's kinds only when there is one for
                // each trip.
                let kinds = line.kinds?[name].map(Array.init).flatMap { $0.count == flat.count ? $0 : nil }
                let names = line.trains?[name].flatMap { $0.count == flat.count ? $0 : nil }
                sets[name] = try flat.enumerated().map { index, trip in
                    let kind = kinds.flatMap { $0[index] == "0" ? nil : $0[index] }
                    guard var parsed = RealTimetableTrip(flat: trip, kind: kind) else {
                        throw RealTimetables.FormatError.malformedTrip(line: id, set: name, index: index)
                    }
                    parsed.name = names?[index]
                    return parsed
                }
            }
            lines[id] = RealLineTimetable(
                days: line.days ?? [],
                holiday: line.holiday,
                sets: sets,
                dates: line.dates ?? [:],
                isEstimated: line.estimated ?? raw.estimated ?? false
            )
        }
        system = raw.system
        sourceNotes = raw.source_notes
        isEstimated = raw.estimated ?? false
        self.lines = lines
    }
}

/// One day's trains of a scheduled system (`api/thsr-schedule.json`).
public struct RealDailySchedule: Hashable, Sendable {
    public struct Stop: Hashable, Sendable {
        public let name: String
        public let coordinate: RealRailways.Coordinate
        public let arrivalSecond: Int
        public let departureSecond: Int
        /// Whether the train stops (`stop`), not just passes.
        public let stops: Bool
    }

    public struct Train: Hashable, Sendable {
        public let number: String
        public let stops: [Stop]
        /// The model the data names (`carName`, the TRA's `自強(3000障)`),
        /// when it names one (decision 240).
        public var model: String? = nil
    }

    public let system: String
    /// The day, `YYYYMMDD`.
    public let date: String?
    public let trains: [Train]

    public init(data: Data) throws {
        struct RawStop: Decodable {
            let name: String
            let lat: Double
            let lon: Double
            let arrSec: Int
            let depSec: Int
            let stop: Bool?
        }
        struct RawTrain: Decodable {
            let train: String
            let stops: [RawStop]
            let carName: String?
        }
        struct RawFile: Decodable {
            let system: String
            let date: String?
            let trains: [RawTrain]
        }
        let raw = try JSONDecoder().decode(RawFile.self, from: data)
        system = raw.system
        date = raw.date
        trains = raw.trains.map { train in
            Train(number: train.train, stops: train.stops.map {
                Stop(
                    name: $0.name,
                    coordinate: RealRailways.Coordinate(latitude: $0.lat, longitude: $0.lon),
                    arrivalSecond: $0.arrSec,
                    departureSecond: $0.depSec,
                    stops: $0.stop ?? true
                )
            }, model: train.carName)
        }
    }

    /// Each way's headway, in seconds, in the site's peak hours
    /// (``RealTimetables/peakHours``) or outside them: the time divided by
    /// the trains of the busier direction that leave their first stop in
    /// it. The site has no headway for a scheduled system (it runs each
    /// train), so this is the game's own reading of the day's trains.
    /// `nil` without trains.
    public func headwaySeconds(peak: Bool) -> Int? {
        var counts: [String: Int] = [:]
        var first = Int.max, last = Int.min
        for train in trains {
            guard let start = train.stops.first, let end = train.stops.last, train.stops.count >= 2 else { continue }
            first = min(first, start.departureSecond)
            last = max(last, start.departureSecond)
            guard RealTimetables.isPeak(second: start.departureSecond) == peak else { continue }
            // The High Speed Rail runs north and south.
            counts[end.coordinate.latitude < start.coordinate.latitude ? "south" : "north", default: 0] += 1
        }
        guard let busiest = counts.values.max(), busiest > 0, first < last else { return nil }
        let peakSeconds = RealTimetables.peakHours.reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) * 3_600 }
        let span = peak ? peakSeconds : max(Double(last - first) - peakSeconds, 3_600)
        return Int((span / Double(busiest)).rounded())
    }
}

public enum RealTimetables {
    public enum FormatError: Error, Hashable {
        case malformedTrip(line: String, set: String, index: Int)
    }

    /// The site's peak hours (`index.html` `PEAK`): 07:00–09:00 and
    /// 17:00–19:30.
    public static let peakHours: [ClosedRange<Double>] = [7 ... 9, 17 ... 19.5]

    /// The site's `isPeak(h)`: whether hour `hour` (fractional) is in the
    /// peak, `[a, b)`.
    public static func isPeak(hour: Double) -> Bool {
        peakHours.contains { hour >= $0.lowerBound && hour < $0.upperBound }
    }

    /// ``isPeak(hour:)`` at a second of the day (past 86,400 wraps).
    public static func isPeak(second: Int) -> Bool {
        isPeak(hour: Double(second % 86_400) / 3_600)
    }

    /// The site's `headwayOf(ln, h)`: the peak headway in the peak, the
    /// off-peak one otherwise.
    public static func headway(of line: RealOperationLine, atHour hour: Double) -> Int? {
        isPeak(hour: hour) ? line.peakHeadwaySec : line.offpeakHeadwaySec
    }

    /// The site's `TW_DAYTYPE`: Taiwan's public holidays of 2026 and 2027,
    /// as `index.html` lists them (1: a holiday).
    public static let publicHolidays: [String: Int] = [
        "2026-01-01": 1, "2026-02-15": 1, "2026-02-16": 1, "2026-02-17": 1, "2026-02-18": 1, "2026-02-19": 1,
        "2026-02-20": 1, "2026-02-27": 1, "2026-02-28": 1, "2026-04-03": 1, "2026-04-04": 1, "2026-04-05": 1,
        "2026-04-06": 1, "2026-05-01": 1, "2026-06-19": 1, "2026-09-25": 1, "2026-09-28": 1, "2026-10-09": 1,
        "2026-10-10": 1, "2026-10-25": 1, "2026-10-26": 1, "2026-12-25": 1,
        "2027-01-01": 1, "2027-02-04": 1, "2027-02-05": 1, "2027-02-06": 1, "2027-02-07": 1, "2027-02-08": 1,
        "2027-02-09": 1, "2027-02-10": 1, "2027-02-28": 1, "2027-03-01": 1, "2027-04-04": 1, "2027-04-05": 1,
        "2027-04-06": 1, "2027-04-30": 1, "2027-05-01": 1, "2027-06-09": 1, "2027-09-15": 1, "2027-09-28": 1,
        "2027-10-10": 1, "2027-10-11": 1, "2027-10-25": 1, "2027-12-24": 1, "2027-12-25": 1, "2027-12-31": 1,
    ]

    /// The weekday of `YYYY-MM-DD`, 0 for Sunday (JavaScript's
    /// `getUTCDay`), or `nil` for anything else. Computed from the
    /// proleptic Gregorian calendar, without a clock or time zone.
    public static func weekday(of day: String) -> Int? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1 ... 12).contains(m), (1 ... 31).contains(d) else { return nil }
        // Days from 1970-01-01 (Howard Hinnant's days_from_civil).
        let year = m <= 2 ? y - 1 : y
        let era = (year >= 0 ? year : year - 399) / 400
        let yoe = year - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        // 1970-01-01 was a Thursday.
        return ((days % 7) + 7 + 4) % 7
    }
}

/// One line's real trains for the real-world demo (decision 133), as
/// `tools/real-timetables/extract_pingxi_runs.py` writes them
/// (`tra_pingxi_runs.json`, from TRA's open data): the line's stations in
/// order, its trains each from one of them to another with every call's
/// arrival and departure second of the day and the weekdays it runs (0
/// Sunday), and where its trainsets stand at midnight.
public struct RealLineRuns: Sendable, Equatable {
    public struct Call: Sendable, Equatable {
        public let station: String
        public let arrival: Int64
        public let departure: Int64
    }

    public struct Run: Sendable, Equatable {
        /// The train number (`回送` for a positioning run).
        public let train: String
        public let calls: [Call]
        public let days: [Int]
        /// Whether it is not one of TRA's trains but added so the day ends
        /// where it began.
        public let positioning: Bool
        /// Decision 535 (continued, KLRT): on a ring, the way round it
        /// goes (``RingDirection/inner`` along ``RealLineRuns/stops``);
        /// `nil` on any other line.
        public var way: RingDirection? = nil

        /// Decision 605: the stations among its calls it passes without
        /// stopping (`"passes"`, the Taoyuan Airport MRT's express trains);
        /// empty for a run that stops at every one.
        public var passes: [String] = []

        /// Decision 1336: the train's kind as the file names it (`"type"`),
        /// which a four-track line's lanes are told by
        /// (``RealLineRuns/laned(by:)``); `nil` where the file names none.
        public var kind: String? = nil
        /// The more specific TRA formation when the weekly table names it.
        var model: String? = nil

        /// Decision 1336: the lane it runs on (`"lane"`, `"local"` or
        /// `"express"`; decision 1304's ``LineRun/lane``), on a line laid
        /// on four tracks; `nil` on every other line, and for a run of no
        /// lane.
        public var lane: RunLane? = nil

        /// The game's run of it on a line whose stops are `stops`, or the
        /// reverse of `stops` when `reversed`: from its first call to its
        /// last, the stations it ``passes`` passed (decision 605) and
        /// timed only where it stops.
        ///
        /// A run leaving from a station between the line's ends (the
        /// Taoyuan Airport MRT's expresses from Huanbei and Chang Gung)
        /// calls at the station after it, which it would pass: its train
        /// turns back there, and under traffic control a train whose own
        /// way out is held leaves by the route the line names for its first
        /// leg (decisions 323, 570), which the line names only between
        /// stations next to each other. Passing it, the run was never sent
        /// (decision 605, TYMC-EXPRESS-B).
        ///
        /// Decision 1336: a run of a lane (``lane``) keeps every pass,
        /// from a station between the ends too: a line laid on four
        /// tracks names each lane's leg past stations by its whole way
        /// (decision 1307), so the run's first leg is named, and a fast
        /// train starting on the way does not stop at the next station.
        /// Its lane goes with it, the same either way along the stops.
        public func lineRun(stops: [String], reversed: Bool = false) -> LineRun {
            let last = stops.count - 1
            func index(_ station: String) -> Int {
                let found = stops.firstIndex(of: station) ?? 0
                return reversed ? last - found : found
            }
            let passes = stoppingPasses(stops: stops)
            let stopping = passes.isEmpty ? calls : calls.filter { !passes.contains($0.station) }
            return LineRun(
                from: index(calls[0].station), to: index(calls[calls.count - 1].station),
                times: stopping.map { LineRunTime(arrival: $0.arrival, departure: $0.departure) },
                days: days.reduce(0) { $0 | 1 << $1 },
                way: reversed ? way.map { $0 == .inner ? .outer : .inner } : way,
                passes: passes.map(index), lane: lane
            )
        }

        /// The stations it passes as the game runs it on a line whose
        /// stops are `stops` (``lineRun(stops:reversed:)``): ``passes``,
        /// but for a run of no lane from a station between the line's
        /// ends, which calls at the station after it.
        func stoppingPasses(stops: [String]) -> [String] {
            var passes = passes
            if lane == nil, calls.count > 1, calls[0].station != stops.first, calls[0].station != stops.last {
                passes.removeAll { $0 == calls[1].station }
            }
            return passes
        }
    }

    /// The line's stations, by their Chinese names.
    public internal(set) var stops: [String]
    public internal(set) var runs: [Run]
    /// The trainsets standing at each station at midnight.
    public let overnight: [String: Int]
    /// The tracks with a platform each station needs: the most trainsets
    /// standing there at once (decision 315); 1 where the file does not say.
    /// HONGSHULIN-TURN: more at an end another line's trains run on to
    /// (``RealBranchLine/joinedTracks(_:in:)``).
    public internal(set) var tracks: [String: Int]
    /// Decision 535 (continued, KLRT): whether the line is a ring (the
    /// Kaohsiung Circular Light Rail), its runs going round it each way,
    /// its last stop followed by its first.
    public var ring = false
    /// Decision 2549: the trains of the fast lane that stand for the night
    /// on its own tracks, by the station: how many there face the line's
    /// last stop, and how many its first.
    public internal(set) var expressOvernight: [String: [Int]] = [:]

    /// Decision 1336: the timetable with each run of no lane on the lane
    /// `lane` names for its kind (``Run/kind``, the empty name for a run
    /// of none; a four-track line's, its kinds' lanes as its stretch
    /// lists them), a run that names its own lane keeping it. `nil` for a
    /// ring, whose runs have no lanes, and where two runs that stop at
    /// the same stations would then run on different lanes
    /// (``laneConflicts``), which a line refuses (decision 1304): nothing
    /// is put on a lane quietly.
    func laned(by lane: (String) -> RunLane) -> RealLineRuns? {
        guard !ring else { return nil }
        var copy = self
        copy.runs = runs.map { run in
            var run = run
            run.lane = run.lane ?? lane(run.kind ?? "")
            return run
        }
        return copy.laneConflicts.isEmpty ? copy : nil
    }

    /// Decision 1336: each two runs that stop at the same stations in the
    /// same order (as the game runs them, ``Run/stoppingPasses(stops:)``)
    /// on different lanes, or one on a lane and one on none, by their
    /// train numbers: the first run of each lane with the first run found
    /// before it on another. A line takes one lane for one order of stops
    /// (decision 1304: a train on its way reads its lane back from its
    /// calls). Empty where no run has a lane.
    var laneConflicts: [(first: String, second: String)] {
        guard runs.contains(where: { $0.lane != nil }) else { return [] }
        var seen: [[String]: [(lane: RunLane?, train: String)]] = [:]
        var conflicts: [(first: String, second: String)] = []
        for run in runs {
            let passes = run.stoppingPasses(stops: stops)
            let order = run.calls.map(\.station).filter { !passes.contains($0) }
            let before = seen[order] ?? []
            guard !before.contains(where: { $0.lane == run.lane }) else { continue }
            if let other = before.first { conflicts.append((other.train, run.train)) }
            seen[order, default: []].append((run.lane, run.train))
        }
        return conflicts
    }

    /// The timetable with every run stopping at each station it calls at:
    /// the Taoyuan Airport MRT's as it was before decision 605.
    func stoppingEverywhere() -> RealLineRuns {
        var copy = self
        copy.runs = runs.map { run in
            var run = run
            run.passes = []
            return run
        }
        return copy
    }

    /// Reads the file. Throws for one out of shape: a call that is not
    /// `[station, arrival, departure]`, or a run calling at a station that
    /// is not one of the line's.
    public init(data: Data) throws {
        try self.init(file: JSONDecoder().decode(File.self, from: data))
    }

    /// The lines of `tra_branch_runs.json` (decision 315,
    /// `tools/real-timetables/extract_branch_runs.py`), by their
    /// `tra.json` id (`PINGXI`).
    public static func branchLines(data: Data) throws -> [String: RealLineRuns] {
        struct Branches: Decodable {
            struct Line: Decodable {
                let network: String
            }

            let lines: [Line]
        }
        struct Files: Decodable {
            let lines: [File]
        }
        let names = try JSONDecoder().decode(Branches.self, from: data).lines.map(\.network)
        let files = try JSONDecoder().decode(Files.self, from: data).lines
        var lines: [String: RealLineRuns] = [:]
        for (name, file) in zip(names, files) {
            lines[name] = try RealLineRuns(file: file)
        }
        return lines
    }

    /// Decision 400 (10j-2): the lines of `metro_runs.json`
    /// (`tools/real-timetables/extract_metro_runs.py`), by their purchase's
    /// name (`ntdlrt:VB`); a line that shares its first stations with
    /// another also from where they part, for when the other is bought, by
    /// `ntdlrt:VB after ntdlrt:V`.
    public static func metroLines(data: Data) throws -> [String: RealLineRuns] {
        struct Metros: Decodable {
            struct Line: Decodable {
                let id: String
                let after: String?
                let through: String?
                /// KS-OLD-SAVE-SOUTH: the station a line's runs for a map
                /// that holds it only that far end at.
                let to: String?
            }

            let lines: [Line]
        }
        struct Files: Decodable {
            let lines: [File]
        }
        let names = try JSONDecoder().decode(Metros.self, from: data).lines.map { line in
            line.after.map { "\(line.id) after \($0)" } ?? line.through.map { "\(line.id) through \($0)" } ?? line.to.map { "\(line.id) to \($0)" } ?? line.id
        }
        let files = try JSONDecoder().decode(Files.self, from: data).lines
        var lines: [String: RealLineRuns] = [:]
        for (name, file) in zip(names, files) {
            var runs = try RealLineRuns(file: file)
            // Decision 995: its stations' real tracks.
            for (station, count) in RealBranchLine.realTracks(of: name) where runs.stops.contains(station) {
                runs.tracks[station] = count
            }
            lines[name] = runs
        }
        return lines
    }

    private struct File: Decodable {
        struct Run: Decodable {
            let train: String
            let calls: [[Call]]
            let days: [Int]
            let positioning: Bool?
            let way: String?
            let passes: [String]?
            /// Decision 1336: the train's kind, kept for a four-track
            /// line's lanes; anything but a name is read as none, as
            /// every file was before the key was read.
            let type: Kind?
            let model: String?
            let lane: String?
        }

        struct Kind: Decodable {
            let name: String?

            init(from decoder: any Decoder) throws {
                name = try? decoder.singleValueContainer().decode(String.self)
            }
        }

        enum Call: Decodable {
            case name(String)
            case second(Int64)

            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let second = try? container.decode(Int64.self) {
                    self = .second(second)
                } else {
                    self = .name(try container.decode(String.self))
                }
            }
        }

        let stops: [String]
        let overnight: [String: Int]
        let tracks: [String: Int]?
        let loop: Bool?
        let expressOvernight: [String: [Int]]?
        let runs: [Run]
    }

    /// Decision 2549: its runs but those of the fast lane, for a line laid
    /// without that lane's tracks.
    func withoutExpresses() -> RealLineRuns {
        var copy = self
        copy.runs.removeAll { $0.lane == .express }
        copy.expressOvernight = [:]
        return copy
    }

    private init(file: File) throws {
        func corrupt(_ why: String) -> DecodingError {
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: why))
        }
        stops = file.stops
        overnight = file.overnight
        tracks = file.tracks ?? [:]
        ring = file.loop ?? false
        expressOvernight = file.expressOvernight ?? [:]
        runs = try file.runs.map { run in
            let calls = try run.calls.map { call -> Call in
                guard call.count == 3, case .name(let station) = call[0], case .second(let arrival) = call[1], case .second(let departure) = call[2],
                      file.stops.contains(station)
                else { throw corrupt("Train \(run.train)'s call is not [one of the line's stations, arrival, departure].") }
                return Call(station: station, arrival: arrival, departure: departure)
            }
            // Decision 535 (continued, KLRT): a ring's run goes one way
            // round it; any other line's has none.
            let way: RingDirection?
            switch (file.loop ?? false, run.way) {
            case (false, nil): way = nil
            case (true, "inner"): way = .inner
            case (true, "outer"): way = .outer
            default: throw corrupt("Train \(run.train)'s way round is not inner or outer on a ring, or it has one on a line with ends.")
            }
            let passes = run.passes ?? []
            guard passes.allSatisfy({ name in calls.dropFirst().dropLast().contains { $0.station == name } }) else {
                throw corrupt("Train \(run.train) passes a station that is not one of its calls between its first and last.")
            }
            // Decision 1336: a lane is one of decision 1304's, and a
            // ring's run has none.
            let lane: RunLane?
            switch run.lane.map(RunLane.init(rawValue:)) {
            case nil: lane = nil
            case .some(let named?) where !(file.loop ?? false): lane = named
            default: throw corrupt("Train \(run.train)'s lane is not local or express, or it has one on a ring.")
            }
            return Run(
                train: run.train, calls: calls, days: run.days, positioning: run.positioning ?? false, way: way, passes: passes, kind: run.type?.name, model: run.model, lane: lane
            )
        }
        if let conflict = laneConflicts.first {
            throw corrupt("Trains \(conflict.first) and \(conflict.second) stop at the same stations on different lanes.")
        }
    }
}

/// Decision 532: a system's every train of a week (`tra-schedule.json`,
/// Taiwan Railway's, as `tools/real-timetables/extract_tra_schedule.py`
/// packs TRA's timetable of 2026-10-16): one real day of each weekday and
/// one weekday public holiday, each train with its number, kind and model,
/// the days it runs, and every station it calls at or passes with its
/// arrival and departure second of the service day (past 86,400 after
/// midnight).
public struct RealWeekTimetable: Hashable, Sendable {
    public struct Stop: Hashable, Sendable {
        /// The station, as the system's `<system>.json` names it.
        public let name: String
        public let arrival: Int
        public let departure: Int
        /// Whether the train stops, not just passes.
        public let stops: Bool
    }

    public struct Train: Hashable, Sendable {
        /// The train number (`2551`).
        public let number: String
        /// Its kind as the timetable sorts it (`區間車`, `自強`).
        public let kind: String
        /// Its model as the timetable names it (`自強(3000障)`).
        public let model: String
        /// Bit w for weekday w (Sunday 0) of ``RealWeekTimetable/days``,
        /// bit 7 for ``RealWeekTimetable/holiday``.
        public let dayBits: Int
        public let stops: [Stop]

        /// Whether it runs on game day `day` (``RealWeekTimetable/bit(of:)``).
        public func runs(on day: RealServiceDay) -> Bool {
            dayBits & (1 << RealWeekTimetable.bit(of: day)) != 0
        }
    }

    public enum FormatError: Error, Hashable {
        case malformedTrain(String)
    }

    /// The real day each weekday stands for, Sunday first (`YYYY-MM-DD`).
    public let days: [String]
    /// The real public holiday a holiday of the game stands for.
    public let holiday: String?
    public let trains: [Train]

    /// The bit of ``Train/dayBits`` game day `day` runs: a holiday the
    /// holiday's, any other day its weekday's.
    public static func bit(of day: RealServiceDay) -> Int {
        day.isHoliday ? 7 : day.weekday
    }

    public init(data: Data) throws {
        struct RawTrain: Decodable {
            let n: String
            let t: Int
            let k: Int
            let d: Int
            let s: [Int]
        }
        struct RawFile: Decodable {
            let days: [String]
            let holiday: String?
            let kinds: [String]
            let models: [String]
            let stations: [String]
            let trains: [RawTrain]
        }
        let raw = try JSONDecoder().decode(RawFile.self, from: data)
        days = raw.days
        holiday = raw.holiday
        trains = try raw.trains.map { train in
            // Three numbers a stop: the station (negative for one passed),
            // the first's arrival or the seconds since the stop before it
            // left, and how long it stands.
            guard train.s.count >= 6, train.s.count.isMultiple(of: 3), raw.kinds.indices.contains(train.t),
                  raw.models.indices.contains(train.k) else { throw FormatError.malformedTrain(train.n) }
            var stops: [Stop] = []
            stops.reserveCapacity(train.s.count / 3)
            var left = 0
            for at in stride(from: 0, to: train.s.count, by: 3) {
                let code = train.s[at], gap = train.s[at + 1], dwell = train.s[at + 2]
                let station = code >= 0 ? code : -code - 1
                guard raw.stations.indices.contains(station), gap >= 0, dwell >= 0 else { throw FormatError.malformedTrain(train.n) }
                let arrival = stops.isEmpty ? gap : left + gap
                left = arrival + dwell
                stops.append(Stop(name: raw.stations[station], arrival: arrival, departure: left, stops: code >= 0))
            }
            return Train(number: train.n, kind: raw.kinds[train.t], model: raw.models[train.k], dayBits: train.d, stops: stops)
        }
    }
}
