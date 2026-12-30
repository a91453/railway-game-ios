import Map3DMeshData

/// Sha Tin Racecourse (沙田馬場) by the East Rail line in Hong Kong, decision
/// 2473: the two grandstands along the course and, behind them, the parade
/// ring under its white arched canopy and masts, from the author's studio's
/// model, its shape checked against the Lands Department's 3D Visualisation
/// Map. Its outlines © OpenStreetMap contributors, ODbL 1.0; its fronts from
/// photographs. No writing or badge is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4.4 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKShaTinRacecourse {
    static let latitude = 22.4012550441, longitude = 114.2050730099

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-shatin-racecourse", map: "hongkong", latitude: latitude, longitude: longitude,
        baseHeight: 12, sink: 8.7,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.cityRoof, Map3DPalette.tankSteel,
            Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.arcade, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.terracottaTile, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.redBrick,
        ],
        glass: [6], floodlit: [5],
        source: .packed(Map3DHKShaTinRacecourseMesh.self),
        // The buildings by its walls and under the canopy's edge that it does
        // not draw.
        keeps: [(157.3, 174.5), (-7.9, 92.2), (14.8, 82), (-12.9, 12.9), (-121.7, -217.6), (-100.7, -212.9)],
        // The rectangle round it as it lies: its box east and north would
        // reach over the East Rail line's racecourse branch.
        body: [(-75.27, -253.1), (197.81, 136.9), (59.71, 233.6), (-213.37, -156.4)],
        size: (376.20, 427.92, 61.70),
        // The parade ring, lower than the ground round it.
        terraces: [Map3DLandmarkTerrace([(47.11, 66.06, 4.7), (129.95, 156.44, 4.7), (83.36, 199.14, 4.7), (0.52, 108.77, 4.7)])],
        clearsProps: true)
}
