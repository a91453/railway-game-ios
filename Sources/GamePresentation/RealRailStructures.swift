import Foundation

// Where the real railway is on bridges and viaducts or in tunnels
// (ARCHITECTURE decision 279), so that track built along it can stand where
// the real one does: up on the viaduct south of Yilan, down in the tunnels
// round Sandiaoling, and on the ground where the real line is.
//
// The owner's `Railway/` site settles each OpenStreetMap way's structure
// (`rail-3d/physical/level-profiles.json`, after its `classifyRailStructure`
// in `structure-kind.js`): OpenStreetMap's own bridge and tunnel tags, filled
// in from the National Land Surveying and Mapping Center's railway
// geometry; `tools/real-railways/extract_structures.py` keeps the running
// lines' of the TRA, the High Speed Rail, the Alishan Forest Railway and the
// metros and light rails (`rail_structures.json`).

/// The stretches of Taiwan's real railways that are on bridges and viaducts
/// or in tunnels (decision 279), as `rail_structures.json` lists them.
public struct RealRailStructures: Sendable, Equatable {
    public enum Kind: String, Sendable, Hashable, Decodable {
        /// On a bridge or a viaduct.
        case bridge
        case tunnel
    }

    public struct Structure: Sendable, Equatable {
        /// The system it is a line of, as ``RealRailways/System/id`` names
        /// it (`tra_sched`).
        public let system: String
        public let kind: Kind
        /// Along the track, at least two.
        public let points: [RealRailways.Coordinate]
        /// Decision 2162: the height its track is laid at, metres over the
        /// map's datum, where a landmark carries it
        /// (``Map3DLandmarkRailDeck/trackLevel(ofWay:system:)``).
        var rail: Double?
    }

    public let structures: [Structure]

    /// Structures already read (decision 697: Taiwan's with an open
    /// overseas city's).
    init(structures: [Structure]) {
        self.structures = structures
    }

    /// Reads the file. Throws for one out of shape: a structure of fewer
    /// than two points, or a point off the Earth.
    public init(data: Data) throws {
        struct File: Decodable {
            struct Structure: Decodable {
                let system: String
                let kind: Kind
                let points: [[Double]]
                let way: Way?
            }

            /// OpenStreetMap's way: a number, or in Taiwan's file the
            /// reference site's name for a piece of it, which none is.
            struct Way: Decodable {
                let id: Int?

                init(from decoder: any Decoder) throws {
                    id = try? decoder.singleValueContainer().decode(Int.self)
                }
            }

            let structures: [Structure]
        }
        structures = try JSONDecoder().decode(File.self, from: data).structures.flatMap { structure -> [Structure] in
            let points = try structure.points.map { point -> RealRailways.Coordinate in
                guard point.count == 2, (-180...180).contains(point[0]), (-90...90).contains(point[1]) else {
                    throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "A structure's point is not [longitude, latitude]"))
                }
                return RealRailways.Coordinate(latitude: point[1], longitude: point[0])
            }
            guard points.count >= 2 else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "A structure has fewer than two points"))
            }
            let rail = structure.way?.id.flatMap { Map3DLandmarkRailDeck.trackLevel(ofWay: $0, system: structure.system) }
            // Decision 2236: a way that begins on a viaduct on land is only
            // level from where its landmark begins.
            if rail != nil, structure.way?.id == Map3DSkyGateBridge.way, let parts = Map3DSkyGateBridge.cut(points) {
                return [Structure(system: structure.system, kind: structure.kind, points: parts.before),
                        Structure(system: structure.system, kind: structure.kind, points: parts.on, rail: rail)]
            }
            return [Structure(system: structure.system, kind: structure.kind, points: points, rail: rail)]
        }
    }

    /// How far from `path` a structure may lie and still be its: the other
    /// track of a double line, and the few metres a centre line strays.
    static let reach = 20.0 * RealWorldDemo.metre

    /// The systems it has structures of.
    public var systems: Set<String> { Set(structures.map(\.system)) }

    /// How far apart a structure is followed along its length: its ways'
    /// points can be far apart on a straight viaduct.
    static let sampleSpacing = 16.0 * RealWorldDemo.metre
    /// How much of its own length a run along the path covers of the path:
    /// less, and it crosses the path rather than runs along it.
    static let alongShare = 0.8
    /// How long a run that is only part of its structure must be: the end
    /// of another line's structure where it leaves the path is shorter.
    static let shortestPart = 64.0 * RealWorldDemo.metre

    /// The stretches of `path` (in world units of `frame`) that `system`'s
    /// real line carries on a bridge or in a tunnel: each run of a
    /// structure, every ``sampleSpacing`` along it, within ``reach`` of the
    /// path and along it (``alongShare``), from the nearest point of the
    /// path to its first sample to the nearest to its last (a part of a
    /// structure at least ``shortestPart`` long); one stretch where those
    /// of a kind overlap or touch. In order along the path.
    ///
    /// A line laid a lane's width beside the real one (decision 753) looks
    /// that much further off, `reach`, for its tunnels (decision 867) and
    /// for its bridges and viaducts (decision 875).
    func stretches(along path: WorldPath, frame: RealWorldFrame, system: String, reach: Double = RealRailStructures.reach) -> [TrackRise.Carried] {
        let xs = path.points.map(\.x), ys = path.points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [] }
        let box = (x: (minX - reach)...(maxX + reach), y: (minY - reach)...(maxY + reach))
        var found: [TrackRise.Carried] = []
        // Built once the first structure reaches the box: most calls have none.
        var near: WorldPath.Near?
        for structure in structures where structure.system == system {
            let points = structure.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
            // A piece's box, not only its points: a straight viaduct's two
            // points can lie kilometres beyond a short path along it.
            guard zip(points, points.dropFirst()).contains(where: { a, b in
                min(a.x, b.x) <= box.x.upperBound && box.x.lowerBound <= max(a.x, b.x)
                    && min(a.y, b.y) <= box.y.upperBound && box.y.lowerBound <= max(a.y, b.y)
            }) || points.contains(where: { box.x.contains($0.x) && box.y.contains($0.y) }) else { continue }
            let whole = zip(points, points.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
            var samples = [points[0]]
            for (a, b) in zip(points, points.dropFirst()) {
                let steps = max(1, Int(((b - a).length / Self.sampleSpacing).rounded(.up)))
                samples += (1...steps).map { a + (b - a) * (Double($0) / Double(steps)) }
            }
            var run: [Double] = [], length = 0.0, first = 0
            func close(at last: Int) {
                defer { run = []; length = 0 }
                guard run.count >= 2, let start = run.min(), let end = run.max(), end - start >= Self.alongShare * length else { return }
                guard (first == 0 && last == samples.count - 1) || end - start >= Self.shortestPart else { return }
                found.append(TrackRise.Carried(range: start...end, kind: structure.kind, length: whole, rail: structure.rail.map { $0 * RealWorldDemo.metre }))
            }
            if near == nil { near = WorldPath.Near(path, reach: reach) }
            for (index, sample) in samples.enumerated() {
                let inBox = box.x.contains(sample.x) && box.y.contains(sample.y)
                guard inBox, let nearest = near?.nearest(sample) else {
                    close(at: index - 1)
                    continue
                }
                if run.isEmpty { first = index } else { length += (sample - samples[index - 1]).length }
                run.append(nearest.along)
            }
            close(at: samples.count - 1)
        }
        var merged: [TrackRise.Carried] = []
        for kind in [Kind.bridge, .tunnel] {
            for stretch in found.filter({ $0.kind == kind }).sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
                if let last = merged.last, last.kind == kind, last.rail == stretch.rail, stretch.range.lowerBound <= last.range.upperBound {
                    merged[merged.count - 1] = TrackRise.Carried(
                        range: last.range.lowerBound...max(last.range.upperBound, stretch.range.upperBound), kind: kind,
                        length: max(last.length, stretch.length), rail: last.rail
                    )
                } else {
                    merged.append(stretch)
                }
            }
        }
        // Decision 2254: the high-speed stations its viaducts carry.
        let stands = HighSpeedStationHeights.stands(along: path, frame: frame, system: system, beside: reach - Self.reach)
        if !stands.isEmpty {
            merged = merged.map { stretch in
                guard stretch.kind == .bridge, stretch.rail == nil else { return stretch }
                return TrackRise.Carried(range: stretch.range, kind: .bridge, length: stretch.length, stands: stands.filter { stretch.range.contains($0.at) })
            }
        }
        return merged.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}
