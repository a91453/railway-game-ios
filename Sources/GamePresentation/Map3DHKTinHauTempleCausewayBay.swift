import Map3DMeshData

/// The Tin Hau Temple (天后廟) in Causeway Bay, decision 2571, of the 18th
/// century: a recessed porch of two granite columns with lanterns and red
/// racks, a green tiled front roof under a white ridge with two dragons and a
/// flaming pearl, and a red tiled rear hall with a small roof between, from
/// the author's own model, its shape checked against the Lands Department's 3D
/// Visualisation Map; its terrace and its two flights of stairs are laid to the
/// game's hillside. Its outline © OpenStreetMap contributors, way 266353492,
/// ODbL 1.0; its front from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.4 --centre --pack`: the
/// middle of its plan is 0.68 m east and 0.32 m south of the model's origin,
/// and the place, the body, the house and the terraces move with it. It is
/// 6 cm from a path, so the place keeps every digit.
enum Map3DHKTinHauTempleCausewayBay {
    static let latitude = 22.28220499373398, longitude = 114.1927137340498

    /// The ground as the map has it, kept so when the tunnels near it are laid
    /// too: they give the cells over them back to the world's whole metres, and
    /// the temple would sink 2.5 m with Tin Hau Temple Road.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-tin-hau-temple-causeway-bay", latitude: latitude, longitude: longitude, corners: [
            (-75, 40.52, 9), (-11, 40.52, 12), (53, 40.52, 20.001), (-75, -23.48, 10), (-11, -23.48, 13), (53, -23.48, 31.001),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tin-hau-temple-causeway-bay", map: "hongkong", latitude: latitude, longitude: longitude,
        // 4.05 under the ground at the model's own origin; here the ground is 0.2 m
        // higher, and it stands as high as there.
        sink: 4.25,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.gold, Map3DPalette.hallRoofs[1],
            Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.playerRim, Map3DPalette.portal, Map3DPalette.signBracket, Map3DPalette.terracottaTile,
            Map3DPalette.trainRed, Map3DPalette.trunk,
        ],
        // The red band under its eaves, its door and racks, and its lanterns; it has no glass.
        floodlit: [5, 12],
        source: .packed(Map3DHKTinHauTempleCausewayBayMesh.self),
        replaces: [(1.47, -0.08)],
        // The house to its north-east.
        keeps: [(12.04, 10.08)],
        body: [
            (8.37, -10.21), (0.1, -8.27), (-9.48, -6.01), (-12.12, -5.08), (-10.85, 0.69), (-9.94, 4.52), (-8.52, 10.22),
            (-6.87, 10.1), (-5.73, 9.96), (1.19, 8.34), (12.13, 5.76), (12.06, 5.22), (11.98, 4.86), (11.48, 2.73),
            (8.89, -8.28), (8.72, -8.99), (8.55, -9.7),
        ],
        size: (24.25, 20.43, 13.2),
        // Its two light wells.
        terraces: [
            Map3DLandmarkTerrace([(1.939, 7.696, 4.37), (1.323, 5.078, 4.37), (3.172, 4.643, 4.37), (3.789, 7.261, 4.37)]),
            Map3DLandmarkTerrace([(-0.942, -4.549, 4.37), (-1.622, -7.44, 4.37), (0.227, -7.876, 4.37), (0.907, -4.985, 4.37)]),
        ],
        clearsProps: true)
}
