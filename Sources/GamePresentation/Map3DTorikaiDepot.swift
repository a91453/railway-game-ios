import Map3DMeshData

/// JR Central's Torikai rolling stock depot (鳥飼車両基地) in Settsu, beside
/// the Tokaido Shinkansen, decision 2332: the workshops at its north-eastern
/// end, the hall of seven tracks along the line with its skylights, the hall
/// of two beside it, the short through shed on the north, the wings and the
/// offices behind them, from the author's studio's model. Its eleven bays are
/// open from end to end and hold no train; the tracks, the wires and the
/// trains are the game's. Its outlines and place © OpenStreetMap
/// contributors, ways 665118870, 601937243, 665118868, 665119126 and 665119187
/// to 665119190, ODbL 1.0; its ground and its roofs' lines from the Geospatial
/// Information Authority of Japan's elevation tiles and air photographs; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`: the studio's origin is
/// the middle of its footprint already.
enum Map3DTorikaiDepot {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-torikai-shinkansen-depot", map: OverseasMap.kansai.packFolder,
        latitude: 34.7836788877, longitude: 135.5806199889,
        // Its foot 1 m under the sea's level wherever the ground at its
        // middle: the yard under it is 3 to 6 m over the sea.
        baseHeight: 6, sink: 7,
        palette: [
            Map3DPalette.paved, Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.platform,
            Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.paneSky,
            Map3DPalette.cityRoof, Map3DPalette.slatGold, Map3DPalette.terrazzo,
        ],
        glass: [9],
        // Lit at night (decision 2242): the skylights, warm from the lamps of
        // the halls under them, where the trains are looked over after the
        // last run.
        floodlit: [1],
        source: .packed(Map3DTorikaiDepotMesh.self),
        // The halls, the wings and the offices, whose outlines run on past it.
        replaces: [
            (-34.41, -3.62), (41.24, 74.62), (104.70, 134.15), (-176.94, -30.84), (85.88, 146.93), (100.99, 158.60), (189.19, 179.75),
            (127.66, 156.98),
        ],
        // Turned with its walls, and drawn in 3 m on the side of the line. The
        // Tokaido Shinkansen as it is bought has its nearer track 1.9 m from
        // the eaves at the north-eastern corner, where the real one has 4.7 m:
        // a car clears them, but the 4 m a body keeps would leave the whole
        // depot out beside its own line.
        body: [(-133.03, -186.78), (191.86, 132.48), (136.55, 188.76), (-188.33, -130.51)],
        size: (438.96, 419.61, 29.08),
        clearsProps: true)
}
