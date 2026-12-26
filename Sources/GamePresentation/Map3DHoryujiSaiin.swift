import Map3DMeshData

/// Decision 2155: the western precinct (Saiin Garan) of Horyuji (法隆寺) at
/// Ikaruga, Nara, the oldest wooden buildings standing: the main hall, the
/// five-storied pagoda, the middle gate, the cloister round them, the great
/// lecture hall, the belfry and the sutra store, and the white gravel court
/// between them, from the studio's model (outlines © OpenStreetMap
/// contributors, ODbL 1.0; heights from the Geospatial Information Authority
/// of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.0 --centre`. The
/// studio measured from the middle of the court (34.614340, 135.734260) and
/// its heights from the gravel, 59.25 m over the sea; it is registered at
/// the middle of its footprint, 2.67 m east and 2.55 m north of that, so
/// every building stands on its own outline.
enum Map3DHoryujiSaiin {
    static let latitude = 34.6143630, longitude = 135.7342893

    /// The 64 m corners under the precinct, fitted to the elevation tiles:
    /// as the map had it the ground fell 9 m from its north-western corner to
    /// its south-eastern one, where the real court is level. The pond south-east
    /// of the middle gate is half a cell across; the coarse water made the whole
    /// cell a lake 3 m too low, under the court's corner.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-horyuji-saiin", latitude: latitude, longitude: longitude, corners: [
        (-95.1, 70.8, 67.7), (-31.1, 70.8, 63.4), (32.9, 70.8, 61.3), (96.9, 70.8, 57.1),
        (-95.1, 6.8, 61.8), (-31.1, 6.8, 57.7), (32.9, 6.8, 58.5), (96.9, 6.8, 56.5),
        (-95.1, -57.2, 59.1), (-31.1, -57.2, 57.8), (32.9, -57.2, 57.1), (96.9, -57.2, 55.5),
        (-95.1, -121.2, 54.9), (-31.1, -121.2, 55.4), (32.9, -121.2, 54.4), (96.9, -121.2, 53.4),
    ], land: [(64.9, -89.2)])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-horyuji-saiin", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // The gravel is 3 m over the model's foot; the fitted ground at its
        // middle, out of sight under the gravel, is 1.31 m lower.
        sink: 1.69,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.concrete, Map3DPalette.terrazzo, Map3DPalette.patinaGreen, Map3DPalette.trunk, Map3DPalette.embankment,
            Map3DPalette.limestoneWarm, Map3DPalette.portal, Map3DPalette.paved, Map3DPalette.arcade, Map3DPalette.shopInterior,
            Map3DPalette.heritageBrick, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.slatGold,
        ],
        floodlit: [7, 10, 13],
        encoded: encoded,
        // A hut 1.4 m from the eastern cloister (way 809901312).
        keeps: [(52.8, -22.4)],
        size: (103.17, 114.07, 35.50),
        terraces: court + slopes)

    /// The ground under the northern half of the court and its buildings, a
    /// hand lower than the gravel, or grass would stand in it.
    private static let court: [Map3DLandmarkTerrace] = ([
        [(-43.33, 10.89, 2.83), (-28.95, 38.52, 2.83), (-47.15, 35.72, 2.83)],
        [(8.19, 44.50, 2.83), (6.35, 56.48, 2.83), (-30.84, 50.75, 2.83)],
        [(8.19, 44.50, 2.83), (32.26, 23.85, 2.83), (28.60, 47.64, 2.83)],
        [(32.26, 23.85, 2.83), (50.38, -39.39, 2.83), (40.45, 25.11, 2.83)],
        [(-43.33, 10.89, 2.83), (-51.00, 9.71, 2.83), (-41.14, -54.38, 2.83)],
        [(-30.84, 50.75, 2.83), (-28.95, 38.52, 2.83), (8.19, 44.50, 2.83)],
        [(11.63, -45.33, 2.83), (50.38, -39.39, 2.83), (32.26, 23.85, 2.83)],
        [(-41.14, -54.38, 2.83), (-5.26, -48.86, 2.83), (-43.33, 10.89, 2.83)],
        [(-28.95, 38.52, 2.83), (-43.33, 10.89, 2.83), (8.19, 44.50, 2.83)],
        [(-43.33, 10.89, 2.83), (11.63, -45.33, 2.83), (32.26, 23.85, 2.83)],
        [(11.63, -45.33, 2.83), (-43.33, 10.89, 2.83), (-5.26, -48.86, 2.83)],
        [(32.26, 23.85, 2.83), (8.19, 44.50, 2.83), (-43.33, 10.89, 2.83)],
    ] as [[(x: Float, y: Float, z: Float)]]).map { Map3DLandmarkTerrace($0, surface: .gravel) }

    /// The slopes from the foot of the northern cloister and the lecture hall
    /// up to the higher ground behind them: their points, metres east and
    /// north of the middle and over the model's foot, and their triangles.
    private static let bank: [Float] = [
        -46.19, 29.51, 3.10, -47.15, 35.72, 3.10, -50.18, 32.44, 5.36, -45.07, 39.58, 5.65, -51.14, 38.65, 5.98, -35.02, 37.59, 3.10,
        -28.95, 38.52, 4.33, -32.94, 41.45, 5.01, -30.84, 50.75, 4.33, -28.53, 54.65, 6.09, -34.83, 53.68, 6.22, -3.32, 58.53, 6.05,
        -9.62, 57.56, 6.21, -6.05, 54.57, 4.33, 0.15, 55.53, 4.33, 6.35, 56.48, 4.33, 2.98, 59.50, 5.89, 10.20, 54.48, 5.43,
        9.28, 60.47, 5.72, 21.80, 46.59, 3.10, 28.60, 47.64, 3.10, 24.73, 50.58, 4.78, 32.45, 45.68, 4.31, 31.53, 51.63, 4.60,
        31.35, 29.80, 3.10, 35.19, 27.84, 3.45, 34.28, 33.79, 3.74, 32.26, 23.85, 3.10, 33.36, 39.74, 4.03, 29.52, 41.69, 3.10,
        17.92, 49.54, 4.96, 11.12, 48.49, 5.14, 14.99, 45.55, 3.10, 7.27, 50.49, 4.33, 8.19, 44.50, 4.33, -15.93, 56.59, 6.38,
        -22.23, 55.62, 6.26, -18.44, 52.66, 4.33, -24.64, 51.71, 4.33, -29.89, 44.64, 4.33, -41.08, 36.65, 3.10, -49.23, 26.24, 4.75,
        -45.24, 23.31, 3.10, -47.32, 13.82, 3.48, -43.33, 10.89, 3.10, -44.28, 17.10, 3.10, -51.15, 13.23, 3.67, -51.00, 9.71, 3.10,
        -47.16, 10.30, 3.10, -54.99, 12.64, 3.87, 36.36, 24.48, 3.10, -48.27, 20.03, 4.12, -54.00, 6.18, 3.27, -50.01, 3.30, 3.10,
        -39.01, 40.52, 5.33, -33.88, 47.56, 5.61, -12.25, 53.62, 4.33, 30.43, 35.75, 3.10, 40.45, 25.11, 3.10, 39.29, 28.47, 3.35,
    ]
    private static let bankTriangles: [Int] = [
        0, 1, 2, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 15, 17, 18, 19, 20, 21, 20, 22, 23, 24, 25, 26,
        25, 24, 27, 28, 22, 29, 30, 31, 32, 31, 33, 34, 35, 36, 37, 36, 9, 38, 7, 6, 39, 3, 1, 40, 41, 42, 0, 43, 44, 45,
        46, 47, 48, 47, 46, 49, 13, 14, 11, 27, 50, 25, 51, 43, 45, 49, 52, 47, 53, 47, 52, 45, 42, 51, 41, 51, 42, 2, 41, 0,
        4, 2, 1, 54, 3, 40, 40, 5, 54, 7, 54, 5, 55, 7, 39, 39, 8, 55, 10, 55, 8, 38, 9, 8, 38, 37, 36, 37, 56, 35,
        12, 35, 56, 56, 13, 12, 16, 11, 14, 18, 16, 15, 33, 17, 15, 33, 31, 17, 34, 32, 31, 32, 19, 30, 21, 30, 19, 23, 21, 20,
        29, 22, 20, 29, 57, 28, 50, 58, 59, 26, 28, 57, 59, 25, 50, 57, 24, 26,
    ]
    private static var slopes: [Map3DLandmarkTerrace] {
        stride(from: 0, to: bankTriangles.count, by: 3).map { at in
            Map3DLandmarkTerrace(bankTriangles[at..<(at + 3)].map { (bank[$0 * 3], bank[$0 * 3 + 1], bank[$0 * 3 + 2]) }, surface: .gravel)
        }
    }
}

extension Map3DHoryujiSaiin {
    static var encoded: [String: String] { Map3DMeshData.Map3DHoryujiSaiinMesh.encoded }
}
