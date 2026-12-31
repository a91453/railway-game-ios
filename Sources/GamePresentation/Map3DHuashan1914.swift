import Map3DMeshData

/// Huashan 1914 Creative Park (華山1914文化創意產業園區) in Taipei, decision
/// 2296: the whole of the old winery and the camphor works west of it, 38
/// buildings in one landmark: the high tower's gable and arched window, the
/// 47 m chimney, the four stepped halls and the three-aisled one under green
/// roofs, the red brick works, the lawn and the open-air stage, from the
/// author's studio's model. The lane between the two is the map's own. Their
/// outlines and place © OpenStreetMap contributors, ODbL 1.0; their fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.2 --centre`: the
/// studio's origin is 25.0445761, 121.5287852; it is registered at the middle
/// of its footprint, 0.93 m west and 2.47 m south of that.
enum Map3DHuashan1914 {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-huashan-1914", map: "taiwan", latitude: 25.0445539, longitude: 121.5287760,
        // Its floors 5 m over the datum, as surveyed; its foundations go
        // 2.2 m down from there.
        baseHeight: 5, sink: 2.2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.ballast,
            Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.paneSky, Map3DPalette.timber,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.patinaGreen, Map3DPalette.embankment,
            Map3DPalette.crown, Map3DPalette.trunk, Map3DPalette.plaza, Map3DPalette.playerRim, Map3DPalette.park,
            Map3DPalette.portal,
        ],
        // Its windows, a third of them lit; its walls, chimney and roofs
        // stay dark, as the park is at night.
        glass: [8],
        source: .packed(Map3DHuashan1914Mesh.self),
        // The line round all of it: its box's corners are other streets.
        body: [(-146.47, 52.38), (11.17, -103.21), (14.68, -102.43), (96.43, -79.73), (120.84, -41.25), (142.4, 40.23), (146.47, 58.89),
               (145.18, 65.97), (144.42, 69.39), (136.51, 101.16), (135.96, 103.21), (-135.45, 91.48), (-137.32, 84.94), (-145.15, 57.53)],
        size: (292.94, 206.42, 49.20),
        clearsProps: true)
}
