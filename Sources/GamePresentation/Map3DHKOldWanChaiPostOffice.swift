import Map3DMeshData

/// The Old Wan Chai Post Office (舊灣仔郵政局) on Queen's Road East, decision
/// 2545, of 1912: one storey of white walls on a high stone base, its stairs
/// along the front, a round-topped gable over its green door, two roofs of
/// dark tiles that cross and a small paved yard behind, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way
/// 184798462, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.8 --pack`: the studio's
/// origin is the middle of its footprint already, within 0.3 m.
enum Map3DHKOldWanChaiPostOffice {
    static let latitude = 22.274304222708146, longitude = 114.17327893508505

    /// The ground under it, level 14 m over the datum. It stands a street
    /// away from the Blue House, and two of the 64 m corners under it are
    /// the Blue House's too: the first ground listed holds them, so this one
    /// is listed before ``Map3DHKBlueHouse/ground``, and its east edge stops
    /// at 5.68 m, short of the next square, so that none of the ground under
    /// the Blue House moves.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "hk-landmark-old-wanchai-post-office", latitude: latitude, longitude: longitude, corners: [])
        ground.level = (14, [
            (-1.68, -9.62), (-2.92, -9.33), (-3.41, -9.21), (-6.29, 6), (-5.98, 7.39), (-5.5, 9.47), (-5.38, 9.97), (-5.08, 10),
            (0.7, 9.74), (0.89, 9.7), (1.25, 9.62), (5.68, 8.59), (5.68, 5.38), (4.29, -2.2), (4.15, -2.83), (3.53, -5.52),
            (1.98, -10.26), (1.88, -10.44),
        ])
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-old-wanchai-post-office", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.8,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.rail,
            Map3DPalette.redBrick, Map3DPalette.shutterGrey, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
        ],
        floodlit: [2],
        source: .packed(Map3DHKOldWanChaiPostOfficeMesh.self),
        body: [
            (1.88, -10.44), (-1.68, -9.62), (-2.92, -9.33), (-3.41, -9.21), (-6.29, 6), (-5.98, 7.39), (-5.5, 9.47), (-5.38, 9.97),
            (-5.08, 10), (0.7, 9.74), (0.89, 9.7), (1.25, 9.62), (6.01, 8.52), (5.99, 7.12), (5.76, 5.81), (4.29, -2.2),
            (4.15, -2.83), (3.53, -5.52), (1.98, -10.26),
        ],
        size: (12.06, 20.18, 8.7),
        clearsProps: true)
}
