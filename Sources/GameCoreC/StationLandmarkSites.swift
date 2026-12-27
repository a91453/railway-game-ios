import GameCore
import Map3DTrackLayout

// Decision 2289: the station landmarks standing on the drawn land (Hakata's,
// Kyoto's, Taoyuan's: the 3D packs' own buildings, each on its real place),
// whose stations keep no generic canopy and, where the landmark has platforms of
// its own, no generic platform either. The rules are GamePresentation's
// (`Map3DScene.Builder.stationLandmarkSuppressions`, decisions 1020, 1200, 1284
// and 1384) on what this target knows: the anchors file's outline of the
// landmark instead of its mesh. The app tells which landmarks it has stood
// (``rg_world_set_suppressed_stations``); with none told nothing is left out.

/// A station landmark on the land, as `<region>_anchors.json` describes it.
public struct StationLandmarkSite: Equatable, Sendable {
    /// Which generic platforms it takes the place of
    /// (`Map3DStationLandmark.PlatformSuppression`).
    public enum Platforms: Int, Comparable, Sendable {
        case none = 0, elevated = 1, all = 2

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        func suppresses(_ structure: TrackStructure) -> Bool {
            switch self {
            case .none: false
            case .elevated: structure == .elevated || structure == .bridge
            case .all: structure != .tunnel
            }
        }
    }

    public var latitude: Double
    public var longitude: Double
    /// How high its floor stands over the datum where that is above the ground, metres.
    public var baseHeight: Float
    /// How far its foot is under its floor, metres.
    public var sink: Float
    public var platforms: Platforms
    /// How high over its foot the rails it was built round are; `nil` for none.
    public var railHeight: Float?
    /// The highest over its foot the drawn rails may be to be those.
    public var maxRailAboveGround: Float?
    /// How far beside its outline a platform's middle may be, metres.
    public var platformReach: Float
    /// Its outline, convex: metres east and south of its place, in turn.
    public var footprint: [SIMD2<Float>]

    public init(latitude: Double, longitude: Double, baseHeight: Float = 0, sink: Float = 0, platforms: Platforms,
                railHeight: Float? = nil, maxRailAboveGround: Float? = nil, platformReach: Float = 0, footprint: [SIMD2<Float>]) {
        self.latitude = latitude
        self.longitude = longitude
        self.baseHeight = baseHeight
        self.sink = sink
        self.platforms = platforms
        self.railHeight = railHeight
        self.maxRailAboveGround = maxRailAboveGround
        self.platformReach = platformReach
        self.footprint = footprint
    }

    /// How many numbers a site has before its outline's (`RG_SUPPRESSED_STATION_HEAD`).
    static let head = 9
    static let mostCorners = 256
    static let mostSites = 512
    /// A platform's middle this near the outline is under it, as
    /// `LandmarkPlan.covers` takes a cell (4 m) beside its own.
    static let coverMargin: Float = 4
    /// `Map3DScene.Builder.stationRailsShare`: rails lower than this share of
    /// its own over its foot are another storey's.
    static let railsShare: Float = 0.5

    /// Sites packed one after another, ``head`` numbers each (latitude,
    /// longitude, base height, sink, platforms, rail height, highest rail,
    /// reach, corners; NaN for no height) and then x and z of each corner;
    /// `nil` when they are not that.
    static func read(_ values: UnsafeBufferPointer<Double>) -> [StationLandmarkSite]? {
        var sites: [StationLandmarkSite] = []
        var at = 0
        while at < values.count {
            guard values.count - at >= head, sites.count < mostSites else { return nil }
            let latitude = values[at], longitude = values[at + 1], platforms = values[at + 4], corners = values[at + 8]
            guard (-90...90).contains(latitude), (-180...180).contains(longitude),
                  (-1_000...10_000).contains(values[at + 2]), (0...100).contains(values[at + 3]), (0...1_000).contains(values[at + 7]),
                  let kind = Int(exactly: platforms).flatMap(Platforms.init(rawValue:)),
                  let count = Int(exactly: corners), (3...mostCorners).contains(count), values.count - at - head >= count * 2 else { return nil }
            func height(_ value: Double) -> Float?? {
                value.isNaN ? .some(nil) : (0...1_000).contains(value) ? .some(Float(value)) : nil
            }
            guard let railHeight = height(values[at + 5]), let highest = height(values[at + 6]) else { return nil }
            var footprint: [SIMD2<Float>] = []
            for corner in 0..<count {
                let x = values[at + head + corner * 2], z = values[at + head + corner * 2 + 1]
                guard (-5_000...5_000).contains(x), (-5_000...5_000).contains(z) else { return nil }
                footprint.append(SIMD2(Float(x), Float(z)))
            }
            sites.append(StationLandmarkSite(
                latitude: latitude, longitude: longitude, baseHeight: Float(values[at + 2]), sink: Float(values[at + 3]),
                platforms: kind, railHeight: railHeight, maxRailAboveGround: highest, platformReach: Float(values[at + 7]), footprint: footprint))
            at += head + count * 2
        }
        return sites
    }

    /// How far `point` (metres from its place) is outside the outline; 0 inside.
    func distance(to point: SIMD2<Float>) -> Float {
        var inside = false
        var nearest = Float.greatestFiniteMagnitude
        for (index, b) in footprint.enumerated() {
            let a = footprint[index == 0 ? footprint.count - 1 : index - 1]
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            let ab = b - a, ap = point - a
            let length = ab.x * ab.x + ab.y * ab.y
            let share = length > 0 ? min(max((ab.x * ap.x + ab.y * ap.y) / length, 0), 1) : 0
            let d = ap - ab * share
            nearest = min(nearest, d.x * d.x + d.y * d.y)
        }
        return inside ? 0 : nearest.squareRoot()
    }

    func covers(_ point: SIMD2<Float>) -> Bool {
        distance(to: point) <= max(Self.coverMargin, platformReach)
    }

    /// The larger half of its box: how far from its middle its rails are looked for.
    var halfExtent: Float {
        let xs = footprint.map(\.x), zs = footprint.map(\.y)
        return max((xs.max() ?? 0) - (xs.min() ?? 0), (zs.max() ?? 0) - (zs.min() ?? 0)) / 2
    }
}

/// A platform of a station as ``Scene3DBuilder`` draws it.
struct StationPlatformPlace {
    /// Its middle, world units.
    let middle: WorldCoordinate
    let direction: PlanVector
    let structure: TrackStructure
}

extension Scene3DBuilder {
    /// The platforms of `station`, each at its middle on its own track.
    static func platformPlaces(of station: StationID, in world: GameWorld) -> [StationPlatformPlace] {
        world.network.platforms(of: station).compactMap { platform in
            guard let edge = world.network.edge(platform.edge), let geometry = world.trackGeometry(of: platform.edge) else { return nil }
            let at = geometry.location(at: (platform.start + platform.end) / 2)
            // As `GameWorld.railwaySnapshot()`: what carries the section it starts in.
            let structure = edge.sectionSpans.first { $0.start <= platform.start && platform.start < $0.end }?.kind.structure ?? edge.structure
            return StationPlatformPlace(middle: at.position, direction: at.direction, structure: structure)
        }
    }

    /// Where `site` stands, world units, or `nil` for a map without a place on the Earth.
    private static func place(of site: StationLandmarkSite, frame: WorldFrame) -> (x: Double, y: Double) {
        let point = frame.planPoint(latitude: site.latitude, longitude: site.longitude)
        return (Double(point.x), Double(point.y))
    }

    /// The scene height of the rails `site` is built round as they are drawn
    /// (`Map3DTrainRoom.railHeight(near:within:below:)`): the nearest track
    /// to its middle, or a storey 4 m or more over it that is within reach
    /// too; not a tunnel's, a guideway's, one over
    /// ``StationLandmarkSite/maxRailAboveGround`` or one under half its own
    /// rails' height. `nil` where there is none, and it stands on the ground.
    static func railHeight(of site: StationLandmarkSite, in world: GameWorld) -> Float? {
        guard let own = site.railHeight, let frame = WorldFrame(world: world) else { return nil }
        let centre = place(of: site, frame: frame)
        let foot = max(groundHeightMetres(world: world, worldX: centre.x, worldY: centre.y), site.baseHeight) - site.sink
        let reach = site.halfExtent
        var candidates: [(distance: Float, height: Float)] = []
        for edge in world.network.edges where !edge.system.isGuideway {
            guard let geometry = world.trackGeometry(of: edge.id), geometry.points.count >= 2 else { continue }
            let spans = edge.sectionSpans
            for index in 1..<geometry.points.count {
                let p = geometry.points[index - 1], q = geometry.points[index]
                let ax = Float((Double(p.x) - centre.x) / unitsPerMetre), az = Float((Double(p.y) - centre.y) / unitsPerMetre)
                let bx = Float((Double(q.x) - centre.x) / unitsPerMetre), bz = Float((Double(q.y) - centre.y) / unitsPerMetre)
                if min(ax, bx) > reach || max(ax, bx) < -reach || min(az, bz) > reach || max(az, bz) < -reach { continue }
                let dx = bx - ax, dz = bz - az
                let share = min(max(-(ax * dx + az * dz) / max(dx * dx + dz * dz, 1e-6), 0), 1)
                let x = ax + dx * share, z = az + dz * share
                let distance = (x * x + z * z).squareRoot()
                guard distance <= reach else { continue }
                let along = geometry.distances[index - 1] + Int64(Float(geometry.distances[index] - geometry.distances[index - 1]) * share)
                if spans.first(where: { along >= $0.start && along <= $0.end })?.kind == .tunnel { continue }
                // As `addTracks` draws it: never under the ground's top.
                let ground = groundHeightMetres(world: world, worldX: centre.x + Double(x) * unitsPerMetre, worldY: centre.y + Double(z) * unitsPerMetre)
                let height = max(Float((Double(p.z) + Double(q.z - p.z) * Double(share)) / unitsPerMetre) + railLift, ground + 0.45)
                if let highest = site.maxRailAboveGround, height > foot + highest { continue }
                candidates.append((distance, height))
            }
        }
        guard let nearest = candidates.min(by: { $0.distance < $1.distance }), let top = candidates.map(\.height).max() else { return nil }
        let height = top - nearest.height < 4 ? nearest.height
            : candidates.filter { $0.height >= top - 4 }.min { $0.distance < $1.distance }!.height
        return height - foot >= own * StationLandmarkSite.railsShare ? height : nil
    }

    /// The stations under a landmark of `sites`, each with the most generic
    /// platforms any of those takes the place of. A landmark built round
    /// rails that are not there (``railHeight(of:in:)``) leaves its stations'
    /// platforms.
    static func stationsUnderLandmarks(_ sites: [StationLandmarkSite], in world: GameWorld) -> [StationID: StationLandmarkSite.Platforms] {
        guard !sites.isEmpty, let frame = WorldFrame(world: world) else { return [:] }
        var covered: [StationID: StationLandmarkSite.Platforms] = [:]
        let stations = world.stations.filter { !$0.isDepot }.map { station in
            (id: station.id, points: [(Double(station.point.x), Double(station.point.y))]
                + platformPlaces(of: station.id, in: world).map { (Double($0.middle.x), Double($0.middle.y)) })
        }
        for site in sites {
            let centre = place(of: site, frame: frame)
            let under = stations.filter { station in
                station.points.contains { point in
                    site.covers(SIMD2(Float((point.0 - centre.x) / unitsPerMetre), Float((point.1 - centre.y) / unitsPerMetre)))
                }
            }
            guard !under.isEmpty else { continue }
            let platforms = site.railHeight != nil && site.platforms != .none && railHeight(of: site, in: world) == nil ? .none : site.platforms
            for station in under { covered[station.id] = max(covered[station.id] ?? .none, platforms) }
        }
        return covered
    }
}

// MARK: - C ABI exports

/// The station landmarks standing on the drawn land, in place of those told
/// before; none (`count` 0) for none. `count` numbers of
/// ``StationLandmarkSite/read(_:)``. 1 when they are others than before (the
/// scene mesh is then built anew when next asked for), 0 when they are the
/// same, -1 for no world or numbers that are not that, and nothing changes.
/// Drawing only: never part of the world or its save.
@c(rg_world_set_suppressed_stations)
public func worldSetSuppressedStations(_ handle: UnsafeMutableRawPointer?, _ values: UnsafePointer<Double>?, _ count: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), count >= 0, count == 0 || values != nil,
          let sites = StationLandmarkSite.read(UnsafeBufferPointer(start: values, count: Int(count))) else { return -1 }
    guard sites != box.stationLandmarks else { return 0 }
    box.stationLandmarks = sites
    box.cachedScene3D = nil
    box.cachedScene3DKey = nil
    return 1
}

/// For each landmark of ``worldSetSuppressedStations(_:_:_:)``, in its order,
/// the scene height of the drawn rails its own are put on, NaN where it stands
/// on the ground. Writes at most `capacity` and gives how many there are.
@c(rg_world_suppressed_station_rails)
public func worldSuppressedStationRails(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<Float>?, _ capacity: Int32) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    if let out {
        for (index, site) in box.stationLandmarks.prefix(Int(max(0, capacity))).enumerated() {
            out[index] = Scene3DBuilder.railHeight(of: site, in: box.world) ?? .nan
        }
    }
    return Int32(box.stationLandmarks.count)
}
