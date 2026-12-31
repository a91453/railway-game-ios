import Foundation

// Decision 244: the street furniture of a real-world map's 3D streets —
// street trees, street lights and Taiwan's ubiquitous utility poles —
// each one small model (``Map3DModelPack``) drawn as instances near the
// camera, as the trains are (decision 230). The models are this project's
// own low-poly shapes in the 3D map's colours, sized after this
// repository's 3D city view (`Web/CityView/src/world/props.js`, MIT:
// `poleGeometry`, `lightGeometry`, `blobTreeGeometry`).

/// A kind of street furniture and its model.
public enum Map3DProp: String, CaseIterable, Sendable {
    /// A street tree: a trunk 2.4 m tall under a crown of three lumps. The
    /// crown takes the instance's colour (alpha 0), so each tree is its
    /// own green.
    case tree
    /// A street light: a mast 8.6 m tall, a 2.1 m arm over the road and a
    /// flat head.
    case lamp
    /// A concrete utility pole (電線桿) 10.2 m tall: two crossarms with
    /// their insulators and a pole-top transformer.
    case pole
    /// Decision 355: a traffic signal (紅綠燈) at a junction's approach: a
    /// 6.3 m mast at the kerb, a 3.4 m arm over the lanes and a level
    /// head of three lights facing the traffic, red nearest the road's
    /// middle. One lit green and one lit red, so the crossing roads show
    /// the two; the lit light glows at night.
    /// Decision 429: and one lit amber; the renderer draws the one the
    /// game clock shows (``Map3DSignalTiming``).
    case signalGo
    case signalStop
    case signalAmber
    /// Decision 355: a bus stop (公車站): the station kit's shelter, bench
    /// and glass made 4.4 m along the kerb and 1.9 m deep, and the stop's
    /// sign on its pole.
    case busStop
    /// Decision 355: the station kit's unbranded vending machine, its
    /// body the instance's colour.
    case vending

    /// Decision 355: what ``Map3DQuality/saving`` leaves out: the small
    /// things on the pavement (the signals stay).
    public static let leftOutWhenSaving: Set<Map3DProp> = [.busStop, .vending]

    /// The models of ``leftOutWhenSaving`` in `pack`, when the map looks
    /// as `quality` says; none otherwise.
    public static func modelsLeftOut(_ quality: Map3DQuality, in pack: Map3DModelPack = .standard) -> Set<Int> {
        guard quality == .saving else { return [] }
        // Decision 458: and the bushes; decision 467: and the post boxes
        // and stop poles; decision 1202: and the calm-water waterfowl;
        // decision 1204: and the studio low-poly shrubs.
        return Set((leftOutWhenSaving.map(\.modelName)
                    + (Map3DSceneryProp.bushClumps + Map3DSceneryProp.streetFurniture).map(\.modelName)
                    + Map3DWaterfowl.Unit.allCases.map(\.modelName)
                    + Map3DNatureTrees.shrubUnits.map(\.modelName))
            .compactMap { pack.index(of: $0) })
    }
}

/// Track 4b: distance-based LOD culling for instanced street props so
/// sub-pixel small furniture (vending machines, post boxes, bushes, bus stops)
/// and medium poles/signals are skipped beyond their visible distance while
/// trees and glowing street lamps remain visible across the full detailed range.
public enum Map3DPropLOD {
    public enum Tier: Equatable, Sendable {
        /// Small pavement furniture (vending, bus stops, bushes, post boxes; < 3.2 m).
        case small
        /// Medium street props (utility poles, traffic signals, low structures; < 7.5 m).
        case medium
        /// Tall props and night-glow anchors (trees, street lamps, cranes; >= 7.5 m).
        case tall

        public var maxDistance: Float {
            switch self {
            case .small: return Map3DPropLOD.smallDistance
            case .medium: return Map3DPropLOD.mediumDistance
            case .tall: return .infinity
            }
        }
    }

    public static let smallDistance: Float = 420
    public static let mediumDistance: Float = 950

    public struct Table: Sendable {
        public let tiers: [Tier]
        private let farSwaps: [Int: (far: Int, distance: Float)]

        public init(pack: Map3DModelPack) {
            let smallNames = Set(
                Map3DProp.leftOutWhenSaving.map(\.modelName)
                    + (Map3DSceneryProp.bushClumps + Map3DSceneryProp.streetFurniture).map(\.modelName)
                    + Map3DWaterfowl.Unit.allCases.map(\.modelName)
                    + Map3DNatureTrees.shrubUnits.map(\.modelName)
            )
            let mediumNames: Set<String> = [
                Map3DProp.pole.modelName,
                Map3DProp.signalGo.modelName,
                Map3DProp.signalStop.modelName,
                Map3DProp.signalAmber.modelName,
            ]
            let alwaysTallNames = Set(
                [Map3DProp.tree.modelName, Map3DProp.lamp.modelName]
                    + Map3DNatureTrees.treeUnits.map(\.modelName)
            )
            tiers = pack.models.map { model in
                if alwaysTallNames.contains(model.name) { return .tall }
                if smallNames.contains(model.name) { return .small }
                if mediumNames.contains(model.name) { return .medium }
                // Model space is +z up (Map3DProp.model()).
                let height = max(model.maximum.z - model.minimum.z, model.maximum.y - model.minimum.y)
                if height < 3.2 { return .small }
                if height < 7.5 { return .medium }
                return .tall
            }
            var swaps: [Int: (far: Int, distance: Float)] = [:]
            for unit in Map3DNatureTrees.Unit.allCases {
                guard let far = unit.far,
                      let nearIndex = pack.index(of: unit.modelName),
                      let farIndex = pack.index(of: far.modelName) else { continue }
                swaps[nearIndex] = (farIndex, unit.isShrub ? Map3DNatureTrees.shrubFarDistance : Map3DNatureTrees.treeFarDistance)
            }
            // Decision 1912: the level crossings' posts and cabinets.
            for unit in Map3DCrossingGate.standing {
                guard let near = pack.index(of: unit.rawValue), let far = pack.index(of: unit.farName) else { continue }
                swaps[near] = (far, Map3DCrossingGate.farDistance)
            }
            farSwaps = swaps
        }

        public func tier(of model: Int) -> Tier {
            guard tiers.indices.contains(model) else { return .tall }
            return tiers[model]
        }

        public func draws(model: Int, chunkDistance: Float) -> Bool {
            chunkDistance <= tier(of: model).maxDistance
        }

        /// Decision 1204: returns `nil` when `model` is culled beyond its LOD
        /// tier reach, the matching closed `-far` LOD model index beyond its
        /// swap threshold (380 m for trees, 200 m for shrubs), or `model`.
        public func drawn(model: Int, chunkDistance: Float) -> Int? {
            guard draws(model: model, chunkDistance: chunkDistance) else { return nil }
            if let swap = farSwaps[model], chunkDistance > swap.distance { return swap.far }
            return model
        }
    }
}

/// Track 4b: cubic smoothstep reveal factor (`0 → 1` over ``duration``) for
/// newly streamed 3D map chunks so incoming horizon tiles fade in smoothly
/// instead of hard-popping, while respecting Reduce Motion.
public enum Map3DChunkReveal {
    public static let duration: Double = 0.28

    public static func factor(elapsed: Double, reduceMotion: Bool) -> Float {
        if reduceMotion || elapsed >= duration { return 1 }
        if elapsed <= 0 { return 0 }
        let t = elapsed / duration
        return Float(t * t * (3 - 2 * t))
    }
}

extension Map3DProp {

    /// The model's name in ``Map3DModelPack``.
    public var modelName: String { "prop-" + rawValue }

    /// Its model, in the pack's space (+x along the street, +y toward the
    /// road, +z up, its foot at the origin).
    func model() -> Map3DModelPack.Model {
        // Decision 903: the studio's street light, pole and signals.
        if let studio = Map3DTaiwanStreet.model(self) { return studio }
        var mesh = Map3DMesh()
        // Built in the scene's axes (x, y up, z): the road is toward −z, as
        // the model's +y.
        switch self {
        case .tree:
            mesh.addCylinder(base: .zero, radius: 0.16, height: 2.4, sides: 6, top: Map3DPalette.trunk, side: Map3DPalette.trunk)
            // Three lumps, lighter on top: the colour's alpha is 0, so the
            // instance's green shows, shaded by each face.
            for (centre, size) in [(Map3DPoint(0, 4.4, 0), Float(2.3)), (Map3DPoint(1.1, 3.9, 0.6), 1.6), (Map3DPoint(-1.0, 4.0, -0.7), 1.7)] {
                Self.addLump(&mesh, centre: centre, radius: size)
            }
        case .lamp:
            let steel = Map3DColor.rgb(0x9AA0A8)
            mesh.addCylinder(base: .zero, radius: 0.09, height: 8.6, sides: 6, top: steel, side: steel)
            mesh.addBox(base: Map3DPoint(0, 8.5, -1.05), forward: Map3DPoint(0, 0, -1), length: 2.1, width: 0.1, height: 0.1, top: steel, side: steel)
            // The head, lit from within at night in a warm white (the
            // sodium and LED lights of Taiwan's streets).
            let head = mesh.vertices.count
            mesh.addBox(base: Map3DPoint(0, 8.48, -2.25), forward: Map3DPoint(0, 0, -1), length: 0.75, width: 0.3, height: 0.12,
                        top: Self.lampLight, side: Self.lampLight)
            mesh.makeGlowing(from: head)
        case .pole:
            let concrete = Map3DColor.rgb(0xC9C8C2), steel = Map3DColor.rgb(0x7D838B)
            mesh.addCylinder(base: .zero, radius: 0.15, height: 10.2, sides: 6, top: concrete, side: concrete)
            for (height, length) in [(Float(9.6), Float(1.9)), (8.9, 1.5)] {
                mesh.addBox(base: Map3DPoint(0, height, 0), length: 0.09, width: length, height: 0.09, top: steel, side: steel)
            }
            for x: Float in [-0.85, 0, 0.85] {
                mesh.addBox(base: Map3DPoint(x, 9.69, 0), length: 0.08, width: 0.08, height: 0.16, top: Map3DColor.rgb(0xE6E4DC),
                            side: Map3DColor.rgb(0xE6E4DC))
            }
            mesh.addCylinder(base: Map3DPoint(0, 7.3, 0.42), radius: 0.3, height: 0.85, sides: 8, top: steel, side: Map3DColor.rgb(0x8E949B))
        case .signalGo, .signalStop:
            Self.addSignal(&mesh, lit: self == .signalGo ? 2 : 0)
        case .signalAmber:
            Self.addSignal(&mesh, lit: 1)
        case .busStop:
            var kit = StationKitBuilder()
            Self.addBusStop(&kit)
            mesh = Self.facingTheRoad(kit.mesh)
        case .vending:
            var kit = StationKitBuilder()
            kit.part(.vendingMachine)
            // The body takes the instance's colour.
            mesh = Self.facingTheRoad(kit.mesh) { $0 == StationKitBuilder.white ? $0 & 0x00FF_FFFF : $0 }
        }
        return Map3DModelPack.Model.flat(named: modelName, from: mesh)
    }

    /// Decision 355: the signal's lights, from the road's middle out: red,
    /// yellow, green, lit and unlit.
    static let signalLights: [(lit: UInt32, unlit: UInt32)] = [
        (Map3DColor.rgb(0xFF4433), Map3DColor.rgb(0x4A2422)), (Map3DColor.rgb(0xFFC23A), Map3DColor.rgb(0x4A3F22)),
        (Map3DColor.rgb(0x35E89A), Map3DColor.rgb(0x1F4A3A)),
    ]
    /// The housing and visor round the lights.
    static let signalHousing = Map3DPalette.dark

    /// A signal (`Web/CityView/src/world/props.js` `signalGeometry`, MIT:
    /// mast 6.3 m, arm 3.4 m, head 1.3 m at 5.6 m), its light `lit` (an
    /// index of ``signalLights``) glowing. The road is toward −z, the
    /// traffic it faces comes from −x.
    static func addSignal(_ mesh: inout Map3DMesh, lit: Int) {
        let steel = Map3DPalette.steel, dark = signalHousing, across = Map3DPoint(0, 0, -1)
        mesh.addCylinder(base: .zero, radius: 0.12, height: 6.3, sides: 6, top: steel, side: steel)
        mesh.addBox(base: Map3DPoint(0, 6.0, -1.7), forward: across, length: 3.4, width: 0.1, height: 0.1, top: steel, side: steel)
        mesh.addBox(base: Map3DPoint(0, 5.37, -3.05), forward: across, length: 1.3, width: 0.22, height: 0.46, top: dark, side: dark)
        // The visor over the lights.
        mesh.addBox(base: Map3DPoint(-0.04, 5.83, -3.05), forward: across, length: 1.34, width: 0.3, height: 0.05, top: dark, side: dark)
        for (index, light) in signalLights.enumerated() {
            let start = mesh.vertices.count
            let colour = index == lit ? light.lit : light.unlit
            mesh.addBox(base: Map3DPoint(-0.12, 5.45, -3.45 + Float(index) * 0.4), forward: across, length: 0.3, width: 0.04, height: 0.3,
                        top: colour, side: colour)
            if index == lit { mesh.makeGlowing(from: start) }
        }
    }

    /// A bus stop in the station kit's axes (+x toward the road): its
    /// shelter (``Map3DStationKit/Part/busShelter``'s posts, canopy,
    /// benches and glass, made shallow for a pavement), and the sign on
    /// its pole beyond the shelter's end (`props.js` `busStopGeometry`).
    static func addBusStop(_ kit: inout StationKitBuilder) {
        for z: Float in [-1.95, 1.95] { kit.box(-0.7, 0, z, 0.12, 0.12, 2.55, StationKitBuilder.steel) }
        kit.canopy(-0.05, 2.5, 0, length: 1.9, width: 4.4, rise: 0.18, color: Map3DPalette.canopy)
        kit.box(-0.72, 0.35, 0, 0.05, 3.7, 1.9, StationKitBuilder.glass)
        for z: Float in [-0.95, 0.95] { kit.bench(-0.25, 0, z) }
        kit.cylinder(0.6, 0, 2.7, radius: 0.05, height: 2.9, color: StationKitBuilder.steel, sides: 6)
        kit.box(0.6, 1.0, 2.7, 0.5, 0.06, 0.8, StationKitBuilder.white)
        kit.box(0.6, 2.2, 2.7, 0.6, 0.08, 0.6, Map3DPalette.canopy)
        kit.box(0.6, 2.3, 2.7, 0.4, 0.1, 0.4, StationKitBuilder.white)
    }

    /// `mesh`, built in the station kit's axes with its front +x, turned
    /// so its front faces −z (the road, the model's +y), each colour
    /// changed by `colour`.
    static func facingTheRoad(_ mesh: Map3DMesh, colour: (UInt32) -> UInt32 = { $0 }) -> Map3DMesh {
        var turned = Map3DMesh()
        for start in stride(from: 0, to: mesh.indices.count, by: 3) {
            turned.appendTriangle((0..<3).map { corner in
                let v = mesh.vertices[Int(mesh.indices[start + corner])]
                return Map3DVertex(Map3DPoint(v.z, v.y, -v.x), normal: Map3DPoint(v.nz, v.ny, -v.nx), color: colour(v.color), u: v.u, v: v.v,
                                   layer: v.layer)
            })
        }
        return turned
    }

    /// A rough ball of twenty faces (a cap, two staggered rings of five
    /// and a base), its colour the instance's.
    static func addLump(_ mesh: inout Map3DMesh, centre: Map3DPoint, radius: Float) {
        let top = centre + Map3DPoint(0, radius * 0.95, 0), bottom = centre - Map3DPoint(0, radius * 0.6, 0)
        func ring(_ height: Float, _ size: Float, _ turn: Float) -> [Map3DPoint] {
            (0..<5).map { index in
                let angle = (Float(index) + turn) * 2 * Float.pi / 5
                return centre + Map3DPoint(cosf(angle) * radius * size, radius * height, sinf(angle) * radius * size)
            }
        }
        let upper = ring(0.45, 0.78, 0), lower = ring(-0.2, 0.98, 0.5)
        let leaf = Map3DColor.rgb(0x6FA85A) & 0x00FF_FFFF
        for index in 0..<5 {
            let next = (index + 1) % 5
            mesh.addFacet([top, upper[next], upper[index]], color: leaf)
            mesh.addFacet([upper[index], upper[next], lower[index]], color: leaf)
            mesh.addFacet([upper[next], lower[next], lower[index]], color: leaf)
            mesh.addFacet([bottom, lower[index], lower[next]], color: leaf)
        }
    }

    /// A street light's light: its head, and its pool on the ground.
    /// Decision 2313: the 3000 K warm white, and the light of a street
    /// light with no region; each region's own is ``Map3DLampLight``.
    public static let lampLight = Map3DColor.rgb(0xFFE3B0)
    /// How far a street light's head is from its foot, along its left
    /// (the way its arm reaches).
    static let lampReach: Float = 2.25
    /// Ten level directions round a circle, for a light's pool.
    static let poolRing: [Map3DPoint] = (0..<10).map { index in
        let angle = Float(index) * 2 * Float.pi / 10
        return Map3DPoint(cosf(angle), 0, sinf(angle))
    }

    /// The street trees' greens, one picked for each tree (decision 272:
    /// livelier, as the parks').
    /// Decision 370: in the model look (``Map3DLook``).
    public static let greens: [UInt32] = [0x5FAD48, 0x4E9E3E, 0x6FBA52, 0x58A240, 0x7CC058].map { Map3DLook.colour(Map3DColor.rgb($0)) }
}

extension Map3DModelPack.Model {
    /// `mesh` in a model's space (+x the front, +y the left, +z up), three
    /// vertices to a triangle, each with the triangle's own normal. With
    /// `keepsCurves` (decision 2268: a train put together of studio cars), a
    /// triangle whose corners face different ways keeps their normals.
    static func flat(named name: String, from mesh: Map3DMesh, keepsCurves: Bool = false) -> Map3DModelPack.Model {
        var vertices: [Map3DVertex] = []
        vertices.reserveCapacity(mesh.indices.count)
        for start in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
            let points = corners.map { Map3DPoint($0.x, -$0.z, $0.y) }
            guard let normal = (points[1] - points[0]).cross(points[2] - points[0]).normalized else { continue }
            var normals = [normal, normal, normal]
            if keepsCurves {
                let own = corners.map { Map3DPoint($0.nx, -$0.nz, $0.ny) }
                if own[0] != own[1] || own[0] != own[2] { normals = own }
            }
            for ((corner, point), normal) in zip(zip(corners, points), normals) {
                // Decision 615: a train material (a cabin's marked glass) keeps
                // its layer; everything else is plain or glowing as before.
                let layer = corner.isTrainMaterial ? corner.layer : corner.glows ? Map3DVertex.glowing : Map3DVertex.plain
                vertices.append(Map3DVertex(point, normal: normal, color: corner.color, u: corner.isTrainMaterial ? corner.u : 0, layer: layer))
            }
        }
        var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
        for v in vertices {
            low = Map3DPoint(min(low.x, v.x), min(low.y, v.y), min(low.z, v.z))
            high = Map3DPoint(max(high.x, v.x), max(high.y, v.y), max(high.z, v.z))
        }
        return Map3DModelPack.Model(name: name, vertices: vertices, minimum: low, maximum: high)
    }
}

extension Map3DInstance {
    /// A prop of model `index` standing on `foot`, its front along
    /// `forward` (its left, where a lamp's arm reaches, then toward the
    /// road), `scale` times its size, `tint` showing where its colour's
    /// alpha is 0.
    static func prop(_ index: Int, at foot: Map3DPoint, forward: Map3DPoint, scale: Float, tint: UInt32) -> Map3DInstance {
        let along = Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let left = Map3DPoint(along.z, 0, -along.x)
        let up = along.cross(left)
        let x = along * scale, y = left * scale, z = up * scale
        func channel(_ shift: UInt32) -> Float { Float((tint >> shift) & 0xFF) / 255 }
        return Map3DInstance(model: index, transform: [x.x, x.y, x.z, 0, y.x, y.y, y.z, 0, z.x, z.y, z.z, 0, foot.x, foot.y, foot.z, 1],
                             stripe: (channel(0), channel(8), channel(16)))
    }
}
