import Map3DMeshData

/// The Shuinan Transit Hub (水湳轉運中心) in Taichung, decision 2515: three folds
/// of pale metal roof with two dark bands of windows between them, a corner of
/// glass cut slantwise into each front, and under them the open floors of bus
/// platforms with their ramps, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, way 1305878254, ODbL 1.0; its south front from
/// a photograph. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the studio's
/// origin is the middle of its footprint already.
///
/// The skybridge comes onto its first deck (``Map3DShuinanSkybridge``), so it
/// is laid from the bridge (``Map3DLandmarkGroups``).
enum Map3DShuinanTransitHub {
    static let latitude = 24.19736612465192, longitude = 120.65315366206795
    /// Its first deck, metres over its foot.
    static let deck: Float = 8.58

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-shuinan-transit-hub", map: "taiwan", latitude: latitude, longitude: longitude,
        // Its first deck level with the skybridge's, whatever the ground at
        // its middle is: 114.73 m to 114.92 m as a game's 64 m squares fall,
        // which is 1.41 m to 1.6 m over its foot.
        baseHeight: Map3DShuinanSkybridge.northEnd, sink: deck,
        palette: [
            Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.paved,
            Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
            Map3DPalette.tunnelWall,
        ],
        glass: [3],
        // Its columns.
        floodlit: [2],
        source: .packed(Map3DShuinanTransitHubMesh.self),
        size: (138.65, 147.17, 36.56),
        clearsProps: true)
}
