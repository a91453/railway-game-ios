import Map3DMeshData

/// The National Museum of Natural Science (國立自然科學博物館) in Taichung,
/// decision 2340: the long main hall with its rounded end and its banners,
/// the Space Theater on its columns, the Life Science Hall's arcade round
/// the forecourt, and the older halls round their oval court, from the
/// author's studio's model. Its outlines and place © OpenStreetMap
/// contributors, ways 936530136 to 936530143 and 936987363, ODbL 1.0; its
/// fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --centre`: the studio's origin
/// is 24.1573, 120.6661; it is registered at the middle of its footprint,
/// 15.89 m east and 33.63 m south of that.
enum Map3DNMNSMainHall {
    static let latitude = 24.1569979, longitude = 120.6662564

    /// The line round it, metres east and north of its middle.
    private static let outline: [(Float, Float)] = [
        (-93.6, 4.4), (-82.3, 11.6), (-92.4, 27.3), (-86.2, 31.3), (-106.0, 62.4), (-71.3, 84.6), (-77.7, 94.6), (-67.6, 101.0),
        (-74.3, 111.5), (-50.3, 126.8), (-43.6, 116.3), (-33.5, 122.7), (-31.8, 120.0), (-22.3, 126.1), (-19.1, 121.0),
        (1.3, 134.0), (21.0, 103.1), (44.5, 90.4), (49.3, 93.4), (64.5, 91.5), (74.9, 97.8), (86.1, 80.2), (76.1, 73.8),
        (71.6, 63.8), (64.6, 59.3), (56.7, 37.4), (48.0, 27.4), (75.4, -15.6), (88.5, -7.3), (102.4, -29.2), (102.0, -37.3),
        (77.3, -53.0), (93.1, -77.8), (87.2, -81.6), (106.0, -111.1), (70.1, -134.0), (54.0, -108.7), (25.7, -126.7),
        (-21.8, -85.8), (-6.4, -76.0), (-39.6, -24.0), (-55.6, -34.2), (-67.5, -15.6), (-77.0, -21.7),
    ]

    /// The ground under it, level at the 93 m of the Botanical Garden's
    /// conservatory (``Map3DNMNSRainforestConservatory/site``), 60 m from
    /// it: some games lay a corner of the ground under both.
    static let ground = Map3DSurveyedGround(id: "tw-landmark-nmns-taichung", latitude: latitude, longitude: longitude,
                                            corners: [], level: (height: 93, outline: outline.map { (east: $0.0, north: $0.1) }))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-nmns-taichung", map: "taiwan", latitude: latitude, longitude: longitude,
        baseHeight: 93, sink: 0.10,
        palette: [
            Map3DPalette.concrete, Map3DPalette.shutterGrey, Map3DPalette.limestoneWarm, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.arcade, Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.signBracket,
            Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.tankSteel, Map3DPalette.redBrick, Map3DPalette.heritageBrick,
            Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.playerRim, Map3DPalette.trunk, Map3DPalette.embankment, Map3DPalette.crown,
        ],
        // Its bands of windows and its skylights' upright panes.
        glass: [10, 11],
        // The cream slats: the sunburst paving and the ring round it, lit at
        // night (decision 2242).
        floodlit: [2],
        source: .packed(Map3DNMNSMainHallMesh.self),
        body: outline.map { (x: $0.0, y: $0.1) },
        size: (207.88, 263.85, 37.60),
        terraces: plan.map { ring in Map3DLandmarkTerrace(ring.map { ($0.0, $0.1, 0.26) }, open: Set(ring.indices)) } + [garden],
        clearsProps: true)

    /// The lawn round its eastern garden, over the rim of the base map's pond
    /// there, which would run round the garden as a ditch.
    private static let garden = Map3DLandmarkTerrace([
        (72.80, -15.90), (66.10, -51.60), (68.10, -55.60), (101.50, -37.30), (102.70, -30.30), (87.60, -6.30),
    ].map { ($0.0, $0.1, 0.22) }, surface: .lawn)

    /// Its courts and halls in convex pieces, metres east and north of its
    /// middle, for the park and the paths the map lays there to be cut away:
    /// they lie up to 0.42 m over the ground, over its paving.
    private static let plan: [[(Float, Float)]] = [
            [(-32.22, 117.95), (-19.56, 118.91), (-22.80, 123.96)],
            [(-19.56, 118.91), (17.39, 103.34), (18.55, 104.11), (0.83, 131.90)],
            [(-44.07, 114.21), (-50.77, 124.70), (-72.16, 111.07), (-65.48, 100.58)],
            [(-62.44, 73.46), (-32.22, 117.95), (-33.96, 120.64), (-44.07, 114.21), (-65.48, 100.58), (-75.59, 94.12)],
            [(65.11, 89.86), (74.77, 74.71), (84.03, 80.62), (74.37, 95.76)],
            [(53.52, 54.06), (70.39, 64.81), (74.77, 74.71), (65.11, 89.86), (49.61, 91.84), (36.12, 83.25)],
            [(-84.06, 30.83), (-67.74, 70.09), (-74.51, 80.71), (-103.91, 61.97)],
            [(-62.44, 73.46), (-67.74, 70.09), (-84.06, 30.83)],
            [(53.52, 54.06), (55.36, 38.16), (58.36, 46.46)],
            [(53.52, 54.06), (36.12, 83.25), (26.44, 98.44), (17.39, 103.34), (-19.56, 118.91), (-32.22, 117.95), (-62.44, 73.46), (-84.06, 30.83), (-80.22, 11.12), (-39.14, -21.91), (-25.13, -30.51), (42.65, 23.65), (55.36, 38.16)],
            [(-80.22, 11.12), (-84.06, 30.83), (-90.25, 26.86)],
            [(-65.25, -12.37), (-80.22, 11.12), (-91.52, 3.92), (-76.56, -19.56)],
            [(61.02, -5.21), (65.77, -12.66), (69.95, -9.98), (65.22, -2.56)],
            [(-80.22, 11.12), (-65.25, -12.37), (-39.14, -21.91)],
            [(42.65, 23.65), (-25.13, -30.51), (-9.31, -55.33), (-0.43, -49.69), (61.02, -5.21)],
            [(-39.14, -21.91), (-65.25, -12.37), (-56.37, -26.31)],
            [(-39.14, -21.91), (-56.37, -26.31), (-58.13, -27.46), (-55.16, -32.11)],
            [(-25.13, -30.51), (-39.14, -21.91), (-31.20, -34.36)],
            [(100.52, -36.46), (100.89, -29.61), (88.00, -9.39), (70.70, -20.39), (75.22, -52.59)],
            [(70.70, -20.39), (65.77, -12.66), (61.02, -5.21), (-0.43, -49.69), (10.59, -67.00)],
            [(75.22, -52.59), (85.11, -81.16), (91.01, -77.38)],
            [(70.70, -20.39), (10.59, -67.00), (25.79, -124.86), (54.46, -106.59), (75.22, -52.59)],
            [(85.11, -81.16), (75.22, -52.59), (54.46, -106.59)],
            [(10.59, -67.00), (-19.27, -86.02), (25.79, -124.86)],
            [(85.11, -81.16), (54.46, -106.59), (70.59, -131.89), (103.91, -110.66)],
    ]
}
