import Map3DMeshData

/// Decision 1993: Yasaka Shrine in Kyoto, the whole precinct on the slope of
/// Higashiyama: the main hall, the dance hall, the west and south gates and
/// the small shrines round them, from the studio's model (outlines
/// © OpenStreetMap contributors, ODbL 1.0; heights from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 10.00 --centre`. The
/// studio measured from the middle of the main hall (35.00361, 135.77861);
/// it is registered at the middle of its footprint, 21.57 m west and 19.72 m
/// south of that, where the drawn ground is 0.53 m lower, hence a `sink` of
/// 9.47 and not 10: the main hall's datum is on the ground at the hall.
/// Its paving is level or evenly sloping piece by piece, and the hillside
/// is cut away where it lies over them.
enum Map3DYasakaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-yasaka-shrine", map: OverseasMap.kansai.packFolder,
        latitude: 35.0034330, longitude: 135.7783735,
        sink: 9.47,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.trunk, Map3DPalette.timber,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.cityRoof,
                  Map3DPalette.tunnelLining, Map3DPalette.patinaGreen, Map3DPalette.embankment, Map3DPalette.ground,
                  Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm,
                  Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.slatGold],
        floodlit: [0, 20],
        encoded: encoded,
        // Four neighbours the precinct bends round, 0.6 m from it at the nearest
        // (ways 328903225, 466400446, 466400427 and 466400419).
        keeps: [(30, -47), (56.2, -43.7), (-76, -19), (-87, -10)],
        size: (186.86, 146.47, 25.21),
        terraces: terraces)

    static let terraces: [Map3DLandmarkTerrace] = [
        // The stairs up from the street to the west gate.
        .init([(-89.79, 28.81, 2.29), (-84.89, 28.30, 4.08), (-83.72, 39.23, 4.08), (-88.63, 39.75, 2.29)], open: [3]),
        .init([(-84.89, 28.30, 4.34), (-83.27, 28.12, 4.34), (-82.10, 39.05, 4.34), (-83.72, 39.23, 4.34)]),
        // Under the west gate and its wings.
        .init([(-86.31, 25.32, 4.59), (-87.00, 18.86, 4.59), (-73.77, 17.45, 4.59), (-83.82, 25.06, 4.59)]),
        .init([(-83.82, 25.06, 4.59), (-73.77, 17.45, 4.59), (-70.56, 47.48, 4.59), (-81.99, 42.16, 4.59)]),
        .init([(-81.99, 42.16, 4.59), (-70.56, 47.48, 4.59), (-83.79, 48.89, 4.59), (-84.48, 42.44, 4.59)]),
        // The west water pavilion.
        .init([(-67.91, 39.05, 5.59), (-62.53, 38.52, 5.59), (-62.25, 41.42, 5.59), (-67.63, 41.95, 5.59)]),
        // The hall of votive pictures.
        .init([(-56.46, 58.36, 7.24), (-32.01, 61.14, 7.24), (-32.94, 69.30, 7.24), (-57.39, 66.50, 7.24)]),
        // Eki Shrine.
        .init([(-44.55, 25.39, 7.30), (-36.34, 26.57, 7.30), (-37.37, 33.70, 7.30), (-45.58, 32.52, 7.30)]),
        // The court.
        .init([(-1.32, -11.38, 10.18), (27.08, -13.76, 10.18), (44.52, 9.87, 10.18), (46.76, 36.56, 10.18), (-2.47, 40.70, 10.18)]),
        // The path to the south gate and its stairs.
        .init([(10.28, -11.86, 10.19), (17.59, -27.51, 10.19), (18.85, -12.57, 10.19)]),
        .init([(10.28, -11.86, 10.29), (9.02, -26.79, 10.29), (17.59, -27.51, 10.29)]),
        .init([(10.38, -26.57, 10.38), (10.12, -29.85, 10.97), (16.30, -30.35, 10.97), (16.56, -27.07, 10.38)]),
        .init([(10.12, -29.85, 11.08), (9.99, -31.38, 11.08), (16.17, -31.88, 11.08), (16.30, -30.35, 11.08)]),
        // The south water pavilion.
        .init([(1.09, -27.97, 10.60), (5.72, -28.32, 10.60), (5.97, -25.06, 10.60), (1.34, -24.71, 10.60)]),
        // The south gate.
        .init([(-2.08, -43.08, 11.20), (22.54, -45.05, 11.20), (23.57, -32.25, 11.20), (-1.05, -30.26, 11.20)]),
        // The south approach.
        .init([(11.44, -43.56, 11.70), (9.08, -72.86, 11.70), (13.66, -73.23, 11.70), (16.02, -43.92, 11.70)]),
    ]
}

extension Map3DYasakaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DYasakaShrineMesh.encoded }
}
