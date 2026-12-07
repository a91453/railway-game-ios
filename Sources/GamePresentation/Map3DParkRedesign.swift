import Foundation
import Map3DMeshData

/// Decision 1171: the park kit's pavilion and slide made anew, and a bench
/// and a park tree for its scenes, the local studio's
/// (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/park-redesign-2026-12/revision-2`, #1089;
/// lessons in `docs/studio/lessons/park-redesign.md`), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `park-pavilion`: a Taiwanese neighbourhood park's pavilion: a thin
///   stone base with one step at its front, four red-brown timber posts on
///   stone feet, a bench rail on three sides, a dark tiled hipped roof
///   whose four corners turn up, a square finial (4.8 × 4.8 m, 4.6 m
///   high); the studio's far version is not taken: the kit is drawn
///   close up only, a box standing for it from farther;
/// - `park-slide`: a children's slide, a warm yellow chute between two
///   lips, a timber frame and steps behind (2.8 × 1.1 m, 1.9 m);
/// - `park-bench`: a timber bench with a back, 1.8 m along x, its seat
///   towards −y and its back at +y (1.8 × 0.7 m, 0.85 m);
/// - `park-tree`: a low faceted tree, the landmark groves' four greens
///   (decision 1165) over a stout trunk (3.6 × 3.6 m, 5.2 m).
///
/// Each stands on z 0, its middle at its own origin; the pavilion's open
/// side and the slide's foot are at +x.
enum Map3DParkRedesign {
    /// The models' names in ``encoded``.
    static let pavilionName = "park-pavilion"
    static let slideName = "park-slide"
    static let benchName = "park-bench"
    static let treeName = "park-tree"

    /// The studio's materials in the order `glb_to_swift.py --materials`
    /// gave them, each its game colour: none new.
    static let meshPalette: [UInt32] = [
        Map3DPalette.slateRoofTile,             // roof tiles #4F5660
        Map3DPalette.roofSlate,                 // tile ribs #5A5F65
        Map3DPalette.mtrCharcoal,               // ridges, eaves, the finial's seat #464B51
        Map3DPalette.heritageBrick,             // timber: posts, rails, the slide's frame, the bench's slats #9E5846
        Map3DPalette.trackPaving,               // the posts' stone feet, the finial #9D9A90
        Map3DPalette.concrete,                  // the base and its step #CFCBC2
        Map3DPalette.taipeiTempleRidgeGold,     // the slide's chute #E5C581
        Map3DPalette.timberSiding,              // the bench's side frames #4E392F
        Map3DPalette.cityRoofs[3].color,        // the tree's crown, lowest #3C8A5A
        Map3DPalette.containers[2],             // #6F9B6C
        Map3DPalette.trackLawn,                 // #86A96B
        Map3DPalette.embankment,                // topmost #9DB07E
        Map3DPalette.trunk,                     // the trunk #8A6A4F
    ]

    /// The model called `name` in its colours, named `id` (its own name
    /// when `nil`); `nil` if it does not decode.
    static func model(_ name: String, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? name, palette: meshPalette)
    }

    /// The bench and the tree, decoded once: a scene stands several.
    static let bench = model(benchName)
    static let tree = model(treeName)
}

extension Map3DParkRedesign {
    static var encoded: [String: String] { Map3DMeshData.Map3DParkRedesignMesh.encoded }
}
