import Map3DMeshData

/// Decision 1987: Sōfuku-ji (長崎崇福寺, 1629) in Kajiyamachi, Nagasaki, the
/// oldest of the Ming-style temples the city's Chinese merchants built: the
/// red Ryūgū gate at the foot of the hill, the long stone stairs that turn
/// up to the First Gate, the court, the Main Hall, the Maso Hall and the
/// founder's hall against the hillside. Modelled by the local studio on
/// OpenStreetMap's outlines (ODbL), the national elevation data and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 16.00 --centre --deeper-bases=-7.4:0.6` (``encoded``). A registered
/// landmark (decision 895), `jp76` of the sights.
enum Map3DNagasakiSofukuji {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-sofukuji-nagasaki", map: "fukuoka",
        // The middle of its footprint, 23.8 m west and 13.3 m south of the
        // studio's origin (32.7425588, 129.8835169), so every part stands
        // where it was surveyed.
        latitude: 32.7424393, longitude: 129.8832622,
        // The street outside its gate is 16 m under its hall's paving; the
        // ground at its middle, on the stairs, 9.3 m over that street.
        sink: 9.30,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.slateRoofTile,
                  Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.cityRoof, Map3DPalette.signBracket, Map3DPalette.paved,
                  Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.slatGold],
        floodlit: [0, 8, 17],
        encoded: encoded,
        // The house beside the abbot's lodgings (way 716597807), its own.
        keeps: [(13.9, -25.9)],
        // 13 m over the hall's paving to the ridge of its roof.
        size: (106.01, 77.64, 29.04),
        terraces: terraces)

    /// Its nine terraces and the stairs between them, lowest first
    /// (``Map3DLandmarkRegistration/terraces``).
    static let terraces: [Map3DLandmarkTerrace] = [
        // 前庭
        .init([(-53.00, 16.16, 2.58), (-47.25, 6.08, 2.58), (-44.17, 7.84, 2.58)]),
        .init([(-44.17, 7.84, 2.58), (-39.92, 0.42, 2.58), (-32.92, 4.42, 2.58)]),
        .init([(-53.00, 16.16, 2.58), (-44.17, 7.84, 2.58), (-32.92, 4.42, 2.58), (-37.16, 11.84, 2.58)]),
        .init([(-53.00, 16.16, 2.58), (-37.16, 11.84, 2.58), (-35.20, 12.96, 2.58), (-40.97, 23.04, 2.58)], open: [3]),
        // 山門前石階
        .init([(-49.92, 19.87, 1.25), (-45.73, 22.27, 1.25), (-44.89, 20.80, 2.25), (-49.09, 18.40, 2.25)], open: [0]),
        // 下段石階
        .init([(-35.58, 3.59, 2.58), (-35.58, 7.19, 2.58), (-29.39, 7.19, 4.51), (-29.39, 3.59, 4.51)]),
        // 轉折平台
        .init([(-29.39, 3.09, 4.90), (-26.39, 3.09, 4.90), (-26.39, 8.09, 4.90), (-29.39, 8.09, 4.90)]),
        // 長石階
        .init([(-26.89, 4.57, 4.90), (-24.50, 5.85, 6.25), (-26.09, 8.85, 6.25), (-28.50, 7.57, 4.90)]),
        .init([(-24.50, 5.85, 6.45), (-21.50, 7.45, 6.65), (-23.09, 10.45, 6.65), (-26.09, 8.85, 6.45)]),
        .init([(-21.50, 7.45, 6.65), (-10.69, 13.21, 11.65), (-12.29, 16.21, 11.65), (-23.09, 10.45, 6.65)]),
        .init([(-10.69, 13.21, 11.85), (-7.09, 15.13, 12.78), (-8.69, 18.13, 12.78), (-12.29, 16.21, 11.85)]),
        // 第一峰門前平台
        .init([(-7.33, 14.17, 12.78), (-0.29, 16.99, 12.78), (-3.34, 24.64, 12.78), (-10.39, 21.82, 12.78)]),
        // 中庭
        .init([(25.75, -8.79, 14.80), (13.67, 21.41, 14.80), (9.77, 19.85, 14.80)]),
        .init([(9.77, 19.85, 14.80), (6.83, 27.20, 14.80), (3.88, 26.02, 14.80)]),
        .init([(3.88, 26.02, 14.80), (-1.24, 38.82, 14.80), (-8.50, 35.92, 14.80)]),
        .init([(-4.75, 10.91, 14.80), (6.25, -16.59, 14.80), (25.75, -8.79, 14.80), (0.64, 13.07, 14.80)]),
        .init([(-8.50, 35.92, 14.80), (0.64, 13.07, 14.80), (25.75, -8.79, 14.80), (9.77, 19.85, 14.80), (3.88, 26.02, 14.80)]),
        // 庭園
        .init([(11.28, 17.38, 15.88), (28.68, 24.34, 15.88), (26.76, 29.14, 15.88), (9.36, 22.18, 15.88)]),
        // 大殿平台
        .init([(24.88, -9.66, 15.98), (44.42, -1.84, 15.98), (33.06, 26.56, 15.98), (13.52, 18.74, 15.98)]),
        // 媽祖堂
        .init([(39.80, -2.76, 17.02), (53.01, 2.52, 17.02), (48.89, 12.82, 17.02), (35.69, 7.54, 17.02)]),
        // 開山堂
        .init([(39.45, 8.58, 17.64), (49.64, 12.66, 17.64), (39.66, 37.61, 17.64), (29.47, 33.53, 17.64)]),
        // 方丈
        .init([(23.23, -11.89, 16.25), (19.77, -13.28, 16.25), (23.55, -22.52, 16.25)]),
        .init([(37.94, -5.95, 16.25), (37.10, -3.98, 16.25), (22.48, -10.10, 16.25), (23.23, -11.89, 16.25)]),
        .init([(37.94, -5.95, 16.25), (23.23, -11.89, 16.25), (23.55, -22.52, 16.25), (24.90, -21.98, 16.25)]),
        .init([(37.94, -5.95, 16.25), (24.90, -21.98, 16.25), (30.00, -34.10, 16.25), (39.06, -30.34, 16.25)]),
        .init([(50.73, -35.51, 16.25), (45.42, -22.39, 16.25), (37.94, -5.95, 16.25), (39.06, -30.34, 16.25), (42.48, -38.80, 16.25)]),
        .init([(37.94, -5.95, 16.25), (45.42, -22.39, 16.25), (50.28, -20.38, 16.25), (47.19, -13.00, 16.25)]),
        .init([(37.94, -5.95, 16.25), (47.19, -13.00, 16.25), (49.55, -12.05, 16.25), (45.76, -2.80, 16.25)]),
    ]
}

extension Map3DNagasakiSofukuji {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiSofukujiMesh.encoded }
}
