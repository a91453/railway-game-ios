import Map3DMeshData

/// Usuki Castle's site (臼杵城跡) in Oita, decision 2300: the whole hill that
/// was Nyujima, an island, on its stone walls: the zigzag approach with its
/// white wall, the great gate's turret at the head of its stairs, the
/// two-storeyed turret beside it and the one at the eastern gate, the shrine
/// and the lawns of the second and main baileys under their trees, a dry
/// moat between them; from the author's studio's model. Its outlines and
/// place © OpenStreetMap contributors, ODbL 1.0; its levels from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2`: the studio's origin
/// is the middle of its footprint already.
enum Map3DUsukiCastle {
    static let latitude = 33.1215063, longitude = 131.8033195

    /// The 64 m corners under the hill and at its foot, at the town's height
    /// in the elevation tiles. The hill is the model's own: the map's, a
    /// mound of 18 m with its slopes 60 m out into the streets, hid the
    /// lower half of its walls and the whole of the approach.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-usuki-castle", latitude: latitude, longitude: longitude, corners: [
        (-70.0, 137.5, 2.1), (-6.0, 137.5, 2.3), (58.0, 137.5, 2.3), (122.0, 137.5, 2.1), (186.0, 137.5, 2.2),
        (-198.0, 73.5, 2.4), (-134.0, 73.5, 2.4), (-70.0, 73.5, 2.6), (-6.0, 73.5, 2.5), (58.0, 73.5, 2.3), (122.0, 73.5, 2.2),
        (186.0, 73.5, 2.2), (250.0, 73.5, 2.0),
        (-262.0, 9.5, 2.3), (-198.0, 9.5, 2.4), (-134.0, 9.5, 3.0), (-70.0, 9.5, 2.7), (-6.0, 9.5, 2.0), (58.0, 9.5, 2.0),
        (122.0, 9.5, 2.1), (186.0, 9.5, 2.2), (250.0, 9.5, 1.9),
        (-262.0, -54.5, 2.4), (-198.0, -54.5, 2.4), (-134.0, -54.5, 2.7), (-70.0, -54.5, 2.4), (-6.0, -54.5, 1.9), (58.0, -54.5, 2.0),
        (122.0, -54.5, 1.9), (186.0, -54.5, 1.9),
        (-198.0, -118.5, 2.9), (-134.0, -118.5, 2.6), (-70.0, -118.5, 2.4), (-6.0, -118.5, 2.1),
        (-134.0, -182.5, 3.3),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-usuki-castle", map: "fukuoka", latitude: latitude, longitude: longitude,
        // The studio's heights are over the sea and its foot 2 m under it,
        // whatever the ground at its middle.
        baseHeight: 25, sink: 27,
        palette: [
            Map3DPalette.steel, Map3DPalette.arcade, Map3DPalette.shopInterior, Map3DPalette.embankment, Map3DPalette.platform,
            Map3DPalette.ballast, Map3DPalette.limestoneWarm, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.water,
            Map3DPalette.terrazzo, Map3DPalette.ground, Map3DPalette.slateRoofTile, Map3DPalette.crown, Map3DPalette.timber,
            Map3DPalette.trunk, Map3DPalette.signBracket, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.concrete,
            Map3DPalette.terracottaTile,
        ],
        // Lit at night (decision 2242): the turrets' and the approach's
        // white plaster.
        floodlit: [11, 17],
        source: .packed(Map3DUsukiCastleMesh.self),
        // The town's houses within 6 m of the foot of its walls.
        keeps: houses,
        body: [(-224.66, -81.86), (-182.61, -119.48), (-147.81, -121.85), (177.75, -2.51), (224.64, 70.53), (209.79, 105.29), (178.86, 121.73),
               (131.95, 120.88), (37.02, 115.86), (-36.78, 106.29), (-193.95, -2.16), (-224.52, -66.75)],
        size: (449.30, 243.23, 36.25),
        clearsProps: true)

    /// Metres east and north of its middle.
    private static let houses: [(east: Float, north: Float)] = [
        (-198.0, 5.3), (-202.4, 1.8), (-35.3, -68.4), (-66.6, -83.1), (-80.0, -95.1), (-45.7, -71.7), (-107.4, -110.7),
        (-170.1, -127.4), (27.8, 120.9), (84.0, 113.1), (183.3, 25.6), (184.1, 13.3), (111.1, -32.2), (102.6, -33.2),
        (129.1, -24.4), (163.7, -15.4), (90.0, -42.6), (76.8, -43.5), (47.6, -49.7), (32.9, -52.8),
    ]
}
