import Map3DMeshData

/// The main house of the Shilin Official Residence (士林官邸正館), decision
/// 2539: a house of 1950 under crossed grey gables at the foot of Fushan, its
/// porch on two round columns, blue-grey walls, a balcony along its west side
/// and five chimneys, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, way 435039500, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.36 --pack`: the model's
/// origin is the middle of its footprint already, within 8 cm.
enum Map3DShilinResidence {
    static let latitude = 25.09301120647718, longitude = 121.5323995399531

    /// The ground under it level at 18.8 m: the map's 64 m ground lays the
    /// hill's side over the lawn it stands on.
    static let ground = Map3DSurveyedGround(
        id: "tw-landmark-shilin-residence", latitude: latitude, longitude: longitude, corners: [],
        level: (height: 18.8, outline: [
            (-1.22, -28.63), (-11.94, -25.82), (-12.52, -24.52), (-14.77, -13.3), (-17.79, 4.08), (-16.71, 11.71), (-14.18, 24.83), (-10.52, 25.67),
            (-10.22, 25.73), (-6.64, 26.34), (15.29, 28.68), (16.55, 22.92), (16.61, 22.62), (17.63, 16.97), (17.09, 3.26), (15.18, -11.92),
            (9.69, -26.44),
        ]))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-shilin-residence", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.91,
        palette: [
            Map3DPalette.concrete, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.arcade, Map3DPalette.tankSteel,
            Map3DPalette.signBracket, Map3DPalette.steel, Map3DPalette.terrazzo, Map3DPalette.ballast,
        ],
        // Its windows, their white frames and the edges of its gables: a house
        // in a garden, not a monument lit up.
        glass: [5], floodlit: [4],
        source: .packed(Map3DShilinResidenceMesh.self),
        body: [
            (-1.21, -28.42), (9.54, -26.27), (14.98, -11.87), (16.89, 3.28), (17.43, 16.96), (16.41, 22.58), (16.35, 22.88), (15.13, 28.46),
            (-6.61, 26.14), (-10.18, 25.53), (-10.48, 25.47), (-14.01, 24.66), (-16.51, 11.68), (-17.59, 4.08), (-14.57, -13.26), (-12.33, -24.46),
            (-11.8, -25.65),
        ],
        size: (35.02, 56.88, 15.99),
        clearsProps: true)
}
