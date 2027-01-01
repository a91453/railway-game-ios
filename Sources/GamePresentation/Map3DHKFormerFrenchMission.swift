import Map3DMeshData

/// The Former French Mission Building (前法國外方傳道會大樓) on Battery Path
/// in Central, decision 2533, of 1917: three storeys of red brick with pale
/// stone bands on a granite terrace, an octagonal corner tower, a white dome
/// with its lantern and open verandas to the south-east, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way 85320697,
/// ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --allow-ground-plate
/// --pack`: the studio's origin is the middle of its footprint already.
enum Map3DHKFormerFrenchMission {
    static let latitude = 22.279442112910903, longitude = 114.15967358048097

    /// Its ground is the map's own, its six corners held at the heights they
    /// have before any line is bought: the Island and Tsuen Wan lines laid,
    /// in their tunnels 117 m and more away, the scene read it again 2 m
    /// lower and the building went down with it. Battery Path's service road
    /// (way 295407284), which OpenStreetMap draws through the building's own
    /// outline, is cut off where it runs into it.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-former-french-mission", latitude: latitude, longitude: longitude, corners: [
            (-65.39, 27.92, 21.3), (-1.39, 27.92, 17), (62.61, 27.92, 14),
            (-65.39, -36.08, 30), (-1.39, -36.08, 22.87), (62.61, -36.08, 18.92),
        ])
        ground.paths = [(-16, -4, -14, 8)]
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-former-french-mission", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 5.2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.redBrick,
            Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.tunnelLining,
        ],
        // Its windows, and the white of its dome, lantern and tower columns.
        glass: [5], floodlit: [4],
        source: .packed(Map3DHKFormerFrenchMissionMesh.self),
        // The shops under its terrace to the north-east, and the car park
        // under the ground to the south-east.
        keeps: [(16.7, 18.81), (39.29, -23.54)],
        size: (41.19, 47.67, 31.76),
        clearsProps: true)
}
