import Map3DMeshData

/// Decision 2112: the red brick distillery at the foot of the hills in
/// Shimamoto, Osaka, beside the lines from Osaka to Kyoto: the flat-roofed
/// front block with its white band and plain six-sided panel, the two dark
/// kilns on its roof, the still house and the halls behind it, the white
/// plastered old malt house, the two warehouses dug into the hill, the pot
/// stills out of doors and the gatehouse, 22 buildings in all, from the
/// studio's model (outlines © OpenStreetMap contributors, ODbL 1.0; heights
/// from photographs, the ground from the Geospatial Information Authority of
/// Japan's elevation tiles). No sign, name or logo is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 7.0 --centre`. The studio
/// measured from 34.892950, 135.674500 and its heights from 25.50 m over the
/// sea; it is registered at the middle of its footprint, 5.41 m east and
/// 24.38 m south of that, so every building stands on its own outline.
enum Map3DYamazakiDistillery {
    static let latitude = 34.8927308, longitude = 135.6745593

    /// The 64 m corners under the works, fitted to the elevation tiles: the
    /// real works stand in a level hollow cut between two hillsides, which
    /// the map had as an even slope 2 to 10 m over it. (The
    /// hill to the east stays the map's: its coarse water has a level cell
    /// there.)
    static let ground = Map3DSurveyedGround(id: "jp-landmark-yamazaki-distillery", latitude: latitude, longitude: longitude, corners: [
        (-87.1, 80.0, 30.7), (-23.1, 80.0, 26.7), (40.9, 80.0, 35.3),
        (-87.1, 16.0, 45.3), (-23.1, 16.0, 25.0), (40.9, 16.0, 25.4),
        (-87.1, -48.0, 40.0), (-23.1, -48.0, 20.4), (40.9, -48.0, 21.2),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-yamazaki-distillery", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 25.50 m is 7 m over the model's foot; the fitted
        // ground at its middle, before the museum's halls, is 1.40 m lower.
        sink: 5.60,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.crown,
            Map3DPalette.embankment, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.portal, Map3DPalette.redBrick, Map3DPalette.signBracket,
            Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
            Map3DPalette.trunk, Map3DPalette.tunnelWall,
        ],
        glass: [8],
        encoded: encoded,
        // The three works buildings behind it (ways 472440186, 472440187 and
        // 472440183), within its box but none of its own.
        keeps: [(-17.8, 99.2), (41.4, 85.6), (29.4, 70.0)],
        size: (154.57, 193.81, 38.30))
}

extension Map3DYamazakiDistillery {
    static var encoded: [String: String] { Map3DMeshData.Map3DDistilleryMesh.encoded }
}
