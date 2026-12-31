import Map3DMeshData

/// Fung Ying Seen Koon (蓬瀛仙館) in Fanling, Hong Kong, decision 2332, the
/// whole of the Taoist temple up its hillside by the East Rail line: the gate
/// on Pak Wo Road and its steps, the long gallery with the guardians' hall on
/// it, the great stairs and the gilt Hall of the Three Saints with its double
/// eaves, the two higher buildings with green roofs either side of it, the
/// pond and its garden, and the memorial hall on the hill behind, from the
/// author's studio's model. Its outlines and place © OpenStreetMap
/// contributors, ODbL 1.0; its heights and proportions checked against the
/// Lands Department's 3D Visualisation Map; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --centre`, which moves
/// it 0.16 m west and 9.01 m north, and set that much east and south of the
/// studio's place (22.4902855463, 114.1381144048), so that every wall of it
/// stands where it was surveyed.
enum Map3DFungYingSeenKoon {
    static let latitude = 22.4902046873, longitude = 114.1381159589

    /// The 64 m corners round it, for the ground at its gate to be the road's.
    /// Pak Wo Road passes the gate at 24.2 m over the datum and the drive
    /// beside it climbs from there; the ground levelled over the terrain
    /// file's corners stands 2 to 4 m over that, and falls again once the
    /// East Rail Line is bought. The four nearest the gate (26, 23, 22 and
    /// 19 m) are fitted to it; the rest stay as they were levelled, so that
    /// buying the line moves none.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-fung-ying-seen-koon", latitude: latitude, longitude: longitude, corners: [
        (-86.0, 112.8, 32), (-22.0, 112.8, 29), (42.0, 112.8, 23), (106.0, 112.8, 19),
        (-86.0, 48.8, 43), (-22.0, 48.8, 34), (42.0, 48.8, 26), (106.0, 48.8, 22),
        (-86.0, -15.2, 55), (-22.0, -15.2, 41), (42.0, -15.2, 32), (106.0, -15.2, 26),
        (-86.0, -79.2, 63), (-22.0, -79.2, 42), (42.0, -79.2, 33), (106.0, -79.2, 26),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-fung-ying-seen-koon", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // Its foot 20 m over the datum wherever the ground at its middle (33
        // to 38 m): every court is at the height it was surveyed at.
        baseHeight: 44, sink: 24,
        palette: [
            Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.slatGold,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile,
            Map3DPalette.playerRim, Map3DPalette.playerRoof, Map3DPalette.timber, Map3DPalette.embankment, Map3DPalette.crown,
            Map3DPalette.redBrick, Map3DPalette.ground, Map3DPalette.water,
        ],
        // Lit at night (decision 2242): the gilt roofs of the great hall, the
        // guardians' hall and the gate, and the red columns and brackets
        // under them. It has no glass.
        floodlit: [4, 6],
        source: .packed(Map3DFungYingSeenKoonMesh.self),
        // The house between its bank and the drive is not its own.
        keeps: [(68.65, 30.79)],
        size: (140.12, 151.87, 36.81),
        terraces: terraces,
        clearsProps: true)

    /// Its eighteen courts up the hill, the upper of two that overlap first,
    /// for the ground over them to be cut away: metres east and north of its
    /// middle and over its foot, a hand under the model's paving.
    static let terraces: [Map3DLandmarkTerrace] = [
        // The spur over it.
        level(33.32, [(-38.43, -75.93), (-45.22, -56.12), (-43.55, -54.45), (-29.96, -67.62)]),
        // The memorial hall on the hill.
        level(28.56, [(-30.19, -67.61), (-49.69, -52.43), (-53.46, -28.10), (-50.67, -14.31), (-13.78, -51.20)]),
        // The southern halls.
        level(23.35, [(-16.17, -50.69), (-70.06, 3.20), (-58.41, 14.85), (-4.52, -39.04)]),
        // The garden.
        level(20.83, [(-8.63, -37.99), (-22.73, -23.89), (-9.35, -10.51), (4.75, -24.61)]),
        // Before the southern halls.
        level(19.73, [(-20.11, -25.31), (-58.69, 13.27), (-52.42, 19.54), (-13.84, -19.04)]),
        // The pond's terrace.
        level(19.47, [(-0.32, -35.94), (-52.28, 16.02), (-37.36, 30.94), (14.60, -21.02)]),
        // Under the Hall of the Three Saints.
        level(18.51, [(15.82, 18.90), (1.08, 33.64), (5.74, 38.30), (20.48, 23.56)]),
        // The great hall's terrace.
        level(18.38, [(-1.71, -6.87), (-38.00, 29.42), (-14.97, 52.45), (21.32, 16.16)]),
        // The wall of the scripture.
        level(13.69, [(4.86, -16.10), (-3.65, -7.59), (23.59, 19.65), (32.10, 11.14)]),
        // The library.
        level(13.56, [(20.77, 2.51), (13.98, 9.30), (25.88, 21.20), (32.67, 14.41)]),
        // The court of the great stairs.
        level(13.31, [(26.81, 9.69), (-4.72, 41.22), (4.79, 50.73), (36.32, 19.20)]),
        // The eastern building.
        level(13.07, [(35.07, -33.47), (2.38, -13.30), (26.07, 10.39), (45.20, -8.74), (43.64, -21.08)]),
        // Between it and the court.
        level(13.00, [(36.96, -2.66), (24.09, 10.21), (33.75, 19.87), (46.62, 7.00)]),
        // The lower court.
        level(12.89, [(44.67, 5.33), (-7.45, 57.45), (9.17, 72.65), (23.42, 73.74), (64.50, 32.66), (60.47, 23.39)]),
        // Its western end.
        level(12.67, [(-0.87, 46.49), (-12.11, 57.73), (-6.55, 63.29), (4.69, 52.05)]),
        // The bank by the drive.
        level(4.69, [(59.98, 28.42), (45.62, 42.78), (62.97, 59.99), (70.06, 39.84)]),
        // The bank on the west.
        level(4.55, [(30.24, 60.06), (16.10, 74.20), (35.66, 75.94), (42.91, 72.73)]),
        // The gate on Pak Wo Road.
        level(4.23, [(50.17, 46.27), (30.90, 65.54), (41.33, 74.27), (56.20, 72.30), (61.58, 65.82), (63.61, 59.71)]),
    ]

    private static func level(_ height: Float, _ ring: [(x: Float, y: Float)]) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) })
    }
}
