import Foundation
import GameCore

// QUAD-TRACK-PHASE2A-ENGINE (decision 1307): a real line laid on four
// main tracks. Decision 1304 gave runs and route preferences a lane
// (``RunLane``), so a fast train and a stopping train that both call at
// the same two stations can each keep to their own pair of tracks; this
// file says how such a line is laid: which of its four tracks is which
// lane and which way, where each station's platforms stand, how the
// tracks move apart round a platform and back, where the lanes may change
// tracks, and the line's whole layout as the purchase builds it
// (``QuadTrackLaying``).
//
// No real line is declared four-track yet (``QuadTrackSpec/declared``
// is empty): every line sold lays and runs as before, bit for bit. The
// second stage (B) declares the real lines and lays them along their
// real ways.
//
// Which side the fast trains run is never fixed here: a line's
// ``ExpressSide`` says it (outside, as JR West's Kyoto and Kobe Lines; or
// inside, as the Keihan Main Line), and the line's old double track (its
// first track at 0 and its second 5 m to the left) is the stopping pair
// with the fast trains outside, the fast pair with them inside.
//
// Neither reference lays four tracks: native.

/// How a line's four tracks are shared out (decision 1307).
enum TrackArrangement: Hashable, Sendable {
    /// By direction: a fast and a stopping track each way, the lanes of
    /// one line (``RunLane``).
    case directional
    /// By line: two double lines side by side sharing their stations,
    /// each its own ``ServiceLine`` with no lanes.
    case byLine
}

/// Which pair of a directional four-track line the fast trains run on.
enum ExpressSide: Hashable, Sendable {
    /// Outside, the stopping trains inside (JR West's Kyoto and Kobe
    /// Lines): the line's old double track is the stopping pair.
    case outer
    /// Inside, the stopping trains outside (the Keihan Main Line): the
    /// line's old double track is the fast pair.
    case inner
}

/// Decision 1334. Physical roles in increasing offset order, looking
/// toward the last stop. A pair by line needs an explicit left-hand
/// line, since neither line is the inner pair there.
enum QuadTrackOrder: Hashable, Sendable {
    case directional(ExpressSide)
    case byLine(left: RunLane)

    var slots: [QuadTrackLaying.Track] {
        typealias Track = QuadTrackLaying.Track
        let forward = Track(lane: .express, up: true)
        let reverse = Track(lane: .express, up: false)
        let localForward = Track(lane: .local, up: true)
        let localReverse = Track(lane: .local, up: false)
        switch self {
        case .directional(.outer): return [forward, localForward, localReverse, reverse]
        case .directional(.inner): return [localForward, forward, reverse, localReverse]
        case .byLine(left: .express): return [forward, reverse, localForward, localReverse]
        case .byLine(left: .local): return [localForward, localReverse, forward, reverse]
        }
    }
}

/// Standard four-track sections in metres, centred on the midpoint of
/// the old double track. Unlike the anchored Phase 2A cross-section,
/// even the track at zero moves when the middle gap takes an island.
enum QuadSection: Hashable, Sendable {
    case through, singleIsland, twinIslands, tripleIslands

    private static let spacing = QuadGeometry.spacing / QuadGeometry.metre
    private static let island = QuadGeometry.island / QuadGeometry.metre

    var centres: [Double] {
        let middle = -Self.spacing / 2
        let halfGap = (self == .singleIsland || self == .tripleIslands ? Self.island : Self.spacing) / 2
        let outer = halfGap + (self == .twinIslands || self == .tripleIslands ? Self.island : Self.spacing)
        return [middle - outer, middle - halfGap, middle + halfGap, middle + outer]
    }

    func offset(of track: QuadTrackLaying.Track, in order: QuadTrackOrder) -> Double? {
        order.slots.firstIndex(of: track).map { centres[$0] }
    }
}

/// Whether a station's fast tracks have platforms.
enum ExpressPlatformUse: Hashable, Sendable {
    /// They do, as its form lays them.
    case open
    /// They do not: the fast trains pass, and no ``TrackPlatform`` is
    /// laid on their tracks there.
    case closed
    /// They do, used at the peaks only (the timetable says when); laid as
    /// ``open``.
    case peakOnly
}

/// One track of a four-track line's cross-section.
struct QuadTrack: Hashable, Sendable {
    /// How far it stands from the line's way, in world units: positive on
    /// the right going up the way (toward its last node), as a loop's
    /// offset; the line's first track at 0, its second at
    /// `-HighSpeedDemo.trackOffset`.
    let offset: Double
    let lane: RunLane
    /// Whether its trains run up the way (toward its last node, keeping
    /// left: the tracks on the left); `false`, down.
    let up: Bool
    /// Whether it has a platform at the station.
    let platform: Bool
}

/// The form of a four-track station: where its platforms stand among its
/// tracks.
enum QuadPlatformForm: Hashable, Sendable {
    /// No platforms: four tracks at the line's spacing.
    case through
    /// One island between the two stopping tracks; the fast tracks pass
    /// outside it. Only with the fast trains outside (``ExpressSide/outer``).
    case localIsland
    /// A side platform outside each stopping track; the fast tracks have
    /// none.
    case localSides
    /// Two islands, each between a direction's fast and stopping track:
    /// a change across the platform the same way.
    case twinIslands
    /// Three islands, one between each two tracks.
    case tripleIslands
    /// One island between the two fast tracks, a side platform outside
    /// each stopping track. Only with the fast trains inside
    /// (``ExpressSide/inner``).
    case expressCentreIsland
    /// A station's own tracks, as listed.
    case perStation([QuadTrack])
}

/// A four-track station's (or the line between them) tracks across the
/// way, right to left.
struct QuadCrossSection: Hashable, Sendable {
    /// Its tracks, from the right (the largest offset) to the left.
    let tracks: [QuadTrack]

    /// How far its tracks stand to either side of the way.
    var extent: ClosedRange<Double> {
        let offsets = tracks.map(\.offset)
        return min(0, offsets.min() ?? 0)...max(0, offsets.max() ?? 0)
    }

    /// The track of `lane` that runs `up` or down.
    func track(lane: RunLane, up: Bool) -> QuadTrack? {
        tracks.first { $0.lane == lane && $0.up == up }
    }

    /// The same, the fast tracks with no platform (``ExpressPlatformUse/closed``).
    var closingExpressPlatforms: QuadCrossSection {
        QuadCrossSection(tracks: tracks.map { QuadTrack(offset: $0.offset, lane: $0.lane, up: $0.up, platform: $0.lane == .express ? false : $0.platform) })
    }

    /// The cross-section of a station of `form` on a line whose fast
    /// trains run on `express`'s pair. The two tracks of the line's old
    /// double track stand where they did (the right one at 0, the left
    /// one the line's spacing or an island's width to the left of it);
    /// the others move out from them. A form a line's ``ExpressSide``
    /// cannot have (``QuadPlatformForm/localIsland`` inside,
    /// ``QuadPlatformForm/expressCentreIsland`` outside, which
    /// ``QuadTrackSpec/issues(stops:)`` reports) is laid as the nearest
    /// it can: side platforms, or two islands.
    static func of(_ form: QuadPlatformForm, express: ExpressSide) -> QuadCrossSection {
        let s = QuadGeometry.spacing, i = QuadGeometry.island
        let lanes: [RunLane] = express == .outer ? [.express, .local, .local, .express] : [.local, .express, .express, .local]
        func section(_ offsets: [Double], platforms: (RunLane) -> Bool) -> QuadCrossSection {
            QuadCrossSection(tracks: (0..<4).map { QuadTrack(offset: offsets[$0], lane: lanes[$0], up: $0 >= 2, platform: platforms(lanes[$0])) })
        }
        switch form {
        case .through:
            return section([s, 0, -s, -2 * s]) { _ in false }
        case .localIsland:
            guard express == .outer else { return of(.localSides, express: express) }
            return section([s, 0, -i, -i - s]) { $0 == .local }
        case .localSides:
            // Outside, a side platform between each stopping track and
            // the fast track beyond it: an island's width apart.
            return express == .outer ? section([i, 0, -s, -s - i]) { $0 == .local } : section([s, 0, -s, -2 * s]) { $0 == .local }
        case .twinIslands:
            return section([i, 0, -s, -s - i]) { _ in true }
        case .tripleIslands:
            return section([i, 0, -i, -2 * i]) { _ in true }
        case .expressCentreIsland:
            guard express == .inner else { return of(.twinIslands, express: express) }
            return section([s, 0, -i, -i - s]) { _ in true }
        case .perStation(let tracks):
            return QuadCrossSection(tracks: tracks.sorted { $0.offset > $1.offset })
        }
    }

    /// What is wrong with it for a directional line: each lane once each
    /// way, the old first track at 0, and neighbours at least
    /// ``RailwayNetwork/trackSpacing`` apart.
    var problems: [String] {
        var problems: [String] = []
        if tracks.count != 4 { problems.append("\(tracks.count) tracks, not 4") }
        for lane in [RunLane.local, .express] {
            for up in [false, true] where tracks.filter({ $0.lane == lane && $0.up == up }).count != 1 {
                problems.append("not one \(lane.rawValue) track \(up ? "up" : "down")")
            }
        }
        if !tracks.contains(where: { $0.offset == 0 }) { problems.append("no track at the line's way") }
        let offsets = tracks.map(\.offset).sorted()
        for (a, b) in zip(offsets, offsets.dropFirst()) where b - a < Double(RailwayNetwork.trackSpacing) {
            problems.append("two tracks \(Int((b - a) / QuadGeometry.metre)) m apart")
        }
        return problems
    }
}

/// A station of a four-track stretch.
struct QuadStationSpec: Hashable, Sendable {
    /// By the name the line's stops have.
    let name: String
    let form: QuadPlatformForm
    let expressPlatforms: ExpressPlatformUse
    /// Whether the lanes may change tracks here: only such a station has
    /// crossovers between a direction's fast and stopping tracks.
    let changeover: Bool

    init(name: String, form: QuadPlatformForm, expressPlatforms: ExpressPlatformUse = .open, changeover: Bool = false) {
        self.name = name
        self.form = form
        self.expressPlatforms = expressPlatforms
        self.changeover = changeover
    }

    /// Its cross-section on a line whose fast trains run on `express`'s
    /// pair.
    func section(express: ExpressSide) -> QuadCrossSection {
        let section = QuadCrossSection.of(form, express: express)
        return expressPlatforms == .closed ? section.closingExpressPlatforms : section
    }
}

/// A real line's four-track stretch (decision 1307).
struct QuadTrackSpec: Hashable, Sendable {
    /// The line, as it is sold (``RealBranchLine/id``).
    let line: String
    let arrangement: TrackArrangement
    let express: ExpressSide
    /// Its first and last stations, by the line's stop names.
    let from: String
    let to: String
    /// Every station from `from` to `to`, in the line's order.
    let stations: [QuadStationSpec]
    /// The lane whose tracks the line's depot leads leave
    /// (``RealLineDepotLayout``): the outer pair's, as a lead may not
    /// cross the other lane's track.
    let depotLane: RunLane
    /// The real timetable's train kinds, by their name, and the lane each
    /// runs on; a kind not named runs on the stopping lane.
    let lanes: [String: RunLane]

    init(
        line: String, arrangement: TrackArrangement = .directional, express: ExpressSide, from: String, to: String,
        stations: [QuadStationSpec], depotLane: RunLane = .local, lanes: [String: RunLane] = [:]
    ) {
        self.line = line
        self.arrangement = arrangement
        self.express = express
        self.from = from
        self.to = to
        self.stations = stations
        self.depotLane = depotLane
        self.lanes = lanes
    }

    /// The lane a train of the real kind `kind` runs on.
    func lane(ofKind kind: String) -> RunLane { lanes[kind] ?? .local }

    /// The cross-section between its stations.
    var plain: QuadCrossSection { .of(.through, express: express) }

    /// The real lines' four-track stretches. None in the first part of
    /// the second stage: every line is laid as before.
    static let declared: [QuadTrackSpec] = []

    /// Stretches a test lays in place of ``declared`` (bound with
    /// `QuadTrackSpec.$injected.withValue`); `nil` in the game.
    @TaskLocal static var injected: [QuadTrackSpec]? = nil

    /// The four-track stretch of `line`, if one is declared.
    static func declared(of line: String) -> QuadTrackSpec? {
        (injected ?? declared).first { $0.line == line }
    }

    /// What is wrong with it for a line whose stations are `stops`; empty
    /// when nothing is.
    func issues(stops: [String]) -> [String] {
        var issues: [String] = []
        guard let first = stops.firstIndex(of: from) else { return ["\(from) is not a station of the line"] }
        guard let last = stops.lastIndex(of: to) else { return ["\(to) is not a station of the line"] }
        guard first < last else { return ["\(from) does not come before \(to)"] }
        let names = stations.map(\.name)
        if names != Array(stops[first...last]) {
            for name in names where !stops[first...last].contains(name) { issues.append("\(name) is not a station from \(from) to \(to)") }
            for name in stops[first...last] where !names.contains(name) { issues.append("\(name) has no four-track station") }
            if issues.isEmpty { issues.append("its stations are not in the line's order") }
        }
        if arrangement == .byLine, !lanes.isEmpty { issues.append("a four-track line by line has no lanes") }
        for station in stations {
            switch (station.form, express) {
            case (.localIsland, .inner): issues.append("\(station.name): one island between the stopping tracks needs the fast trains outside")
            case (.expressCentreIsland, .outer): issues.append("\(station.name): one island between the fast tracks needs them inside")
            default: break
            }
            if arrangement == .directional {
                issues += station.section(express: express).problems.map { "\(station.name): \($0)" }
            }
        }
        // The depot's leads leave the outermost track on their side.
        let outer: RunLane = express == .outer ? .express : .local
        if arrangement == .directional, depotLane != outer { issues.append("the depot's leads would cross the \(outer.rawValue) track") }
        if !SharedCorridorSpec.declared(of: line).isEmpty || SharedCorridorSpec.declared.contains(where: { $0.host == line }) {
            issues.append("\(line) also runs on, or carries, a shared corridor")
        }
        return issues
    }
}

/// The geometry of a four-track line (decision 1307 §2).
enum QuadGeometry {
    static let metre = RealLineAcquisition.metre
    /// Two neighbouring tracks with no platform between: the line's
    /// spacing, 5 m.
    static let spacing = HighSpeedDemo.trackOffset
    /// Two tracks with an island between: 11 m, the 8 m grade of
    /// ``islandWidths``.
    static let island = RealLineAcquisition.islandSpacing
    /// The grades of an island platform's width (decision 1304 §9.1), in
    /// world units: 6, 8, 10 and 14 m.
    static let islandWidths = [6.0, 8, 10, 14].map { $0 * metre }
    /// What an island's two tracks stand apart beside the platform's
    /// width: a car's width and the gap to the platform edge each side,
    /// 3 m in all, so the game's 11 m is the 8 m grade.
    static let islandMargin = 3 * metre

    /// The tracks' spacing round an island `width` wide.
    static func islandSpacing(width: Double) -> Double { width + islandMargin }

    /// How far apart two turnouts of a four-track throat stand along the
    /// line: the base 6 m that keeps their geometry apart, but never
    /// closer than any two nodes the game lays (``NetworkBuilding/minimumSpacing``,
    /// 22 m).
    static let crossoverStagger = max(6 * metre, Double(NetworkBuilding.minimumSpacing))

    /// How far a track moves `offset` across: 50 m, and 10 m more for
    /// each metre.
    static func reach(offset: Double) -> Double { 50 * metre + 10 * abs(offset) }

    /// ``reach(offset:)``, no more than half `gap`, the stretch it is laid
    /// in.
    static func reach(offset: Double, within gap: Double) -> Double { min(reach(offset: offset), max(0, gap / 2)) }

    /// The radius a crossover between a four-track line's tracks is laid
    /// at.
    static let crossoverRadius = 160 * metre

    /// The base length of a scissors crossover between two tracks.
    static let scissorsBase = 40 * metre

    /// The length of a scissors crossover between tracks `spacing` apart
    /// for trains that turn no tighter than `radius`: the base 40 m, or
    /// the two reverse curves of `radius` across `spacing`
    /// (√(4Rs − s²)) where longer, but never so long that its middle's
    /// diamond is shallower than ``NetworkDiamond/minimumSine``. Longer
    /// with a wider spacing and with a larger radius.
    static func scissorsLength(spacing: Double, radius: Double) -> Double {
        let curves = (max(0, 4 * radius * spacing - spacing * spacing)).squareRoot()
        return min(longestScissors(spacing: spacing), max(scissorsBase, curves))
    }

    /// The longest scissors crossover between tracks `spacing` apart whose
    /// diamond keeps to ``NetworkDiamond/minimumSine``.
    static func longestScissors(spacing: Double) -> Double {
        spacing / tan(asin(NetworkDiamond.minimumSine) / 4)
    }

    /// The sine of the angle the two diagonals of a scissors crossover
    /// `length` long between tracks `spacing` apart cross at: each a pair
    /// of reverse curves, steepest in the middle at twice the chord's
    /// angle, so they cross at four times it.
    static func diamondSine(spacing: Double, length: Double) -> Double {
        sin(4 * atan(spacing / length))
    }

    /// A main line's cant and the cant deficiency its trains may run
    /// with, in millimetres on 1,067 mm gauge: the game's curve limit
    /// (``CurveSpeedLimit/kmhSquaredPerMetre``, V = 4.4√R) is what the two
    /// together give, V² = 127·R·(105 + 58) ÷ 1067 = 19.4·R.
    static let mainLineCant = 105.0
    static let cantDeficiency = 58.0

    /// The limit through a curve of `radius` (world units) on a track the
    /// fast trains pass a station on: the main line's, its cant kept.
    static func throughSpeedLimit(radius: Double) -> Int64? {
        CurveSpeedLimit.speed(radiusMetres: Int64((radius / metre).rounded(.down)))
    }

    /// The limit through a curve of `radius` (world units) beside a
    /// platform, where the track has no cant: the deficiency alone, so
    /// V² = 19.4·R·58 ÷ 163; posted as the curve rule posts them, in
    /// steps of 5 km/h rounded down and never below the lowest, and
    /// `nil` where it is at least the highest.
    static func platformSpeedLimit(radius: Double) -> Int64? {
        let squared = Double(CurveSpeedLimit.kmhSquaredPerMetre) / 100 * (radius / metre) * cantDeficiency / (mainLineCant + cantDeficiency)
        let speed = squared.squareRoot()
        guard speed < Double(CurveSpeedLimit.highest) else { return nil }
        return max(CurveSpeedLimit.lowest, Int64(speed) / CurveSpeedLimit.step * CurveSpeedLimit.step)
    }
}

/// A four-track line's layout along its way, as the purchase builds it
/// (decision 1307 §3): its four tracks, each a piece of its own from one
/// end of the line to the other with its lane and way
/// (``RealLineAcquisition/Piece/lane``, ``RealLineAcquisition/Piece/up``),
/// moving out from the line's spacing to each station's cross-section and
/// back; at each changeover station two crossovers each way between the
/// direction's two lanes; at each end, a ladder of crossovers from the
/// tracks coming in to those going out, where the trains turn back; the
/// platforms; and a train of each lane standing at each end.
struct QuadTrackLaying {
    /// A track, by its lane and way.
    struct Track: Hashable, Sendable {
        let lane: RunLane
        let up: Bool
    }

    /// A crossover laid: between which tracks, by its pieces, and at
    /// which station (by its index).
    struct Crossover: Hashable, Sendable {
        let piece: Int
        let from: Track
        let to: Track
        let stop: Int
    }

    let pieces: [RealLineAcquisition.Piece]
    let platforms: [RealLineAcquisition.Platform]
    let stops: [RealLineAcquisition.Stop]
    /// Each track's piece.
    let tracks: [Track: Int]
    let crossovers: [Crossover]
    /// The tracks' plans, by piece.
    let plans: [RealWorldDemo.TrackPlan]

    /// A train of `lane` standing overnight at the line's first station
    /// (`atStart`) or its last: on the platform of its lane's track the
    /// trains come in on there, facing out along the line.
    func start(_ name: String, lane: RunLane, atStart: Bool, length: Int64) -> RealLineAcquisition.Start? {
        let track = Track(lane: lane, up: !atStart)
        guard let piece = tracks[track] else { return nil }
        let stop = atStart ? 0 : stops.count - 1
        guard let platform = platforms.first(where: { $0.stop == stop && $0.at.piece == piece }) else { return nil }
        return RealLineAcquisition.Start(name: name, at: platform.at, forward: atStart)
    }

    /// Decision 1400 (REVIEW-L52 P3-8): the tracks in the order their
    /// pieces are laid, `main` first and then the rest of `order` (right to
    /// left); `nil` unless `order` names four different tracks, `main`
    /// among them. The pieces are then taken by position, not looked up
    /// by number in a dictionary, so a repeated track cannot crash.
    static func laidOrder(main: Track, order: [Track]) -> [Track]? {
        guard order.count == 4, Set(order).count == order.count, order.contains(main) else { return nil }
        return [main] + order.filter { $0 != main }
    }

    /// The line `spec` laid along `path`, its stations `stops` at the
    /// distances `at` along it, with platforms `platformLength` long;
    /// `nil` where the spec does not fit (``QuadTrackSpec/issues(stops:)``),
    /// does not cover the line from end to end (this stage), or the
    /// stations stand too close for their crossovers.
    static func lay(
        _ spec: QuadTrackSpec, stops: [String], at: [Double], along path: WorldPath, platformLength: Int64, structure: TrackStructure = .surface
    ) -> QuadTrackLaying? {
        guard spec.arrangement == .directional, spec.issues(stops: stops).isEmpty, stops.first == spec.from, stops.last == spec.to,
              at.count == stops.count, stops.count >= 2, zip(at, at.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        let n = stops.count
        let sections = spec.stations.map { $0.section(express: spec.express) }
        let plain = spec.plain
        let keys = [false, true].flatMap { up in [RunLane.local, .express].map { Track(lane: $0, up: up) } }
        func offset(_ section: QuadCrossSection, _ key: Track) -> Double { section.track(lane: key.lane, up: key.up)?.offset ?? 0 }
        // The main track: the one at 0 between the stations, which every
        // section keeps at 0.
        guard let main = keys.first(where: { offset(plain, $0) == 0 }),
              sections.allSatisfy({ offset($0, main) == 0 }) else { return nil }

        let half = Double(platformLength) / 2 + RealWorldDemo.platformMargin
        let holds = at.map { ($0 - half)...($0 + half) }
        guard holds[0].lowerBound > 0, holds[n - 1].upperBound < path.length else { return nil }
        // Each station's ramps: as long as its widest move, no more than
        // half the stretch to the next.
        func move(_ section: QuadCrossSection) -> Double { keys.map { abs(offset(section, $0) - offset(plain, $0)) }.max() ?? 0 }
        var rampIn = [Double](repeating: 0, count: n), rampOut = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let shift = move(sections[i])
            guard shift > 0 else { continue }
            if i > 0 { rampIn[i] = QuadGeometry.reach(offset: shift, within: holds[i].lowerBound - holds[i - 1].upperBound) }
            if i < n - 1 { rampOut[i] = QuadGeometry.reach(offset: shift, within: holds[i + 1].lowerBound - holds[i].upperBound) }
        }
        func step(_ t: Double) -> Double { let t = min(1, max(0, t)); return t * t * (3 - 2 * t) }
        func offset(_ key: Track, at d: Double) -> Double {
            if d <= holds[0].upperBound { return offset(sections[0], key) }
            if d >= holds[n - 1].lowerBound { return offset(sections[n - 1], key) }
            for i in 0..<n where holds[i].contains(d) { return offset(sections[i], key) }
            guard let i = (0..<(n - 1)).first(where: { holds[$0].upperBound < d && d < holds[$0 + 1].lowerBound }) else { return offset(plain, key) }
            let flat = offset(plain, key)
            let out = holds[i].upperBound + rampOut[i], back = holds[i + 1].lowerBound - rampIn[i + 1]
            if rampOut[i] > 0, d < out { return flat + (offset(sections[i], key) - flat) * (1 - step((d - holds[i].upperBound) / rampOut[i])) }
            if rampIn[i + 1] > 0, d > back { return flat + (offset(sections[i + 1], key) - flat) * step((d - back) / rampIn[i + 1]) }
            return flat
        }

        // The crossovers, each from a track at its lower end to one at
        // its upper end, along the way.
        let length = QuadGeometry.scissorsLength(spacing: QuadGeometry.spacing, radius: QuadGeometry.crossoverRadius)
        let stagger = QuadGeometry.crossoverStagger, clear = RealWorldDemo.platformMargin
        var crossings: [(lower: Track, upper: Track, at: Double, stop: Int)] = []
        let order = plain.tracks.map { Track(lane: $0.lane, up: $0.up) } // right to left
        // Decision 1400 (REVIEW-L52 P3-8): four different tracks, the main
        // among them, or nothing is laid (never a crash on a bad order).
        guard let laidOrder = Self.laidOrder(main: main, order: order) else { return nil }
        // The first station's ladder: in on the down tracks, out up the
        // way on the up tracks, moving left a track at a time.
        var low = holds[0].upperBound + rampOut[0] + clear
        for k in 0..<3 {
            crossings.append((order[k], order[k + 1], low, 0))
            low += length + stagger
        }
        // The last station's: in on the up tracks, out down the way on
        // the down tracks, moving right.
        var high = holds[n - 1].lowerBound - rampIn[n - 1] - clear
        for k in (1...3).reversed() {
            crossings.append((order[k - 1], order[k], high - length, n - 1))
            high -= length + stagger
        }
        // A changeover station's: before it up the way (the up tracks'
        // trains come to it from below), after it down the way; each
        // direction from the fast track to the stopping one and back.
        for i in 1..<max(1, n - 1) where spec.stations[i].changeover {
            for up in [true, false] {
                let fast = Track(lane: .express, up: up), slow = Track(lane: .local, up: up)
                if up {
                    let end = holds[i].lowerBound - rampIn[i] - clear
                    crossings.append((fast, slow, end - 2 * length - stagger, i))
                    crossings.append((slow, fast, end - length, i))
                } else {
                    let start = holds[i].upperBound + rampOut[i] + clear
                    crossings.append((slow, fast, start, i))
                    crossings.append((fast, slow, start + length + stagger, i))
                }
            }
        }
        // Each crossover where the tracks stand at the line's spacing, no
        // two overlapping, none in a ramp or beside a platform.
        var busy: [ClosedRange<Double>] = holds.enumerated().map { i, hold in (hold.lowerBound - rampIn[i])...(hold.upperBound + rampOut[i]) }
        for crossing in crossings {
            let span = crossing.at...(crossing.at + length)
            guard span.lowerBound > 0, span.upperBound < path.length, !busy.contains(where: { $0.overlaps(span) }) else { return nil }
            busy.append((span.lowerBound - stagger / 2)...(span.upperBound + stagger / 2))
        }

        // The main track's plan: a node at each end of every platform,
        // ramp and crossover, none between.
        var forced = [0, path.length]
        var avoiding: [ClosedRange<Double>] = []
        for i in 0..<n {
            forced += [holds[i].lowerBound, holds[i].upperBound]
            avoiding.append(holds[i])
            if rampIn[i] > 0 {
                forced.append(holds[i].lowerBound - rampIn[i])
                avoiding.append((holds[i].lowerBound - rampIn[i])...holds[i].lowerBound)
            }
            if rampOut[i] > 0 {
                forced.append(holds[i].upperBound + rampOut[i])
                avoiding.append(holds[i].upperBound...(holds[i].upperBound + rampOut[i]))
            }
        }
        for crossing in crossings {
            forced += [crossing.at, crossing.at + length]
            avoiding.append(crossing.at...(crossing.at + length))
        }
        let mainPlan = RealWorldDemo.TrackPlan(path, forced: forced, avoiding: avoiding, structure: structure)
        let besides = Array(laidOrder.dropFirst())
        let plans = [mainPlan] + RealLineLaying.quadPlans(beside: mainPlan, tracks: besides) { offset($0, at: $1) }
        var tracks: [Track: Int] = [main: 0]
        for (number, key) in besides.enumerated() { tracks[key] = number + 1 }
        guard plans.count == laidOrder.count, plans.allSatisfy({ !$0.nodes.isEmpty }) else { return nil }

        func coordinates(_ plan: RealWorldDemo.TrackPlan) -> [WorldCoordinate] {
            plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) }
        }
        func ground(_ nodes: [WorldCoordinate], _ curves: [TrackCurve]) -> [PlanPoint] {
            curves.indices.flatMap { index -> [PlanPoint] in
                let surveyed = TrackGeometry(from: nodes[index], to: nodes[index + 1], curve: curves[index]).map(NetworkBuilding.groundCover(of:)) ?? []
                return [nodes[index].plan, nodes[index + 1].plan] + surveyed
            }
        }
        var pieces: [RealLineAcquisition.Piece] = []
        for (key, plan) in zip(laidOrder, plans) {
            let nodes = coordinates(plan)
            var piece = RealLineAcquisition.Piece(
                nodes: nodes, start: nil, end: nil, curves: plan.curves, distances: plan.distances, structure: plan.structure, together: false,
                ground: ground(nodes, plan.curves)
            )
            piece.lane = key.lane
            piece.up = key.up
            pieces.append(piece)
        }
        var crossovers: [Crossover] = []
        for crossing in crossings {
            guard let a = mainPlan.distances.firstIndex(where: { abs($0 - crossing.at) < 1 }),
                  let b = mainPlan.distances.firstIndex(where: { abs($0 - (crossing.at + length)) < 1 }),
                  let lower = tracks[crossing.lower], let upper = tracks[crossing.upper] else { return nil }
            let from = pieces[lower].nodes[a], to = pieces[upper].nodes[b]
            let way = plans[lower].nodes[a].direction.unit, onward = plans[upper].nodes[b].direction.unit
            let handle = length / 3
            let curve = TrackCurve.cubic((WorldVector(from.plan) + way * handle).plan, (WorldVector(to.plan) - onward * handle).plan)
            let nodes = [from, to]
            pieces.append(RealLineAcquisition.Piece(
                nodes: nodes, start: RealLineAcquisition.NodeAt(piece: lower, node: a), end: RealLineAcquisition.NodeAt(piece: upper, node: b),
                curves: [curve], distances: [crossing.at, crossing.at + length], structure: structure, together: false, ground: ground(nodes, [curve])
            ))
            crossovers.append(Crossover(piece: pieces.count - 1, from: crossing.lower, to: crossing.upper, stop: crossing.stop))
        }

        var platforms: [RealLineAcquisition.Platform] = []
        for i in 0..<n {
            for track in sections[i].tracks where track.platform {
                guard let piece = tracks[Track(lane: track.lane, up: track.up)] else { continue }
                platforms.append(RealLineAcquisition.Platform(
                    stop: i, at: RealLineAcquisition.PieceAt(piece: piece, distance: at[i] - Double(platformLength) / 2), length: platformLength
                ))
            }
        }
        let laidStops = stops.indices.map { i in
            RealLineAcquisition.Stop(
                name: stops[i], at: (path.point(at: at[i]) + path.tangent(at: at[i]).normal * (sections[i].extent.lowerBound - 20 * QuadGeometry.metre)).plan,
                existing: nil, demand: StationDemand(kind: .residential, dailyTrips: 0)
            )
        }
        return QuadTrackLaying(pieces: pieces, platforms: platforms, stops: laidStops, tracks: tracks, crossovers: crossovers, plans: plans)
    }
}
