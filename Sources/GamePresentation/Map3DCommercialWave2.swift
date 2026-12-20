import Foundation
import Map3DMeshData

/// Decision 1669: Wave B3-A studio commercial buildings — four buildings,
/// each with a closed near and `-far` LOD mesh decoded from
/// ``Map3DMeshData/Map3DCommercialWave2Mesh`` at `perMetre = 1000` with
/// zero custom colours and zero emissive faces:
///
/// - `commercial-arcade-shop` (`.yellowCafe`): three-storey corner arcade
///   cafe with brick-footed terrazzo columns, green-and-white striped awning,
///   recessed `paneSky` storefronts, vertical sign box and mansard roof with
///   stair house, water tank and HVAC units (11.50 × 13.00 × 9.60 m);
/// - `commercial-stacked-shophouse` (`.stackedShopHouse`): four-storey
///   Taiwanese arcade shophouse with double-bay ground colonnade, three-band
///   horizontal signboard, cantilevered upper balconies, terracotta belt
///   courses and rooftop stair house with elevated steel tank
///   (11.98 × 8.50 × 14.20 m; far 11.95 × 8.50 × 14.20 m);
/// - `commercial-supermarket` (`.supermarket`): L-shaped neighbourhood
///   supermarket with corner ground sign pylon, tri-colour fascia ribbon,
///   two-post entrance canopy, loading shutter with bollards and roof HVAC
///   (16.00 × 22.00 × 7.20 m);
/// - `commercial-gas-station` (`.gasStation`): four-column highway filling
///   station with blue-and-red canopy fascia, white parapet coping framing an
///   inset `cityRoof` deck with structural ribs, twin chamfered pump islands
///   with four dispensers and `slatGold` bollards, and a rear convenience
///   store (13.50 × 16.00 × 6.00 m).
///
/// Each stands on z 0, centred on its origin, front facing +x, unturned,
/// without a separate plinth or pavement slab. The pilot trio
/// (``Map3DCommercialPilot``: `.cornerOffice`, `.bankBranch`,
/// `.metroEntrance`) and Wave A1/A2 street/market props remain untouched.
enum Map3DCommercialWave2 {
    /// The commercial kit parts backed by Wave B3-A studio models.
    static let parts: [Map3DCommercialKit.Part] = [
        .yellowCafe,
        .stackedShopHouse,
        .supermarket,
        .gasStation,
    ]

    /// Studio materials in exact `glb_to_swift.py --materials` order (22 slots,
    /// 100% existing ``Map3DPalette`` entries, zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.schoolWalls,                 // 0: schoolWalls #EFE5CF
        Map3DPalette.tileWhite,                   // 1: tileWhite #EDEFF0
        Map3DPalette.shopAwnings[3],              // 2: awningWhite #F2F0EA
        Map3DPalette.concrete,                    // 3: concrete #CFCBC2
        Map3DPalette.terrazzo,                    // 4: terrazzo #E3DCCB
        Map3DPalette.limestoneWarm,               // 5: limestoneWarm #DDD2BE
        Map3DPalette.cityRoof,                    // 6: cityRoof #BABDC8
        Map3DPalette.steel,                       // 7: steel #8A9099
        Map3DPalette.mtrCharcoal,                 // 8: mtrCharcoal #464B51
        Map3DPalette.slateRoofTile,               // 9: slateRoofTile #4F5660
        Map3DPalette.heritageBrick,               // 10: heritageBrick #9E5846
        Map3DPalette.terracottaTile,              // 11: terracottaTile #B56A4C
        Map3DPalette.patinaGreen,                 // 12: patinaGreen #6D8E82
        Map3DPalette.canopy,                      // 13: canopy #2F6DB5
        Map3DPalette.shopAwnings[0],              // 14: teal #3E8C8C
        Map3DPalette.timber,                      // 15: timber #9A7657
        Map3DPalette.timberSiding,                // 16: timberSiding #4E392F
        Map3DPalette.tunnelLamp,                  // 17: warmIvory #FFE2A6
        Map3DPalette.taipeiTempleRidgeGold,       // 18: ridgeGold #E5C581
        Map3DPalette.taipeiTempleRoofTerracotta,  // 19: roofTerracotta #DB9E7F
        Map3DPalette.paneSky,                     // 20: paneSky #7A93A6
        Map3DPalette.slatGold,                    // 21: safetyYellow (slatGold) #A8904A
    ]

    /// The encoded mesh key for `part` (near or `-far`), or `nil` for parts
    /// owned by other modules or procedural recipes.
    static func meshName(_ part: Map3DCommercialKit.Part, far: Bool) -> String? {
        let name: String
        switch part {
        case .yellowCafe: name = "commercial-arcade-shop"
        case .stackedShopHouse: name = "commercial-stacked-shophouse"
        case .supermarket: name = "commercial-supermarket"
        case .gasStation: name = "commercial-gas-station"
        default: return nil
        }
        return far ? name + "-far" : name
    }

    /// Decodes `part`'s Wave B3-A model in its game palette, named `part.id`
    /// (`part.id + "-far"` when `far` is true); `nil` for other parts or on
    /// decode failure.
    static func model(_ part: Map3DCommercialKit.Part, far: Bool) -> Map3DModelPack.Model? {
        guard let name = meshName(part, far: far),
              let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
        else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: far ? part.id + "-far" : part.id, palette: meshPalette)
    }
}

extension Map3DCommercialWave2 {
    static var encoded: [String: String] { Map3DMeshData.Map3DCommercialWave2Mesh.encoded }
}
