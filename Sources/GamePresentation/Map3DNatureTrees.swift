import Foundation
import GameCore
import Map3DMeshData

/// Decision 1204 (NATURE-TREES-SHRUBS-GLB): studio closed low-poly species
/// trees (sakura, ginkgo/icho, broadleaf zelkova, spruce, cypress, palm) and
/// shrubs (round, linear bank hedge, flowering bush), each with a matched
/// closed solid `-far` LOD whose height and horizontal envelope match the near
/// mesh within 5% (eliminating the `#3186` cardboard cross-card LODs and
/// distance height-popping).
///
/// Every model is 1:1 metre scale, closed manifold (`0` open/non-manifold
/// edges, `0` coplanar faces), rooted at `(0, 0, 0)` with flat downward base at
/// `z = 0` and no soil disc or pot, and coloured exclusively with existing
/// ``Map3DPalette`` slots (`0` custom colours).
///
/// Decision 1393: the studio's old Taiwanese banyan (`prop-tree-banyan`,
/// near and `-far`), appended after the 18 so none of their pack indices or
/// palette slots moves; its bark is ``Map3DPalette/ballast``, the 16th slot.
public enum Map3DNatureTrees {
    /// All 20 studio vegetation models (7 trees + 3 shrubs, near and `-far`)
    /// in ``Map3DModelPack/standard`` registration order.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cherry blossom tree (6.39 × 5.82 × 7.00 m, 250 triangles).
        case sakura = "prop-tree-sakura"
        /// Cherry blossom far LOD (106 triangles).
        case sakuraFar = "prop-tree-sakura-far"
        /// Ginkgo tree (4.72 × 4.62 × 8.00 m, 178 triangles).
        case icho = "prop-tree-icho"
        /// Ginkgo far LOD (72 triangles).
        case ichoFar = "prop-tree-icho-far"
        /// Broadleaf / zelkova tree (5.42 × 4.80 × 7.60 m, 214 triangles).
        case broadleaf = "prop-tree-broadleaf"
        /// Broadleaf far LOD (90 triangles).
        case broadleafFar = "prop-tree-broadleaf-far"
        /// Layered spruce conifer (4.40 × 4.40 × 8.80 m, 228 triangles).
        case spruce = "prop-tree-spruce"
        /// Spruce far LOD (100 triangles).
        case spruceFar = "prop-tree-spruce-far"
        /// Slender cypress conifer (2.80 × 2.80 × 9.30 m, 192 triangles).
        case cypress = "prop-tree-cypress"
        /// Cypress far LOD (88 triangles).
        case cypressFar = "prop-tree-cypress-far"
        /// Tropical palm tree (4.97 × 5.17 × 8.32 m, 244 triangles).
        case palm = "prop-tree-palm"
        /// Palm far LOD (106 triangles).
        case palmFar = "prop-tree-palm-far"
        /// Rounded mound shrub (2.17 × 2.04 × 1.20 m, 96 triangles).
        case shrubRound = "prop-shrub-round"
        /// Rounded mound shrub far LOD (42 triangles).
        case shrubRoundFar = "prop-shrub-round-far"
        /// Linear trimmed bank hedge (2.50 × 1.48 × 1.12 m, 80 triangles).
        case shrubBank = "prop-shrub-bank"
        /// Linear trimmed bank hedge far LOD (32 triangles).
        case shrubBankFar = "prop-shrub-bank-far"
        /// Flowering garden shrub (2.15 × 2.10 × 1.25 m, 98 triangles).
        case shrubFlower = "prop-shrub-flower"
        /// Flowering garden shrub far LOD (44 triangles).
        case shrubFlowerFar = "prop-shrub-flower-far"
        /// Decision 1393: old Taiwanese banyan with five free-standing prop
        /// roots round a buttressed trunk (7.74 × 7.38 × 7.22 m, 614 triangles).
        case banyan = "prop-tree-banyan"
        /// Banyan far LOD (260 triangles, same envelope).
        case banyanFar = "prop-tree-banyan-far"

        /// The model's name in ``Map3DModelPack``.
        public var modelName: String { rawValue }

        /// Matching closed `-far` LOD for a near unit; `nil` for far units.
        public var far: Unit? {
            switch self {
            case .sakura: .sakuraFar
            case .icho: .ichoFar
            case .broadleaf: .broadleafFar
            case .spruce: .spruceFar
            case .cypress: .cypressFar
            case .palm: .palmFar
            case .shrubRound: .shrubRoundFar
            case .shrubBank: .shrubBankFar
            case .shrubFlower: .shrubFlowerFar
            case .banyan: .banyanFar
            case .sakuraFar, .ichoFar, .broadleafFar, .spruceFar, .cypressFar, .palmFar,
                 .shrubRoundFar, .shrubBankFar, .shrubFlowerFar, .banyanFar:
                nil
            }
        }

        public var isFar: Bool { far == nil }

        public var isShrub: Bool {
            switch self {
            case .shrubRound, .shrubRoundFar, .shrubBank, .shrubBankFar, .shrubFlower, .shrubFlowerFar: true
            default: false
            }
        }

        public var isConifer: Bool {
            switch self {
            case .spruce, .spruceFar, .cypress, .cypressFar: true
            default: false
            }
        }
    }

    public static let treeUnits: [Unit] = Unit.allCases.filter { !$0.isShrub }
    public static let shrubUnits: [Unit] = Unit.allCases.filter(\.isShrub)
    public static let nearTreeUnits: [Unit] = treeUnits.filter { !$0.isFar }
    public static let nearShrubUnits: [Unit] = shrubUnits.filter { !$0.isFar }

    /// Palette colours in `Map3DNatureTreesMesh.swift` material order (16
    /// existing ``Map3DPalette`` slots, zero custom colours):
    /// `cityRoofs3`, `containers2`, `trackLawn`, `embankment`, `patinaGreen`,
    /// `trunk`, `timberSiding`, `houseWalls1`, `houseWalls2`,
    /// `taipeiTempleColumnRose`, `taipeiTempleSoffitWarm`, `hallWalls4`,
    /// `taipeiTempleRidgeGold`, `slatGold`, `taipeiTempleColumnDeep`, and
    /// (decision 1393, `Map3DBanyanTreeMesh.swift`'s 16th material, the
    /// banyan's trunk, buttresses, prop roots and limbs) `ballast`. The
    /// banyan's leaves reuse slots 0–3; the first 15 slots are unchanged.
    static let meshPalette: [UInt32] = [
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.containers[2],
        Map3DPalette.trackLawn,
        Map3DPalette.embankment,
        Map3DPalette.patinaGreen,
        Map3DPalette.trunk,
        Map3DPalette.timberSiding,
        Map3DPalette.houseWalls[1].color,
        Map3DPalette.houseWalls[2].color,
        Map3DPalette.taipeiTempleColumnRose,
        Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.hallWalls[4],
        Map3DPalette.taipeiTempleRidgeGold,
        Map3DPalette.slatGold,
        Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.ballast,
    ]

    /// Neutral instance tint (all vertices are opaque ``Map3DPalette`` colours
    /// and do not blend with the instance stripe colour).
    static let neutralTint: UInt32 = Map3DPalette.containers[2]

    /// Chunk distance (metres) beyond which near trees swap to closed `-far` LODs.
    public static let treeFarDistance: Float = 380

    /// Chunk distance (metres) beyond which near shrubs swap to closed `-far` LODs.
    public static let shrubFarDistance: Float = 200

    /// Decodes `unit`'s mesh in its ``Map3DPalette`` colours (`+x` east,
    /// `+y` north, `+z` up, trunk/shrub base flat at `z = 0`).
    public static func model(_ unit: Unit) -> Map3DModelPack.Model {
        guard let text = encoded[unit.modelName],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: unit.modelName, palette: meshPalette)
        else { preconditionFailure("Map3DNatureTrees: missing encoded mesh for \(unit.modelName)") }
        return decoded
    }

    /// All 20 studio vegetation models, added to ``Map3DModelPack/standard``
    /// before the route buses.
    static var drawn: [Map3DModelPack.Model] { Unit.allCases.map(model) }

    /// Unit horizontal forward direction for a normalized turn value in `0..<1`.
    static func forward(turn: Float) -> Map3DPoint {
        let angle = turn * 2 * Float.pi
        return Map3DPoint(cosf(angle), 0, sinf(angle))
    }

    /// Picks a street tree species for `region` (or `nil` to keep standard
    /// ``Map3DProp/tree``). Snow maps (`snow == true`) always return `nil` so
    /// ``Map3DSnowTrees`` keeps every northern street tree frosted under snow.
    static func streetSpecies(region: Map3DStreetRegion, snow: Bool, random: Float) -> Unit? {
        guard !snow else { return nil }
        switch region {
        case .japan:
            if random < 0.26 { return .broadleaf }
            if random < 0.48 { return .sakura }
            if random < 0.66 { return .icho }
            if random < 0.78 { return .cypress }
            if random < 0.85 { return .palm }
            if random < 0.92 { return .spruce }
            return nil
        case .taiwan:
            // Preserve ~48% classic `prop-tree` coverage on Taiwan streets.
            if random < 0.48 { return nil }
            if random < 0.70 { return .broadleaf }
            if random < 0.82 { return .palm }
            if random < 0.90 { return .sakura }
            if random < 0.96 { return .cypress }
            return .icho
        case .hongKong:
            if random < 0.45 { return nil }
            if random < 0.72 { return .broadleaf }
            if random < 0.92 { return .palm }
            return .cypress
        case .finland:
            if random < 0.45 { return nil }
            if random < 0.75 { return .spruce }
            if random < 0.90 { return .broadleaf }
            return .cypress
        }
    }

    /// Picks a studio conifer species for mountain woodland (`random` in 0..<1),
    /// or `nil` to keep classic ``Map3DSceneryProp/conifers``.
    static func forestConiferSpecies(snow: Bool, random: Float) -> Unit? {
        guard !snow else { return nil }
        guard random >= 0.65 else { return nil }
        return random < 0.84 ? .spruce : .cypress
    }

    /// Picks a broadleaf woodland tree species for `region`, or `nil` to keep
    /// standard ``Map3DProp/tree`` (maintaining > 50% `prop-tree` share in
    /// Taiwan lowland land-cover forests).
    static func forestBroadleafSpecies(region: Map3DStreetRegion, snow: Bool, random: Float) -> Unit? {
        guard !snow else { return nil }
        switch region {
        case .japan:
            if random < 0.30 { return .broadleaf }
            if random < 0.48 { return .cypress }
            if random < 0.60 { return .sakura }
            if random < 0.70 { return .icho }
            if random < 0.76 { return .spruce }
            return nil
        case .taiwan:
            if random < 0.56 { return nil }
            if random < 0.82 { return .broadleaf }
            if random < 0.90 { return .palm }
            if random < 0.95 { return .cypress }
            return .sakura
        case .hongKong:
            if random < 0.50 { return nil }
            if random < 0.82 { return .broadleaf }
            if random < 0.94 { return .palm }
            return .cypress
        case .finland:
            if random < 0.55 { return nil }
            if random < 0.85 { return .spruce }
            return .broadleaf
        }
    }

    /// Picks a residential courtyard tree species for `region`, or `nil` to
    /// keep standard ``Map3DProp/tree``.
    static func yardSpecies(region: Map3DStreetRegion, snow: Bool, random: Float) -> Unit? {
        guard !snow else { return nil }
        switch region {
        case .japan:
            if random < 0.35 { return .sakura }
            if random < 0.55 { return .icho }
            if random < 0.80 { return .broadleaf }
            if random < 0.90 { return .cypress }
            if random < 0.95 { return .palm }
            return nil
        case .taiwan:
            if random < 0.35 { return nil }
            if random < 0.60 { return .broadleaf }
            if random < 0.78 { return .palm }
            if random < 0.90 { return .sakura }
            return .cypress
        case .hongKong:
            if random < 0.35 { return nil }
            if random < 0.65 { return .broadleaf }
            if random < 0.90 { return .palm }
            return .cypress
        case .finland:
            if random < 0.45 { return nil }
            if random < 0.80 { return .spruce }
            return .broadleaf
        }
    }

    /// Picks a studio shrub variant for station plazas (`bank == false`) or
    /// trackside grass embankments (`bank == true`), or `nil` to keep classic
    /// ``Map3DSceneryProp/bushClumps``.
    static func shrubSpecies(bank: Bool, snow: Bool, random: Float) -> Unit? {
        guard !snow else { return nil }
        if bank {
            if random < 0.40 { return nil }
            if random < 0.73 { return .shrubBank }
            if random < 0.91 { return .shrubRound }
            return .shrubFlower
        } else {
            if random < 0.35 { return nil }
            if random < 0.64 { return .shrubFlower }
            if random < 0.87 { return .shrubRound }
            return .shrubBank
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 1204: studio vegetation models in ``Map3DModelCatalog/standard``.
    static let natureTreeModels: [Map3DNatureTrees.Unit: Int] = Dictionary(uniqueKeysWithValues: Map3DNatureTrees.Unit.allCases.compactMap { unit in
        Map3DModelCatalog.standard.index(of: unit.modelName).map { (unit, $0) }
    })

    /// Ground height under a plant base at `(x, z)` that settles into sloped
    /// 64 m terrain cells by sampling `drawnGround` across `±radius` so the
    /// downhill edge of a trunk or shrub base never floats, clamped to at most
    /// `maxTuck` metres below the centre ground height.
    mutating func naturePlantFootY(x: Float, z: Float, radius: Float, maxTuck: Float) -> Float {
        let centre = drawnGround(x: x, z: z)
        guard radius > 0, maxTuck > 0 else { return centre }
        let low = min(
            centre,
            drawnGround(x: x - radius, z: z),
            drawnGround(x: x + radius, z: z),
            drawnGround(x: x, z: z - radius),
            drawnGround(x: x, z: z + radius)
        )
        return max(low, centre - maxTuck)
    }
}

extension Map3DNatureTrees {
    /// The 18 models of decision 1204 and the banyan of decision 1393
    /// (its own generated file, so the 18's file is not rewritten).
    static var encoded: [String: String] {
        Map3DMeshData.Map3DNatureTreesMesh.encoded.merging(Map3DMeshData.Map3DBanyanTreeMesh.encoded) { first, _ in first }
    }
}

// MARK: - Young, grown and old (decision 2000)

extension Map3DNatureTrees {
    /// Decision 2000: one size of a planting: how many of its plants, and
    /// how large they stand against the model.
    struct SizeClass: Equatable, Sendable {
        let share: Float
        let scale: ClosedRange<Float>
    }

    /// Young, grown and old trees. The sizes keep apart (nothing between
    /// 0.62 and 0.85, or 1.05 and 1.25), so a street shows three heights
    /// where one even run of sizes read as one. The shares are those of
    /// hebe13579/slop-taipei (MIT, Copyright (c) 2026 Mr.doob, from
    /// mrdoob/slop-newyork); the sizes are ours, its old trees being 1.75.
    static let treeSizes = [
        SizeClass(share: 0.12, scale: 0.50...0.62),
        SizeClass(share: 0.63, scale: 0.85...1.05),
        SizeClass(share: 0.25, scale: 1.25...1.42),
    ]

    /// Low, middling and full shrubs, likewise.
    static let shrubSizes = [
        SizeClass(share: 0.25, scale: 0.50...0.65),
        SizeClass(share: 0.55, scale: 0.80...1.05),
        SizeClass(share: 0.20, scale: 1.25...1.50),
    ]

    /// Whether a map's plants stand in three sizes: Taiwan's.
    static func sizesTrees(_ look: Map3DRegionLook) -> Bool { look.streets == .taiwan && !look.snow }

    /// The scale at `share` (0 up to 1) of `sizes`: which size it falls in,
    /// and how far along that size's range. One number, already seeded where
    /// the plant stands, so the plant is the same whenever it is built.
    static func scale(_ share: Float, of sizes: [SizeClass]) -> Float {
        var rest = min(max(share, 0), 1)
        for size in sizes {
            if rest < size.share { return size.scale.lowerBound + (size.scale.upperBound - size.scale.lowerBound) * (rest / size.share) }
            rest -= size.share
        }
        return sizes.last?.scale.upperBound ?? 1
    }

    /// A tree's scale by its number `share`: of the three sizes, `times`
    /// larger for a wood's, when `sized`; else `otherwise`.
    static func treeScale(_ share: Float, sized: Bool, times: Float = 1, else otherwise: Float) -> Float {
        sized ? scale(share, of: treeSizes) * times : otherwise
    }

    /// A shrub's scale, likewise.
    static func shrubScale(_ share: Float, sized: Bool, else otherwise: Float) -> Float {
        sized ? scale(share, of: shrubSizes) : otherwise
    }
}
