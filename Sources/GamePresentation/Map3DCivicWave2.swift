import Foundation
import Map3DMeshData

/// Decision 1669: Wave B3-B studio civic halls — three buildings, each with
/// a closed near and `-far` LOD mesh decoded from
/// ``Map3DMeshData/Map3DCivicWave2Mesh`` at `perMetre = 1000` with zero
/// custom colours and zero emissive faces:
///
/// - `civic-library-center` (`.library`, `.dayCareCenter`): three-storey
///   L-shaped community library with a two-storey 12-sided reading rotunda,
///   steel and timber sunshade fins, stepped and ramped +x entry canopy, and
///   rooftop skylight box (16.00 × 18.00 × 11.20 m);
/// - `civic-municipal-hall` (`Map3DCityKitLots` 22 m civic office lot):
///   Y-symmetric classical colonnaded municipal hall with limestone plinth
///   and four-column pedimented +x portico, heritage-brick upper storey,
///   patina-green hipped roof and octagonal cupola (18.00 × 15.00 × 12.80 m);
/// - `civic-service-post` (`.policePost`, `.postOffice`): Y-symmetric
///   two-storey neighbourhood service post with terrazzo ground floor,
///   four-column +x entry canopy with steps and ramps, wrap-around tri-stripe
///   fascia band, tiled upper floor with window visors and rooftop stair
///   house with steel mast (12.00 × 12.50 × 8.20 m).
///
/// Each stands on z 0, centred on its origin, front facing +x, unturned,
/// without a separate plinth or pavement slab. The studio `.clinic` and
/// `.communityHall` (``Map3DCivicRedesign``) and player school/hospital
/// models (``Map3DPlayerSchoolHospital``) remain untouched.
enum Map3DCivicWave2 {
    /// The three Wave B3-B civic building families, keyed by near GLB stem.
    enum Unit: String, CaseIterable, Sendable {
        case libraryCenter = "civic-library-center"
        case municipalHall = "civic-municipal-hall"
        case servicePost = "civic-service-post"
    }

    /// The ``Map3DCivicKit`` parts backed by Wave B3-B studio models.
    static let parts: [Map3DCivicKit.Part] = [
        .library,
        .dayCareCenter,
        .policePost,
        .postOffice,
    ]

    /// Studio materials in exact `glb_to_swift.py --materials` order (14 slots,
    /// 100% existing ``Map3DPalette`` entries, zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.schoolWalls,     // 0: schoolWalls #EFE5CF
        Map3DPalette.tileWhite,       // 1: tileWhite #EDEFF0
        Map3DPalette.concrete,        // 2: concrete #CFCBC2
        Map3DPalette.terrazzo,        // 3: terrazzo #E3DCCB
        Map3DPalette.limestoneWarm,   // 4: limestoneWarm #DDD2BE
        Map3DPalette.steel,           // 5: steel #8A9099
        Map3DPalette.mtrCharcoal,     // 6: mtrCharcoal #464B51
        Map3DPalette.slateRoofTile,   // 7: slateRoofTile #4F5660
        Map3DPalette.heritageBrick,   // 8: heritageBrick #9E5846
        Map3DPalette.patinaGreen,     // 9: patinaGreen #6D8E82
        Map3DPalette.canopy,          // 10: canopy #2F6DB5
        Map3DPalette.terracottaTile,  // 11: terracottaTile #B56A4C
        Map3DPalette.timber,          // 12: timber #9A7657
        Map3DPalette.paneSky,         // 13: paneSky #7A93A6
    ]

    /// Variant palette for `.dayCareCenter`: swaps the entry canopy's blue
    /// trim (`canopy`, slot 10) to `patinaGreen` (already in ``meshPalette``)
    /// so near and far LODs read as a community care wing distinct from
    /// `.library` without adding any custom colour.
    static let dayCarePalette: [UInt32] = {
        var p = meshPalette
        p[10] = Map3DPalette.patinaGreen
        return p
    }()

    /// Variant palette for `.postOffice`: swaps `patinaGreen` (slot 9) and
    /// `canopy` (slot 10) so the service post carries a green postal fascia
    /// band and canopy trim distinct from `.policePost`'s blue fascia while
    /// keeping 100% ``meshPalette`` colours across near and far LODs.
    static let postOfficePalette: [UInt32] = {
        var p = meshPalette
        p[9] = Map3DPalette.canopy
        p[10] = Map3DPalette.patinaGreen
        return p
    }()

    /// Encoded mesh key for `unit` (near or `-far`).
    static func meshName(_ unit: Unit, far: Bool) -> String {
        far ? unit.rawValue + "-far" : unit.rawValue
    }

    /// Encoded mesh key for `part`, or `nil` for parts owned by
    /// ``Map3DCivicRedesign`` or procedural recipes.
    static func meshName(_ part: Map3DCivicKit.Part, far: Bool) -> String? {
        switch part {
        case .library, .dayCareCenter: meshName(.libraryCenter, far: far)
        case .policePost, .postOffice: meshName(.servicePost, far: far)
        default: nil
        }
    }

    /// Decodes a Wave B3-B building `unit` (near or `-far`).
    static func model(_ unit: Unit, far: Bool = false, named id: String? = nil, palette: [UInt32] = meshPalette) -> Map3DModelPack.Model? {
        let name = meshName(unit, far: far)
        guard let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
        else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? name, palette: palette)
    }

    /// Decodes `part`'s Wave B3-B model (near or `-far`), named `part.id`
    /// (`part.id + "-far"` when `far` is true); `nil` for `.clinic`,
    /// `.communityHall` and all other parts.
    static func model(_ part: Map3DCivicKit.Part, far: Bool) -> Map3DModelPack.Model? {
        let label = far ? part.id + "-far" : part.id
        switch part {
        case .library:
            return model(.libraryCenter, far: far, named: label, palette: meshPalette)
        case .dayCareCenter:
            return model(.libraryCenter, far: far, named: label, palette: dayCarePalette)
        case .policePost:
            return model(.servicePost, far: far, named: label, palette: meshPalette)
        case .postOffice:
            return model(.servicePost, far: far, named: label, palette: postOfficePalette)
        default:
            return nil
        }
    }

    /// Cached near and `-far` municipal hall models for ``Map3DScene/Builder/cityKitOffices``.
    static let municipalHall = model(.municipalHall, far: false)
    static let municipalHallFar = model(.municipalHall, far: true)
}

extension Map3DCivicWave2 {
    static var encoded: [String: String] { Map3DMeshData.Map3DCivicWave2Mesh.encoded }
}
