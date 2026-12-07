import Foundation
import Map3DMeshData

/// Decision 398's sequel (2026-11-29): the player's tower hotel (the
/// hotel's first look), the local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/estate-hotel-tower-2026-11/revision-2`),
/// written here by `tools/train-models/glb_to_swift.py --centimetres`
/// (``encoded``): a slab of eleven floors of rooms, eight bays a floor,
/// a glass top floor, on a three-storey podium with a glass lobby and a
/// white canopy over the drive (29.0 × 29.0 m, 48.5 m high to its plant
/// room, 1,184 triangles); and its far version (180).
///
/// It faces −y (its drive), its middle on the plot's, the ground at z 0;
/// drawn close up, and from farther as its far version, as decision 902's
/// shop. Three colour groups by the building's number (``groups``); the
/// resort and the hot-spring inn stay decision 398's kit models.
enum Map3DEstateHotelTower {
    /// The models' names in ``encoded``.
    static let name = "estate-hotel-tower"
    static let farName = "estate-hotel-tower-far"

    /// The studio's materials (the brief's §6), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour; the
    /// first three a colour group's (``groups``).
    static func meshPalette(group: Int) -> [UInt32] {
        groups[group % groups.count] + [
            Map3DPalette.dark,                  // windowDark #2B2F36
            Map3DPalette.glazing,               // glassLobby #9DB3C2
            Map3DPalette.tileWhite,             // canopy #EDEFF0
            Map3DPalette.cityRoofs[1].color,    // roofDeck #6C7279
            Map3DPalette.plant,                 // plantRoom #A7A39A
        ]
    }

    /// The colour groups' wallMain, wallTrim and podiumWall: A beige, B a
    /// brown stone, C dark glass.
    static let groups: [[UInt32]] = [
        [Map3DPalette.houseWalls[4].color, Map3DPalette.houseWalls[3].color, Map3DPalette.cityConcreteWalls[3]],   // #E8D8B8 #D6C2B0 #BBB2A9
        [Map3DPalette.tinRoofs[4], Map3DPalette.houseWalls[6].color, Map3DPalette.cityConcreteWalls[3]],           // #9C8270 #D9B9A2 #BBB2A9
        [Map3DPalette.cityOfficeWalls[5], Map3DPalette.cityOfficeWalls[3], Map3DPalette.cityConcreteWalls[4]],     // #8A949E #D9D4C8 #DADCDD
    ]

    /// The model called `name` in colour group `group`; `nil` if it does
    /// not decode.
    static func model(_ name: String, group: Int) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette(group: group), perMetre: 100)
    }
}

extension Map3DEstateHotelTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DEstateHotelTowerMesh.encoded }
}
