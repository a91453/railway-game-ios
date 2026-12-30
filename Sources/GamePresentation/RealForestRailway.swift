import Foundation

// Decision 2463: the Alishan Forest Railway's own trains, before the player
// buys it. Its day of trains (`afr-schedule.json`) runs on several lines, and
// its trains turn back in dead ends the lines' drawings leave out: a main
// line train runs up into the tail at Diyi Fendao, Dier Fendao and Shenmu
// and comes out the other way, then goes on to Alishan along what the data
// calls the Shenmu Line. Here the lines as the trains run them, put together
// from `afr.json`'s drawings and its station tracks, and each train's run.
//
// Ported from the owner's reference, its forest railway timing
// (`afr-timing.js`): the running (``RealTrainPerformance/forest``), the
// places a train stops though its timetable passes them (`AFR_TURNBACKS`),
// and `createAfrTimetablePolicy`'s two rules for a passing time and its
// `hideAt`.

/// How the Alishan Forest Railway's real trains run (decision 2463).
enum RealForestRailway {
    /// The operations' key.
    static let system = "afr"
    static let mainLine = "AFR_MAIN", shenmuLine = "AFR_SHENMU", zhaopingLine = "AFR_ZHAOPING"
    static let chiayi = "嘉義", shenmu = "神木", alishan = "阿里山", zhaoping = "沼平"
    /// The places its main line trains turn back, from Chiayi.
    static let turnbacks = ["第一分道", "第二分道", "神木"]
    /// The main line's name on the station card and in the idle mode, where
    /// "本線" alone would not say whose.
    static let mainName = "阿里山林鐵本線"
    /// Where its platform track at Chiayi ends (OpenStreetMap way
    /// 840968352); the main line's drawing runs on 187 m past it.
    static let chiayiEnd = RealRailways.Coordinate(latitude: 23.4805, longitude: 120.442224)
    /// Half the length of a train, in km: a locomotive and five coaches, 74
    /// to 75.4 m. A train's place is its middle, so it stands this far short
    /// of a dead end.
    static let halfTrain = 0.038
    /// How far either side of a junction, in km, a drawing may be cut to
    /// join another.
    static let joinReach = 0.06
    /// How far from a turnback's station its corner is looked for, in km.
    static let cornerReach = 0.1
    /// How long after another train ends its run at a station a train may
    /// pass there, in seconds.
    static let clearSeconds = 60
    /// The first leg of each line, counted in turnbacks from Chiayi
    /// (``Map3DPushPull``'s table; the last from the reference's own last
    /// row, Alishan to Zhaoping).
    static let firstLeg = [shenmuLine: 3, zhaopingLine: 4]

    // MARK: - The lines as the trains run them

    /// `lines` with the main line on through its tails to Alishan, and the
    /// Shenmu and Zhaoping lines from the tracks their trains stand on; as
    /// they are where a drawing is missing.
    static func runningLines(_ lines: [RealOperationLine]) -> [RealOperationLine] {
        func shape(_ id: String) -> [RealRailways.Coordinate]? {
            lines.first { $0.id == id }.map(\.shape).flatMap { $0.count >= 2 ? $0 : nil }
        }
        guard let main = lines.first(where: { $0.id == mainLine }), let drawn = RealLineShape(main.shape),
              let start = drawn.points.indices.prefix(while: { drawn.cumulativeKm[$0] < 1 })
                .min(by: { RealLineShape.haversineKm(drawn.points[$0], chiayiEnd) < RealLineShape.haversineKm(drawn.points[$1], chiayiEnd) }),
              let shenmuShape = shape(shenmuLine), let zhaopingShape = shape(zhaopingLine), let stub = shape("AFR_YARD_\(alishan)"),
              let first = corner(at: turnbacks[0], of: main, drawn: drawn), let second = corner(at: turnbacks[1], of: main, drawn: drawn),
              start + 1 < first, first < second else { return lines }
        // Each turnback's tail, the way in and the way out.
        let junctions = [drawn.points[first], drawn.points[second], drawn.points[drawn.points.count - 1]]
        var tails: [(into: [RealRailways.Coordinate], out: [RealRailways.Coordinate])] = []
        for (name, junction) in zip(turnbacks, junctions) {
            guard let into = shape("AFR_YARD_\(name)"), let out = shape("AFR_YARD_\(name)_2") else { return lines }
            tails.append((oriented(into, from: junction), oriented(out, from: junction).reversed()))
        }
        // The platform at Alishan, from the way out to its end.
        let platform = oriented(stub, from: shenmuShape[shenmuShape.count - 1])

        let toAlishan = joined(joined(tails[2].out, shenmuShape), platform)
        let legs = [
            joined([chiayiEnd] + drawn.points[(start + 1)...first], tails[0].into),
            joined(joined(tails[0].out, Array(drawn.points[first...second])), tails[1].into),
            joined(joined(tails[1].out, Array(drawn.points[second...])), tails[2].into),
            toAlishan,
        ]
        var points: [RealRailways.Coordinate] = [], ends: [Int] = []
        for leg in legs {
            points += points.isEmpty ? leg[...] : leg.dropFirst()
            ends.append(points.count - 1)
        }
        guard let whole = RealLineShape(points) else { return lines }
        let turns = ends.dropLast().map { whole.cumulativeKm[$0] }
        // How much farther along each leg of the drawing now is, by a point
        // in its middle.
        func shift(_ from: Int, _ to: Int) -> Double {
            let middle = (from + to) / 2
            return points.firstIndex(of: drawn.points[middle]).map { whole.cumulativeKm[$0] - drawn.cumulativeKm[middle] } ?? 0
        }
        let shifts = [shift(start + 1, first), shift(first, second), shift(second, drawn.points.count - 1)]
        let corners = [drawn.cumulativeKm[first], drawn.cumulativeKm[second]]
        var stations = main.stations.map { station in
            if let turn = turnbacks.firstIndex(of: station.name) { return moved(station, to: turns[turn]) }
            if station.name == chiayi { return moved(station, to: 0) }
            let km = station.distanceKm ?? 0
            return moved(station, to: km + shifts[corners.count { $0 < km }])
        }
        let shenmuStations = lines.first { $0.id == shenmuLine }?.stations ?? []
        if let end = shenmuStations.first(where: { $0.name == alishan }) { stations.append(moved(end, to: whole.lengthKm)) }

        return lines.map { line in
            switch line.id {
            case mainLine:
                return line.running(name: line.name.replacingOccurrences(of: "本線", with: mainName), stations: stations, shape: points, turnsBackAt: turns)
            case shenmuLine:
                guard let along = RealLineShape(toAlishan) else { return line }
                return line.running(name: line.name, stations: line.stations.map { moved($0, to: $0.name == alishan ? along.lengthKm : 0) }, shape: toAlishan)
            case zhaopingLine:
                let way = joined(platform.reversed(), zhaopingShape)
                guard let along = RealLineShape(way), let own = RealLineShape(zhaopingShape),
                      let same = way.firstIndex(of: zhaopingShape[zhaopingShape.count / 2]) else { return line }
                let shift = along.cumulativeKm[same] - own.cumulativeKm[zhaopingShape.count / 2]
                return line.running(name: line.name, stations: line.stations.map {
                    moved($0, to: $0.name == alishan ? 0 : $0.name == zhaoping ? along.lengthKm : ($0.distanceKm ?? 0) + shift)
                }, shape: way)
            default:
                return line
            }
        }
    }

    private static func moved(_ station: RealOperationStation, to km: Double) -> RealOperationStation {
        RealOperationStation(name: station.name, latitude: station.latitude, longitude: station.longitude, distanceKm: km, dwellSec: station.dwellSec)
    }

    /// The point of `drawn` where the line folds back at station `name`: its
    /// sharpest turn within ``cornerReach``.
    private static func corner(at name: String, of line: RealOperationLine, drawn: RealLineShape) -> Int? {
        guard let km = line.stations.first(where: { $0.name == name })?.distanceKm else { return nil }
        return drawn.points.indices.dropFirst().dropLast().filter { abs(drawn.cumulativeKm[$0] - km) <= cornerReach }
            .max { turn(drawn.points[$0 - 1], drawn.points[$0], drawn.points[$0 + 1]) < turn(drawn.points[$1 - 1], drawn.points[$1], drawn.points[$1 + 1]) }
    }

    /// `points` from the end nearer `junction`.
    private static func oriented(_ points: [RealRailways.Coordinate], from junction: RealRailways.Coordinate) -> [RealRailways.Coordinate] {
        RealLineShape.haversineKm(points[0], junction) <= RealLineShape.haversineKm(points[points.count - 1], junction) ? points : points.reversed()
    }

    /// How far the way from `a` through `b` to `c` turns at `b`, in degrees;
    /// none where two are one place.
    static func turn(_ a: RealRailways.Coordinate, _ b: RealRailways.Coordinate, _ c: RealRailways.Coordinate) -> Double {
        let east = cos(b.latitude * .pi / 180)
        let ux = (b.longitude - a.longitude) * east, uy = b.latitude - a.latitude
        let vx = (c.longitude - b.longitude) * east, vy = c.latitude - b.latitude
        guard ux != 0 || uy != 0, vx != 0 || vy != 0 else { return 0 }
        return abs(atan2(ux * vy - uy * vx, ux * vx + uy * vy)) * 180 / .pi
    }

    /// `a` and on along `b`, each cut within ``joinReach`` of where they
    /// meet so that the way turns as little as it can there: a degree of
    /// turn weighs as much as a metre cut away.
    static func joined(_ a: [RealRailways.Coordinate], _ b: [RealRailways.Coordinate]) -> [RealRailways.Coordinate] {
        var best: (cost: Double, i: Int, j: Int)?
        var cutA = 0.0, i = a.count - 1
        while i >= 1, cutA <= joinReach {
            var cutB = 0.0, j = 0
            while j <= b.count - 2, cutB <= joinReach {
                if a[i] != b[j] {
                    let cost = max(turn(a[i - 1], a[i], b[j]), turn(a[i], b[j], b[j + 1])) + (cutA + cutB) * 1_000
                    if best.map({ cost < $0.cost }) ?? true { best = (cost, i, j) }
                }
                cutB += RealLineShape.haversineKm(b[j], b[j + 1])
                j += 1
            }
            cutA += RealLineShape.haversineKm(a[i - 1], a[i])
            i -= 1
        }
        guard let best else { return a + b }
        return Array(a[...best.i]) + Array(b[best.j...])
    }

    // MARK: - The trains

    /// The trains of `trains` that run on `line`: those all of whose stops
    /// are its stations, and no shorter line of `lines`' (a Shenmu Line train
    /// is not the main line's, though its two stations are on it).
    static func trains(of line: RealOperationLine, among lines: [RealOperationLine], in trains: [RealDailySchedule.Train]) -> [RealDailySchedule.Train] {
        let names = Dictionary(lines.map { ($0.id, Set($0.stations.map(\.name))) }, uniquingKeysWith: { a, _ in a })
        return trains.filter { train in
            guard train.stops.count >= 2 else { return false }
            let home = lines.filter { line in train.stops.allSatisfy { names[line.id]?.contains($0.name) ?? false } }
                .min { $0.stations.count < $1.stations.count }
            return home?.id == line.id
        }
    }

    /// `trains`' runs along `line`, each keyed by its number, among `all` the
    /// day's trains; `nil` for none.
    static func runs(of trains: [RealDailySchedule.Train], among all: [RealDailySchedule.Train], on line: RealOperationLine,
                     stationKm: [Double], lengthKm: Double) -> RealTrainTraffic.Runs? {
        let kmByName = Dictionary(zip(line.stations.map(\.name), stationKm), uniquingKeysWith: { a, _ in a })
        let made = trains.compactMap { train in
            run(of: train, among: all, on: line, kmByName: kmByName, lengthKm: lengthKm).map { (key: train.number, run: $0, name: Optional(train.number)) }
        }
        return made.isEmpty ? nil : RealTrainTraffic.Runs(keyed: made)
    }

    private static func run(of train: RealDailySchedule.Train, among all: [RealDailySchedule.Train], on line: RealOperationLine,
                            kmByName: [String: Double], lengthKm: Double) -> RealTrainRun? {
        let places = train.stops.compactMap { kmByName[$0.name] }
        guard places.count == train.stops.count, let from = places.first, let to = places.last, from != to else { return nil }
        let passing = turnbackTimes(of: train, places: places, turnsBackAt: line.turnsBackAt, passing: passingTimes(of: train, among: all))
        let way = to > from ? 1.0 : -1.0
        var stops: [RealTrainRun.Stop] = []
        for (index, stop) in train.stops.enumerated() {
            let isEnd = index == 0 || index == train.stops.count - 1
            let turns = !isEnd && line.turnsBackAt.contains(places[index])
            guard stop.stops || isEnd || turns || passing[index] != nil else { continue }
            let arrival = passing[index] ?? stop.arrivalSecond, departure = passing[index] ?? stop.departureSecond
            if turns {
                // Up to the end of the tail, and out again the other way
                // from the very same place.
                stops.append(.init(km: places[index] - way * halfTrain, arrival: arrival, departure: departure))
                stops.append(.init(km: places[index] + way * halfTrain, arrival: departure, departure: departure))
            } else {
                stops.append(.init(km: min(max(places[index], halfTrain), lengthKm - halfTrain), arrival: arrival, departure: departure))
            }
        }
        // `hideAt`: where another train starts from the place this one stands
        // at after its run, back the way it came, that is the train seen.
        let last = train.stops[train.stops.count - 1], before = train.stops[train.stops.count - 2].name
        let next = all.compactMap { other -> Int? in
            guard other.number != train.number, other.stops.count >= 2, other.stops[0].name == last.name, other.stops[1].name == before,
                  other.stops[0].arrivalSecond >= last.arrivalSecond, other.stops[0].arrivalSecond <= last.departureSecond else { return nil }
            return other.stops[0].arrivalSecond
        }.min()
        if let next, let end = stops.popLast() {
            stops.append(.init(km: end.km, arrival: end.arrival, departure: next))
        }
        return RealTrainRun(stops: stops, performance: .forest, yieldsAtEnd: next != nil)
    }

    /// When `train` passes each stop, by index, where another train of `all`
    /// says so (the times it passes are only reckoned from the distance, so
    /// they give way to those it calls at, `createAfrTimetablePolicy`): on
    /// single track, while a train the other way waits there; and once a
    /// train that ends there has cleared the platform.
    static func passingTimes(of train: RealDailySchedule.Train, among all: [RealDailySchedule.Train]) -> [Int: Int] {
        var times: [Int: Int] = [:]
        let stops = train.stops
        guard stops.count > 2 else { return times }
        for other in all where other.number != train.number {
            for index in 1..<stops.count - 1 where !stops[index].stops {
                guard let at = other.stops.firstIndex(where: { $0.name == stops[index].name }), at > 0 else { continue }
                let wait = other.stops[at], before = stops[index - 1], after = stops[index + 1]
                guard wait.departureSecond > wait.arrivalSecond, other.stops[at - 1].name == after.name else { continue }
                if at < other.stops.count - 1 {
                    guard other.stops[at + 1].name == before.name, wait.arrivalSecond > before.departureSecond,
                          wait.departureSecond < after.arrivalSecond else { continue }
                    times[index] = (wait.arrivalSecond + wait.departureSecond) / 2
                } else if stops[index].arrivalSecond >= wait.arrivalSecond - clearSeconds, stops[index].arrivalSecond <= wait.departureSecond + clearSeconds,
                          wait.departureSecond + clearSeconds < after.arrivalSecond {
                    times[index] = max(times[index] ?? 0, wait.departureSecond + clearSeconds)
                }
            }
        }
        return times
    }

    /// `passing` with the turnbacks `train` could not reach in the time the
    /// timetable leaves (it passes them by reckoned times: 192 seconds from
    /// Dier Fendao to Erwanping, 2.5 km, would take over 90 km/h): those
    /// between two stops it keeps time at, each leg at one speed, with the
    /// time it takes to speed up and to brake (``RealTrainPerformance/forest``).
    static func turnbackTimes(of train: RealDailySchedule.Train, places: [Double], turnsBackAt: [Double], passing: [Int: Int]) -> [Int: Int] {
        var times = passing
        let performance = RealTrainPerformance.forest, stops = train.stops
        // Seconds lost speeding up and braking, for each km/h of speed.
        let lost = (1 / performance.acceleration + 1 / performance.braking) / 2
        func isFree(_ index: Int) -> Bool {
            index > 0 && index < stops.count - 1 && passing[index] == nil && !stops[index].stops && turnsBackAt.contains(places[index])
        }
        /// Kept to the second: where it calls, ends, or waits to pass.
        func isKept(_ index: Int) -> Bool { index == 0 || index == stops.count - 1 || stops[index].stops || passing[index] != nil }
        var before = 0
        for after in stops.indices.dropFirst() where isKept(after) {
            defer { before = after }
            let free = (before + 1..<after).filter(isFree)
            guard !free.isEmpty else { continue }
            let marks = [before] + free + [after]
            let start = passing[before] ?? stops[before].departureSecond, end = passing[after] ?? stops[after].arrivalSecond
            let seconds = [start] + free.map { stops[$0].arrivalSecond } + [end]
            let lengths = zip(marks, marks.dropFirst()).map { abs(places[$1] - places[$0]) * 3_600 }
            let isShort = lengths.indices.contains { leg in
                let speed = min(performance.topSpeed, (lengths[leg] / lost).squareRoot())
                return speed > 0 && Double(seconds[leg + 1] - seconds[leg]) < lengths[leg] / speed + lost * speed
            }
            guard isShort else { continue }
            let whole = lengths.reduce(0, +), time = Double(end - start), each = Double(lengths.count) * lost
            let root = time * time - 4 * each * whole
            guard root > 0 else { continue }
            let speed = (time - root.squareRoot()) / (2 * each)
            var passed = Double(start)
            for (leg, index) in free.enumerated() {
                passed += lengths[leg] / speed + lost * speed
                times[index] = Int(passed.rounded())
            }
        }
        return times
    }

    // MARK: - Which end the locomotive is at

    /// Whether the locomotive of a train `km` along `line` (as it runs,
    /// ``runningLines(_:)``) going `way` (up the km at 0 or more) is behind,
    /// pushing: ``Map3DPushPull``'s table, by the turnbacks below it.
    static func isPushed(line: RealOperationLine, km: Double, way: Double) -> Bool {
        let leg = (firstLeg[line.id] ?? 0) + line.turnsBackAt.count { $0 <= km }
        return !Map3DPushPull.locomotiveLeads(leg: leg, up: way >= 0)
    }
}

extension RealOperationLine {
    /// The line as its trains run it (``RealForestRailway/runningLines(_:)``).
    fileprivate func running(name: String, stations: [RealOperationStation], shape: [RealRailways.Coordinate], turnsBackAt: [Double] = []) -> Self {
        Self(id: id, name: name, color: color, peakHeadwaySec: peakHeadwaySec, offpeakHeadwaySec: offpeakHeadwaySec, isHeadwayEstimated: isHeadwayEstimated,
             stations: stations, dwellSec: dwellSec, segmentRunSec: segmentRunSec, isLoop: isLoop, shape: shape, turnsBackAt: turnsBackAt)
    }
}

extension Map3DRealTrains {
    /// Decision 2463: a path of the trains' assignment (``RealRailDispatch``)
    /// measured from one end to the other, so a train goes along it as it
    /// goes along the line, by how much of the way is behind. Another
    /// system's train takes the point of its path nearest the line's drawing
    /// (``Laid/routePoint(at:system:runs:)``); the forest railway's drawing
    /// lies as much as 130 m from its track, and its paths turn back in the
    /// dead ends.
    struct Course {
        /// A stretch of a track between two of its points, and how far along
        /// the path its ends are, metres, going up the line.
        private struct Piece {
            let track: Int
            let from: Float, to: Float
            let start: Double, end: Double
        }

        private let pieces: [Piece]
        private let length: Double

        /// `runs`, of `tracks`, going up the line or (`up` false) down it;
        /// `nil` for no length.
        init?(_ runs: [RealRailDispatch.Run], of tracks: RealRailTracks, up: Bool) {
            var pieces: [Piece] = [], length = 0.0
            for run in up ? runs : runs.reversed() {
                let (from, to) = up ? (run.from, run.to) : (run.to, run.from)
                let points = tracks.tracks[run.track].points
                for at in stride(from: from, to: to, by: to > from ? 1 : -1) {
                    let next = to > from ? at + 1 : at - 1
                    let metres = RealLineShape.haversineKm(points[at], points[next]) * 1_000
                    guard metres > 0 else { continue }
                    pieces.append(Piece(track: run.track, from: Float(at), to: Float(next), start: length, end: length + metres))
                    length += metres
                }
            }
            guard length > 0 else { return nil }
            self.pieces = pieces
            self.length = length
        }

        /// Where on which track `share` of the way up is (0 at its lower
        /// end, 1 at its upper).
        func place(at share: Double) -> (track: Int, at: Float) {
            let along = min(max(share, 0), 1) * length
            var low = 0, high = pieces.count - 1
            while low < high {
                let middle = (low + high) / 2
                if pieces[middle].end < along { low = middle + 1 } else { high = middle }
            }
            let piece = pieces[low]
            return (piece.track, piece.from + (piece.to - piece.from) * Float((along - piece.start) / (piece.end - piece.start)))
        }
    }
}
