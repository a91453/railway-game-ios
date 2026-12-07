import Foundation
import Map3DMeshData

/// Decision 1172: the coastal kit's auction shelter and beacon tower made
/// anew, and a fishing boat, a marina clubhouse and a sailing dinghy for
/// its scenes, the local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/coastal-redesign-2026-12/revision-2`, #1094;
/// lessons in `docs/studio/lessons/coastal-redesign.md`), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``):
///
/// - `coastal-auction-shelter`: a fishing harbour's auction hall, open at
///   its front under a standing-seam roof on red-brown timber posts, two
///   pale signs under the eaves, the auction bench and fish crates inside
///   (5.8 × 8.0 m, 4.6 m high), with its far version;
/// - `coastal-fishing-boat`: a Taiwanese blue and white fishing boat, a
///   wheelhouse aft of the middle, a brick-red bottom up to its waterline
///   0.45 m over its keel (6.5 × 2.5 m, 2.8 m), with its far version;
/// - `coastal-beacon-tower`: a harbour light, navy and white bands up a
///   tapering tower, a gallery and a glazed lantern (3.0 × 3.0 m, 9.5 m),
///   with its far version;
/// - `coastal-marina-clubhouse`: a marina's clubhouse, cream walls under
///   a hipped tile roof, a navy door and a timber porch (5.4 × 7.2 m,
///   4.2 m), with its far version;
/// - `coastal-sailboat`: a sailing dinghy, white sails on a grey mast, a
///   navy bottom up to its waterline 0.38 m over its keel (5.2 × 2.0 m,
///   4.8 m); no far version.
///
/// Each stands on z 0, its middle at its own origin, its front (the
/// shelter's open side, the doors, the bows) at +x. None has a slab or
/// water of its own: a scene gives them the quay and the water.
enum Map3DCoastalRedesign {
    /// The models' names in ``encoded``; a far version's is its model's
    /// and ``farSuffix``.
    static let shelterName = "coastal-auction-shelter"
    static let fishingBoatName = "coastal-fishing-boat"
    static let towerName = "coastal-beacon-tower"
    static let clubhouseName = "coastal-marina-clubhouse"
    static let sailboatName = "coastal-sailboat"
    static let farSuffix = "-far"

    /// How far over its keel each boat's waterline is, in metres (the
    /// studio's README): its origin goes that far under the water.
    static let fishingBoatWaterline: Float = 0.45
    static let sailboatWaterline: Float = 0.38

    /// The studio's materials in the order `glb_to_swift.py --materials`
    /// gave them, each its game colour: none new.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite,                 // hulls, sails, the tower's white bands #EDEFF0
        Map3DPalette.wallCream,                 // the shelter's and the clubhouse's walls #E9E1CF
        Map3DPalette.limestoneWarm,             // the clubhouse's posts and beams, the decks #DDD2BE
        Map3DPalette.granite,                   // the thin stone bases and steps #D3CDC1
        Map3DPalette.arcade,                    // the posts' stone feet, the bollards #6F6A64
        Map3DPalette.kyushuNavy,                // the tower's bands, the door, the hulls' bands #214168
        Map3DPalette.trimBlue,                  // the shelter's window frames and blue crates #4A72A8
        Map3DPalette.slateRoofTile,             // roof seams and tiles #4F5660
        Map3DPalette.rail,                      // the roof under the seams, the mast and boom #6E7379
        Map3DPalette.mtrCharcoal,               // the tower's door, ironwork #464B51
        Map3DPalette.paneSky,                   // window panes #7A93A6
        Map3DPalette.glazing,                   // the lantern's brighter panes #9DB3C2
        Map3DPalette.terracottaTile,            // the shelter's timber posts and rails #B56A4C
        Map3DPalette.timber,                    // the bench, the porch, the boats' seats #9A7657
        Map3DPalette.timberSiding,              // the clubhouse's window frames #4E392F
        Map3DPalette.cityRoofs[2].color,        // the clubhouse's window panes #5A4E4A
        Map3DPalette.containers[0],             // the fishing boat's bottom, the buoys #B65C4E
        Map3DPalette.hallWalls[4],              // the shelter's signs #EBD099
    ]

    /// The model called `name` in its colours, named `id` (its own name
    /// when `nil`); `nil` if it does not decode.
    static func model(_ name: String, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? name, palette: meshPalette)
    }

    /// The models a scene stands more than once or apart from the kit's
    /// parts, decoded once, and the far versions.
    static let fishingBoat = model(fishingBoatName)
    static let clubhouse = model(clubhouseName)
    static let sailboat = model(sailboatName)
    static let far: [String: Map3DModelPack.Model] = {
        var models: [String: Map3DModelPack.Model] = [:]
        for name in [shelterName, fishingBoatName, towerName, clubhouseName] {
            models[name] = model(name + farSuffix)
        }
        return models
    }()
}

extension Map3DCoastalRedesign {
    static var encoded: [String: String] { Map3DMeshData.Map3DCoastalRedesignMesh.encoded }
}
