import Map3DMeshData

/// The Former Kowloon British School (前九龍英童學校) on Nathan Road in Tsim
/// Sha Tsui, decision 2497, of 1902: red brick under tiled roofs, the
/// two-storey verandah of the south wing, the long arcade of pointed arches
/// along the west front and the stepped gables with their white copings,
/// from the author's studio's model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 692802859, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKKowloonBritishSchool {
    static let latitude = 22.301582017895793, longitude = 114.17219715505217

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-former-kowloon-british-school", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 2.1,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
        ],
        glass: [4], floodlit: [10],
        source: .packed(Map3DHKKowloonBritishSchoolMesh.self),
        // The low building beside its east side.
        keeps: [(11.86, -10.24)],
        // Its own outline: the Tsuen Wan line's tunnel runs by its steps.
        body: [
            (-12.77, 8.12), (-12.85, 9.35), (-12.74860121, 9.35765274), (-13.04, 13.15), (-9.99, 13.24), (-10.34, 17.24),
            (-10.02030892, 17.52940456), (-10.04, 17.85), (-9.63855175, 17.87499526), (-9.39, 18.1), (3.37, 18.8), (3.25, 20.79),
            (12.58, 21.35), (13.81, 1.72), (9.1435136, 1.43183052), (9.52, -4.58), (7.87, -4.68), (7.40384105, 2.76883153),
            (3.59, 2.53), (5.02, -20.37), (-10.65, -21.35), (-10.87861283, -17.69582347), (-13.62, -17.87), (-13.81, -14.86),
            (-11.06645907, -14.69326547), (-11.28, -11.28), (-11.08, -11.26), (-12.04, 4.06), (-12.34, 4.04),
            (-12.35653694, 4.1848331), (-12.43, 4.18), (-12.47, 4.82), (-12.40028655, 4.82458641), (-12.65400614, 8.12656569),
        ],
        size: (27.62, 42.70, 15.97),
        clearsProps: true)
}
