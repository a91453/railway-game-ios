import Foundation
import Map3DMeshData

/// Decision 1664: studio Wave A1 street furniture (six closed, palette-indexed
/// miniature props decoded from ``Map3DMeshData/Map3DStreetFurnitureWaveA1Mesh``
/// at `perMetre = 1000`, zero custom colours):
///
/// - `arterial-lamp`: arterial / elevated boulevard high-mast LED street lamp
///   with chamfered concrete base, tapered steel pole, braced arm reaching +Y
///   over the carriageway and 2 downward `warmLamp_lit` faces (0.60 × 3.20 × 10.20 m);
/// - `retro-lamp`: historic / park plaza cast-iron lantern lamp with stone plinth,
///   four corner ribs, tiered cap and 8 glowing lantern faces (0.68 × 0.68 × 4.20 m);
/// - `bus-shelter`: cantilevered transit shelter with recessed sky-tinted back
///   glass, slatted timber bench and route sign frame, open toward +Y (4.80 × 1.90 × 2.50 m);
/// - `plaza-bench`: three-slat timber park/plaza bench on cast-iron legs,
///   symmetric across Y = 0 (1.80 × 0.56 × 0.46 m);
/// - `trash-bin`: chamfered dual-stream sorting bin with blue/green bands,
///   recessed front/back deposit slots and pitched rain canopy (0.56 × 0.56 × 1.05 m);
/// - `parking-barrier`: single-lane boom gate with striped red/cream arm and
///   end support leg (4.60 × 0.52 × 1.15 m).
///
/// Each stands on z 0, centred on its origin (the arterial lamp's origin sits
/// at its column foot). Only `arterial-lamp` and `retro-lamp` emit night glow
/// via slot 14 (`warmLamp_lit`).
public enum Map3DStreetFurnitureWaveA1 {
    /// The six Wave A1 street furniture models, keyed by GLB file stem.
    public enum Unit: String, CaseIterable, Sendable {
        case arterialLamp = "arterial-lamp"
        case busShelter = "bus-shelter"
        case parkingBarrier = "parking-barrier"
        case plazaBench = "plaza-bench"
        case retroLamp = "retro-lamp"
        case trashBin = "trash-bin"

        /// Whether this unit carries night-glowing `warmLamp_lit` faces.
        public var hasNightGlow: Bool {
            self == .arterialLamp || self == .retroLamp
        }
    }

    /// Distance from column foot to LED lens centre along +Y, metres.
    public static let arterialLampReach: Float = 2.81

    /// Studio materials in exact `glb_to_swift.py --materials` order (15 slots,
    /// 100% existing ``Map3DPalette`` entries, zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete,                  // 0: concrete #CFCBC2
        Map3DPalette.steel,                     // 1: steel #8A9099
        Map3DPalette.tankSteel,                 // 2: tankSteel #C8CDD2
        Map3DPalette.slateRoofTile,             // 3: slateRoofTile #4F5660
        Map3DPalette.tymetroDark,               // 4: frameDark #30363D
        Map3DPalette.paneSky,                   // 5: paneSky #7A93A6
        Map3DPalette.timber,                    // 6: timber #9A7657
        Map3DPalette.cityRoofs[2].color,        // 7: woodDark #5A4E4A
        Map3DPalette.canopy,                    // 8: canopy #2F6DB5
        Map3DPalette.cityRoofs[3].color,        // 9: roofGreen #3C8A5A
        Map3DPalette.terracottaTile,            // 10: terracottaTile #B56A4C
        Map3DPalette.awningCream,               // 11: awningCream #F1EBE0
        Map3DPalette.slatGold,                  // 12: slatGold #A8904A
        Map3DPalette.taipeiTempleRidgeGold,     // 13: ridgeGold #E5C581
        Map3DPalette.tunnelLamp,                // 14: warmLamp_lit #FFE2A6
    ]

    /// Palette index reserved for night-glowing lamp faces (`warmLamp_lit`).
    static let litIndices: Set<Int> = [14]

    /// Decodes `unit` in its game colours, optionally rotating its +Y front to
    /// +X (exact quarter turn `(x, y, z) -> (y, -x, z)` for +X-front kits).
    public static func model(_ unit: Unit, facingPlusX: Bool = false, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let text = encoded[unit.rawValue],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh(
                  [UInt8](data),
                  named: id ?? unit.rawValue,
                  palette: meshPalette,
                  lamps: unit.hasNightGlow ? litIndices : []
              )
        else { return nil }
        return facingPlusX ? rotatedFrontToPlusX(decoded) : decoded
    }

    /// Arterial high-mast or plaza/historic retro street lamp variant.
    public static func streetLamp(arterial: Bool) -> Map3DModelPack.Model? {
        arterial ? arterialLamp : retroLamp
    }

    /// Quarter-turn rotation mapping +Y front to +X front without trigonometric drift,
    /// preserving right-handed CCW winding and outward unit normals.
    static func rotatedFrontToPlusX(_ model: Map3DModelPack.Model) -> Map3DModelPack.Model {
        let vertices = model.vertices.map { v in
            Map3DVertex(
                Map3DPoint(v.y, -v.x, v.z),
                normal: Map3DPoint(v.ny, -v.nx, v.nz),
                color: v.color,
                u: v.u,
                v: v.v,
                layer: v.layer
            )
        }
        let minimum = Map3DPoint(model.minimum.y, -model.maximum.x, model.minimum.z)
        let maximum = Map3DPoint(model.maximum.y, -model.minimum.x, model.maximum.z)
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: minimum, maximum: maximum)
    }

    /// Cached models decoded once for repeated placement across scenes and kits.
    public static let arterialLamp = model(.arterialLamp)
    public static let busShelter = model(.busShelter)
    public static let parkingBarrier = model(.parkingBarrier)
    public static let plazaBench = model(.plazaBench)
    public static let retroLamp = model(.retroLamp)
    public static let trashBin = model(.trashBin)
}

extension Map3DStreetFurnitureWaveA1 {
    static var encoded: [String: String] { Map3DMeshData.Map3DStreetFurnitureWaveA1Mesh.encoded }
}
