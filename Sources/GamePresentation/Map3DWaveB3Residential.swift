import Foundation
import Map3DMeshData

/// Decision 1668: Wave B3-C suburban courtyard detached houses and Nordic
/// steep-pitched / corner mansard streetfront residences (4 buildings, near
/// and `-far` LODs = 8 studio GLBs encoded by
/// `tools/train-models/glb_to_swift.py` at `perMetre = 1000` in
/// `Map3DWaveB3ResidentialMesh`).
///
/// The batch splits into two distinct palette and orientation conventions:
///
/// - **Group A — Suburban courtyard houses (static 11-slot `Map3DPalette`,
///   `+X` street front, `+Y` left, `+Z` up)**:
///   - `suburban-house-courtyard-a`: 1.5-storey pitched-roof detached house
///     with timber front porch (`+X`), side carport (`-Y`), front dormer and
///     brick chimney (10.50 × 9.00 × 6.80 m; near 672 / far 310 triangles);
///   - `suburban-house-courtyard-b`: 2-storey L-shaped terracotta-roof house
///     with inner-corner `+X` entrance and cantilevered upper balcony
///     (11.50 × 8.50 × 7.60 m; near 744 / far 316 triangles).
///
/// - **Group B — Nordic steep-pitched townhouse & corner mansard (dynamic
///   9-slot indices `0..8` aligned with ``Map3DNordicHouses/Material``,
///   `-Y` street front, `+X` along length, `+Z` up)**:
///   - `nordic-townhouse-pitched`: 3-storey symmetrical steep-pitched Nordic
///     townhouse with twin-leaf `-Y` entrance, three front dormers and twin
///     brick chimneys (14.00 × 9.50 × 12.20 m, `roofTop` 11.55 m; near 1,092 /
///     far 476 triangles);
///   - `nordic-corner-mansard`: 4-storey + attic Nordic corner mansard
///     apartment with 45° chamfered `+X/-Y` corner entrance, stacked corner
///     balconies, and framed window bays on all four facades (18.00 × 14.00 ×
///     17.50 m, `roofTop` 16.80 m; near 1,074 / far 522 triangles).
///
/// Neither group overwrites `player-house-kit` (``Map3DPlacedHouses``) or the
/// original five ``Map3DNordicHouses`` models.
enum Map3DWaveB3Residential {
    static let farSuffix = "-far"

    /// Group A suburban courtyard detached houses (static 11-slot palette,
    /// `+X` street front).
    enum SuburbanUnit: String, CaseIterable, Sendable {
        case courtyardA = "suburban-house-courtyard-a"
        case courtyardB = "suburban-house-courtyard-b"

        var farKey: String { rawValue + farSuffix }
    }

    /// Group A's 11 static materials in the exact order encoded by
    /// `glb_to_swift.py --materials`, mapped 1-to-1 to existing
    /// ``Map3DPalette`` constants (zero custom colours).
    static let suburbanPalette: [UInt32] = [
        Map3DPalette.schoolWalls,       // 0: schoolWalls #EFE5CF
        Map3DPalette.tileWhite,         // 1: tileWhite #EDEFF0
        Map3DPalette.terrazzo,          // 2: terrazzo #E3DCCB
        Map3DPalette.concrete,          // 3: concrete #CFCBC2
        Map3DPalette.steel,             // 4: steel #8A9099
        Map3DPalette.mtrCharcoal,       // 5: mtrCharcoal #464B51
        Map3DPalette.slateRoofTile,     // 6: slateRoofTile #4F5660
        Map3DPalette.terracottaTile,    // 7: terracottaTile #B56A4C
        Map3DPalette.heritageBrick,     // 8: heritageBrick #9E5846
        Map3DPalette.timber,            // 9: timber #9A7657
        Map3DPalette.paneSky,           // 10: paneSky #7A93A6
    ]

    /// Group A near models, decoded once in their static ``Map3DPalette``
    /// colours (`+X` front, `+Y` left, `+Z` up, `z = 0` ground).
    static let suburbanNearModels: [SuburbanUnit: Map3DModelPack.Model] = decodeSuburban(far: false)

    /// Group A far LOD models, decoded once in their static ``Map3DPalette``
    /// colours.
    static let suburbanFarModels: [SuburbanUnit: Map3DModelPack.Model] = decodeSuburban(far: true)

    private static func decodeSuburban(far: Bool) -> [SuburbanUnit: Map3DModelPack.Model] {
        var result: [SuburbanUnit: Map3DModelPack.Model] = [:]
        for unit in SuburbanUnit.allCases {
            let key = far ? unit.farKey : unit.rawValue
            guard let text = suburbanEncoded[key],
                  let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
                  let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: key, palette: suburbanPalette)
            else { continue }
            result[unit] = model
        }
        return result
    }

    /// Returns Group A's decoded model for `unit` at near or far LOD,
    /// optionally renamed to `id`.
    static func suburbanModel(_ unit: SuburbanUnit, far: Bool = false, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let cached = far ? suburbanFarModels[unit] : suburbanNearModels[unit] else { return nil }
        guard let id, id != cached.name else { return cached }
        return Map3DModelPack.Model(name: id, vertices: cached.vertices, minimum: cached.minimum, maximum: cached.maximum)
    }

    /// Group B Nordic units added to ``Map3DNordicHouses/Unit`` without
    /// modifying the five original Nordic models.
    static let nordicUnits: [Map3DNordicHouses.Unit] = [.townhousePitched, .cornerMansard]

    /// Returns Group B's index-coded Nordic model (`0..8` material indices
    /// matching ``Map3DNordicHouses/Material``) for near or far LOD.
    static func nordicModel(_ unit: Map3DNordicHouses.Unit, far: Bool = false) -> Map3DModelPack.Model? {
        far ? Map3DNordicHouses.farModels[unit] : Map3DNordicHouses.models[unit]
    }

    /// Decodes a Group B Nordic model directly in a building's dynamic
    /// `wall` and `roof` colours via ``Map3DNordicHouses/colours(wall:roof:)``.
    static func recolouredNordicModel(_ unit: Map3DNordicHouses.Unit, far: Bool = false,
                                      wall: UInt32, roof: UInt32) -> Map3DModelPack.Model? {
        let key = far ? unit.rawValue + farSuffix : unit.rawValue
        guard let text = nordicEncoded[key],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
        else { return nil }
        let colours = Map3DNordicHouses.colours(wall: wall, roof: roof)
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: key, palette: colours)
    }
}

extension Map3DWaveB3Residential {
    static var suburbanEncoded: [String: String] { Map3DMeshData.Map3DWaveB3ResidentialMesh.suburbanEncoded }
    static var nordicEncoded: [String: String] { Map3DMeshData.Map3DWaveB3ResidentialMesh.nordicEncoded }
    static var encoded: [String: String] { Map3DMeshData.Map3DWaveB3ResidentialMesh.encoded }
}
