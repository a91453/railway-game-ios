import Foundation
import Map3DMeshData

/// Decision 963: the player's primary school and hospital, the local
/// studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/civic-school-hospital-2026-11/revision-7`;
/// decision 963's r7 note: the school and its gym drawn anew a second
/// time, the hospital r6's as it was), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `civic-school-main`: a three-storey classroom bar under a terracotta
///   tiled pitched roof, a cross-gabled entrance and stair tower in its
///   middle and a cross-gabled wing at each end, a gallery of balconies
///   on sixteen square columns along both long sides
///   (32.4 × 14.8 m, 11.4 m high);
/// - `civic-school-gym`: the gym under a green folded-plate gabled roof
///   with a steel ridge, clerestory windows in its gables and along its
///   sides between six pilasters, a two-column porch at its door
///   (16.4 × 24.0 m, 10.5 m);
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
    /// ``Map3DPlayerShopOffice/frontTurn``): the r7 README's §3, its east
    /// the layout's left and its south the layout's front. The school
    /// along the plot's front (±23 m), 1.4 m in from it and 1.3 m from
    /// the right; the gym at the back left, 1.4 m in, 4.4 m behind the
    /// school; a yard 26.9 by 28.4 m behind the school and right of the
    /// gym; the hospital 2 m back from the middle of its 30 m plot, 6.2 m
    /// of drive before it.
    static let schoolAt: (x: Float, right: Float) = (14.20, 5.50)
    static let gymAt: (x: Float, right: Float) = (-9.60, -13.40)
    static let hospitalAt: (x: Float, right: Float) = (-2, 0)

    /// The studio's materials (the brief's table, §8, and r7's
    /// `terracottaTile` for the school's tiled roofs), in the order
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
        Map3DPalette.terracottaTile,        // terracottaTile #B56A4C
        Map3DPalette.gymGreen,              // gymRoof #5E8F86
        Map3DPalette.canopy,                // signBlue #2F6DB5
    ]

    /// The model called `name`, in its colours; `nil` if it does not decode.
    static func model(_ name: String) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }
}

extension Map3DPlayerSchoolHospital {
    static var encoded: [String: String] { Map3DMeshData.Map3DPlayerSchoolHospitalMesh.encoded }
}
