import Map3DMeshData

/// Taipei Post Office at Beimen (臺北郵局, 北門郵局), decision 2524: the 1930
/// post office beside the old North Gate, its five round arches between
/// paired columns, the clock over them, its two wings bending round the corner
/// and the five-storey block at the east end, the author's own model. Its
/// outline and place © OpenStreetMap contributors, way 271754072, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.26 --centre --pack`: the
/// middle of its footprint is 20.83 m east and 6.96 m south of the model's own
/// origin (25.047157, 121.511555), and its place here is moved as much, so it
/// stands where it was surveyed.
enum Map3DBeimenPostOffice {
    static let latitude = 25.04709447725578, longitude = 121.5117615423949

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-beimen-post-office", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.38,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.plaza, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo, Map3DPalette.timber,
        ],
        glass: [4],
        // The bands, cornices and window sills; its walls and roofs stay dark.
        floodlit: [3],
        source: .packed(Map3DBeimenPostOfficeMesh.self),
        // The house against its east end.
        keeps: [(47.08, -0.97)],
        body: [
            (-40.59, -34.94), (-39.64, -34.86), (-27.91, -33.32), (40.83, 2.67), (41.75, 6.01), (42.96, 10.43), (44.83, 17.31), (44.68, 18.11),
            (29.02, 22.44), (22.86, 24.12), (-15.28, 34.52), (-15.73, 34.59), (-18.23, 34.94), (-24.31, 34.67), (-43.52, 18.46), (-44.76, 12.42),
            (-44.82, 9.81), (-44.83, 9.36), (-44.53, 6.18),
        ],
        size: (89.56, 69.78, 24.86),
        clearsProps: true)
}
