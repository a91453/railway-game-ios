import Foundation

/// Decision 1671. Sorted by latitude for window queries before projection.
public struct RealPOIs: Sendable {
    public enum Kind: Int, CaseIterable, Comparable, Sendable {
        case containerPort = 0
        case fishingHarbor = 1
        case gasStation = 2
        case campsite = 3
        case fireStation = 4
        case policeStation = 5
        case postOffice = 6
        case library = 7
        case townHall = 8
        /// Decision 1705. Ferry piers and terminals.
        case ferryTerminal = 9
        /// Decision 1705. Yacht and leisure-boat harbours, formerly counted as fishing.
        case marina = 10

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        /// Harbour kinds classify water basins and never replace building footprints.
        public var isHarbor: Bool {
            switch self {
            case .containerPort, .fishingHarbor, .ferryTerminal, .marina: true
            default: false
            }
        }

        /// Equal-distance order: the smaller, more specific harbour wins.
        fileprivate var harborTieRank: Int {
            switch self {
            case .ferryTerminal: 0
            case .marina: 1
            case .fishingHarbor: 2
            default: 3
            }
        }
    }

    public struct POI: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double
        public let kind: Kind
    }

    private struct File: Decodable {
        let version: Int
        let pois: [Int]
    }

    public let pois: [POI]

    public init(data: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: data)
        let values = file.pois
        guard file.version == 1, values.count.isMultiple(of: 3) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Expected v1 POI triples"))
        }
        pois = try stride(from: 0, to: values.count, by: 3).map { i -> POI in
            guard (-9000000...9000000).contains(values[i]),
                  (-18000000...18000000).contains(values[i + 1]),
                  let kind = Kind(rawValue: values[i + 2]) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid POI at offset \(i)"))
            }
            return POI(latitude: Double(values[i]) / 1e5, longitude: Double(values[i + 1]) / 1e5, kind: kind)
        }.sorted { ($0.latitude, $0.longitude, $0.kind) < ($1.latitude, $1.longitude, $1.kind) }
    }

    public func query(latitude: ClosedRange<Double>, longitude: ClosedRange<Double>) -> [POI] {
        var low = 0, high = pois.count
        while low < high {
            let mid = low + (high - low) / 2
            if pois[mid].latitude < latitude.lowerBound { low = mid + 1 } else { high = mid }
        }
        return pois[low...].prefix { $0.latitude <= latitude.upperBound }.filter { longitude.contains($0.longitude) }
    }

    /// Local metres, x east and z south. Bound inputs before products and differences.
    public struct Position: Hashable, Sendable {
        public let x: Double
        public let z: Double

        public init(x: Double, z: Double) {
            self.x = x
            self.z = z
        }

        fileprivate var valid: Bool { abs(x) <= 1e8 && abs(z) <= 1e8 }

        fileprivate func distance(to p: Self) -> Double { hypot(x - p.x, z - p.z) }
    }

    public struct Site: Hashable, Sendable {
        public let position: Position
        public let kind: Kind

        public init(position: Position, kind: Kind) {
            self.position = position
            self.kind = kind
        }
    }
}

public struct RealPOIFootprintCandidate: Sendable {
    public let id: Int
    public let centerX, centerZ, length, width, area, axisAngle: Double
    public let isProtectedLandmark: Bool

    /// Long axis in radians from +x towards +z.
    public init(id: Int, centerX: Double, centerZ: Double, length: Double, width: Double,
                area: Double, axisAngle: Double, isProtectedLandmark: Bool = false) {
        self.id = id
        self.centerX = centerX
        self.centerZ = centerZ
        self.length = length
        self.width = width
        self.area = area
        self.axisAngle = axisAngle
        self.isProtectedLandmark = isProtectedLandmark
    }

    fileprivate var center: RealPOIs.Position { .init(x: centerX, z: centerZ) }

    fileprivate var valid: Bool {
        center.valid && axisAngle.isFinite && length > 0 && width > 0 && length <= 1e8 && width <= 1e8
    }

    fileprivate var replaceable: Bool {
        !isProtectedLandmark && (16...2500).contains(area) && (16...2500).contains(length * width)
            && (3...100).contains(length) && (3...100).contains(width)
    }

    fileprivate func distance(to p: RealPOIs.Position) -> Double {
        let dx = p.x - centerX, dz = p.z - centerZ
        let c = cos(axisAngle), s = sin(axisAngle)
        return hypot(max(0, abs(dx * c + dz * s) - length / 2),
                     max(0, abs(dz * c - dx * s) - width / 2))
    }
}

public enum HarborDockClassifier {
    /// Unknown water stays unclassified. Only docks count unless the caller opts into
    /// open water (decision 1705: overseas basemaps draw harbours such as Victoria
    /// Harbour or Hakata as sea, not dock). At equal distance ferry terminal beats
    /// marina, marina beats fishing harbour, and fishing harbour beats container port.
    public static func classify(isDock: Bool, isOpenWater: Bool = false, allowOpenWater: Bool = false,
                                at point: RealPOIs.Position, sites: [RealPOIs.Site],
                                maxDistance: Double = 500) -> RealPOIs.Kind? {
        guard isDock || (allowOpenWater && isOpenWater), point.valid,
              maxDistance.isFinite, maxDistance >= 0 else { return nil }
        var best: RealPOIs.Kind?
        var limit = maxDistance
        for site in sites where site.kind.isHarbor && site.position.valid {
            let distance = point.distance(to: site.position)
            if distance < limit || (distance == limit
                && (best.map { site.kind.harborTieRank < $0.harborTieRank } ?? true)) {
                limit = distance
                best = site.kind
            }
        }
        return best
    }
}

public enum RealPOIFootprintMatcher {
    public typealias Position = RealPOIs.Position
    public typealias Site = RealPOIs.Site

    public enum Placement: Equatable, Sendable {
        case replaceFootprint(buildingID: Int, position: Position, headingRadians: Double)
        case standalone(position: Position, headingRadians: Double)
    }

    /// A road centreline or an exclusion capsule around track or station geometry.
    public struct Segment: Sendable {
        public let start, end: Position
        public let clearance: Double

        public init(start: Position, end: Position, clearance: Double = 0) {
            self.start = start
            self.end = end
            self.clearance = clearance
        }

        fileprivate var valid: Bool { start.valid && end.valid && (0...1e8).contains(clearance) }

        fileprivate func nearest(to p: Position) -> Position {
            let dx = end.x - start.x, dz = end.z - start.z
            let squared = dx * dx + dz * dz
            guard squared > 1e-12 else { return start }
            let t = min(1, max(0, ((p.x - start.x) * dx + (p.z - start.z) * dz) / squared))
            return Position(x: start.x + t * dx, z: start.z + t * dz)
        }
    }

    private struct Hit {
        let site: Site
        let building: RealPOIFootprintCandidate
        let distance, centerDistance: Double

        var rank: (Double, Double, Int, RealPOIs.Kind, Double, Double) {
            (distance, centerDistance, building.id, site.kind, site.position.x, site.position.z)
        }
    }

    /// Match a whole visible window together. Missing keys are suppressed.
    public static func match(sites: [Site], buildings: [RealPOIFootprintCandidate],
                             roads: [Segment] = [], exclusions: [Segment] = [],
                             standaloneRadius: Double = 6) -> [Site: Placement] {
        guard (0...1e8).contains(standaloneRadius), exclusions.allSatisfy(\.valid),
              buildings.allSatisfy(\.valid) else { return [:] }
        let ordered = Set(sites.filter { !$0.kind.isHarbor && $0.position.valid }).sorted {
            ($0.kind, $0.position.x, $0.position.z) < ($1.kind, $1.position.x, $1.position.z)
        }
        func clear(_ point: Position, radius: Double) -> Bool {
            exclusions.allSatisfy { point.distance(to: $0.nearest(to: point)) > radius + $0.clearance }
        }
        var hits = [Hit]()
        var free = [Site]()
        for site in ordered {
            let p = site.position
            guard clear(p, radius: 0) else { continue }
            var blocked = false
            var nearby = [Hit]()
            for b in buildings {
                let d = b.distance(to: p)
                if d <= standaloneRadius { blocked = true }
                if site.kind != .campsite && d <= 15 && b.replaceable &&
                    clear(b.center, radius: hypot(b.length, b.width) / 2) {
                    nearby.append(Hit(site: site, building: b, distance: d, centerDistance: p.distance(to: b.center)))
                }
            }
            if !nearby.isEmpty {
                hits += nearby
            } else if !blocked && clear(p, radius: standaloneRadius) {
                free.append(site)
            }
        }

        var result = [Site: Placement]()
        var used = Set<Int>()
        for hit in hits.sorted(by: { $0.rank < $1.rank }) {
            let b = hit.building
            guard result[hit.site] == nil, used.insert(b.id).inserted else { continue }
            result[hit.site] = .replaceFootprint(buildingID: b.id, position: b.center, headingRadians: b.axisAngle)
        }
        var placed = [Position]()
        for site in free {
            let p = site.position
            guard placed.allSatisfy({ p.distance(to: $0) > 2 * standaloneRadius }) else { continue }
            let nearest = roads.lazy.filter(\.valid).map { $0.nearest(to: p) }.min {
                (p.distance(to: $0), $0.x, $0.z) < (p.distance(to: $1), $1.x, $1.z)
            }
            let angle = nearest.map { $0 == p ? 0 : atan2($0.z - p.z, $0.x - p.x) } ?? 0
            result[site] = .standalone(position: p, headingRadians: angle)
            placed.append(p)
        }
        return result
    }
}
