import Foundation
import Map3DMeshData

/// Decision 398's sequel (2026-11-29): the player's amusement park, the
/// local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/estate-amusement-park-2026-11/revision-4`),
/// written here by `tools/train-models/glb_to_swift.py --centimetres`
/// (``encoded``): a red-and-white arch gate on the south side, a 50 m
/// Ferris wheel of twenty cabins in the north-west corner, a roller coaster
/// on a long loop, a drop tower, a pirate ship, a carousel, a swing ride, a
/// circus tent, a domed hall, booths and sixteen trees on its plaza
/// (92.5 × 94.8 m, 50.0 m high, 6,040 triangles); and its far version
/// (964).
///
/// It faces −y (its gate), its middle on the plot's, the ground at z 0;
/// drawn close up, and from farther as its far version, as decision 902's
/// shop. Its two colour groups (``groups``) go by the building's number.
enum Map3DEstateAmusementPark {
    /// The models' names in ``encoded``.
    static let name = "estate-amusement-park"
    static let farName = "estate-amusement-park-far"

    /// The studio's materials (the brief's §9), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour; the
    /// last three a colour group's (``groups``).
    static func meshPalette(group: Int) -> [UInt32] {
        [
            Map3DPalette.steel,             // wheelWhite #EDEFF0, the game's steel frame (§9 item 8)
            Map3DPalette.steel,             // steel #8A9099
            Map3DPalette.signs[0],          // cabinA #D9534A
            Map3DPalette.signs[1],          // cabinB #3E7CC0
            Map3DPalette.signs[2],          // cabinC #F0B847
            Map3DPalette.stone,             // towerShaft #BFBBB2
            Map3DPalette.houseWalls[1].color, // boothWall #F2E2D6
            Map3DPalette.crown,             // green #8DC27A
            Map3DPalette.trunk,             // trunk #8A6A4F
            Map3DPalette.dark,              // dark #2B2F36
        ] + groups[group % groups.count]
    }

    /// The colour groups' track, tentA and tentB: A a blue coaster under
    /// red tents, B a red-brown coaster under blue ones.
    static let groups: [[UInt32]] = [
        [Map3DPalette.canopy, Map3DPalette.shopAwnings[1], Map3DPalette.shopAwnings[3]],       // #2F6DB5 #C65A4E #F2F0EA
        [Map3DPalette.templeRidge, Map3DPalette.shopAwnings[2], Map3DPalette.shopAwnings[3]],  // #C64C36 #4E78A8 #F2F0EA
    ]

    /// The model called `name` in colour group `group`; `nil` if it does
    /// not decode.
    static func model(_ name: String, group: Int) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette(group: group), perMetre: 100)
    }
}

extension Map3DEstateAmusementPark {
    static var encoded: [String: String] { Map3DMeshData.Map3DEstateAmusementParkMesh.encoded }
}
