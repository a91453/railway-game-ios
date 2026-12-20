import Foundation
import Map3DMeshData

/// Decision 1664: studio Wave A2 night-market, park/plaza and freight/works
/// miniature assets (7 models, 9 GLBs including two closed `-far` LOD meshes,
/// decoded from ``Map3DMeshData/Map3DMarketParkWorksWaveA2Mesh`` at
/// `perMetre = 1000`, zero custom colours, zero emissive faces):
///
/// - `stall-canopy`: night-market striped canopy stall with timber counter,
///   brick kickplate, stainless worktop, menu board, warming pot and food boxes
///   (2.60 × 2.00 × 2.85 m, front +Y);
/// - `stall-umbrella`: wheeled night-market food cart under an 8-panel gold and
///   cream umbrella (2.50 × 2.50 × 2.60 m, front +Y);
/// - `park-shelter-pavilion`: community park shade pavilion with limestone gable
///   end walls, brick trim bands, slate roof, timber rafters and twin benches
///   (7.20 × 4.20 × 3.80 m);
/// - `plaza-fountain` (`+far`): two-bowl tiered stone plaza fountain with
///   12-sided (far: 8-sided) basin, inset water pools and central plume
///   (6.40 × 6.40 × 3.40 m, 0.000 m near/far envelope difference);
/// - `freight-cargo-crates`: three-pallet timber crate and tarped cargo stack
///   (5.40 × 2.00 × 1.65 m);
/// - `works-bulldozer`: tracked earthmoving bulldozer with front blade (+X),
///   push arms, hydraulic cylinders, glazed cab and rear ripper (4.60 × 2.70 × 2.80 m);
/// - `works-tower-crane` (`+far`): luffing-free lattice tower crane with grounded
///   ballast blocks, operator cab, counter-jib, 21 m main jib (+X) and hoisted load
///   (30.00 × 4.60 × 28.00 m, X −9.0…+21.0 m, 0.000 m near/far envelope difference).
///
/// Each stands on z 0 with its origin at the base centre (the tower crane's
/// origin sits at the mast base centre).
public enum Map3DMarketParkWorksWaveA2 {
    /// The seven Wave A2 asset families, keyed by near GLB file stem.
    public enum Unit: String, CaseIterable, Sendable {
        case stallCanopy = "stall-canopy"
        case stallUmbrella = "stall-umbrella"
        case parkShelterPavilion = "park-shelter-pavilion"
        case plazaFountain = "plaza-fountain"
        case freightCargoCrates = "freight-cargo-crates"
        case worksBulldozer = "works-bulldozer"
        case worksTowerCrane = "works-tower-crane"

        /// Whether a dedicated closed `-far` LOD mesh exists for this unit.
        public var hasFar: Bool {
            self == .plazaFountain || self == .worksTowerCrane
        }

        /// Encoded mesh key for the requested LOD (`nil` when `far` has no mesh).
        public func meshKey(far: Bool) -> String? {
            if far { return hasFar ? rawValue + Map3DMarketParkWorksWaveA2.farSuffix : nil }
            return rawValue
        }
    }

    public static let farSuffix = "-far"

    /// Units that ship both near and `-far` LOD meshes.
    public static let dualLODUnits: [Unit] = [.plazaFountain, .worksTowerCrane]

    /// Studio materials in exact `glb_to_swift.py --materials` order (17 slots,
    /// 100% existing ``Map3DPalette`` entries, zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete,                  // 0: concrete #CFCBC2
        Map3DPalette.limestoneWarm,             // 1: limestoneWarm #DDD2BE
        Map3DPalette.steel,                     // 2: steel #8A9099
        Map3DPalette.tankSteel,                 // 3: tankSteel #C8CDD2
        Map3DPalette.slateRoofTile,             // 4: slateRoofTile #4F5660
        Map3DPalette.tymetroDark,               // 5: frameDark #30363D
        Map3DPalette.paneSky,                   // 6: paneSky #7A93A6
        Map3DPalette.timber,                    // 7: timber #9A7657
        Map3DPalette.cityRoofs[2].color,        // 8: woodDark #5A4E4A
        Map3DPalette.canopy,                    // 9: canopy #2F6DB5
        Map3DPalette.cityRoofs[3].color,        // 10: roofGreen #3C8A5A
        Map3DPalette.terracottaTile,            // 11: terracottaTile #B56A4C
        Map3DPalette.heritageBrick,             // 12: heritageBrick #9E5846
        Map3DPalette.awningCream,               // 13: awningCream #F1EBE0
        Map3DPalette.slatGold,                  // 14: slatGold #A8904A
        Map3DPalette.taipeiTempleRidgeGold,     // 15: ridgeGold #E5C581
        Map3DPalette.water,                     // 16: water #86D3E3
    ]

    /// Decodes `unit` (near or `-far`), returning `nil` when `far` is requested
    /// for a single-LOD unit or if decoding fails.
    public static func model(_ unit: Unit, far: Bool = false, facingPlusX: Bool = false, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let key = unit.meshKey(far: far),
              let text = encoded[key],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? key, palette: meshPalette)
        else { return nil }
        return facingPlusX ? Map3DStreetFurnitureWaveA1.rotatedFrontToPlusX(decoded) : decoded
    }

    /// Cached models decoded once for repeated placement across kits and scenes.
    public static let stallCanopy = model(.stallCanopy)
    public static let stallUmbrella = model(.stallUmbrella)
    public static let parkShelterPavilion = model(.parkShelterPavilion)
    public static let plazaFountain = model(.plazaFountain)
    public static let plazaFountainFar = model(.plazaFountain, far: true)
    public static let freightCargoCrates = model(.freightCargoCrates)
    public static let worksBulldozer = model(.worksBulldozer)
    public static let worksTowerCrane = model(.worksTowerCrane)
    public static let worksTowerCraneFar = model(.worksTowerCrane, far: true)
}

extension Map3DMarketParkWorksWaveA2 {
    static var encoded: [String: String] { Map3DMeshData.Map3DMarketParkWorksWaveA2Mesh.encoded }
}
