import Map3DMeshData

/// The Taichung International Convention and Exhibition Center (臺中國際會展中心) at
/// Shuinan, decision 2515: one waving roof 417 m long over the long hall and
/// the round one, its panels of solar cells, the trusses along its edges, the
/// crossed struts that open like a tree round the round hall, the terrace with
/// its five openings and the ramp that bends down from it, the author's own
/// model. Its outline and place © OpenStreetMap contributors, way 1305878545,
/// ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 21.70909 --raise 2.2 --centre
/// --wide-roofs-as railTop:roof:20 --pack`: the middle of its footprint is
/// 17.46 m east and 1.34 m north of the studio's origin, and its place here is
/// moved as much.
///
/// The skybridge comes onto its terrace (``Map3DShuinanSkybridge``), so it is
/// laid from the bridge (``Map3DLandmarkGroups``).
enum Map3DTaichungConventionCenter {
    static let latitude = 24.19383772796609, longitude = 120.65178870729916

    /// The ground round it level at 112 m, the studio's 0: its terrace is
    /// then 119.12 m up, where the skybridge comes onto it.
    static let ground = Map3DSurveyedGround(
        id: "tw-landmark-taichung-convention-center", latitude: latitude, longitude: longitude, corners: [],
        level: (height: 112, outline: [
            (-191.47, -132.14), (140.06, -7.71), (197.8, 24.54), (197.84, 26.01), (197.62, 26.55), (156.28, 130.4), (156.07, 130.89),
            (155.21, 131.78), (154.36, 131.79), (139.54, 126.18), (-79.48, 43.05), (-141.78, 18.24), (-196.77, -7.76), (-197.43, -8.49),
            (-198.15, -9.79), (-196.93, -118.69), (-192.04, -130.94),
        ]))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-convention-center", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.2,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.rail, Map3DPalette.railTop,
            Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tunnelLining,
        ],
        glass: [2],
        // Its trusses, struts and the edges of its terrace; the wide panels of
        // the same metal on its roof are of the roof's, and stay dark.
        floodlit: [4],
        source: .packed(Map3DTaichungConventionCenterMesh.self),
        body: [
            (-190.78, -130.44), (139.5, -6.48), (196.47, 25.34), (196.48, 25.77), (155.03, 129.89), (154.6, 130.44), (140.02, 124.92),
            (-78.99, 41.79), (-141.24, 17.01), (-195.95, -8.87), (-196.8, -10.14), (-195.58, -118.42),
        ],
        size: (392.86, 260.77, 47.13),
        clearsProps: true)
}
