import Map3DMeshData

/// King Yin Lei (景賢里) on Stubbs Road, decision 2533, a mansion of 1937: red
/// brick under green tiled roofs, a raised pavilion in the middle, two storeys
/// of pale columns before its front, two wings round a court and two garden
/// pavilions joined by a walk, from the author's studio's model, its shape
/// checked against the Lands Department's 3D Visualisation Map. Its outline
/// © OpenStreetMap contributors, way 948435415, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --deeper-bases 0:1
/// --centre --pack`: the studio's origin is 4.5 m off the middle of its plan,
/// and the place and the body move with it; its walls stop at the ground, and
/// go 1 m into it here.
enum Map3DHKKingYinLei {
    static let latitude = 22.266750003, longitude = 114.180775158

    /// Its outline.
    private static let outline: [(x: Float, y: Float)] = [
        (-23.97, -20.22), (-27.28, -16.58), (-31.25, -8.61), (-30.37, -6.81), (-13.94, 8.53), (-10.14, 12.01), (-0.81, 20.21),
        (-0.59, 20.2), (23.15, 9.82), (27.99, 7.37), (28.13, 7.23), (30.04, 2.02), (31.18, -1.57), (31.24, -4.53), (30.26, -8.17),
        (28.68, -13.46), (28.53, -13.61), (21.41, -15.06), (15.7, -16.11),
    ]

    /// The terrace it stands on, 147.26 m over the datum, but for its
    /// south-west corner 0.4 m up the hillside and its north-west one 0.4 m
    /// down it. A level under the whole outline would hold the grid's corner
    /// 66 m east too, which lies under none of it, and lift the towers there
    /// 16 m; so they stay, and Stubbs Road goes down 4.9 m and not 7.1.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-king-yin-lei", latitude: latitude, longitude: longitude, corners: [
        (-61.88, 31.97, 146.3), (2.12, 31.97, 147.26),
        (-61.88, -32.03, 150), (2.12, -32.03, 147.26),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-king-yin-lei", map: "hongkong", latitude: latitude, longitude: longitude,
        // The ground at its middle is 0.03 m under its terrace.
        sink: 0.97,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.portal,
            Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
            Map3DPalette.timber,
        ],
        // Its windows, and the pale columns and railings of its verandas.
        glass: [7], floodlit: [9],
        source: .packed(Map3DHKKingYinLeiMesh.self),
        body: outline,
        size: (62.32, 40.27, 18.81),
        clearsProps: true)
}
