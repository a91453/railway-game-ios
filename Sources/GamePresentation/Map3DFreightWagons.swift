import Foundation
import GameCore
import Map3DMeshData

/// Decision 837: what a freight line's train carries, as the 3D map draws
/// it (FREIGHT_DEEPENING F1): nothing (the bare flat wagons), goods (decision
/// 539's containers) or building materials (stone in half-height open-top
/// containers).
public enum Map3DFreightLoad: String, CaseIterable, Sendable {
    case empty
    case goods
    case materials
    /// Decision 1033: building materials loaded mostly at cement silo
    /// yards (``Map3DFreightYard/isCement(_:)``).
    case cement

    /// The load of a train carrying `cargo`: the kind it carries most tons
    /// of (goods on a tie), nothing when it carries none; building
    /// materials as cement when more of their tons came from silo yards
    /// than from stone yards.
    public static func of(_ cargo: TrainCargo?) -> Map3DFreightLoad {
        guard let cargo, cargo.tons > 0 else { return .empty }
        var goods: Int64 = 0, stone: Int64 = 0, cement: Int64 = 0
        for group in cargo.groups {
            switch group.kind {
            case .goods: goods += group.tons
            case .materials:
                if Map3DFreightYard.isCement(group.origin) { cement += group.tons } else { stone += group.tons }
            }
        }
        guard stone + cement > goods else { return .goods }
        return cement > stone ? .cement : .materials
    }

    /// The load of each train with cargo in `world` (none without freight).
    public static func loads(in world: GameWorld) -> [TrainID: Map3DFreightLoad] {
        var loads: [TrainID: Map3DFreightLoad] = [:]
        for cargo in world.freight?.loads ?? [] { loads[cargo.train] = of(cargo) }
        return loads
    }

    /// The train set a freight train carrying this is drawn as.
    public var setKey: String {
        switch self {
        case .empty: Map3DFreightWagons.emptyKey
        case .goods: Map3DTrainSet.freightKey
        case .materials: Map3DFreightWagons.bulkKey
        case .cement: Map3DFreightWagons.cementKey
        }
    }
}

/// Decision 837: the freight wagons beside decision 539's container wagons
/// (``Map3DContainerWagon``): the same skeletal flat wagon bare, and the
/// same wagon carrying two 20 ft half-height open-top containers heaped with
/// stone, the box used for heavy bulk such as stone and ore (ISO 668's 1CC
/// half height, 6.058 × 2.438 × 1.295 m), now drawn only in the freight
/// yards (``Map3DFreightYard``) and if the hopper's mesh does not decode.
/// A stone train's wagons are Taiwan Railway's hopper wagons (石斗車,
/// FREIGHT_DEEPENING §2.5), the local studio's model
/// (``Map3DFreightHopper``). No logos or lettering.
///
/// Metres, +X the front, +Y left, +Z up, the rail at 0 (``Map3DModelPack``);
/// the builder works in x front, y up, z right and turns once at the end.
public enum Map3DFreightWagons {
    /// The sets' keys: a freight train running empty and one carrying
    /// building materials (``Map3DFreightLoad/setKey``).
    public static let emptyKey = "FREIGHTEMPTY"
    public static let bulkKey = "FREIGHTBULK"
    /// Decision 1033: one carrying cement (``Map3DCementWagon``).
    public static let cementKey = "FREIGHTCEMENT"
    /// Mixed scenic freight: tank car, boxcar and timber gondola (``Map3DScenicFreightWagons``).
    public static let mixedKey = "FREIGHTMIXED"

    public enum Wagon: String, CaseIterable, Sendable {
        /// The bare flat wagon.
        case empty
        /// The bare flat wagon with the red tail marker lamp.
        case emptyTail
        /// The hopper wagon of stone, its discharge doors black.
        case stone
        /// The same, its discharge doors rust red (the 35B1000s).
        case stoneGreen
        /// The last wagon: the black hopper with the tail marker lamp.
        case stoneTail

        var isTail: Bool { self == .emptyTail || self == .stoneTail }
    }

    /// A half-height container's height, and how far under its rim the
    /// stone's sides start and over it its ridge stands.
    static let halfHeight: Float = 1.295
    static let stoneEdge: Float = 0.35
    static let stoneRidge: Float = 0.30
    /// The stone: the ballast's grey.
    static let stone = Map3DPalette.ballast

    public static func model(_ wagon: Wagon, far: Bool = false) -> Map3DModelPack.Model {
        let name = "freight-wagon-\(wagon.rawValue)" + (far ? "-far" : "")
        if let hopper = Map3DFreightHopper.model(wagon, far: far) {
            return Map3DModelPack.Model(name: name, vertices: hopper.vertices, minimum: hopper.minimum, maximum: hopper.maximum)
        }
        var b = StationKitBuilder()
        b.containerWagon(far: far)
        if far {
            // The hand brake wheel on the front end, which the container
            // wagon's far version leaves out (its containers stand higher).
            // On the bare wagon it is the highest part, so without it the
            // far wagon stood 0.09 m under the near one's box (decision 432).
            b.civicTube(Map3DPoint(6.92, 1.02, 0.85), Map3DPoint(6.96, 1.02, 0.85), radius: 0.20,
                        color: Map3DContainerWagon.metal, sides: 6)
        }
        switch wagon {
        case .empty, .emptyTail: break
        case .stone, .stoneGreen, .stoneTail:
            let colour = wagon == .stone ? Map3DContainerWagon.rust : wagon == .stoneGreen ? Map3DContainerWagon.green : Map3DContainerWagon.ochre
            for x: Float in [3.067, -3.067] { b.openTop(x: x, length: 6.058, colour: colour, far: far) }
        }
        if wagon.isTail {
            // The tail marker lamp, on the back end sill's left, as the
            // container wagon's.
            let half = Map3DContainerWagon.halfLength
            b.box(-half + 0.36, 1.20, -1.05, 0.06, 0.20, 0.20, Map3DContainerWagon.metal)
            let lens = b.mesh.vertices.count
            b.box(-half + 0.32, 1.22, -1.05, 0.02, 0.16, 0.16, Map3DPalette.lantern)
            b.mesh.makeGlowing(from: lens)
        }
        return .flat(named: name, from: b.mesh)
    }

    /// Decision 837: the registered sets (decision 782), each the R200 of
    /// decision 539's set (``Map3DTrainSet/headOf``) and its wagons.
    static let registration = Map3DTrainRegistration(
        id: "freightWagons",
        sets: [Map3DTrainSet.freightEmpty(), .freightEmpty(far: true), .freightBulk(), .freightBulk(far: true),
               .freightCement(), .freightCement(far: true), .freightMixed(), .freightMixed(far: true)],
        showcase: [
            .init(emptyKey, "Empty freight, R200 diesel", "空車貨物列車（R200 柴電機車）", .taiwanRailway, cars: 8, most: 12),
            .init(bulkKey, "Stone freight, R200 diesel", "砂石列車（R200 柴電機車）", .taiwanRailway, cars: 8, most: 12),
            .init(cementKey, "Cement freight, R200 diesel", "水泥列車（R200 柴電機車）", .taiwanRailway, cars: 8, most: 12),
            .init(mixedKey, "Mixed freight, R200 diesel", "混合貨物列車（R200 柴電機車）", .taiwanRailway, cars: 8, most: 12),
        ],
        // Decision 1033: from the cement wagon's 11.6 m.
        triangles: 300...4_100, length: 11.5...14.3)
}

/// The local studio's hopper wagon of Taiwan Railway's stone trains
/// (石斗車, the 35B1000 and 35B1300 kinds), modelled in Blender from
/// photographs and checked against them over five rounds
/// (the private assets repository,
/// `game-art-previews/docs/art/freight-hopper-2026-11/revision-5`), one
/// palette colour a triangle, and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``): a black open hopper
/// 12 m over the couplers, its two heaps of stone standing 0.27 m over the
/// sides, the discharge chutes under it, a hand brake wheel on the front
/// end. It has no glass, so nothing on it lights at night but the last
/// wagon's tail lamp. No logos or lettering.
enum Map3DFreightHopper {
    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: the studio's material
    /// names body, frame, bogie, metal, stone, chute, handwheel, taillamp
    /// (decision 539's wagon colours, the ballast's grey for the stone).
    static let meshPalette: [UInt32] = [
        Map3DContainerWagon.frame, Map3DContainerWagon.frame, Map3DContainerWagon.bogie, Map3DContainerWagon.metal,
        Map3DFreightWagons.stone, Map3DContainerWagon.rust, Map3DPalette.tankWhite, Map3DPalette.lantern,
    ]

    /// The GLB each stone wagon is.
    static func file(_ wagon: Map3DFreightWagons.Wagon) -> String? {
        switch wagon {
        case .empty, .emptyTail: nil
        case .stone: "freight-hopper"
        case .stoneGreen: "freight-hopper-b"
        case .stoneTail: "freight-hopper-tail"
        }
    }

    /// `wagon`'s hopper, its front at +x, the tail lamp (on the last one)
    /// lit; `nil` for the empty wagons and if its mesh does not decode.
    /// No face is marked glass (``Map3DRedCommuter/decodedMesh(_:named:palette:glass:)``
    /// with no glass index; its colours are none of the glass shades).
    static func model(_ wagon: Map3DFreightWagons.Wagon, far: Bool) -> Map3DModelPack.Model? {
        guard let file = file(wagon) else { return nil }
        let name = file + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, smooth: true) else { return nil }
        return Map3DTrainSet.litLenses(mesh, front: false)
    }
}

extension Map3DTrainSet {
    /// Decision 837: a freight train running empty: the R200 and the bare
    /// flat wagons, the last one with the tail lamp.
    static func freightEmpty(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DFreightWagons.emptyKey
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, far: far ? nil : key + "Far",
                             headOf: far ? "R200CKFar" : "R200CK") {
            Cars(head: Map3DR200.leading(far: far), middle: Map3DFreightWagons.model(.empty, far: far),
                 tail: Map3DFreightWagons.model(.emptyTail, far: far), single: nil)
        }
    }

    /// Decision 837: a freight train carrying building materials: the R200
    /// and the hopper wagons of stone (``Map3DFreightHopper``), black and
    /// rust-doored in turn, the last one with the tail lamp.
    static func freightBulk(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DFreightWagons.bulkKey
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.middle, .centre], ownLengths: true, far: far ? nil : key + "Far",
                             headOf: far ? "R200CKFar" : "R200CK") {
            Cars(head: Map3DR200.leading(far: far), middle: Map3DFreightWagons.model(.stone, far: far),
                 tail: Map3DFreightWagons.model(.stoneTail, far: far), single: nil,
                 centre: Map3DFreightWagons.model(.stoneGreen, far: far))
        }
    }
}

extension StationKitBuilder {
    /// A half-height open-top container centred at `x` on the wagon's
    /// floor (or `deck`): its floor, four walls a wall's thickness thick,
    /// the corner posts, the top rail and, heaped over the rim, the stone.
    mutating func openTop(x centre: Float, length: Float, colour: UInt32, far: Bool, deck: Float = Map3DContainerWagon.deck) {
        let width: Float = 2.438, height = Map3DFreightWagons.halfHeight, wall: Float = 0.06
        let half = length / 2, post = Map3DColor.shaded(colour, 0.80), frame = Map3DContainerWagon.frame
        box(centre, deck, 0, length - 0.02, width - 0.04, 0.12, frame)
        for side: Float in [-1, 1] {
            box(centre, deck + 0.12, side * (width / 2 - wall / 2 - 0.02), length - 0.02, wall, height - 0.12, colour)
            box(centre + side * (half - wall / 2 - 0.01), deck + 0.12, 0, wall, width - 0.04 - 2 * wall, height - 0.12, colour)
            // The top rail along each side, standing a little proud.
            box(centre, deck + height - 0.10, side * (width / 2 - 0.02), length - 0.30, 0.06, 0.10, post)
        }
        for sx: Float in [-1, 1] {
            for side: Float in [-1, 1] {
                box(centre + sx * (half - 0.08), deck, side * (width / 2 - 0.08), 0.17, 0.17, height, post)
                box(centre + sx * (half - 0.09), deck, side * (width / 2 - 0.09), 0.19, 0.19, 0.12, frame)
            }
        }
        if !far {
            // The side ribs and the door end's locking bars.
            for side: Float in [-1, 1] {
                for x in stride(from: centre - half + 0.50, through: centre + half - 0.50, by: Float(0.56)) {
                    box(x, deck + 0.14, side * (width / 2 + 0.005), 0.10, 0.03, height - 0.30, post)
                }
            }
            for z: Float in [-0.6, 0.6] {
                beam(Map3DPoint(centre - half - 0.03, deck + 0.14, z), Map3DPoint(centre - half - 0.03, deck + height - 0.14, z), 0.04,
                     Map3DContainerWagon.metal)
            }
        }
        // The stone: a low heap from under the rim to a ridge along the
        // container, its two slopes and its two ends.
        let inner = width / 2 - wall - 0.03, ends = half - wall - 0.03
        let low = deck + height - Map3DFreightWagons.stoneEdge, top = deck + height + Map3DFreightWagons.stoneRidge
        let ridge = ends - 0.6
        let inside = Map3DPoint(centre, low, 0), stone = Map3DFreightWagons.stone
        for side: Float in [-1, 1] {
            face([Map3DPoint(centre - ends, low, side * inner), Map3DPoint(centre + ends, low, side * inner),
                  Map3DPoint(centre + ridge, top, 0), Map3DPoint(centre - ridge, top, 0)],
                 inside: inside, color: Map3DColor.shaded(stone, side < 0 ? 0.92 : 1))
            face([Map3DPoint(centre + side * ends, low, -inner), Map3DPoint(centre + side * ends, low, inner),
                  Map3DPoint(centre + side * ridge, top, 0)],
                 inside: inside, color: Map3DColor.shaded(stone, 0.85))
        }
    }
}

extension Map3DFreightHopper {
    static var encoded: [String: String] { Map3DMeshData.Map3DFreightHopperMesh.encoded }
}
