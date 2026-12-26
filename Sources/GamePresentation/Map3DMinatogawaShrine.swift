import Map3DMeshData

/// Decision 2053: Minatogawa Shrine in Kobe, the whole precinct: the brown
/// gate of 1942 with its stone lanterns, the long paved approach under the
/// great torii, the court and its steps, the grey-roofed main hall of 1952,
/// the green-roofed offices and the row of twelve red torii, from the
/// studio's model (outlines © OpenStreetMap contributors, ODbL 1.0; heights
/// from the Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4.0 --centre`. The studio
/// measured from a point on the approach (34.6813599, 135.1757060); it is
/// registered at the middle of its footprint, 2.45 m east and 0.26 m south
/// of that. The real ground rises 1 m at the court's steps and lies flat
/// before them, the map's rises evenly all the way, so the shrine stands
/// half a metre up on its own levels and what the map still has over the
/// court and the approach's end is cut away (decision 1987's terraces).
enum Map3DMinatogawaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-minatogawa-shrine", map: OverseasMap.kansai.packFolder,
        latitude: 34.6813576, longitude: 135.1757329,
        // The 4 m its bases go down, less the half metre its 0 stands over
        // the ground at the registered point.
        sink: 3.50,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
                  Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
                  Map3DPalette.trunk],
        // paneSky: the windows of the offices and the assembly hall.
        glass: [5], floodlit: [10, 15],
        encoded: encoded,
        size: (180.18, 201.75, 17.66),
        terraces: terraces)

    static let terraces: [Map3DLandmarkTerrace] = [
        // The approach's upper end, its gravel strips with it.
        .init([(-5.17, -1.79, 3.96), (0.27, 2.29, 3.96), (-14.73, 22.29, 4.15), (-20.17, 18.21, 4.15)], open: [0, 1, 2, 3]),
        // The court before the steps, round the fenced tree and beyond.
        .init([(-22.25, 16.65, 4.29), (-12.65, 23.86, 4.29), (-16.79, 29.37, 4.29), (-26.39, 22.18, 4.29)], open: [0, 1, 2, 3]),
        .init([(-28.71, 20.43, 4.36), (-14.47, 31.11, 4.36), (-20.98, 39.80, 4.36), (-35.22, 29.12, 4.36)], open: [0, 1, 2, 3]),
        // The lowest four of its six steps.
        .init([(-35.30, 29.06, 4.55), (-20.90, 39.86, 4.55), (-21.11, 40.14, 4.55), (-35.51, 29.34, 4.55)], open: [0, 1, 2, 3]),
        .init([(-35.51, 29.34, 4.72), (-21.11, 40.14, 4.72), (-21.32, 40.42, 4.72), (-35.72, 29.62, 4.72)], open: [0, 1, 2, 3]),
        .init([(-35.72, 29.62, 4.89), (-21.32, 40.42, 4.89), (-21.53, 40.70, 4.89), (-35.93, 29.90, 4.89)], open: [0, 1, 2, 3]),
        .init([(-35.93, 29.89, 5.06), (-21.53, 40.70, 5.06), (-21.74, 40.98, 5.06), (-36.14, 30.18, 5.06)], open: [0, 1, 2, 3]),
    ]
}

extension Map3DMinatogawaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DMinatogawaShrineMesh.encoded }
}
