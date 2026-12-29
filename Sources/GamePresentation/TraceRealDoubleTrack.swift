import Foundation
import GameCore

/// Why a traced stretch's second track cannot be laid (decision 247), as
/// the player reads it.
struct TraceDoubleProblem: Error {
    let text: String
    /// ``text`` in the pill's one short line (decision 803, continued).
    var brief: String? = nil
}

// MARK: - Single or double, as the real line is

// Decision 247, later: traced along the TRA, the stretch is single or
// double as the real line is there, from `tra_track_sections.json` (each
// section between two adjacent stations, `tracks` 1 or 2), unless the
// player chose with the "Double" switch. The whole stretch is one or the
// other (one command, one second track), double where half its length or
// more runs through double sections: the same half the source draws its
// own line between single and double with (`parallelFrac` ≥ 0.5).

extension GameSession {
    /// How near a traced stretch a TRA station stands for its sections to
    /// be looked at: 150 m.
    static let tracedStationReach = 150 * RealRailwayTraces.metre
    /// How far apart the places along a traced stretch lie that each find
    /// the section they are in: 100 m.
    static let tracedSectionStep = 100 * RealRailwayTraces.metre

    /// Whether the traced `built` edges get a second track beside them
    /// (`double`): as the player set the "Double" switch, once they have;
    /// until then as the real line is (``realDoubleTrack(along:)``,
    /// `real` is its answer), or as the switch is where the data says
    /// nothing.
    func tracedDouble(_ built: [PlayerCommand.TrackStretch]) -> (double: Bool, real: Bool?) {
        guard !networkDoubleChosen, !built.isEmpty, let real = realDoubleTrack(along: built) else { return (networkBuildsDouble, nil) }
        return (real, real)
    }

    /// Whether the TRA's real track is double along the traced `built`
    /// edges: each place ``tracedSectionStep`` apart is in the section
    /// whose two stations it lies most nearly between (the least detour
    /// from one station through it to the other); double where half the
    /// places or more are in double sections, single where half or more
    /// are in single ones. `nil` off the TRA, without the data, or where
    /// it knows too little of the stretch.
    func realDoubleTrack(along built: [PlayerCommand.TrackStretch]) -> Bool? {
        guard let railways, let data = railways.stationData, let frame = RealWorldFrame(world: world),
              let traces = realRailwayTraces else { return nil }
        let path = WorldPath(built.flatMap(\.geometryPoints).map { WorldVector($0.plan) })
        guard path.points.count > 1, path.length > 0,
              let snap = traces.snap(path.point(at: path.length / 2), within: RealRailwayTraces.joinReach),
              traces.lines[snap.place.line].system == Self.traSystem else { return nil }

        func key(_ name: String) -> String { name.replacingOccurrences(of: "台", with: "臺") }
        var stations: [String: WorldVector] = [:]
        for station in railways.stations where station.system.id == Self.traSystem {
            let point = WorldVector(frame.worldPosition(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude))
            if stations[key(station.chinese)] == nil { stations[key(station.chinese)] = point }
        }
        var sections: [(a: String, b: String, from: WorldVector, to: WorldVector, double: Bool)] = []
        for (pair, section) in data.trackSections.sorted(by: { $0.key < $1.key }) {
            let names = pair.split(separator: "|").map { key(String($0)) }
            guard names.count == 2, let from = stations[names[0]], let to = stations[names[1]] else { continue }
            sections.append((names[0], names[1], from, to, section.isDoubleTrack))
        }
        // The sections of the stations the stretch passes, or every
        // section for a stretch between two stations.
        let reach = Self.tracedStationReach
        let xs = path.points.map(\.x), ys = path.points.map(\.y)
        let near = Set(stations.compactMap { name, point -> String? in
            guard point.x >= (xs.min() ?? 0) - reach, point.x <= (xs.max() ?? 0) + reach,
                  point.y >= (ys.min() ?? 0) - reach, point.y <= (ys.max() ?? 0) + reach,
                  path.nearest(point).away <= reach else { return nil }
            return name
        })
        let candidates = near.isEmpty ? sections : sections.filter { near.contains($0.a) || near.contains($0.b) }

        let count = max(1, Int((path.length / Self.tracedSectionStep).rounded()))
        var double = 0, single = 0
        for index in 0..<count {
            let point = path.point(at: path.length * (Double(index) + 0.5) / Double(count))
            var best: (detour: Double, double: Bool)?
            for section in candidates {
                let span = (section.to - section.from).length
                let detour = (point - section.from).length + (point - section.to).length - span
                // Not beyond either station by more than the span itself.
                guard detour <= span, best == nil || detour < best!.detour else { continue }
                best = (detour, section.double)
            }
            switch best?.double {
            case true?: double += 1
            case false?: single += 1
            case nil: break
            }
        }
        if double * 2 >= count { return true }
        if single * 2 >= count { return false }
        return nil
    }

    /// The TRA's system in the bundled lines and stations.
    static let traSystem = "tra_sched"

    /// What the preview and the message say when the real line decided:
    /// "Double track, as the real railway is here."
    static func realTrackCountText(double: Bool, in language: DisplayLanguage) -> String {
        double
            ? language.text("Double track, as the real railway is here.", "照真實鐵路鋪成複線。")
            : language.text("Single track, as the real railway is here.", "照真實鐵路鋪成單線。")
    }
}

// MARK: - The side the second track goes on

extension GameSession {
    /// How far either side of a traced stretch the real line's other track
    /// is looked for: 15 m, past an island platform's and short of most
    /// lines beside it.
    static let realTrackSideReach = 15 * RealRailwayTraces.metre
    /// How near the traced way a real track is the one it was drawn along:
    /// 1 m.
    static let realTrackOwnReach = RealRailwayTraces.metre
    /// The widest angle to the stretch a track beside it runs at: 60°, as
    /// its cosine.
    private static let realTrackLeastCosine = 0.5

    /// Decision 2379: the side of the traced `built` edges, the way they
    /// run, the TRA's real second track is on: each place
    /// ``tracedSectionStep`` apart votes for the side of the nearest real
    /// running track (``RealRailTracks``, no siding) that is not the one
    /// drawn along, and most votes win. `nil` for a tie, with no such track
    /// or without the data.
    func realSecondTrackSide(along built: [PlayerCommand.TrackStretch]) -> PlatformTrackSide? {
        guard let tracks = railways?.tracks, let frame = RealWorldFrame(world: world) else { return nil }
        let path = WorldPath(built.flatMap(\.geometryPoints).map { WorldVector($0.plan) })
        guard path.points.count > 1, path.length > 0 else { return nil }

        // The real tracks' pieces near the stretch.
        let reach = Self.realTrackSideReach
        let xs = path.points.map(\.x), ys = path.points.map(\.y)
        let west = (xs.min() ?? 0) - reach, east = (xs.max() ?? 0) + reach
        let north = (ys.min() ?? 0) - reach, south = (ys.max() ?? 0) + reach
        var pieces: [(a: WorldVector, b: WorldVector)] = []
        for track in tracks.tracks where track.system == Self.traSystem && !track.isService {
            let points = track.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
            for (a, b) in zip(points, points.dropFirst())
            where max(a.x, b.x) >= west && min(a.x, b.x) <= east && max(a.y, b.y) >= north && min(a.y, b.y) <= south {
                pieces.append((a, b))
            }
        }

        let count = max(1, Int((path.length / Self.tracedSectionStep).rounded()))
        var left = 0, right = 0
        for index in 0..<count {
            let along = path.length * (Double(index) + 0.5) / Double(count)
            let point = path.point(at: along), way = path.tangent(at: along)
            // y grows south, so a quarter turn from (x, y) to (-y, x) is to
            // the right, and ``DoubleTrack/beside(_:way:side:distance:)``'s
            // left, (y, -x), the other way.
            let across = way.normal
            var nearest: Double?
            for (a, b) in pieces {
                // Where the piece crosses the line across the stretch here.
                let from = (a - point).dot(way), to = (b - point).dot(way)
                guard (from <= 0) != (to <= 0), abs((b - a).unit.dot(way)) >= Self.realTrackLeastCosine else { continue }
                let aside = (a + (b - a) * (from / (from - to)) - point).dot(across)
                guard abs(aside) > Self.realTrackOwnReach, abs(aside) <= reach, abs(aside) < nearest.map(abs) ?? .infinity else { continue }
                nearest = aside
            }
            guard let nearest else { continue }
            if nearest > 0 { right += 1 } else { left += 1 }
        }
        return left == right ? nil : left > right ? .left : .right
    }
}
