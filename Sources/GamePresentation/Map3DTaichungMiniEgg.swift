import Map3DMeshData

/// The Intercontinental Mini Dome (臺中洲際迷你蛋) south of the ballpark in
/// Taichung's Beitun District, decision 2604: a white dome stitched in red as
/// a baseball is, the barrel vault over its south-eastern entrance under an
/// arched red truss, two red drums on the south-west and the three-storey
/// wing on the north-east, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, way 506841320, ODbL 1.0; its fronts from
/// photographs. No name, sign or mark of any business is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.5 --centre --pack`: the
/// studio's origin is 24.1984243, 120.6846822; it is registered at the middle
/// of its footprint, 1.75 m east and 1.05 m south of that.
enum Map3DTaichungMiniEgg {
    static let latitude = 24.19841486769, longitude = 120.68469943493

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-intercontinental-mini-egg", map: "taiwan", latitude: latitude, longitude: longitude,
        // The ground at its middle is 1 m over the studio's 0.
        sink: 3.5,
        palette: [
            Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.playerRim, Map3DPalette.rail, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
        ],
        glass: [4],
        // Lit at night (decision 2242): the red stitches over the dark dome,
        // the truss and the two drums; not the white vault, one bright slab
        // from above.
        floodlit: [2, 12],
        source: .packed(Map3DTaichungMiniEggMesh.self),
        // The dome, its north-eastern wing and its north-western arcade. The
        // ballpark and the shopping centre beside it are landmarks of their
        // own (decisions 2296 and 2477), and their old buildings not kept.
        replaces: [(-20.17, 33.11), (-8.55, -9.86), (28.06, -31.34)],
        body: [
            (-42.55, -26.85), (-42.23, -28.46), (-38.71, -34.17), (-32.23, -43.53), (-30.77, -44.51), (-29.05, -44.85),
            (19.71, -41.92), (23.59, -41.48), (24.25, -41.22), (24.9, -40.93), (25.62, -40.53), (26.32, -40.11),
            (27.24, -39.44), (28.1, -38.77), (28.99, -38.04), (29.89, -37.25), (30.78, -36.43), (31.65, -35.58),
            (32.47, -34.73), (33.25, -33.87), (33.96, -33.04), (34.68, -32.16), (35.12, -31.48), (35.56, -30.77),
            (35.89, -30.14), (36.17, -29.49), (36.8, -25.64), (42.55, 28.85), (42.55, 33.45), (38.19, 38.79),
            (-33.55, 44.85), (-35.95, 42.65), (-41.64, -3.75),
        ],
        size: (85.10, 89.70, 33.80),
        clearsProps: true)
}
