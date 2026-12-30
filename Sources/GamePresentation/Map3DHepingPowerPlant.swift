import Map3DMeshData

/// Heping Power Plant (和平電廠) on the coast of Xiulin, Hualien, decision
/// 2309: the painted 250 m chimney with its two flues, the two boilers in
/// their dark steel frames, the long turbine hall, the three domes the coal
/// is kept under and the covered conveyors between them, as the North-Link
/// Line's trains pass it, from the author's studio's model. Its outlines and
/// place © OpenStreetMap contributors, way 274895730, ODbL 1.0; its heights
/// and fronts from published figures and photographs. No name or mark of a
/// company is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`: the studio's origin
/// is the middle of its footprint already.
enum Map3DHepingPowerPlant {
    /// The harbour lies 53 m or more off its south-western side, but the
    /// world's coarse water, in 64 m cells, reaches under it wherever the
    /// game's grid falls so, and left the feet of a coal dome and of the
    /// turbine hall up to 1 m in the air. The cells of the quay some 30 m
    /// outside its walls are land.
    static let ground = Map3DSurveyedGround(id: "tw-landmark-heping-power-plant", latitude: 24.30619654, longitude: 121.7658898, corners: [], land: [
        (-83, -40), (-83, -89), (-57, -131), (-12, -154), (36, -150), (74, -174), (100, -218), (147, -241),
        (-182, -35), (-158, -56), (-134, -77), (-265, 37), (-281, 12), (-240, 5), (-215, -20),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-heping-power-plant", map: "taiwan",
        latitude: 24.30619654, longitude: 121.7658898,
        // Its foot 1 m over the datum wherever the game began: the studio's
        // 0 at 4 m, under the lowest ground of the shore round it.
        baseHeight: 10, sink: 9,
        palette: [
            Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
            Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
        ],
        // The upright bands of windows of its halls.
        glass: [5],
        // Lit at night (decision 2242): the chimney's painted shaft, dark
        // over 240 m as lamps at its foot leave it.
        floodlit: [7, 12, 13],
        source: .packed(Map3DHepingPowerPlantMesh.self),
        // Its own buildings, as OpenStreetMap has them.
        replaces: [
            (162.7, -151.4), (252.8, -12.0), (5.3, -64.0), (-163.0, 181.5), (-69.4, 55.0), (-165.3, 60.2), (-104.6, 138.3), (-138.3, 159.8),
            (-222.5, 104.1), (-241.4, 38.2), (-194.0, 5.4), (-145.0, -33.1), (-294.0, 70.5), (-315.6, 85.5), (129.1, 37.1), (33.6, 50.9),
            (-31.0, 43.0), (-239.7, 174.3), (-184.8, 138.2), (-266.8, 130.0), (-231.9, 208.4), (-215.0, 159.0), (-196.2, 156.9), (-205.3, 142.8),
        ],
        // The plant's other buildings beside its, and the neighbours'.
        keeps: [
            (-247.8, 80.3), (-211.6, 229.4), (124.2, 10.2), (274.9, -99.8), (343.1, 16.9), (93.2, -25.3), (-295.0, 51.8), (101.7, 22.7),
            (337.6, -10.8), (110.2, -11.4), (-214.9, 18.1), (-169.5, -17.2), (30.5, 122.5), (-202.6, 245.7), (-79.0, 166.4),
            (-43.2, 148.7), (-144.5, 83.7), (44.2, -165.7),
        ],
        size: (647.84, 445.79, 259.00),
        clearsProps: true)
}
