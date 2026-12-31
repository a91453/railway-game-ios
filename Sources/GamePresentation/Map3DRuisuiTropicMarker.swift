import Map3DMeshData

/// The Tropic of Cancer marker (北回歸線標誌公園) at Wuhe, Ruisui in Hualien,
/// decision 2340: the white sundial's stele with its arrow and its seven
/// arches on a round plaza of three steps, from the author's studio's
/// model. Its outline and place © OpenStreetMap contributors, way
/// 619373565, ODbL 1.0; its fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.60 --centre`: the
/// studio's origin is 23.4655, 121.357833; it is registered at the plaza's
/// middle, 4.60 m east and 6.30 m south of that.
enum Map3DRuisuiTropicMarker {
    static let latitude = 23.4654434, longitude = 121.3578780

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-ruisui-tropic-of-cancer-marker", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.20,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.ground, Map3DPalette.patinaGreen, Map3DPalette.paved,
            Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
        ],
        // Lit at night (decision 2242): the stele and the arches. It has no
        // glass.
        floodlit: [3],
        source: .packed(Map3DRuisuiTropicMarkerMesh.self),
        size: (17.88, 17.88, 16.00),
        terraces: [
            // The ground over its lowest step, for it to be cut away.
            Map3DLandmarkTerrace([
                (-8.94, 0, 2.36), (-8.64, 2.31, 2.36), (-7.74, 4.47, 2.36), (-6.32, 6.32, 2.36), (-4.47, 7.74, 2.36), (-2.31, 8.64, 2.36),
                (0, 8.94, 2.36), (2.31, 8.64, 2.36), (4.47, 7.74, 2.36), (6.32, 6.32, 2.36), (7.74, 4.47, 2.36), (8.64, 2.31, 2.36),
                (8.94, 0, 2.36), (8.64, -2.31, 2.36), (7.74, -4.47, 2.36), (6.32, -6.32, 2.36), (4.47, -7.74, 2.36), (2.31, -8.64, 2.36),
                (0, -8.94, 2.36), (-2.31, -8.64, 2.36), (-4.47, -7.74, 2.36), (-6.32, -6.32, 2.36), (-7.74, -4.47, 2.36), (-8.64, -2.31, 2.36),
            ], open: Set(0..<24)),
        ],
        clearsProps: true)
}
