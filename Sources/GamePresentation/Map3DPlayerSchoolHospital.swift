import Foundation

/// Decision 963: the player's primary school and hospital, the local
/// studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/civic-school-hospital-2026-11/revision-6`;
/// decision 963's r6 note: drawn anew, no longer the author's old
/// SwiftRailMac 学校 and 病院), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `civic-school-main`: a straight three-storey classroom bar with
///   end wings and a middle stair tower under a brown hipped crown
///   (32.4 × 14.4 m, 11.4 m high);
/// - `civic-school-gym`: the gym under three sawtooth bays of green
///   roof (16.4 × 23.7 m, 10.4 m);
/// - `civic-hospital`: a two-storey podium with a brown roof terrace, a
///   four-storey ward block set back on it, a blue sign with a white
///   cross on its roof house both ways, a canopy over the emergency
///   drive (26.4 × 21.6 m, 14.0 m).
///
/// Each faces −y (its gate or door), its middle at its own origin, the
/// ground at z 0; drawn close up, and from farther as the box round it
/// (``Map3DScene/Builder/PlacedKitLayout``), as decision 902's shop.
enum Map3DPlayerSchoolHospital {
    /// The models' names in ``encoded``.
    static let schoolName = "civic-school-main"
    static let gymName = "civic-school-gym"
    static let hospitalName = "civic-hospital"

    /// Where each stands on its plot (a ``Map3DScene/Builder/PlacedKitLayout``'s
    /// `x` ahead and `right`, its front turned to the layout's by
    /// ``Map3DPlayerShopOffice/frontTurn``): the r6 README's §3, its east
    /// the layout's left and its south the layout's front. The school
    /// along the plot's front (±23 m), 1.4 m in from it and from the
    /// right; the gym at the back left, 1.4 to 1.55 m in, 4.95 m behind
    /// the school; a yard 26.9 by 28.65 m behind the school and right of
    /// the gym; the hospital 2 m back from the middle of its 30 m plot,
    /// 6.2 m of drive before it.
    static let schoolAt: (x: Float, right: Float) = (14.40, 5.50)
    static let gymAt: (x: Float, right: Float) = (-9.60, -13.40)
    static let hospitalAt: (x: Float, right: Float) = (-2, 0)

    /// The studio's materials (the brief's table, §8), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.schoolWalls,           // wallCream #EFE5CF
        Map3DPalette.tileWhite,             // wallTile #EDEFF0
        Map3DPalette.stone,                 // stone #BFBBB2
        Map3DPalette.concrete,              // concrete #CFCBC2
        Map3DDepotFacilities.glass,         // glass #26313D
        Map3DPalette.steel,                 // steel #8A9099
        Map3DPalette.roof,                  // roofGrey #C4C8D6
        Map3DPalette.cityRoofs[5].color,    // roofBrown #B85A42
        Map3DPalette.gymGreen,              // gymRoof #5E8F86
        Map3DPalette.canopy,                // signBlue #2F6DB5
    ]

    /// The model called `name`, in its colours; `nil` if it does not decode.
    static func model(_ name: String) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }
}
