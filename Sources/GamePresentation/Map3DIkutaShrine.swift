import Map3DMeshData

/// Decision 2073: Ikuta Shrine in Kobe, the whole precinct north of
/// Sannomiya: the approach from the street under the plain torii and the
/// great red one, the red gate with its green roof, the court and the
/// worship hall with its wave-shaped gable, the main hall behind it, the
/// row of 22 red torii up to the Inari shrine, the wood of Ikuta and its
/// pond, from the studio's model (outlines © OpenStreetMap contributors,
/// ODbL 1.0; heights from the Geospatial Information Authority of Japan's
/// elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 5.2 --centre`. The
/// studio measured from the middle of the court (34.6946474, 135.1907414);
/// it is registered at the middle of its footprint, 20.48 m west and
/// 12.23 m north of that, where the drawn ground is as high as the court's
/// paving should lie, so all of its paving and every step is over the
/// ground. The pond alone is lower than the ground round it.
enum Map3DIkutaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-ikuta-shrine", map: OverseasMap.kansai.packFolder,
        latitude: 34.6947576, longitude: 135.1905169,
        sink: 5.2,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.embankment, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.portal,
                  Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.timber,
                  Map3DPalette.trunk, Map3DPalette.water],
        // paneSky: the windows of the offices, the assembly hall and the tea house.
        glass: [7], floodlit: [13, 17],
        encoded: encoded,
        // The two-storey house on the precinct's eastern edge (way
        // 1424613450), of which the studio built the part inside it.
        replaces: [(east: 62.3, north: -41.7)],
        // The neighbours within 1.4 m of it, north of the Inari shrine's
        // hall and south of the shop (ways 319177924 and 315897864).
        keeps: [(east: 30.0, north: 71.2), (east: 62.3, north: -87.6)],
        size: (144.40, 191.36, 27.50),
        terraces: pond)

    /// The pond's water over the model's foot: the level the studio
    /// surveyed, a hand's breadth over its own sheet of it, which this one
    /// lies in the place of.
    static let water: Float = 5.55

    /// The pond of Ikuta (the map's own lake, relation 9408550) round its
    /// island, in convex pieces, its banks as high as the ground.
    static let pond: [Map3DLandmarkTerrace] = [
        [(-52.87, 9.94), (-46.02, 21.68), (-45.53, 16.79)],
        [(-46.02, 21.68), (-52.87, 9.94), (-43.57, 26.09)],
        [(-42.60, 12.88), (-52.87, 9.94), (-45.53, 16.79)],
        [(-42.11, 26.09), (-46.02, 21.68), (-43.57, 26.09)],
        [(-17.15, -8.65), (-27.92, -14.03), (-32.32, -6.21), (-34.28, 12.39), (-29.87, 16.79), (-22.53, 18.26), (-15.68, -5.72)],
        [(-40.15, -10.61), (-52.87, 9.94), (-42.60, 12.88), (-34.28, 12.39), (-32.32, -6.21)],
        [(-30.85, 20.71), (-22.53, 18.26), (-29.87, 16.79), (-30.85, 19.24)],
        [(-30.85, 19.24), (-38.68, 26.09), (-37.70, 27.07), (-30.85, 20.71)],
        [(-37.70, 27.07), (-38.68, 26.09), (-42.11, 26.09), (-43.57, 26.09), (-41.62, 27.56)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, water) }, open: Set(ring.indices), surface: .water) }
}

extension Map3DIkutaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DIkutaShrineMesh.encoded }
}
