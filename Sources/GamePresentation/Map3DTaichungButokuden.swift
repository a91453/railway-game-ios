import Map3DMeshData

/// The Butokuden of the former Taichung Prison (臺中刑務所演武場) on Linsen Road,
/// decision 2589, of 1937: the martial arts hall of washed stone under a
/// hip-and-gable roof of dark tiles, a balustrade round it and steps up to its
/// doors, the timber side hall with its open veranda, the stage in the court
/// and the old banyan, the author's own model. Its outlines and place ©
/// OpenStreetMap contributors, ways 753462308 and 839821658, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.5 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaichungButokuden {
    static let latitude = 24.1343697, longitude = 120.6740067

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-butokuden", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.72,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.signBracket,
            Map3DPalette.slateRoofTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // The windows and glass doors of both halls; their washed-stone walls and
        // plinths, not the roofs or the tree.
        glass: [6], floodlit: [2],
        source: .packed(Map3DTaichungButokudenMesh.self),
        replaces: [(-7.65, 4.85), (4.13, 5.8), (13.6, -1.81)],
        // The houses west of it and north-east of it.
        keeps: [(-16.57, -5.58), (12.4, 11.04)],
        body: [
            (-15.75, 2.71), (-9.82, -14.4), (-8.13, -16.09), (-5.81, -16.72), (-5.79, -16.72), (15.75, -11.92),
            (15.75, 5.18), (3.95, 15.21), (-4.09, 16.72), (-7.71, 16.72), (-15.75, 15.21),
        ],
        size: (31.4, 33.34, 12.1),
        clearsProps: true)
}
