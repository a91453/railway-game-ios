import Map3DMeshData

/// Kimiidera (紀三井寺) in Wakayama, decision 2396: the vermilion gate at the
/// foot of its hill, the long flight of 231 steps, and on the terrace over
/// the bay the main hall, the bell tower, the many-treasure pagoda and the
/// great Buddha's hall, from the author's studio's model. Its outlines
/// © OpenStreetMap contributors, way 718344919, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DKimiidera {
    static let latitude = 34.184659212465526, longitude = 135.18970724612925

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kimiidera", map: "kansai", latitude: latitude, longitude: longitude,
        // Its foot 1.8 m over the sea whatever the ground at its middle, up
        // the hill (39 m): the studio's 0, 4 m over its foot, is 5.8 m over
        // the sea, as surveyed.
        baseHeight: 60, sink: 58.2,
        palette: [
            Map3DPalette.paved, Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.ballast,
            Map3DPalette.arcade, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terracottaTile,
            Map3DPalette.heritageBrick, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.slatGold, Map3DPalette.patinaGreen,
            Map3DPalette.paneSky,
        ],
        // The windows of the Buddha's hall, and the vermilion and bare
        // timbers lit at night (decision 2242).
        glass: [15], floodlit: [9, 10, 11, 12],
        source: .packed(Map3DKimiideraMesh.self),
        // The houses of the temple and the town beside its stairs and courts,
        // none of them modelled.
        keeps: [(35.1, 75.9), (60.9, 10.7), (-12.7, -7.9), (-54.9, -11.5), (-51.9, -40.9), (-32.8, -16.7), (4.5, -55.3)],
        size: (137.5, 138.6, 68.55),
        terraces: terraces,
        clearsProps: true)

    /// The 64 m corners round it, in whole metres, fitted to the survey's
    /// elevation tiles and to its paving together: the map's own levelled
    /// ground stands 2 to 6 m over the town at the foot of the hill and up to
    /// 9 m over its western slope, over the gate and half the stairs.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-87.4, 83.7, 3), (-23.4, 83.7, 38), (40.6, 83.7, 48), (104.6, 83.7, 76),
            (-87.4, 19.7, 4), (-23.4, 19.7, 32), (40.6, 19.7, 42), (104.6, 19.7, 68),
            (-87.4, -44.3, 2), (-23.4, -44.3, 16), (40.6, -44.3, 54), (104.6, -44.3, 97),
            (-87.4, -108.3, 2), (-23.4, -108.3, 13), (40.6, -108.3, 55), (104.6, -108.3, 100),
        ])

    /// Its stairs, its courts, and its gate, for the hill over them to be cut
    /// away: metres east and north of its middle and over its foot, a hand
    /// under the model's paving.
    static let terraces: [Map3DLandmarkTerrace] = [
        // The 231 steps in their four flights, under the backs of the treads.
        Map3DLandmarkTerrace([(-49.15, -25.72, 4.632), (0.85, -22.22, 29.201), (0.85, -18.78, 29.319), (-49.15, -22.28, 4.749)]),
        Map3DLandmarkTerrace([(0.85, -22.22, 29.232), (6.85, -22.02, 31.907), (6.85, -18.58, 31.958), (0.85, -18.78, 29.283)]),
        Map3DLandmarkTerrace([(6.85, -22.02, 31.893), (21.25, -21.52, 40.744), (21.25, -18.08, 40.818), (6.85, -18.58, 31.966)]),
        Map3DLandmarkTerrace([(21.25, -21.52, 40.655), (25.56, -20.64, 42.23), (25.56, -17.2, 42.476), (21.25, -18.08, 40.901)]),
        // The court of the main hall, the belfry and the Buddha's hall.
        level(42.2, [(7.8, -69.25), (27.32, -69.25), (28.72, -33.8), (7.88, -33.8)]),
        level(42.2, [(7.88, -33.8), (28.72, -33.8), (35.82, -23.82), (7.9, -23.82)]),
        level(42.2, [(25.4, -23.82), (35.82, -23.82), (36.95, -16.75), (25.4, -16.75)]),
        level(42.2, [(10.8, -16.75), (36.95, -16.75), (38.55, -6.8), (10.82, -6.8)]),
        level(42.2, [(10.82, -6.8), (38.55, -6.8), (38.55, 11.2), (10.92, 11.2)]),
        level(42.2, [(10.92, 11.2), (38.55, 11.2), (41.2, 24.2), (10.97, 24.2)]),
        level(42.2, [(10.97, 24.2), (41.2, 24.2), (41.2, 33.2), (11, 33.2)]),
        level(42.2, [(11, 33.2), (41.2, 33.2), (41.2, 69.25), (13.1, 69.25)]),
        // The pagoda's.
        level(50.57, [(54.64, 19.65), (68.7, 19.65), (68.7, 58.75), (54.64, 58.75)]),
        // The gate's.
        level(4.64, [(-68.7, -27.32), (-49.02, -27.32), (-49.02, -21.9), (-54.16, -17.22), (-68.7, -18.76)]),
        level(4.64, [(-64.95, -27.32), (-64.95, -34.33), (-49.02, -27.52), (-49.02, -27.32)]),
    ]

    private static func level(_ height: Float, _ ring: [(x: Float, y: Float)]) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) })
    }
}
