import Map3DMeshData

/// The Kwun Yum Temple (觀音廟) on Station Lane in Hung Hom, decision 2550, of
/// 1873: a porch of granite columns with red screens and plain lanterns, a
/// ridge of glazed figures between gables shaped like a wok's ears, a small
/// roof over its incense court and the main hall behind, all under grey tiles,
/// from the author's own model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 184575603, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --pack`: the model's
/// origin is the middle of its footprint already, within 0.3 m. Its right wall
/// is 7 mm from the school beside it, so the place keeps every digit.
enum Map3DHKHungHomKwunYumTemple {
    static let latitude = 22.308055722547344, longitude = 114.18578614281137

    /// The ground as the map has it, kept so when the tunnels near it are laid
    /// too: they give the cells over them back to the world's whole metres, and
    /// the temple would go down 2 m with its street.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-hung-hom-kwun-yum-temple", latitude: latitude, longitude: longitude, corners: [
            (-65.78, 44.05, 9.86), (-1.78, 44.05, 9.612), (62.22, 44.05, 9.119),
            (-65.78, -19.95, 7.684), (-1.78, -19.95, 7.701), (62.22, -19.95, 7.71),
        ])
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-hung-hom-kwun-yum-temple", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.22,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.patinaGreen,
            Map3DPalette.plaza, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.trainRed, Map3DPalette.tunnelLining,
        ],
        glass: [10], floodlit: [3, 9],
        source: .packed(Map3DHKHungHomKwunYumTempleMesh.self),
        replaces: [(-1, 0.04)],
        // The school to its right, a house behind its left corner and two small ones at its back.
        keeps: [(15.16, -13.08), (-18.91, 14.04), (5.42, 13.3), (-6.32, 13.44)],
        body: [
            (2.61, -12.3), (2.34, -12.14), (-12.83, -2.59), (-12.76, -2.3), (-12.6, -1.87), (-12.25, -1.36), (-9.72, 2.32),
            (-2.45, 12.89), (-2.32, 12.89), (-2.06, 12.78), (-1.75, 12.58), (-0.54, 11.75), (6.82, 6.69), (12.17, 3.01),
            (12.48, 2.79), (12.64, 2.59), (4.73, -9.41), (2.75, -12.29),
        ],
        size: (25.47, 25.19, 10.28),
        clearsProps: true)
}
