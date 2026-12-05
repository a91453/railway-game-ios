import Foundation
import GameCore

extension Map3DPalette {
    /// Decision 1181: cherry blossom, ginkgo golden foliage and duck plumage
    /// tints for ``Map3DRailCTrees`` and ``Map3DWaterDuck``.
    public static let sakuraBlossoms: [UInt32] = [Map3DColor.rgb(0xE8B4BF), Map3DColor.rgb(0xF0C2CC), Map3DColor.rgb(0xE2AAB7)]
    public static let ichoGolds: [UInt32] = [Map3DColor.rgb(0xDFC463), Map3DColor.rgb(0xD4B34C), Map3DColor.rgb(0xE6CF77)]
    public static let duckPlumage: [UInt32] = [Map3DColor.rgb(0x8C7862), Map3DColor.rgb(0x786A54), Map3DColor.rgb(0x9E8D76)]
}

/// Decision 1181 (TRAIN-SIM-TREES-PACK): the author's six low-poly tree
/// species (`sakura`, `icho`, `keyaki`, `kusu`, `cedar`, `pine`) and two
/// shrubs (`shrub`, `shrub_bank`), near (20–90 triangles) and 4–6-face far
/// cross-card LODs (`-far`), converted from vertex-colour `COLOR_0` GLBs via
/// `tools/train-models/glb_to_swift.py`.
///
/// The foliage uses four luminance bands mapped to alpha-0/tint-blended
/// ``Map3DPalette`` slots so every crown keeps both baked depth shading and
/// per-instance species tints (``sakuraBlossoms``, ``ichoGolds``,
/// ``Map3DProp/greens``, ``Map3DScene/Builder/broadleafGreens``,
/// ``Map3DSceneryProp/coniferGreens``, ``Map3DSceneryProp/bushGreens``) as
/// well as winter snow frosting (``Map3DSnowTrees``). The trunks use opaque
/// ``Map3DPalette/trackInsulator`` and ``Map3DPalette/trunk``.
public enum Map3DRailCTrees {
    /// Each near species and its matching far cross-card LOD.
    public enum Unit: String, CaseIterable, Sendable {
        case sakura = "prop-tree-sakura"
        case sakuraFar = "prop-tree-sakura-far"
        case icho = "prop-tree-icho"
        case ichoFar = "prop-tree-icho-far"
        case keyaki = "prop-tree-keyaki"
        case keyakiFar = "prop-tree-keyaki-far"
        case kusu = "prop-tree-kusu"
        case kusuFar = "prop-tree-kusu-far"
        case cedar = "prop-tree-cedar"
        case cedarFar = "prop-tree-cedar-far"
        case pine = "prop-tree-pine"
        case pineFar = "prop-tree-pine-far"
        case shrub = "prop-shrub"
        case shrubFar = "prop-shrub-far"
        case shrubBank = "prop-shrub-bank"
        case shrubBankFar = "prop-shrub-bank-far"

        /// Key in ``encoded`` (the source GLB stem).
        var meshKey: String {
            switch self {
            case .sakura: "tree_sakura"
            case .sakuraFar: "tree_sakura_far"
            case .icho: "tree_icho"
            case .ichoFar: "tree_icho_far"
            case .keyaki: "tree_keyaki"
            case .keyakiFar: "tree_keyaki_far"
            case .kusu: "tree_kusu"
            case .kusuFar: "tree_kusu_far"
            case .cedar: "tree_cedar"
            case .cedarFar: "tree_cedar_lo"
            case .pine: "tree_pine"
            case .pineFar: "tree_pine_far"
            case .shrub: "tree_shrub"
            case .shrubFar: "tree_shrub_far"
            case .shrubBank: "tree_shrub_bank"
            case .shrubBankFar: "tree_shrub_bank_lo"
            }
        }

        /// The matching far cross-card LOD for a near unit; `nil` for far cards.
        public var far: Unit? {
            switch self {
            case .sakura: .sakuraFar
            case .icho: .ichoFar
            case .keyaki: .keyakiFar
            case .kusu: .kusuFar
            case .cedar: .cedarFar
            case .pine: .pineFar
            case .shrub: .shrubFar
            case .shrubBank: .shrubBankFar
            case .sakuraFar, .ichoFar, .keyakiFar, .kusuFar, .cedarFar, .pineFar, .shrubFar, .shrubBankFar: nil
            }
        }

        public var isFar: Bool { far == nil }
        public var isShrub: Bool { self == .shrub || self == .shrubFar || self == .shrubBank || self == .shrubBankFar }
        public var isConifer: Bool { self == .cedar || self == .cedarFar || self == .pine || self == .pineFar }

        /// Normalizing multiplier so street canopies match `prop-tree` (6.6 m nominal).
        public var streetScaleFactor: Float {
            switch self {
            case .sakura, .sakuraFar: 0.85
            case .icho, .ichoFar: 0.68
            case .keyaki, .keyakiFar: 0.62
            case .kusu, .kusuFar: 0.72
            case .cedar, .cedarFar: 0.82
            case .pine, .pineFar: 0.76
            case .shrub, .shrubFar, .shrubBank, .shrubBankFar: 0.95
            }
        }
    }

    public static let treeUnits: [Unit] = Unit.allCases.filter { !$0.isShrub }
    public static let shrubUnits: [Unit] = Unit.allCases.filter(\.isShrub)
    public static let coniferUnits: [Unit] = [.cedar, .cedarFar, .pine, .pineFar]

    /// Six-slot palette in `Map3DRailCTreesMesh.swift` order:
    /// leafShade2, leafShade1, leafBase, leafHighlight, barkShadow, barkLit.
    static let meshPalette: [UInt32] = [
        (Map3DPalette.dark & 0x00FF_FFFF) | 0x3800_0000,
        (Map3DPalette.dark & 0x00FF_FFFF) | 0x1C00_0000,
        Map3DPalette.sidewalk & 0x00FF_FFFF,
        (Map3DPalette.sidewalk & 0x00FF_FFFF) | 0x1800_0000,
        Map3DPalette.trackInsulator,
        Map3DPalette.trunk,
    ]

    public static let sakuraTints: [UInt32] = Map3DPalette.sakuraBlossoms.map { Map3DLook.colour($0) }
    public static let ichoTints: [UInt32] = Map3DPalette.ichoGolds.map { Map3DLook.colour($0) }

    /// Every un-frosted leaf tint a near or far species tree may carry.
    public static var allSummerTints: [UInt32] {
        sakuraTints + ichoTints + Map3DProp.greens + Map3DScene.Builder.broadleafGreens
            + Map3DSceneryProp.coniferGreens + Map3DSceneryProp.bushGreens
    }

    /// Distance beyond which near trees / shrubs swap to their 4–6-face far LODs.
    public static let treeFarDistance: Float = 380
    public static let shrubFarDistance: Float = 200

    /// Every model in `Unit.allCases` order, registered in ``Map3DModelPack``.
    static var drawn: [Map3DModelPack.Model] {
        Unit.allCases.map { model($0) }
    }

    public static func model(_ unit: Unit) -> Map3DModelPack.Model {
        guard let text = encoded[unit.meshKey],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: unit.rawValue, palette: meshPalette)
        else { preconditionFailure("Map3DRailCTrees: missing encoded mesh for \(unit)") }
        return decoded
    }

    /// Instance colour for `unit`, drawn from its species tints.
    public static func tint(for unit: Unit, random: Float, woodland: Bool) -> UInt32 {
        let pool: [UInt32]
        switch unit {
        case .sakura, .sakuraFar: pool = sakuraTints
        case .icho, .ichoFar: pool = ichoTints
        case .cedar, .cedarFar, .pine, .pineFar: pool = Map3DSceneryProp.coniferGreens
        case .shrub, .shrubFar, .shrubBank, .shrubBankFar: pool = Map3DSceneryProp.bushGreens
        case .keyaki, .keyakiFar, .kusu, .kusuFar:
            pool = woodland ? Map3DScene.Builder.broadleafGreens : Map3DProp.greens
        }
        return pool[min(Int(max(random, 0) * Float(pool.count)), pool.count - 1)]
    }

    /// Picks a street tree unit (or `nil` to use standard ``Map3DProp/tree``)
    /// appropriate for `region` while preserving minimum Taiwan ``prop-tree`` coverage.
    static func streetSpecies(region: Map3DStreetRegion, random: Float) -> Unit? {
        switch region {
        case .japan:
            if random < 0.30 { return .keyaki }
            if random < 0.52 { return .sakura }
            if random < 0.70 { return .icho }
            if random < 0.85 { return .kusu }
            if random < 0.95 { return .pine }
            return nil
        case .taiwan:
            if random < 0.50 { return nil }
            if random < 0.76 { return .kusu }
            if random < 0.92 { return .keyaki }
            return .sakura
        case .hongKong:
            if random < 0.50 { return nil }
            if random < 0.82 { return .kusu }
            return .keyaki
        case .finland:
            if random < 0.45 { return nil }
            if random < 0.70 { return .keyaki }
            if random < 0.85 { return .pine }
            return .cedar
        }
    }

    /// Picks a broadleaf woodland tree unit (or `nil` for standard ``Map3DProp/tree``).
    static func forestBroadleafSpecies(region: Map3DStreetRegion, snow: Bool, random: Float) -> Unit? {
        if snow {
            return random < 0.65 ? nil : .keyaki
        }
        switch region {
        case .japan:
            if random < 0.30 { return .keyaki }
            if random < 0.55 { return .kusu }
            if random < 0.65 { return .sakura }
            if random < 0.73 { return .icho }
            return nil
        case .taiwan, .hongKong:
            if random < 0.56 { return nil }
            if random < 0.82 { return .kusu }
            return .keyaki
        case .finland:
            return random < 0.60 ? nil : .keyaki
        }
    }

    /// Picks a residential courtyard / backyard tree (or `nil` for standard ``Map3DProp/tree``).
    static func yardSpecies(region: Map3DStreetRegion, snow: Bool, random: Float) -> Unit? {
        if snow {
            if random < 0.50 { return nil }
            return random < 0.75 ? .pine : .cedar
        }
        switch region {
        case .japan:
            if random < 0.35 { return .sakura }
            if random < 0.60 { return .icho }
            if random < 0.85 { return .keyaki }
            return .kusu
        case .taiwan, .hongKong:
            if random < 0.40 { return nil }
            if random < 0.70 { return .kusu }
            if random < 0.85 { return .sakura }
            return .keyaki
        case .finland:
            if random < 0.50 { return nil }
            return random < 0.75 ? .keyaki : .pine
        }
    }
}
