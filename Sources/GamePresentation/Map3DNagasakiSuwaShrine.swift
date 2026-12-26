import Map3DMeshData

/// Decision 1987: Chinzei Taisha Suwa Shrine (鎮西大社諏訪神社) over the east
/// of Nagasaki, home of the Kunchi festival: four stone and concrete torii
/// up a 230 m approach three streets cross, the long stairs of 73 steps with
/// the festival's stands on both sides, the copper-roofed gate between its
/// long wings, the court, the hall of worship and the main shrine 48 m over
/// the tram. Modelled by the local studio on OpenStreetMap's outlines
/// (ODbL), the national elevation data and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 37.00 --centre
/// --deeper-bases=-11.6:1.6,-11.0:1.6,-10.5:1.8,-7.7:3.3,-7.6:1.4,-2.9:2.1`
/// (``encoded``). A registered landmark (decision 895), `jp77` of the sights.
enum Map3DNagasakiSuwaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-chinzei-suwa-shrine", map: "fukuoka",
        // The middle of its footprint, 65.3 m east and 44.1 m south of the
        // studio's origin (32.75416, 129.88172), so every part stands where
        // it was surveyed.
        latitude: 32.7537636, longitude: 129.8824187,
        // The hall's paving 0.9 m over the ground at the studio's origin:
        // the approach then comes out level with the streets across it.
        sink: 20.93,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.patinaGreen, Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.rail, Map3DPalette.steel,
                  Map3DPalette.cityRoof, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paved,
                  Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.embankment, Map3DPalette.heritageBrick,
                  Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.slatGold],
        floodlit: [8, 16, 19],
        encoded: encoded,
        // The houses along both sides of the approach and behind the gate,
        // which stand within a cell of it.
        keeps: [(13.9, 46.8), (26.2, 3.9), (52.5, -23.7), (57.7, -32.2), (36.0, -40.9), (44.1, -50.3), (49.6, -56.5),
                (54.1, -63.6), (71.6, -77.1), (80.1, -88.7), (97.8, -72.3)],
        // 17.3 m over the hall's paving to the main shrine's ridge.
        size: (202.60, 194.92, 54.30),
        terraces: terraces)

    /// Its terraces, stairs and approach, highest first
    /// (``Map3DLandmarkRegistration/terraces``); the three streets run
    /// between them.
    static let terraces: [Map3DLandmarkTerrace] = [
        // 本殿
        .init([(-83.65, 85.15, 45.70), (-66.54, 68.04, 45.70), (-54.23, 80.35, 45.70), (-71.34, 97.46, 45.70)]),
        // 社務所
        .init([(-101.30, 19.10, 37.30), (-92.40, 14.33, 37.30), (-89.09, 20.50, 37.30)]),
        .init([(-89.09, 20.50, 37.30), (-82.57, 17.00, 37.30), (-76.12, 26.48, 37.30)]),
        .init([(-101.30, 19.10, 37.30), (-89.09, 20.50, 37.30), (-76.12, 26.48, 37.30)]),
        .init([(-76.12, 26.48, 37.30), (-69.07, 22.70, 37.30), (-59.26, 32.76, 37.30)]),
        .init([(-56.02, 38.57, 37.30), (-76.86, 50.71, 37.30), (-80.03, 44.80, 37.30)]),
        .init([(-80.03, 44.80, 37.30), (-85.85, 47.92, 37.30), (-101.30, 19.10, 37.30)]),
        .init([(-56.02, 38.57, 37.30), (-80.03, 44.80, 37.30), (-101.30, 19.10, 37.30), (-76.12, 26.48, 37.30), (-59.26, 32.76, 37.30)]),
        // 拜殿前石坪
        .init([(-47.23, 38.13, 37.00), (-31.67, 53.69, 37.00), (-32.31, 54.33, 37.00)]),
        .init([(-32.31, 54.33, 37.00), (-18.03, 68.61, 37.00), (-27.64, 78.22, 37.00), (-36.55, 69.31, 37.00)]),
        .init([(-32.31, 54.33, 37.00), (-36.55, 69.31, 37.00), (-42.77, 75.53, 37.00), (-63.70, 54.60, 37.00), (-47.23, 38.13, 37.00)]),
        // 拜殿南側
        .init([(-60.74, 33.82, 36.92), (-54.80, 27.88, 36.92), (-45.68, 37.00, 36.92), (-51.62, 42.94, 36.92)]),
        // 中庭
        .init([(-59.67, 29.51, 32.70), (-37.25, 7.09, 32.70), (-0.06, 44.28, 32.70), (-22.48, 66.70, 32.70)]),
        // 大門
        .init([(-42.28, 8.44, 32.86), (-36.34, 2.50, 32.86), (-4.45, 34.39, 32.86), (-10.39, 40.33, 32.86)]),
        // 東北社殿
        .init([(-9.61, 46.41, 32.86), (-2.64, 39.44, 32.86), (9.13, 51.21, 32.86), (2.16, 58.18, 32.86)]),
        // 東北社殿西翼
        .init([(-19.44, 62.52, 32.94), (-5.58, 48.66, 32.94), (-0.34, 53.90, 32.94), (-9.39, 62.95, 32.94)]),
        .init([(-11.30, 70.66, 32.94), (-19.44, 62.52, 32.94), (-9.39, 62.95, 32.94), (-6.49, 65.85, 32.94)]),
        // 長坂
        .init([(-17.07, 21.77, 32.70), (-12.05, 26.79, 32.70), (2.59, 12.15, 21.26), (-2.43, 7.13, 21.26)]),
        // 看台
        .init([(-23.61, 11.11, 28.20), (-15.01, 19.71, 28.20), (-2.94, 7.64, 21.20), (-11.54, -0.96, 21.20)]),
        .init([(-9.99, 24.73, 28.20), (3.55, 38.27, 28.20), (15.62, 26.20, 21.20), (2.08, 12.66, 21.20)]),
        // 長坂下石坪
        .init([(-12.30, -0.48, 21.26), (-9.19, -3.59, 21.26), (18.25, 23.85, 21.26), (15.14, 26.96, 21.26)], open: [1]),
        // 四之鳥居段
        .init([(1.71, -0.05, 20.60), (9.34, 7.58, 20.60), (16.98, -0.06, 20.60), (9.35, -7.69, 20.60)], open: [0]),
        .init([(9.35, -7.69, 20.42), (16.98, -0.06, 20.42), (23.48, -6.56, 16.02), (15.85, -14.19, 16.02)]),
        .init([(15.85, -14.19, 16.02), (23.48, -6.56, 16.02), (27.58, -10.66, 16.02), (19.95, -18.29, 16.02)]),
        .init([(19.95, -18.29, 15.85), (27.58, -10.66, 15.85), (29.00, -12.08, 14.98), (21.37, -19.71, 14.98)]),
        .init([(21.37, -19.71, 14.98), (29.00, -12.08, 14.98), (36.14, -19.22, 14.08), (28.51, -26.85, 14.08)], open: [2]),
        // 三之鳥居段
        .init([(34.52, -32.72, 12.60), (41.73, -25.51, 12.60), (42.51, -26.29, 12.60), (35.30, -33.50, 12.60)], open: [0]),
        .init([(35.30, -33.50, 12.45), (42.51, -26.29, 12.45), (48.59, -32.37, 10.20), (41.38, -39.58, 10.20)]),
        .init([(41.38, -39.58, 10.20), (48.59, -32.37, 10.20), (52.69, -36.47, 10.20), (45.48, -43.68, 10.20)]),
        .init([(45.48, -43.68, 10.20), (52.69, -36.47, 10.20), (64.57, -48.35, 8.88), (57.36, -55.56, 8.88)]),
        .init([(57.36, -55.56, 8.88), (64.57, -48.35, 8.88), (67.54, -51.32, 8.88), (60.33, -58.53, 8.88)]),
        .init([(60.33, -58.53, 8.73), (67.54, -51.32, 8.73), (68.39, -52.17, 8.28), (61.18, -59.38, 8.28)]),
        .init([(61.18, -59.38, 8.28), (68.39, -52.17, 8.28), (72.56, -56.34, 7.92), (65.35, -63.55, 7.92)], open: [2]),
        // 二之、一之鳥居段
        .init([(70.42, -68.95, 7.32), (78.17, -62.64, 7.32), (81.33, -66.52, 7.32), (73.57, -72.83, 7.32)], open: [0]),
        .init([(73.57, -72.83, 7.15), (81.33, -66.52, 7.15), (86.63, -73.03, 5.60), (78.88, -79.34, 5.60)]),
        .init([(78.88, -79.34, 5.60), (86.63, -73.03, 5.60), (89.79, -76.91, 5.60), (82.03, -83.22, 5.60)]),
        .init([(82.03, -83.22, 5.43), (89.79, -76.91, 5.43), (95.72, -84.20, 3.40), (87.97, -90.51, 3.40)]),
        .init([(87.97, -90.51, 3.40), (95.72, -84.20, 3.40), (101.53, -91.34, 2.52), (93.77, -97.65, 2.52)], open: [2]),
    ]
}

extension Map3DNagasakiSuwaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiSuwaShrineMesh.encoded }
}
