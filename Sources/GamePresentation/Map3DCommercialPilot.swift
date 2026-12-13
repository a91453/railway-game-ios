import Foundation
import Map3DMeshData

/// Decision 1393: the commercial kit's station-front pilot, three buildings
/// the local studio made anew (#1435, revision 1), each near and `-far`,
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `commercial-corner-office`: a five-storey corner office, arcades on
///   two sides (+x and +y), a gold sign over the front and a terracotta one
///   on the side, three recessed windows a side on floors 2–5, brick caps
///   at the parapet's corners, a stair house, water tank and plant on the
///   roof (16.17 × 15.17 m, 23.00 m high; far 16.11 × 15.11 m);
/// - `commercial-bank-branch`: four tapering columns and a pediment over
///   its +x entrance, 26 recessed bays round it, a patina-green hipped roof
///   (14.00 × 16.00 m, 10.46 m; far the same);
/// - `commercial-metro-entrance`: a granite low wall, steel posts, blue-grey
///   glass and a teal band round a stair going down from its +x mouth
///   (7.50 × 4.48 m, 4.00 m; far 3.91 m).
///
/// Each stands on z 0, its middle at its own origin, its front at +x, as
/// the kit's other buildings and the procedural ones they replace
/// (``Map3DCommercialKit/Part/cornerOffice``, ``Map3DCommercialKit/Part/bankBranch``,
/// ``Map3DCommercialKit/Part/metroEntrance``); none is turned. Each is
/// closed, with no plinth, pavement or grass of its own.
enum Map3DCommercialPilot {
    /// The kit's parts the studio's models draw.
    static let parts: [Map3DCommercialKit.Part] = [.cornerOffice, .bankBranch, .metroEntrance]

    /// The studio's materials in the order `glb_to_swift.py --materials`
    /// gave them, each its game colour (the studio's palette convergence
    /// table): none new.
    static let meshPalette: [UInt32] = [
        Map3DPalette.schoolWalls,                 // schoolWalls: the office's walls #EFE5CF
        Map3DPalette.tileWhite,                   // tileWhite: the entrance's posts and stair house, the office's plant room #EDEFF0
        Map3DPalette.shopAwnings[3],              // awningWhite: the bank's walls and columns, the office's copings #F2F0EA
        Map3DPalette.concrete,                    // concrete: the bases #CFCBC2
        Map3DPalette.limestoneWarm,               // limestoneWarm: the bank's pediment #DDD2BE
        Map3DPalette.steel,                       // steel: the office's roof deck #8A9099
        Map3DPalette.mtrCharcoal,                 // mtrCharcoal: window recesses #464B51
        Map3DPalette.slateRoofTile,               // slateRoofTile: window frames #4F5660
        Map3DPalette.heritageBrick,               // heritageBrick: the office's corner caps, column feet, middle window frames #9E5846
        Map3DPalette.taipeiTempleRoofTerracotta,  // taipeiTempleRoofTerracotta: the office's side sign and belts #DB9E7F
        Map3DPalette.taipeiTempleRidgeGold,       // taipeiTempleRidgeGold: the office's front sign #E5C581
        Map3DPalette.timber,                      // timber: the water tank #9A7657
        Map3DPalette.terracottaTile,              // terracottaTile: the office's shopfronts #B56A4C
        Map3DPalette.patinaGreen,                 // patinaGreen: the bank's roof #6D8E82
        Map3DPalette.tunnelLamp,                  // warmIvory: the bank's name band, the stair's treads #FFE2A6
        Map3DPalette.paneSky,                     // paneSky: the entrance's glass #7A93A6
        Map3DPalette.shopAwnings[0],              // teal: the entrance's band #3E8C8C
    ]

    /// The studio's model of `part` in ``encoded``, or `nil` for a part the
    /// procedural recipe still draws.
    static func meshName(_ part: Map3DCommercialKit.Part, far: Bool) -> String? {
        let name: String
        switch part {
        case .cornerOffice: name = "commercial-corner-office"
        case .bankBranch: name = "commercial-bank-branch"
        case .metroEntrance: name = "commercial-metro-entrance"
        default: return nil
        }
        return far ? name + "-far" : name
    }

    /// `part`'s studio model in its colours, named as the kit names the
    /// part (`-far` added for the far one); `nil` for the other parts or
    /// if it does not decode.
    static func model(_ part: Map3DCommercialKit.Part, far: Bool) -> Map3DModelPack.Model? {
        guard let name = meshName(part, far: far), let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: far ? part.id + "-far" : part.id, palette: meshPalette)
    }
}

extension Map3DCommercialPilot {
    static var encoded: [String: String] { Map3DMeshData.Map3DCommercialPilotMesh.encoded }
}
