import Map3DMeshData

/// Maryknoll Convent School (瑪利諾修院學校) at Boundary Street and Waterloo
/// Road in Kowloon Tong, decision 2571, of 1937: brick wings with stepped
/// gables and dark red roofs round a court, a square tower with battlements, a
/// stone porch over three arches and a pointed arch over the school's drive to
/// the east wing, from the author's own model, its shape checked against the
/// Lands Department's 3D Visualisation Map. Its outlines © OpenStreetMap
/// contributors, ways 688176785, 688176788 and 688365500 and relation 9563160,
/// ODbL 1.0; its fronts from photographs. No writing, badge or cross is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --centre --pack`: the
/// middle of its plan is 1.12 m east and 0.08 m south of the model's origin,
/// and the place, the body and the houses move with it. Its walls are 6 mm
/// from the drive, so the place keeps every digit.
enum Map3DHKMaryknollConventSchool {
    static let latitude = 22.3274934809183, longitude = 114.17918122337306

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-maryknoll-convent-school", map: "hongkong", latitude: latitude, longitude: longitude,
        // 2.1 under the ground at the model's own origin; here the ground is 2 cm
        // higher, and it stands as high as there.
        sink: 2.12,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment,
            Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.stonePink, Map3DPalette.timber,
            Map3DPalette.timberSiding,
        ],
        // Its windows; its brick and its stone are each one colour all over, and stay dark.
        glass: [6],
        source: .packed(Map3DHKMaryknollConventSchoolMesh.self),
        // The map has the school as two blocks, one over the other.
        replaces: [(-19.26, 2.68), (-5.76, -0.52)],
        body: [
            (-7.28, -38.81), (-38.57, -38.66), (-46.06, -38.24), (-50.81, -33.57), (-50.08, -20.49), (-45.14, 28.31),
            (-39.71, 33), (-4.04, 38.82), (17.82, 37.59), (50.81, -9.81), (50.22, -21.49), (49.06, -28.64), (47.96, -33.28),
            (47.54, -33.36), (5.47, -37.86),
        ],
        size: (101.62, 77.63, 31.75),
        clearsProps: true)
}
