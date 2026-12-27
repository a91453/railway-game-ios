import Map3DMeshData

/// Decision 926: the Miramar Ferris wheel (美麗華摩天輪) at Dazhi, on the
/// roof of its shopping centre. Decision 2294: modelled again by the local
/// studio from photographs (lessons in the private assets repository's
/// `docs/studio/lessons/tw-landmark-miramar-wheel.md`): a 70 m wheel of two
/// dark brick-red rims and 48 cabins from red round to blue, two of them
/// clear, on a braced tower of steel tubes either side, over white awnings
/// and the two decks its riders board from. Already turned along the long
/// side of the shopping centre's OpenStreetMap outline (way 155816458),
/// 0.47 degrees north of east, its origin under the axle, and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.50` (``encoded``).
enum Map3DMiramarWheel {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-miramar-wheel", map: "taiwan",
        // OpenStreetMap's node of the wheel (5121602758).
        latitude: 25.0828070, longitude: 121.5577156,
        // On the shopping centre's roof as the map draws it, one storey over
        // the ground, at 9.6 to 9.7 m (decision 2294), its anchors down into
        // it.
        baseHeight: 9.80, sink: 1.50,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.tileWhite, Map3DPalette.slateRoofTile, Map3DPalette.paneSky,
            Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.crown,
            Map3DPalette.patinaGreen, Map3DPalette.water, Map3DPalette.canopy, Map3DPalette.arcade,
        ],
        // The cabins' windows; at night (decision 2242) the legs and spokes
        // floodlit and the two rims shining.
        glass: [3, 4], floodlit: [0], glowing: [5],
        encoded: encoded,
        size: (79.94, 15.68, 85.73))
}

extension Map3DMiramarWheel {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiramarWheelMesh.encoded }
}
