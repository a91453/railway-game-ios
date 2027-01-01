import Map3DMeshData

/// St Teresa's Church (聖德肋撒堂) on Prince Edward Road West, decision 2550, of
/// 1932: a bell tower with a pointed roof at its street corner, a long nave and
/// a transept under red tiles, an eight-sided lantern where they cross and a
/// round apse, in pale stone, from the author's own model, its shape
/// checked against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, way 1482812384, ODbL 1.0; its fronts from
/// photographs. No writing or cross is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.5 --wide-roofs-as
/// limestoneWarm:concrete:0.29 --pack`: after dark its warm stone is lit, and
/// the floor of its porch and the treads of its steps, in the stone of its
/// walls, stay dark. The model's origin is half a metre west of the middle of
/// its footprint, as near as the registry asks. It is 1.3 cm from a path,
/// 2.5 cm from a storehouse and 2.7 cm from a street, so the place keeps every
/// digit.
enum Map3DHKStTeresasChurch {
    static let latitude = 22.326188298068846, longitude = 114.17801914003702

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-st-teresas-church", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.5,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.portal, Map3DPalette.slateRoofTile, Map3DPalette.timberSiding,
        ],
        glass: [6], floodlit: [4],
        source: .packed(Map3DHKStTeresasChurchMesh.self),
        replaces: [(-2.45, 7.53)],
        // The parish building to its west.
        keeps: [(-27, 10)],
        body: [
            (0.67, -31.11), (-4.21, -29.26), (-4.77, -28.35), (-16.03, 0.37), (-16.68, 2.45), (-17.01, 3.96), (-17.43, 6.18),
            (-17.84, 8.4), (-18.09, 9.92), (-18.83, 15.47), (-19.44, 21.22), (-18.64, 23.07), (-18.22, 24.03), (-17.2, 25.64),
            (-16.68, 26.46), (-14.32, 28.82), (-11.55, 29.89), (-8.62, 30.96), (-5.7, 31.76), (-2.58, 31.57), (-0.08, 31.25),
            (0.77, 31.01), (2.51, 30.51), (4.68, 29.05), (6.58, 27.32), (9.94, 23.26), (12.29, 15.63), (12.61, 14.12),
            (19.27, -18.32), (19.46, -19.32), (20.26, -23.56), (20.44, -24.55), (8.1, -29.71),
        ],
        size: (39.88, 62.87, 41.3),
        clearsProps: true)
}
