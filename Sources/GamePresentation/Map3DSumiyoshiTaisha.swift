import Map3DMeshData

/// Decision 2041: Sumiyoshi Taisha in Osaka, its way in from the west: the
/// red arched bridge over the sacred pond, the steps and the square-pillared
/// torii, the gates and corridors, the white court and the four main halls
/// (national treasures of 1810) in an L, from the studio's model (outlines
/// © OpenStreetMap contributors, ODbL 1.0; heights from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 8.00 --centre`. The
/// studio measured from the first hall (34.61239, 135.49376); it is
/// registered at the middle of its footprint, 64.49 m west and 1.21 m north
/// of that. The real ground falls 4.3 m from the halls to the bridge, the
/// map's only 1.9 m, so the shrine stands as it was measured on its own
/// levels: the court on the drawn ground, and the approach, the bridge's
/// west end and the pond cut into it (decision 1987's terraces).
enum Map3DSumiyoshiTaisha {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-sumiyoshi-taisha", map: OverseasMap.kansai.packFolder,
        latitude: 34.6124009, longitude: 135.4930530,
        // The 8 m its bases go down, less the 1.25 m its 0 stands over the
        // ground at the registered point: the court's north-eastern corner,
        // where the map's ground is highest, is 0.18 m over it.
        sink: 6.75,
        // hiwadaBark, timberDark, vermilion, vermilionShade, plasterWhite,
        // copperRoof, copperRidge, stoneWarm, stoneGrey, hinokiTread,
        // timberBrown, sand, roofTile, gold; it has no glass.
        palette: [Map3DPalette.arcade, Map3DPalette.signBracket, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.paved, Map3DPalette.embankment, Map3DPalette.patinaGreen, Map3DPalette.limestoneWarm,
                  Map3DPalette.ballast, Map3DPalette.timber, Map3DPalette.shopInterior, Map3DPalette.plaza,
                  Map3DPalette.slateRoofTile, Map3DPalette.slatGold],
        floodlit: [2, 13],
        encoded: encoded,
        // Real buildings within 5 m of it that stay the map's: the
        // purification hall (way 530931817), Omotosha (234736167) and four
        // small ones (1255498128, 1255497608, 530931801, 530430660).
        keeps: [(19.8, 27.3), (12.9, -27.8), (4.9, 21.4), (39.0, 25.5), (97.6, 3.6), (97.4, -9.8)],
        size: (178.10, 63.02, 19.84),
        terraces: terraces + pond)

    /// The pond's water over the model's foot: 1.57 m over the sea by the
    /// survey, 4.82 m under the studio's 0.
    static let water: Float = 3.18

    static let terraces: [Map3DLandmarkTerrace] = [
        // The approach from the foot of the steps down to the bridge.
        .init([(-64.79, 13.64, 4.33), (-65.67, 7.48, 4.33), (-54.51, 5.39, 5.28)], open: [0, 1, 2]),
        .init([(-64.79, 13.64, 4.33), (-54.51, 5.39, 5.28), (-54.51, 12.09, 5.28)], open: [0, 1, 2]),
        .init([(-54.51, 12.09, 5.28), (-54.51, 5.39, 5.28), (-47.61, 3.19, 6.07)], open: [0, 1, 2]),
        .init([(-54.51, 12.09, 5.28), (-47.61, 3.19, 6.07), (-47.61, 12.49, 6.07)], open: [0, 1, 2]),
        // The lowest of the eight steps.
        .init([(-47.83, 3.14, 6.21), (-47.48, 3.14, 6.21), (-47.48, 12.58, 6.21), (-47.83, 12.58, 6.21)], open: [0, 1, 2, 3]),
        .init([(-47.48, 3.14, 6.35), (-47.13, 3.14, 6.35), (-47.13, 12.58, 6.35), (-47.48, 12.58, 6.35)], open: [0, 1, 2, 3]),
        .init([(-47.13, 3.14, 6.50), (-46.79, 3.14, 6.50), (-46.79, 12.58, 6.50), (-47.13, 12.58, 6.50)], open: [0, 1, 2, 3]),
        .init([(-46.79, 3.14, 6.64), (-46.45, 3.14, 6.64), (-46.45, 12.58, 6.64), (-46.79, 12.58, 6.64)], open: [0, 1, 2, 3]),
        // The paving at the bridge's west end.
        .init([(-87.75, 18.42, 4.02), (-89.05, 9.32, 4.02), (-85.83, 10.36, 4.32)], open: [0, 1, 2]),
        .init([(-87.75, 18.42, 4.02), (-85.83, 10.36, 4.32), (-84.95, 16.52, 4.32)], open: [0, 1, 2]),
        // The path from the west down to it.
        .init([(-87.75, 18.42, 4.02), (-89.05, 9.32, 4.02), (-104.89, 11.58, 5.62), (-103.59, 20.68, 5.62)], open: [0, 1, 2, 3], surface: .stone),
    ]

    /// The pond (the map's own lake, way 234511291), up to the stone ends
    /// of the model's paving either side of the bridge, in convex pieces.
    static let pond: [Map3DLandmarkTerrace] = [
        [(-96.71, -43.81), (-101.61, -57.51), (-88.91, -61.01), (-88.41, -51.21), (-88.91, -43.81)],
        [(-50.31, 72.59), (-47.31, 88.29), (-65.91, 90.69), (-53.21, 73.09)],
        [(-88.91, -61.01), (-84.51, -52.61), (-88.41, -51.21)],
        [(-84.01, -17.91), (-73.71, -18.91), (-67.93, 7.19), (-83.11, 16.79), (-83.91, 10.09), (-84.51, 4.59)],
        [(-84.95, 16.52), (-85.83, 10.36), (-83.91, 10.09), (-83.11, 16.79)],
        [(-67.41, 60.89), (-73.71, 61.89), (-77.21, 40.79), (-66.43, 13.89)],
        [(-67.93, 7.19), (-65.67, 7.48), (-64.79, 13.64), (-66.43, 13.89)],
        [(-65.91, 90.69), (-69.31, 75.09), (-64.91, 73.59), (-53.21, 73.09)],
        [(-84.51, 4.59), (-88.91, -0.81), (-98.71, -40.41), (-96.71, -43.81), (-88.91, -43.81), (-85.51, -41.91), (-84.51, -32.61), (-84.01, -17.91)],
        [(-53.21, 73.09), (-64.91, 73.59), (-67.41, 60.89), (-66.43, 13.89)],
        [(-66.43, 13.89), (-77.21, 40.79), (-83.11, 16.79), (-67.93, 7.19)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, water) }, surface: .water) }
}

extension Map3DSumiyoshiTaisha {
    static var encoded: [String: String] { Map3DMeshData.Map3DSumiyoshiTaishaMesh.encoded }
}
