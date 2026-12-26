import Map3DMeshData

/// Decision 2222: Yilan Station (臺鐵宜蘭站) on the Yilan Line and, across
/// the street from it, the Diu Diu Dang Forest (丟丟噹森林): the brick
/// station with its three arches, red-tiled clock tower and the giraffe
/// before it, the tiled footbridge over the tracks, and nine steel trees
/// under one folded green canopy with a little train hung in the air, the
/// brick house of 1930 beside them and the yellow gallery to the south.
/// Modelled by the local studio on OpenStreetMap's outlines and tracks
/// (ODbL), the Ministry of the Interior's heights and photographs, its
/// walls and signs plain, with no painting or lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.0` (``encoded``): its
/// feet reach 2 m under the square before the station.
enum Map3DYilanStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-yilan", map: "taiwan",
        // The studio's origin, the middle of the model's footprint.
        latitude: 24.7545058, longitude: 121.7576698,
        // The studio's 2.00 m less 0.32 m: the map's ground is triangles
        // between points 64 m apart, up to 8 cm over the model's square
        // depending on where the game began, and draws its park 21 cm over
        // that; the paving stays over both, its feet still 1.36 m deep.
        sink: 1.68,
        // brick_lit, brick_warm, brick_shade, trim_stone, plaza_pave,
        // canopy_steel, bridge_steel, tree_trunk, tree_crown, giraffe_gold,
        // wood_accent, train_boiler, deep_frame, glass_vert, underground,
        // coach_window: all existing slots.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.terrazzo,
                  Map3DPalette.plaza, Map3DPalette.cityRoof, Map3DPalette.steel, Map3DPalette.patinaGreen,
                  Map3DPalette.crown, Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.rail,
                  Map3DPalette.signBracket, Map3DPalette.paneSky, Map3DPalette.arcade, Map3DPalette.playerRoof],
        // glass_vert: upright panes only.
        glass: [13], floodlit: [7, 9],
        encoded: encoded,
        // On its square, not set on the rails, and never moved off its
        // survey: only its footbridge crosses the tracks, over the trains.
        // The game lays the tracks and the platforms, whose middles are
        // beside the station's building, up to 12 m past it; the model is
        // clear of them, so only the trains' room is cut out of it.
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .none, maxShift: 0, ownsPlatforms: true, platformReach: 12),
        // The roofs of the real platforms, 1,500 m² each: the map draws a
        // roof as a building of four storeys, across the tracks and round
        // the footbridge.
        replaces: [(east: 73.1, north: 70.1), (east: 74.6, north: 34.2)],
        // 14.40 m over the square, to the top of the steel trees.
        size: (198.18, 68.54, 16.40),
        // The map has a park where the steel trees stand.
        clearsProps: true)
}

extension Map3DYilanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DYilanStationMesh.encoded }
}
