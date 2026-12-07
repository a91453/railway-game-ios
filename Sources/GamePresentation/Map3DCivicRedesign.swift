import Foundation
import Map3DMeshData

/// Decision 1173: the civic kit's clinic and community hall made anew, the
/// local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/civic-clinic-community-2026-12/revision-1`,
/// #1106; lessons in `docs/studio/lessons/civic-clinic-community.md`),
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `civic-clinic`: a two-storey cream neighbourhood clinic, a teal belt
///   between its floors and round its parapet, a teal canopy over its
///   glass doors, recessed windows on all four sides, a stair house on its
///   flat roof with a white cross on blue both ways, planters at its sides
///   and on its roof (8.4 × 9.9 m, 7.6 m high);
/// - `civic-community-hall`: a tall one-room hall under a terracotta tiled
///   pitched roof with a steel ridge, a tiled porch on six square columns
///   along its front, two steps and a ramp to its doors, a band of high
///   windows between pilasters (11.0 × 14.0 m, 7.8 m).
///
/// Each stands on z 0, its middle at its own origin, its doors at +x, as
/// the kit's other buildings; neither has a plinth or anything beside it.
enum Map3DCivicRedesign {
    /// The models' names in ``encoded``.
    static let clinicName = "civic-clinic"
    static let communityHallName = "civic-community-hall"

    /// The studio's materials in the order `glb_to_swift.py --materials`
    /// gave them, each its game colour: none new.
    static let meshPalette: [UInt32] = [
        Map3DPalette.schoolWalls,       // wallCream: the walls #EFE5CF
        Map3DPalette.tileWhite,         // wallTile: the cross, the porch's board #EDEFF0
        Map3DPalette.concrete,          // concrete: the foot, the flat roof, columns, eaves #CFCBC2
        Map3DPalette.stone,             // stone: the hall's lower step and ramp #BFBBB2
        Map3DDepotFacilities.glass,     // glass: windows and doors #26313D
        Map3DPalette.steel,             // steel: mullions, the roof's plant, the ridge #8A9099
        Map3DPalette.gymGreen,          // clinicTeal: the belts and the canopy #5E8F86
        Map3DPalette.canopy,            // signBlue: the sign's board #2F6DB5
        Map3DPalette.containers[2],     // planterLeaf #6F9B6C
        Map3DPalette.terracottaTile,    // hallRoof #B56A4C
    ]

    /// The model called `name` in its colours, named `id` (its own name
    /// when `nil`); `nil` if it does not decode.
    static func model(_ name: String, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? name, palette: meshPalette)
    }
}

extension Map3DCivicRedesign {
    static var encoded: [String: String] { Map3DMeshData.Map3DCivicRedesignMesh.encoded }
}
