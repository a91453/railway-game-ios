import Map3DMeshData

/// Béthanie (伯大尼修院) on Pok Fu Lam Road, decision 2578, of 1875: a
/// sanatorium of two storeys of arcades round three sides, a neo-Gothic chapel
/// with flying buttresses and a many-sided apse, and a pointed porch at its
/// south end, on a stone base down the hillside, from the author's own model,
/// its shape checked against the Lands Department's 3D Visualisation Map. Its
/// outline © OpenStreetMap contributors, way 342540425, ODbL 1.0; its fronts
/// from photographs. No writing or cross is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.4 --pack`: the model's
/// origin is the middle of its footprint already, within 11 cm. Its stone base
/// goes 7.5 m further down than the real one, so no ground is cut or levelled.
enum Map3DHKBethanie {
    static let latitude = 22.26209349292574, longitude = 114.13534448959913

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-bethanie", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 10.35,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel,
        ],
        glass: [4], floodlit: [3],
        source: .packed(Map3DHKBethanieMesh.self),
        replaces: [(2.99, 6.71)],
        // The old dairy's cowsheds to its south-east, and its annex.
        keeps: [(40.71, -66.5), (57.58, -159.7)],
        body: [
            (-24.46, 31.72), (-7.1, -26.59), (-3.51, -33.28), (8.42, -39.21), (13.48, -38.07), (21.8, -27.59), (24.45, 0.26),
            (24.24, 2.88), (19.36, 20.4), (11.95, 38.99), (10.23, 38.74), (6.98, 38.15), (-18.84, 32.99),
        ],
        size: (48.91, 78.2, 31.67),
        clearsProps: true)
}
