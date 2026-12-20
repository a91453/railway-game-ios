import Foundation

/// Decision 1685. Plan one window before emitting its procedural buildings.
public enum Map3DRealPOIBuildings: Sendable {
    public typealias Position = RealPOIs.Position

    /// Scene metres. Width runs along yaw (+x toward +z), depth across it.
    public struct FootprintInput: Sendable {
        public let center: Position
        public let width, depth, yaw, height, groundY: Double
        public let isProtectedLandmark: Bool

        public init(center: Position, width: Double, depth: Double, yaw: Double,
                    height: Double, groundY: Double, isProtectedLandmark: Bool = false) {
            self.center = center
            self.width = width
            self.depth = depth
            self.yaw = yaw
            self.height = height
            self.groundY = groundY
            self.isProtectedLandmark = isProtectedLandmark
        }
    }

    public struct Placement: Equatable, Sendable {
        public let site: RealPOIs.Site
        public let footprintIndex: Int?
        public let center: Position
        public let yaw, groundY: Double
        public let scale: Float
        public let modelName: String
    }

    public struct Output: Sendable {
        public fileprivate(set) var placements = [Placement]()
        public fileprivate(set) var replacedFootprintIndices = Set<Int>()
        public fileprivate(set) var mesh = Map3DMesh()
    }

    private typealias Model = Map3DModelPack.Model
    private static let models: [RealPOIs.Kind: Model] = {
        var result: [RealPOIs.Kind: Model] = [:]
        result[.gasStation] = Map3DCommercialWave2.model(.gasStation, far: false)
        result[.fireStation] = Map3DCivicKit.model(for: .fireStation)
        result[.policeStation] = Map3DCivicWave2.model(.policePost, far: false)
        result[.postOffice] = Map3DCivicWave2.model(.postOffice, far: false)
        result[.library] = Map3DCivicWave2.model(.library, far: false)
        result[.townHall] = Map3DCivicWave2.municipalHall
        return result
    }()

    /// Project through the same frame and scene origin as the footprints.
    /// Return nil outside this window. Supplying a ground sampler opts into
    /// standalone stations. Return nil for water or unavailable terrain.
    /// `isWater` (decision 1705) also refuses a standalone station on water,
    /// such as a fuel barge in a typhoon shelter.
    public static func replace(
        footprints: [FootprintInput], pois: RealPOIs? = nil,
        project: (RealPOIs.POI) -> Position?,
        standaloneGroundY: ((Position) -> Double?)? = nil,
        exclusions: [RealPOIFootprintMatcher.Segment] = [],
        isWater: ((Position) -> Bool)? = nil
    ) -> Output {
        var output = Output()
        guard let pois, !pois.pois.isEmpty else { return output }
        let sites = pois.pois.compactMap { poi -> RealPOIs.Site? in
            guard models[poi.kind] != nil, let position = project(poi) else { return nil }
            return .init(position: position, kind: poi.kind)
        }
        guard !sites.isEmpty else { return output }
        let candidates = footprints.enumerated().map { index, f in
            RealPOIFootprintCandidate(id: index, centerX: f.center.x, centerZ: f.center.z,
                length: f.width, width: f.depth, area: f.width * f.depth, axisAngle: f.yaw,
                isProtectedLandmark: f.isProtectedLandmark || !Float(f.groundY).isFinite)
        }
        let gas = models[.gasStation]
        let radius = gas.map { hypot(Double($0.length), Double($0.maximum.y - $0.minimum.y)) / 2 } ?? 0
        let matches = RealPOIFootprintMatcher.match(sites: sites, buildings: candidates,
            exclusions: exclusions, standaloneRadius: max(15, radius))
        // The matcher ranks the claims. Emit in stable order independent of dictionary hashing.
        for site in matches.keys.sorted(by: {
            ($0.kind, $0.position.x, $0.position.z) < ($1.kind, $1.position.x, $1.position.z)
        }) {
            guard let model = models[site.kind], !model.vertices.isEmpty, let match = matches[site] else { continue }
            let placement: Placement
            switch match {
            case let .replaceFootprint(index, center, yaw):
                let f = footprints[index]
                let fit = min(Float(f.width) / model.length, Float(f.depth) / (model.maximum.y - model.minimum.y))
                let scale = min(1.25, max(0.75, fit))
                placement = Placement(site: site, footprintIndex: index, center: center, yaw: yaw,
                                      groundY: f.groundY, scale: scale, modelName: model.name)
                output.replacedFootprintIndices.insert(index)
            case let .standalone(center, yaw):
                guard site.kind == .gasStation, isWater?(center) != true,
                      let ground = standaloneGroundY?(center),
                      Float(ground).isFinite else { continue }
                placement = Placement(site: site, footprintIndex: nil, center: center, yaw: yaw,
                                      groundY: ground, scale: 1, modelName: model.name)
            }
            output.placements.append(placement)
            emit(model, at: placement, into: &output.mesh)
        }
        return output
    }

    private static func emit(_ model: Model, at placement: Placement, into mesh: inout Map3DMesh) {
        let mid = (model.minimum + model.maximum) * 0.5
        let base = Map3DPoint(Float(placement.center.x), Float(placement.groundY), Float(placement.center.z))
        let along = Map3DPoint(Float(cos(placement.yaw)), 0, Float(sin(placement.yaw)))
        let left = Map3DPoint.up.cross(along)
        // Kit axes are forward, left, up. Rotate normals without translating or scaling.
        func rotate(_ x: Float, _ y: Float, _ z: Float) -> Map3DPoint {
            along * x + left * y + Map3DPoint.up * z
        }
        let vertices = model.vertices.map { v in
            let offset = rotate(v.x - mid.x, v.y - mid.y, v.z - model.minimum.z)
            return Map3DVertex(base + offset * placement.scale, normal: rotate(v.nx, v.ny, v.nz),
                               color: v.color, u: v.u, v: v.v, layer: v.layer)
        }
        mesh.append(Map3DMesh(vertices: vertices, indices: Array(0..<UInt32(vertices.count))))
    }
}
