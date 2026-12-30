import Map3DMeshData

/// Shofukuji in Fukuoka (聖福寺), decision 2420, the first Zen temple of Japan:
/// the Chokushimon and the main gate on the street, the arched stone bridge,
/// the two-storey Sanmon, the Buddha hall, the hall behind it and the belfry,
/// all on one axis across the temple's grounds. Modelled by the author's
/// studio on OpenStreetMap's outlines (© OpenStreetMap contributors, ODbL
/// 1.0) and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --raise 3.1 --pack`, no `--turn` and no
/// `--centre`: the middle of its box is where it stands. No writing is on it.
enum Map3DHakataShofukuji {
    /// The outline round all of it, metres east and north of its middle.
    private static let grounds: [(x: Float, y: Float)] = [
        (-40.39, -68.87), (-47.31, -65.61), (-51.37, -62.13), (-55.65, -55.79), (35.49, 68.87), (51.81, 57.99),
        (55.65, 55.43), (40.77, 17.7), (16.39, -32.24), (13.41, -36.71), (12.71, -37.76),
    ]

    /// One level under the whole of it, the middle of the map's heights
    /// there, 4.5 to 5.3 m over the sea: the map's ground came within 2 cm
    /// of its lowest floors.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: registration.latitude, longitude: registration.longitude, corners: [],
        level: (5, grounds.map { (east: $0.x, north: $0.y) }))

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-fukuoka-shofukuji", map: "fukuoka", latitude: 33.59692837783315, longitude: 130.41397670181286,
        baseHeight: 5.05, sink: 3.1,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.signBracket,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the plaster under the eaves, the
        // rafters' edges and the gates' slatted fronts, not the roofs.
        floodlit: [0, 3],
        source: .packed(Map3DHakataShofukujiMesh.self),
        // Three houses of the temple's own between its halls.
        keeps: [(36.6, 7.7), (19.4, 20.5), (-52.8, -47.8)],
        body: grounds,
        size: (111.3, 137.74, 16.9),
        terraces: pond,
        clearsProps: true)

    /// The pond under the stone bridge (way 380341522), which the base map
    /// leaves out, in convex pieces: its water 0.4 m under the ground.
    private static let pond: [Map3DLandmarkTerrace] = [
        [(-29.99, -34.11), (-34.72, -31.87), (-39.44, -32.11), (-40.19, -37.84), (-35.46, -40.32), (-29.86, -37.55)],
        [(-26.4, -39.78), (-29.86, -37.55), (-35.46, -40.32), (-32.97, -40.32)],
        [(-28.49, -44.55), (-25.27, -51.76), (-18.55, -55.49), (-14.08, -54.74), (-10.84, -49.02), (-12.58, -44.3), (-16.81, -41.32), (-26.4, -39.78)],
        [(-32.97, -40.32), (-28.49, -44.55), (-26.4, -39.78)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, 2.65) }, open: Set(ring.indices), surface: .water) }
}
