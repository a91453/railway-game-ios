import Map3DMeshData

/// Decision 2130: Tsui Sing Lau in Ping Shan, Hong Kong's one old pagoda
/// still standing, beside Tin Shui Wai: three hexagonal storeys of brick,
/// each smaller than the one below, white corbels and a green glazed edge
/// under each roof, ridges turned up at the six corners and a low round
/// finial, on a brick terrace with a low wall and three steps, in a paved
/// yard with stone posts and trees. From the studio's model (its size from
/// the Lands Department's 3D Visualisation Map, its place from OpenStreetMap
/// way 114393168, the rest from photographs). No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.5 --centre`: the
/// pagoda's axis, at 22.448811, 114.006119, is 1.62 m west and 0.015 m north
/// of the middle of its yard, where it is registered; the door looks to
/// bearing 145°, already in the mesh.
enum Map3DTsuiSingLau {
    static let latitude = 22.4488109, longitude = 114.0061347

    /// The 64 m corners round it, fitted to the Lands Department's 5 m
    /// Digital Terrain Model: as the map had them the pagoda stood 3.5 m
    /// over its real ground and the lanes at its foot, which keep their
    /// surveyed levels, ran in walled cuttings.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-tsui-sing-lau", latitude: latitude, longitude: longitude, corners: [
        (-66.0, 52.5, 5.52), (-2.0, 52.5, 5.26), (62.0, 52.5, 4.54),
        (-66.0, -11.5, 7.22), (-2.0, -11.5, 4.91), (62.0, -11.5, 5.16),
        (-66.0, -75.5, 7.25), (-2.0, -75.5, 4.56), (62.0, -75.5, 6.00),
        (-66.0, -139.5, 4.44), (-2.0, -139.5, 3.92), (62.0, -139.5, 5.45),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tsui-sing-lau", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0, the yard, is 1.5 m over the model's foot and its
        // paving 8 cm over that: 15 cm more keeps the ground from showing
        // through the paving.
        sink: 1.35,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.shutterGrey, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk],
        floodlit: [7],
        encoded: encoded,
        size: (15.74, 13.99, 14.77))
}

extension Map3DTsuiSingLau {
    static var encoded: [String: String] { Map3DMeshData.Map3DTsuiSingLauMesh.encoded }
}
