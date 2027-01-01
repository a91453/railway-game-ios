import Map3DMeshData

/// The Lo Pan Temple (魯班先師廟) on Ching Lin Terrace in Kennedy Town,
/// decision 2528, of 1884 and rebuilt in 1928: two halls one behind the
/// other under green and grey tiles, stepped gables turned up at their ends,
/// pottery friezes either side of a recessed door and three granite steps,
/// from the author's studio's model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 832193018, ODbL 1.0; its front from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.35 --pack`: the
/// studio's origin is the middle of its footprint already, within 9 cm.
enum Map3DHKLoPanTemple {
    static let latitude = 22.282991484524665, longitude = 114.13193950104882

    /// The terrace it stands on, level, 57 m over the datum, on a hillside
    /// the map's own ground climbs under it. The Island line is in its tunnel
    /// 3.6 m from the temple's middle on the plan, so the corners stay over
    /// tunnels, or buying the line would take the terrace away.
    static let ground = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-lo-pan-temple", latitude: latitude, longitude: longitude, corners: [])
        ground.level = (57, [
            (4.53, -7.76), (4.38, -7.74), (-1.35, -3.33), (-4.14, -1.16), (-8.42, 2.23), (-8.56, 2.85), (-8.53, 2.95),
            (-4.94, 7.56), (-4.3, 7.62), (0.1, 4.3), (2.89, 2.13), (8.6, -2.36), (8.62, -2.53),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-lo-pan-temple", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.35,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen,
            Map3DPalette.playerRim, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
            Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // The stone columns and lintel of its porch and the pale bands along
        // its two ridges; it has no glass.
        floodlit: [3],
        source: .packed(Map3DHKLoPanTempleMesh.self),
        // No. 16, the guild's house next door to the north-east.
        keeps: [(8.32, 5.32)],
        body: [
            (4.47, -7.62), (8.48, -2.46), (2.8, 2.01), (0.01, 4.18), (-4.3, 7.47), (-4.84, 7.45), (-8.41, 2.86), (-8.3, 2.33),
            (-4.05, -1.04), (-1.26, -3.21),
        ],
        size: (16.89, 15.09, 13.11),
        clearsProps: true)
}
