import Map3DMeshData

/// The Memorial Hall of Founding of Yilan Administration (宜蘭設治紀念館),
/// decision 2414, the magistrate's house of 1906 and its garden: the long
/// tiled wings, the western room, the white sand and the pond, the old
/// camphor and the wall with its gate, the author's own model. Its outline
/// and place © OpenStreetMap contributors, ODbL 1.0; its fronts from
/// photographs. No writing is on it. The ticket office by the gate and the
/// Literature Hall behind are the map's.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.4 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DYilanMemorialHall {
    static let latitude = 24.75535569529285, longitude = 121.74951014017029

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-yilan-memorial-hall", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.4,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.slateRoofTile,
            Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the white walls and the windows.
        glass: [8], floodlit: [10],
        source: .packed(Map3DYilanMemorialHallMesh.self),
        // The ticket office by the gate.
        keeps: [(13.3, -27.42)],
        size: (62.80, 60.84, 10.72),
        terraces: terraces,
        clearsProps: true)

    /// What lies on the ground in its garden, 5 cm under the model's own, for
    /// the park's grass the map lays over it to be cut away: the paving at
    /// the door, the brook, the white sand, the pond and the grass beside
    /// them.
    private static let terraces: [Map3DLandmarkTerrace] = [
        garden(1.43, [(11.57, -17.9), (18.38, -5.98), (10.03, -1.21), (3.22, -13.13)]),
        garden(1.51, [(14.81, -5.08), (16.02, -2.96), (11.45, -0.35), (10.24, -2.47)]),
        garden(1.51, [(10.19, -19.99), (11.68, -17.38), (4.1, -13.05), (2.61, -15.66)]),
        garden(1.52, [(11.44, -17.64), (15.29, -10.9), (13.87, -10.09), (10.02, -16.83)]),
        garden(1.43, [(13.16, 8.11), (14.09, 9.1), (5.82, 13.73), (5.21, 12.38)]),
        garden(1.43, [(0.39, 11.71), (5.21, 12.38), (5.82, 13.73), (-0.56, 13.69)]),
        garden(1.45, [(-0.49, 0.96), (1.68, 3.31), (0.77, 6.88), (-2.87, 10.07), (-7.48, 11.4), (-10.85, 10.19), (-11.56, 7.01), (-9.1, 3.38), (-4.73, 0.98)]),
        garden(1.43, [(8.48, -20.41), (9.46, -19.63), (7.85, -17.79), (5.15, -16.71), (4.17, -17.49), (5.78, -19.33)]),
        garden(1.42, [(-3.09, 11), (0.14, 11), (1.52, 12.77), (0.56, 15.44), (-2.44, 17.81), (-5.95, 18.79), (-8.4, 17.89), (-8.63, 15.55), (-6.59, 12.81)]),
        garden(1.44, [(-10.54, -12.89), (-7.86, -11.11), (-9.23, -7.38), (-13.76, -3.95), (-18.84, -2.81), (-21.52, -4.59), (-20.15, -8.32), (-15.62, -11.75)]),
    ]

    private static func garden(_ height: Float, _ ring: [(x: Float, y: Float)]) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) }, open: Set(ring.indices))
    }
}
