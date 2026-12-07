import Foundation
import Map3DMeshData

/// Decision 398's sequel (2026-11-29): the player's department store, the
/// local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/estate-department-store-2026-11/revision-1`),
/// written here by `tools/train-models/glb_to_swift.py --centimetres`
/// (``encoded``): a windowless box of eight floors banded every floor, a
/// rounded glass corner at the front right, a tall glass entrance under a
/// canopy, two red sign panels with nothing on them, plant rooms on its
/// grey roof (44.7 × 44.2 m, 38.0 m high, 2,226 triangles); and its far
/// version (178).
///
/// It faces −y (its entrance), its middle on the plot's, the ground at
/// z 0; drawn close up, and from farther as its far version, as decision
/// 902's shop. Both of the store's looks are this one model (the save's
/// looks stay two): the first white, the second pale grey (``groups``).
enum Map3DEstateDepartmentStore {
    /// The models' names in ``encoded``.
    static let name = "estate-department-store"
    static let farName = "estate-department-store-far"

    /// The studio's materials (the brief's §6), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour; the
    /// first two a colour group's (``groups``).
    static func meshPalette(group: Int) -> [UInt32] {
        groups[group % groups.count] + [
            Map3DPalette.glazing,               // glass #9DB3C2
            Map3DPalette.steel,                 // metal #8A9099
            Map3DScene.Builder.barrierRed,      // signPanel #D9473F
            Map3DPalette.cityRoofs[1].color,    // roofDeck #6C7279
            Map3DPalette.plant,                 // plantRoom #A7A39A
        ]
    }

    /// The colour groups' wallMain and wallBand, one for each look: A
    /// white, its bands the darker grey #A9B0B8 the planner chose
    /// (assets-2 #397: the brief's #C9CCD5 all but lost in the white at
    /// 40 px); B pale grey.
    static let groups: [[UInt32]] = [
        [Map3DPalette.tileWhite, Map3DPalette.cityConcreteWalls[5]],          // #EDEFF0 #A9B0B8
        [Map3DPalette.concreteWalls[0], Map3DPalette.cityConcreteWalls[5]],   // #C9CCD5 #A9B0B8
    ]

    /// The model called `name` in colour group `group`; `nil` if it does
    /// not decode.
    static func model(_ name: String, group: Int) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette(group: group), perMetre: 100)
    }
}

extension Map3DEstateDepartmentStore {
    static var encoded: [String: String] { Map3DMeshData.Map3DEstateDepartmentStoreMesh.encoded }
}
