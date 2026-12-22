import Foundation
import GameCore
import Map3DTrackLayout

// MIXED-TRACK (decision 1264): how many main tracks a real line has,
// stretch by stretch. Until now a line bought was laid on two tracks from
// end to end or on one (``RealBranchLine/isDoubleTrack``), so a real line
// that is double for part of its way and single for the rest was cut in
// two at the station where it changes and sold as two lines (decision
// 1147: the Nippo Main Line at Oita), and one whose last few hundred
// metres are single (the Nagasaki Electric Tramway's Route 5 to
// Ishibashi) could not be laid as it is.
//
// A ``RealLineTrackProfile`` says it by the line's own stations: from
// this station to that one, so many tracks. From it come the places the
// count changes (``cuts(stops:)``), the stations of a single stretch
// where two trains pass (``passingStops(stops:tracks:)``), the stretches
// only one train may be in at a time (``singleTrackBlocks(stops:tracks:)``),
// and where along the line's way the second track leaves the first and
// comes back to it (``transitions(stops:at:on:clear:ramp:)``,
// ``secondTrack(stops:at:on:offset:clear:ramp:)``).
//
// Rules and geometry only: nothing here lays track or reads the world.
// A line with no profile of its own has the one its
// ``RealBranchLine/isDoubleTrack`` gives (``of(_:)``), so the purchase
// can ask every line the same question.
//
// Decision 1360 (TAIWAN-MIXED-TRACK-AND-NORTH-LINK): the purchase asks
// it. ``RealBranchLine/trackLegs(stops:)`` gives the laying each leg's
// tracks, from the line's own profile; the second track runs along the
// line's run of double legs only (``secondTracks(legs:spans:laid:gap:ramp:)``),
// out from the first past the station its double legs begin at and back
// onto it past the one they end at, so both tracks have a platform at a
// cut; a station of a single stretch is laid as a single line's is, with
// the loops its timetable stands trains on. A line of two tracks all its
// way, or one, is laid exactly as before.
//
// Decision 1363 (TAITUNG-LINE-AND-MULTI-DOUBLE-RUNS): a line whose double
// legs come in more than one run (the Taitung Line's four) has a second
// track for each run (``secondTracks(legs:spans:laid:gap:ramp:)``), each
// leaving and rejoining the first past its own cuts, each its own piece
// of the purchase.
//
// Decision 1835 (TERMINAL-DOUBLE-THROAT): a double stretch may end between
// two stations, at the place the real one does (``TrackSegmentSpec/End``):
// past the station it is named to, or short of it. The regions' files
// (``RealLineTerminalThroatsTaiwan`` and its fellows) give their lines'
// profiles beside their throats.
//
// Neither reference lays a line whose track count changes on the way:
// native.

/// A stretch of a real line with the same number of main tracks all its
/// way, from one of the line's stations to a later one.
struct TrackSegmentSpec: Hashable, Sendable {
    /// Its first station, by the name the line's stops have.
    let from: String
    /// Its last station.
    let to: String
    /// Main tracks: 1, 2 or 4.
    let tracks: Int
    /// Decision 1334: the physical order for this stretch only. A count
    /// of four alone still requires the line's Phase 2A specification.
    let order: QuadTrackOrder?
    /// Decision 1835: where its second track begins and ends.
    var starts = End.atTheStation
    var ends = End.atTheStation

    /// Decision 1835: an end of a double stretch's second track.
    enum End: Hashable, Sendable {
        /// Past its station's platforms, as every stretch's before: both
        /// tracks have a platform there.
        case atTheStation
        /// On past its station to this place, short of the next.
        case past(RealRailways.Coordinate)
        /// At this place, short of its station, which has the first track
        /// alone.
        case short(RealRailways.Coordinate)

        /// The place, where it is not its station.
        var place: RealRailways.Coordinate? {
            switch self {
            case .atTheStation: nil
            case .past(let place), .short(let place): place
            }
        }

        var isShort: Bool {
            if case .short = self { return true }
            return false
        }
    }

    init(from: String, to: String, tracks: Int, starts: End = .atTheStation, ends: End = .atTheStation) {
        self.from = from
        self.to = to
        self.tracks = tracks
        order = nil
        self.starts = starts
        self.ends = ends
    }

    init(from: String, to: String, order: QuadTrackOrder) {
        self.from = from
        self.to = to
        tracks = 4
        self.order = order
    }

    var isDoubleTrack: Bool { tracks >= 2 }
}

/// How many main tracks a real line has, stretch by stretch (decision
/// 1264).
struct RealLineTrackProfile: Hashable, Sendable {
    /// The lines it is the profile of, as they are sold
    /// (``RealBranchLine/id``), in the order their stops follow each
    /// other: one, or the pieces of a real line sold apart.
    let lines: [String]
    /// Its stretches, in the line's order, each beginning where the one
    /// before it ends.
    let segments: [TrackSegmentSpec]

    init(lines: [String], segments: [TrackSegmentSpec]) {
        self.lines = lines
        self.segments = segments
    }

    /// What is wrong with a profile for a line's stops.
    enum Issue: Hashable, Sendable {
        case noSegments
        /// A stretch names a station the line does not have.
        case unknownStation(String)
        /// A four-track boundary cannot be resolved uniquely.
        case duplicateStation(String)
        /// A stretch ends at or before the station it begins at.
        case backwards(from: String, to: String)
        /// A stretch with a number of tracks that is not 1, 2 or 4.
        case tracks(Int, from: String, to: String)
        /// Decision 1307: a four-track stretch the line's declared
        /// ``QuadTrackSpec`` does not cover from end to end (none, or one
        /// from and to other stations).
        case noQuadSpec(from: String, to: String)
        /// Decision 1307: a four-track stretch next to a single one at
        /// `at`: four tracks come down to the line's two, never to one.
        case quadMeetsSingle(at: String)
        /// The first stretch does not begin at the line's first station.
        case notFromTheFirstStop(String)
        /// The last stretch does not end at the line's last station.
        case notToTheLastStop(String)
        /// A stretch does not begin where the one before it ends.
        case notContiguous(after: String, next: String)
        /// Decision 1835: a place of its own (``TrackSegmentSpec/End``) at
        /// the end of a stretch at `station` where none can be: of one
        /// that is not double, between two that both are, or past the
        /// line's own end.
        case strayPlace(at: String)
    }

    /// What is wrong with it for a line whose stations are `stops`; empty
    /// when it covers the line from end to end, each stretch once.
    /// Four-track stretches either all specify their order or use the
    /// line's single Phase 2A specification. They never meet one track.
    func issues(stops: [String], quad: QuadTrackSpec?? = nil) -> [Issue] {
        guard !segments.isEmpty else { return [.noSegments] }
        var issues: [Issue] = []
        let ordered = segments.contains { $0.order != nil }
        let quad = ordered ? nil : (quad ?? lines.first.flatMap(QuadTrackSpec.declared(of:)))
        if segments.contains(where: { $0.tracks == 4 }) {
            var seen = Set<String>()
            for stop in stops where !seen.insert(stop).inserted { issues.append(.duplicateStation(stop)) }
        }
        for segment in segments {
            if ![1, 2, 4].contains(segment.tracks) { issues.append(.tracks(segment.tracks, from: segment.from, to: segment.to)) }
            if segment.tracks == 4, segment.order == nil,
               quad?.from != segment.from || quad?.to != segment.to || quad?.issues(stops: stops).isEmpty != true {
                issues.append(.noQuadSpec(from: segment.from, to: segment.to))
            }
            guard let from = stops.firstIndex(of: segment.from) else {
                issues.append(.unknownStation(segment.from))
                continue
            }
            guard let to = stops.lastIndex(of: segment.to) else {
                issues.append(.unknownStation(segment.to))
                continue
            }
            if to <= from { issues.append(.backwards(from: segment.from, to: segment.to)) }
        }
        if let first = segments.first, let stop = stops.first, first.from != stop { issues.append(.notFromTheFirstStop(first.from)) }
        if let last = segments.last, let stop = stops.last, last.to != stop { issues.append(.notToTheLastStop(last.to)) }
        for (before, next) in zip(segments, segments.dropFirst()) {
            if before.to != next.from { issues.append(.notContiguous(after: before.to, next: next.from)) }
            if Set([before.tracks, next.tracks]) == [1, 4] { issues.append(.quadMeetsSingle(at: before.to)) }
            if before.tracks >= 2, next.tracks >= 2, before.ends != .atTheStation || next.starts != .atTheStation { issues.append(.strayPlace(at: before.to)) }
        }
        for (index, segment) in segments.enumerated() {
            for (end, station, isLineEnd) in [(segment.starts, segment.from, index == 0), (segment.ends, segment.to, index == segments.count - 1)]
            where end != .atTheStation && (segment.tracks != 2 || (isLineEnd && !end.isShort)) {
                issues.append(.strayPlace(at: station))
            }
        }
        return issues
    }

    /// The main tracks of each leg of a line whose stations are `stops`
    /// (leg `i` runs from stop `i` to stop `i + 1`); `nil` where the
    /// profile does not fit them (``issues(stops:)``).
    func legs(stops: [String], quad: QuadTrackSpec?? = nil) -> [Int]? {
        guard stops.count >= 2, issues(stops: stops, quad: quad).isEmpty else { return nil }
        var legs = [Int](repeating: 0, count: stops.count - 1)
        for segment in segments {
            guard let from = stops.firstIndex(of: segment.from), let to = stops.lastIndex(of: segment.to) else { return nil }
            for leg in from..<to { legs[leg] = segment.tracks }
        }
        return legs.contains(0) ? nil : legs
    }

    /// The tracks every stretch has, where they all have as many (a line
    /// that is double, or single, all its way); `nil` for a mixed one.
    var uniformTracks: Int? {
        guard let first = segments.first, segments.allSatisfy({ $0.tracks == first.tracks }) else { return nil }
        return first.tracks
    }

    /// A station where the number of main tracks changes.
    struct Cut: Hashable, Sendable {
        /// Its index among the line's stops.
        let stop: Int
        let name: String
        /// Tracks of the leg before it and of the leg after it.
        let before: Int
        let after: Int

        /// Whether the two tracks are on the side of the line's start.
        var doubleBefore: Bool { before > after }
    }

    /// The stations where the track count changes, in the line's order.
    /// Two stretches of as many tracks that meet at a station make none.
    func cuts(stops: [String]) -> [Cut] {
        guard let legs = legs(stops: stops) else { return [] }
        return legs.indices.dropFirst().compactMap { leg in
            legs[leg - 1] == legs[leg] ? nil : Cut(stop: leg, name: stops[leg], before: legs[leg - 1], after: legs[leg])
        }
    }

    /// A change in a section-by-section specification. A boundary
    /// identifies a stop, not the surveyed position of a flyover.
    struct QuadChange: Hashable, Sendable {
        enum Kind: Hashable, Sendable {
            case split(QuadTrackOrder)
            case merge(QuadTrackOrder)
            case reorder(from: QuadTrackOrder, to: QuadTrackOrder)
        }

        let stop: Int
        let kind: Kind
    }

    /// Only Phase 2B sections have explicit slot orders. Return nil for
    /// incomplete input, distinct from a valid line with no changes.
    func quadChanges(stops: [String]) -> [QuadChange]? {
        guard segments.allSatisfy({ $0.tracks != 4 || $0.order != nil }),
              issues(stops: stops).isEmpty else { return nil }
        var changes: [QuadChange] = []
        for (before, after) in zip(segments, segments.dropFirst()) where before.order != after.order {
            guard let stop = stops.firstIndex(of: after.from) else { return nil }
            let kind: QuadChange.Kind
            switch (before.order, after.order) {
            case (nil, let order?): kind = .split(order)
            case (let order?, nil): kind = .merge(order)
            case (let from?, let to?): kind = .reorder(from: from, to: to)
            case (nil, nil): continue
            }
            changes.append(QuadChange(stop: stop, kind: kind))
        }
        return changes
    }

    /// The stations of the line's single stretches where two trains can
    /// pass each other, by their index: one on a single leg that has two
    /// tracks or more (`tracks`, by the station's name, as
    /// ``RealLineRuns/tracks`` counts them: its main track and its
    /// loops), or that the double track reaches (a cut). An end of the
    /// line with one track is none: a train there must leave before the
    /// next comes.
    func passingStops(stops: [String], tracks: [String: Int]) -> [Int] {
        guard let legs = legs(stops: stops) else { return [] }
        return stops.indices.filter { stop in
            let before = stop > 0 ? legs[stop - 1] : nil, after = stop < legs.count ? legs[stop] : nil
            guard before == 1 || after == 1 else { return false }
            return (tracks[stops[stop]] ?? 1) >= 2 || (before ?? 0) >= 2 || (after ?? 0) >= 2
        }
    }

    /// A stretch of single track between two places trains can pass at,
    /// or from one to an end of the line: only one train may be in it at
    /// a time.
    struct SingleTrackBlock: Hashable, Sendable {
        /// Its first and last stations, by their index.
        let from: Int
        let to: Int
        /// Whether it ends at an end of the line with one track, where
        /// the train in it turns back before the next may enter.
        let deadEnd: Bool

        /// The least time between two trains the same way through it,
        /// with a train the other way between them (as a single line is
        /// run): `run` seconds through it each way, and at a dead end
        /// `turn` seconds standing there.
        func leastHeadway(run: Int64, turn: Int64 = 0) -> Int64 {
            2 * run + (deadEnd ? turn : 0)
        }
    }

    /// The line's single stretches as blocks, in its order: each run of
    /// single legs, parted at every station two trains can pass at
    /// (``passingStops(stops:tracks:)``).
    func singleTrackBlocks(stops: [String], tracks: [String: Int]) -> [SingleTrackBlock] {
        guard let legs = legs(stops: stops) else { return [] }
        let passing = Set(passingStops(stops: stops, tracks: tracks))
        var blocks: [SingleTrackBlock] = []
        var start: Int?
        for leg in legs.indices {
            guard legs[leg] == 1 else {
                start = nil
                continue
            }
            let from = start ?? leg
            let ends = leg == legs.count - 1 || legs[leg + 1] != 1 || passing.contains(leg + 1)
            guard ends else {
                start = from
                continue
            }
            let deadEnd = (from == 0 && !passing.contains(0)) || (leg + 1 == stops.count - 1 && !passing.contains(leg + 1))
            blocks.append(SingleTrackBlock(from: from, to: leg + 1, deadEnd: deadEnd))
            start = nil
        }
        return blocks
    }

    /// Where the second track leaves the first, or comes back to it, by a
    /// station the track count changes at: past the station on its single
    /// side, so both of the double line's tracks have a platform there.
    struct Transition: Hashable, Sendable {
        let cut: Cut
        /// How far along the line's way the two tracks meet: the turnout.
        let turnout: Double
        /// The turnout's place in the plan, on the first track.
        let point: WorldVector
        /// How far along the way the second track stands its whole offset
        /// from the first; between there and ``turnout`` it moves across.
        let parallel: Double
        /// The way the line runs at the turnout, toward its single track.
        let way: WorldVector

        /// The turnout's node, at height `z`.
        func node(z: Int64 = 0) -> WorldCoordinate { point.coordinate(z: z) }
    }

    /// The turnouts of a line laid along `path`, its stations `at` those
    /// distances along it (one for each of `stops`): one for each cut.
    /// The second track keeps its offset for `clear` past the station's
    /// point (half its platform and the room kept between a platform and
    /// a node) and moves onto the first over `ramp`, no further than half
    /// way to the next station.
    func transitions(stops: [String], at: [Double], on path: WorldPath, clear: Double, ramp: Double) -> [Transition] {
        guard at.count == stops.count else { return [] }
        return cuts(stops: stops).filter { $0.before == 1 || $0.after == 1 }.map { cut in
            let station = at[cut.stop]
            if cut.doubleBefore {
                let limit = cut.stop + 1 < at.count ? (station + at[cut.stop + 1]) / 2 : path.length
                let parallel = min(station + clear, limit), turnout = min(parallel + ramp, max(limit, parallel))
                return Transition(cut: cut, turnout: turnout, point: path.point(at: turnout), parallel: parallel, way: path.tangent(at: turnout))
            }
            let limit = cut.stop > 0 ? (station + at[cut.stop - 1]) / 2 : 0
            let parallel = max(station - clear, limit), turnout = max(parallel - ramp, min(limit, parallel))
            return Transition(cut: cut, turnout: turnout, point: path.point(at: turnout), parallel: parallel, way: path.tangent(at: turnout).reversed)
        }
    }

    /// A stretch of the second track beside the first.
    struct SecondTrack: Sendable {
        /// Where along the line's way it begins and ends.
        let from: Double
        let to: Double
        /// Whether it leaves the first track at its start (a turnout of
        /// ``transitions(stops:at:on:clear:ramp:)``) rather than beginning
        /// at the line's end, and whether it comes back to it at its end.
        let joinsAtStart: Bool
        let joinsAtEnd: Bool
        /// Its way in the plan.
        let path: WorldPath
    }

    /// The second track of a line laid along `path` (its first track),
    /// one stretch for each run of double legs: `offset` off the first
    /// track (negative on the left going up the line, as the purchase
    /// lays a second track), from one turnout to the next, or from and to
    /// the line's own ends.
    func secondTrack(stops: [String], at: [Double], on path: WorldPath, offset: Double, clear: Double, ramp: Double) -> [SecondTrack] {
        guard let legs = legs(stops: stops), at.count == stops.count else { return [] }
        let turnouts = Dictionary(uniqueKeysWithValues: transitions(stops: stops, at: at, on: path, clear: clear, ramp: ramp).map { ($0.cut.stop, $0) })
        var stretches: [SecondTrack] = []
        var first: Int?
        for leg in legs.indices {
            guard legs[leg] == 2 else { continue }
            let begins = first ?? leg
            guard leg == legs.count - 1 || legs[leg + 1] != 2 else {
                first = begins
                continue
            }
            first = nil
            let start = turnouts[begins], end = turnouts[leg + 1]
            // At a four-track boundary the second track continues into
            // the next section. It never merges onto the first there.
            let from = start?.turnout ?? (begins == 0 ? 0 : at[begins])
            let to = end?.turnout ?? (leg + 1 == legs.count ? path.length : at[leg + 1])
            let beside = Self.beside(
                path, from: from, to: to, by: offset,
                rampIn: start.map { abs($0.parallel - $0.turnout) } ?? 0, rampOut: end.map { abs($0.parallel - $0.turnout) } ?? 0
            )
            stretches.append(SecondTrack(from: from, to: to, joinsAtStart: start != nil, joinsAtEnd: end != nil, path: beside))
        }
        return stretches
    }

    /// A way beside `path` from `start` to `end` along it, `offset` off it
    /// to one side: as ``WorldPath/offset(from:to:by:ramp:from:)`` lays a
    /// loop, but moving out over `rampIn` at its start and back over
    /// `rampOut` at its end, each on a smooth step, and standing off from
    /// the very end where a ramp is 0.
    static func beside(_ path: WorldPath, from start: Double, to end: Double, by offset: Double, rampIn: Double, rampOut: Double) -> WorldPath {
        let count = max(8, Int(((end - start) / (10 * Double(WorldCoordinate.unitsPerMetre))).rounded()))
        func step(_ distance: Double, over ramp: Double) -> Double {
            guard ramp > 0 else { return 1 }
            let t = min(1, max(0, distance / ramp))
            return t * t * (3 - 2 * t)
        }
        // The ends of the ramps too, so the track stands its whole offset
        // from exactly there.
        var distances = (0...count).map { start + (end - start) * Double($0) / Double(count) }
        distances += [start + rampIn, end - rampOut].filter { $0 > start && $0 < end }
        distances.sort()
        return WorldPath(distances.map { distance in
            let share = min(step(distance - start, over: rampIn), step(end - distance, over: rampOut))
            return path.point(at: distance) + path.tangent(at: distance).normal * (offset * share)
        })
    }
}

extension RealLineTrackProfile {
    /// The profile of a line with `tracks` main tracks all its way, from
    /// its first station to its last.
    static func uniform(line: String, from first: String, to last: String, tracks: Int) -> RealLineTrackProfile {
        RealLineTrackProfile(lines: [line], segments: [TrackSegmentSpec(from: first, to: last, tracks: tracks)])
    }

    /// JR Kyushu's Nippo Main Line as one line from Kokura to Miyazaki
    /// Airport: two tracks to Oita and one beyond it, as decision 1147's
    /// two lines are laid (`jrkyushu:NP`, `jrkyushu:NS`). The real line
    /// has two short single stretches north of Oita too (Tateishi to
    /// Naka-Yamaga, Kitsuki to Hiji), between stations the game's line
    /// does not stop at; they stay double here as they are in decision
    /// 1147.
    static let nippoMainLine = RealLineTrackProfile(lines: ["jrkyushu:NP", "jrkyushu:NS"], segments: [
        TrackSegmentSpec(from: "小倉", to: "大分", tracks: 2),
        TrackSegmentSpec(from: "大分", to: "宮崎機場", tracks: 1),
    ])

    /// The Nagasaki Electric Tramway's Route 5: two tracks from
    /// Hotarujaya to Oura-kaigan-dori and one from there to Ishibashi,
    /// the tramway's only single track (some 0.5 km, worked one tram at a
    /// time; Oura Cathedral has no loop, Ishibashi one track between two
    /// platforms).
    static let nagasakiRoute5 = RealLineTrackProfile(lines: ["nagasakitram:5"], segments: [
        TrackSegmentSpec(from: "螢茶屋", to: "大浦海岸通", tracks: 2),
        TrackSegmentSpec(from: "大浦海岸通", to: "石橋", tracks: 1),
    ])

    /// Decision 1360: TRA's Taitung Line, Taitung to Hualien as `tra.json`
    /// has its stations, as the line's measured sections give it
    /// (`tra_track_sections.json`): eight stretches, double and single by
    /// turns, 50 km of two tracks and 101 km of one. Decision 1363: on
    /// sale, its double legs' four runs each with a second track of its
    /// own (``secondTracks(legs:spans:laid:gap:ramp:)``).
    static let taitungLine = RealLineTrackProfile(lines: ["tra:臺東線"], segments: [
        TrackSegmentSpec(from: "臺東", to: "山里", tracks: 2),
        TrackSegmentSpec(from: "山里", to: "東里", tracks: 1),
        TrackSegmentSpec(from: "東里", to: "玉里", tracks: 2),
        TrackSegmentSpec(from: "玉里", to: "三民", tracks: 1),
        TrackSegmentSpec(from: "三民", to: "瑞穗", tracks: 2),
        TrackSegmentSpec(from: "瑞穗", to: "光復", tracks: 1),
        TrackSegmentSpec(from: "光復", to: "壽豐", tracks: 2),
        TrackSegmentSpec(from: "壽豐", to: "花蓮", tracks: 1),
    ])

    /// Decision 1601: TRA's South-Link Line, Fangliao to Taitung as
    /// `tra.json` has its stations: one track all its way but for the
    /// double stretch between the 中央號誌 and 古莊號誌 signal posts
    /// (``TaiwanSouthLinkSpec``), which lies on the leg from Fangye to Dawu,
    /// the only leg the line's measured sections give two tracks
    /// (`tra_track_sections.json`, 0.739 of it parallel): 23 km of two
    /// tracks and 75 km of one.
    static let southLinkLine = RealLineTrackProfile(lines: ["tra:南迴線"], segments: [
        TrackSegmentSpec(from: "枋寮", to: "枋野", tracks: 1),
        TrackSegmentSpec(from: "枋野", to: "大武", tracks: 2),
        TrackSegmentSpec(from: "大武", to: "臺東", tracks: 1),
    ])

    /// Decision 1643: the Western Line from Xinzuoying to Kaohsiung and
    /// the Pingtung Line, including the second track from Nanzhou to Linbian.
    static let pingtungLine = RealLineTrackProfile(lines: ["tra:屏東線"], segments: [
        TrackSegmentSpec(from: "新左營", to: "潮州", tracks: 2),
        TrackSegmentSpec(from: "潮州", to: "南州", tracks: 1),
        TrackSegmentSpec(from: "南州", to: "林邊", tracks: 2),
        TrackSegmentSpec(from: "林邊", to: "枋寮", tracks: 1),
    ])

    /// The real lines whose track count changes on the way; decision 1835:
    /// and the regions' own.
    static let declared = [nippoMainLine, nagasakiRoute5, taitungLine, southLinkLine, pingtungLine] + RealLineTerminalThroat.profiles

    /// The declared profile of the lines `lines`, sold apart or as one,
    /// in their order; `nil` where none is declared for exactly those.
    static func declared(for lines: [String], among profiles: [RealLineTrackProfile] = declared) -> RealLineTrackProfile? {
        profiles.first { $0.lines == lines }
    }

    /// The profile `line` is laid by: its declared one, or two tracks or
    /// one all its way as ``RealBranchLine/isDoubleTrack`` says (every
    /// line sold before decision 1264).
    static func of(_ line: RealBranchLine) -> RealLineTrackProfile? { of(line, among: declared) }

    /// Decision 1835: ``of(_:)``, its declared one looked for in `profiles`.
    static func of(_ line: RealBranchLine, among profiles: [RealLineTrackProfile]) -> RealLineTrackProfile? {
        if let declared = declared(for: [line.id], among: profiles) { return declared }
        guard let first = line.stops.first, let last = line.stops.last, line.stops.count >= 2 else { return nil }
        return uniform(line: line.id, from: first, to: last, tracks: line.isDoubleTrack ? 2 : 1)
    }
}

// MARK: - Decision 1360: the purchase lays a line by its profile

extension RealLineTrackProfile {
    /// ``legs(stops:quad:)`` of a line whose stations are `stops` in either
    /// order: a line sold from the end its data lists last (the Taitung
    /// Line's data runs from Taitung, its sale may from Hualien) has its
    /// legs the other way round.
    func legs(alongEitherWay stops: [String]) -> [Int]? {
        legs(stops: stops) ?? legs(stops: Array(stops.reversed())).map { Array($0.reversed()) }
    }

    /// The runs of double legs of a line whose legs are `legs`, each by
    /// the stops it runs from and to (leg `i` from stop `i` to stop
    /// `i + 1`), in the line's order.
    static func doubleRuns(of legs: [Int]) -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        var start: Int?
        for leg in legs.indices {
            if legs[leg] >= 2 {
                if start == nil { start = leg }
                if leg == legs.count - 1 || legs[leg + 1] < 2, let first = start {
                    runs.append(first...(leg + 1))
                    start = nil
                }
            }
        }
        return runs
    }

    /// Decision 1835: where the second track of each of ``doubleRuns(of:)``
    /// begins and ends for a line whose stations are `stops`, in either
    /// order; empty where every one does at its stations.
    func doubleEnds(alongEitherWay stops: [String]) -> [(starts: TrackSegmentSpec.End, ends: TrackSegmentSpec.End)] {
        guard segments.contains(where: { $0.starts != .atTheStation || $0.ends != .atTheStation }) else { return [] }
        let forward = legs(stops: stops) != nil
        guard let legs = legs(alongEitherWay: stops) else { return [] }
        return Self.doubleRuns(of: legs).map { run in
            let from = stops[run.lowerBound], to = stops[run.upperBound]
            return forward
                ? (segments.first { $0.from == from }?.starts ?? .atTheStation, segments.first { $0.to == to }?.ends ?? .atTheStation)
                : (segments.first { $0.to == from }?.ends ?? .atTheStation, segments.first { $0.from == to }?.starts ?? .atTheStation)
        }
    }

    /// Where the second track of a line whose legs are `legs` runs along
    /// its way, one stretch for each of its runs of double legs
    /// (``doubleRuns(of:)``), in the line's order, by its stations'
    /// stretches there (`spans`, one a stop in the line's order: a
    /// station's platforms and loops, as the purchase lays them). `laid`
    /// is where a line of two tracks all its way has it (from past its
    /// first station's stretch to short of its last's, out beside the
    /// first over `out`), and such a line keeps it, as its one stretch. A
    /// run of double legs that begins or ends at a station between the
    /// line's ends (a cut) has its stretch leave the first track `gap` and
    /// `ramp` short of that station's stretch, out beside it over `ramp`,
    /// and come back onto it as far past the stretch of the station the run
    /// ends at, so both tracks have a platform at a cut and the single legs
    /// beyond have the first track alone; a run from or to an end of the
    /// line has `laid`'s end there. `nil` where it has no double leg, or a
    /// turnout would stand in the stretch of the station before or after
    /// its run, or within `gap` of the turnout of the stretch before it.
    ///
    /// Decision 1363 (TAITUNG-LINE-AND-MULTI-DOUBLE-RUNS): every run, each
    /// stretch laid on its own (the Taitung Line's four); decision 1360
    /// laid only one.
    ///
    /// Decision 1835: `places`, one a run, where along the way a run begins
    /// and ends at a place of its own (``doubleEnds(alongEitherWay:)``):
    /// past its station the stretch runs on there, never nearer than
    /// without it; short of it the turnout stands there. `nil` where the
    /// place is not on its side of its station, or too near another's.
    static func secondTracks(
        legs: [Int], spans: [ClosedRange<Double>], laid: (a: Double, b: Double, out: Double), gap: Double, ramp: Double,
        places: [(starts: Place?, ends: Place?)] = []
    ) -> [(a: Double, b: Double, out: Double)]? {
        // A line of two tracks all its way (every line sold before
        // decision 1360 that has a second track): as it was laid.
        guard !legs.allSatisfy({ $0 >= 2 }) || !places.isEmpty else { return [laid] }
        let runs = doubleRuns(of: legs)
        guard !runs.isEmpty, spans.count == legs.count + 1 else { return nil }
        var stretches: [(a: Double, b: Double, out: Double)] = []
        for run in runs {
            var second = laid
            if run.lowerBound > 0 {
                second.a = spans[run.lowerBound].lowerBound - gap - ramp
                second.out = ramp
                guard second.a > spans[run.lowerBound - 1].upperBound + gap else { return nil }
            }
            if run.upperBound < spans.count - 1 {
                second.b = spans[run.upperBound].upperBound + gap + ramp
                guard second.b < spans[run.upperBound + 1].lowerBound - gap else { return nil }
            }
            if places.indices.contains(stretches.count) {
                let place = places[stretches.count]
                if let starts = place.starts {
                    second.out = ramp
                    if starts.isShort {
                        second.a = starts.at
                        guard second.a > spans[run.lowerBound].upperBound + gap else { return nil }
                    } else {
                        second.a = min(second.a, starts.at)
                        guard run.lowerBound > 0, second.a > spans[run.lowerBound - 1].upperBound + gap else { return nil }
                    }
                }
                if let ends = place.ends {
                    if ends.isShort {
                        second.b = ends.at
                        guard second.b < spans[run.upperBound].lowerBound - gap else { return nil }
                    } else {
                        second.b = max(second.b, ends.at)
                        guard run.upperBound < spans.count - 1, second.b < spans[run.upperBound + 1].lowerBound - gap else { return nil }
                    }
                }
                guard second.b - second.a > second.out + ramp + gap else { return nil }
            }
            // A single edge of the first track alone between the turnout
            // the stretch before rejoins it at and the one this leaves at.
            if let before = stretches.last {
                guard second.a > before.b + gap else { return nil }
            }
            stretches.append(second)
        }
        return stretches
    }

    /// Decision 1835: a place a double stretch's second track begins or
    /// ends at (``TrackSegmentSpec/End``), so far along the line's way.
    struct Place: Hashable, Sendable {
        let at: Double
        let isShort: Bool
    }
}

extension RealBranchLine {
    /// Decision 1360: the main tracks of each of its legs as it is laid
    /// along `stops` (leg `i` from stop `i` to stop `i + 1`), from its
    /// profile (``RealLineTrackProfile/of(_:)``): its declared one where it
    /// changes on the way and fits `stops`, either way round; otherwise two
    /// or one all its way, as ``isDoubleTrack`` says, as every line was
    /// laid before.
    func trackLegs(stops: [String], among profiles: [RealLineTrackProfile] = RealLineTrackProfile.declared) -> [Int] {
        let uniform = [Int](repeating: isDoubleTrack ? 2 : 1, count: max(0, stops.count - 1))
        guard let profile = RealLineTrackProfile.of(self, among: profiles), profile.uniformTracks == nil,
              let legs = profile.legs(alongEitherWay: stops), legs.allSatisfy({ $0 == 1 || $0 == 2 }) else { return uniform }
        return legs
    }

    /// Decision 1360: whether its second track runs past its station
    /// `name`: one of its legs either side of it is double. A line of two
    /// tracks, or one, all its way: ``isDoubleTrack``, as before. Decision
    /// 1835: not at one its second track ends short of.
    func hasSecondTrack(at name: String) -> Bool {
        guard let profile = RealLineTrackProfile.of(self), let index = stops.firstIndex(of: name) else { return isDoubleTrack }
        if stopsShortOf(stops: stops).contains(index) { return false }
        guard profile.uniformTracks == nil else { return isDoubleTrack }
        let legs = trackLegs(stops: stops)
        return (index > 0 && legs[index - 1] >= 2) || (index < legs.count && legs[index] >= 2)
    }
    /// Decision 1835: the stops of `stops`, by index, a double leg runs to
    /// but the second track ends short of (``TrackSegmentSpec/End/short(_:)``).
    func stopsShortOf(stops: [String], among profiles: [RealLineTrackProfile] = RealLineTrackProfile.declared) -> Set<Int> {
        guard let profile = RealLineTrackProfile.of(self, among: profiles) else { return [] }
        let ends = profile.doubleEnds(alongEitherWay: stops)
        guard !ends.isEmpty else { return [] }
        return Set(zip(RealLineTrackProfile.doubleRuns(of: trackLegs(stops: stops, among: profiles)), ends).flatMap { run, ends in
            (ends.starts.isShort ? [run.lowerBound] : []) + (ends.ends.isShort ? [run.upperBound] : [])
        })
    }

    /// Decision 1835: the main tracks it comes to its first and last of
    /// `stops` on (``RealLineTerminalThroat/issues(approach:)``).
    func tracksAtEnds(stops: [String], among profiles: [RealLineTrackProfile] = RealLineTrackProfile.declared) -> (first: Int, last: Int) {
        let legs = trackLegs(stops: stops, among: profiles), short = stopsShortOf(stops: stops, among: profiles)
        return (short.contains(0) ? 1 : legs.first ?? 1, short.contains(stops.count - 1) ? 1 : legs.last ?? 1)
    }
}
