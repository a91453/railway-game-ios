// Decision 1018, remade by decision 2122: Suizenji Jojuen (水前寺成趣園),
// Kumamoto's stroll garden on the Fukuoka map, in six models that each stand
// at their own place round its pond: Izumi Shrine (出水神社), the Kokin-denju
// teahouse (古今伝授の間), the small Mount Fuji of lawn, the Noh stage
// (能楽殿) and the two stone bridges over the islet (outlines ©
// OpenStreetMap contributors, ODbL 1.0; heights from the Geospatial
// Information Authority of Japan's elevation tiles).
//
// Each is converted with `glb_to_swift.py --turn 0 --raise <its base>
// --centre`; its materials' names are the palette's own, and none is glass.
// The studio measured each from an origin of its own; each is registered at
// the middle of its footprint, so every wall stands where it was measured.

import Map3DMeshData

/// Izumi Shrine: the worship hall and its wings, the main hall behind, the
/// two-storey office to the east, the water pavilion, and the great stone
/// torii at the head of eight broad steps down to the pond (ways 277383478
/// and 410730379; measured from 32.7918917, 130.7343696).
enum Map3DSuizenjiShrine {
    /// The level ground of its court: the 64 m cell its hall, its approach
    /// and its torii stand on, at the height surveyed at the hall, 9.62 m.
    /// The world has the cell as water, for the arm of the pond in it, 1.6 m
    /// lower.
    static let site = Map3DLevelledSite(id: "jp-suizenji-garden", latitude: 32.7917874, longitude: 130.7343271,
                                        west: -10, east: 10, south: -10, north: 10, height: 9.62)

    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-shrine", map: "fukuoka",
        latitude: 32.7917874, longitude: 130.7343271,
        sink: 2.34,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paved,
            Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.shopInterior, Map3DPalette.signBracket, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.tunnelLining,
        ],
        floodlit: [3, 9],
        encoded: encoded,
        // The small three-storey house 1.5 m east of its office.
        keeps: [(28.1, 3.6)],
        size: (48.94, 70.37, 12.04),
        terraces: approach + islets + pond)

    /// Over the model's foot: the pond's water, and the shore the bridges,
    /// the islets and the foot of the torii's steps are at, 0.4 m over it.
    /// The studio's 0 is 3.00; surveyed, the shore is 2.2 to 2.7 m and the
    /// water 3.0 to 3.3 m under it.
    static let water: Float = 0.38, shore: Float = 0.78

    /// The torii's eight steps, cut down into the ground, the paving from
    /// their foot to the pond and its eastern bridge, and the landing of the
    /// western one with the path from it up the bank.
    static let approach: [Map3DLandmarkTerrace] = [
        .init([(-2.03, -31.32, 2.40), (5.57, -30.90, 2.40), (5.78, -34.75, 0.80), (-1.82, -35.17, 0.80)], open: [0, 2]),
        .init([(-1.82, -35.15), (5.78, -34.73), (7.87, -45.14), (-4.73, -52.25), (-13.28, -47.50), (-14.93, -44.39)]
            .map { ($0.0, $0.1, shore) }, surface: .stone),
        .init([(-30.55, -55.81, shore), (-31.04, -52.85, shore), (-33.31, -53.23, shore), (-32.82, -56.19, shore)], open: [0, 1, 2, 3], surface: .stone),
        .init([(-32.82, -56.19, shore), (-33.31, -53.23, shore), (-43.86, -54.99, 2.33), (-43.37, -57.95, 2.33)], open: [0, 1, 2, 3], surface: .stone),
    ]

    /// The pond (the map's own lake, way 277383485), in convex pieces, its
    /// stone banks as high as the ground.
    static let pond: [Map3DLandmarkTerrace] = [
        [(-30.57, -98.17), (-38.10, -90.14), (-36.09, -86.13)],
        [(21.10, -116.23), (22.60, -122.75), (16.08, -126.76)],
        [(-13.01, -47.00), (-31.57, -54.03), (-15.52, -42.49)],
        [(-0.98, -194.98), (-3.99, -201.50), (-4.49, -191.47)],
        [(10.06, -139.30), (10.56, -146.32), (2.54, -148.33)],
        [(19.59, -38.47), (37.65, -56.03), (30.12, -58.54)],
        [(24.11, -63.56), (19.59, -38.47), (30.12, -58.54)],
        [(15.08, -84.12), (-4.99, -51.52), (17.08, -73.59)],
        [(15.08, -84.12), (21.10, -116.23), (-30.57, -98.17), (-36.09, -86.13), (-31.57, -54.03), (-13.01, -47.00), (-4.99, -51.52)],
        [(-39.10, -201.00), (-44.12, -201.00), (-53.65, -195.98), (-57.66, -175.42), (-59.67, -152.84), (-50.13, -137.80), (-46.62, -133.28), (-12.01, -161.87), (-11.51, -171.91), (-14.52, -186.45)],
        [(2.54, -148.33), (-7.00, -154.85), (-32.58, -111.71), (-30.57, -98.17), (21.10, -116.23), (16.08, -126.76), (10.06, -139.30)],
        [(-7.00, -154.85), (-12.01, -161.87), (-46.62, -133.28), (-39.60, -119.24), (-32.58, -111.71)],
        [(17.08, -73.59), (-4.99, -51.52), (19.59, -38.47), (24.11, -63.56)],
        [(47.68, -64.56), (37.65, -56.03), (19.59, -38.47), (44.17, -42.99)],
        [(44.17, -42.99), (55.21, -40.98), (61.22, -44.49), (66.24, -49.51), (70.25, -66.06), (69.75, -70.08), (62.23, -71.58), (47.68, -64.56)],
        [(-15.52, -42.49), (-31.57, -54.03), (-34.58, -49.01), (-36.09, -31.45), (-26.06, -25.43), (-21.04, -31.45)],
        [(21.10, -116.23), (15.08, -84.12), (25.61, -92.15), (27.11, -100.68)],
        [(-1.48, -208.02), (1.53, -214.04), (-2.98, -239.12), (-4.49, -238.62), (-9.50, -228.59), (-9.50, -222.57)],
        [(-3.99, -201.50), (-11.51, -187.46), (-8.50, -174.41), (-4.49, -191.47)],
        [(4.04, -260.69), (1.03, -261.70), (-3.99, -247.15), (-4.49, -238.62), (-2.98, -239.12)],
        [(-9.50, -222.57), (-3.99, -201.50), (-0.98, -194.98), (-1.48, -208.02)],
        [(-57.66, -175.42), (-53.65, -195.98), (-59.16, -192.47), (-60.17, -187.96)],
        [(-11.51, -171.91), (-8.50, -174.41), (-11.51, -187.46), (-14.52, -186.45)],
        [(-53.65, -137.29), (-50.13, -137.80), (-59.67, -152.84), (-57.66, -141.81)],
        [(2.54, -148.33), (10.56, -146.32), (15.08, -149.83), (16.08, -152.84), (14.07, -153.85)],
        [(-39.60, -119.24), (-46.62, -133.28), (-48.63, -130.77), (-47.63, -124.75)],
        [(-21.04, -31.45), (-16.02, -33.96), (-13.01, -38.98), (-15.52, -42.49)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, water) }, open: Set(ring.indices), surface: .water) }

    /// Its three islets (ways 682655812, 277383490 and 277383483).
    static let islets: [Map3DLandmarkTerrace] = [
        [(-17.03, -47.00), (-18.53, -56.53), (-23.55, -48.01), (-22.55, -40.48), (-20.54, -40.48)],
        [(-23.05, -58.54), (-26.06, -51.52), (-23.55, -48.01), (-18.53, -56.53)],
        [(-3.48, -79.11), (-7.50, -73.59), (-3.48, -72.08)],
        [(8.05, -71.08), (3.04, -77.60), (-3.48, -79.11), (-3.48, -72.08), (-3.48, -68.57), (-0.47, -59.54), (5.55, -62.55)],
        [(-5.99, -67.07), (-8.00, -63.56), (-0.47, -59.54), (-3.48, -68.57)],
        [(12.07, -93.65), (18.09, -97.67), (21.60, -102.68), (21.60, -106.70), (14.57, -110.71), (10.06, -110.71), (6.55, -103.69), (7.05, -98.17)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, shore) }, open: Set(ring.indices), surface: .islet) }
}

/// The Kokin-denju teahouse on its stone bank by the pond: thick thatch
/// under a tiled box ridge, tiled lower eaves, white paper screens (way
/// 277383480; measured from 32.7908348, 130.7338411).
enum Map3DSuizenjiTeahouse {
    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-teahouse", map: "fukuoka",
        latitude: 32.7908348, longitude: 130.7338413,
        sink: 2.40,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paved,
            Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        floodlit: [3],
        encoded: encoded,
        // The house 3 m south-west of it.
        keeps: [(-4.1, -11.5)],
        size: (13.94, 16.20, 11.52))
}

/// The lawn mound shaped as Mount Fuji, 7.4 m tall, with a lower hill, round
/// clipped shrubs and stones at its foot (peak: node 6393522205, 32.7913322,
/// 130.7355410, which it was measured from).
enum Map3DSuizenjiFujiMound {
    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-fuji-mound", map: "fukuoka",
        latitude: 32.7913079, longitude: 130.7355057,
        sink: 2.00,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.park,
        ],
        encoded: encoded,
        size: (33.80, 37.40, 9.44))
}

/// The Noh stage by the pond's south shore under its hipped-and-gabled tile
/// roof, the bridgeway (橋掛り), the mirror room (鏡の間) and the dressing
/// rooms to its east (ways 1558522737 and 410882145; measured from
/// 32.7898008, 130.7345203).
enum Map3DSuizenjiNohStage {
    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-noh-stage", map: "fukuoka",
        latitude: 32.7897552, longitude: 130.7345814,
        sink: 1.85,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paved,
            Map3DPalette.rail, Map3DPalette.shopInterior, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        floodlit: [4, 10],
        encoded: encoded,
        // The house 2 m south of the dressing rooms.
        keeps: [(7.0, -11.1)],
        size: (24.50, 17.79, 10.64))
}

/// The western of the two arched stone bridges, from the pond's bank to its
/// islet (way 682655809; measured from 32.7913253, 130.7340649).
enum Map3DSuizenjiWestBridge {
    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-stone-bridge-west", map: "fukuoka",
        latitude: 32.7913033, longitude: 130.7340290,
        sink: 3.54,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.paved,
        ],
        encoded: encoded,
        size: (10.18, 4.08, 3.28))
}

/// The eastern one, from the islet to the shrine's approach (way 138868067;
/// measured from 32.7913618, 130.7341782, the middle of its footprint).
enum Map3DSuizenjiEastBridge {
    static let registration = Map3DLandmarkRegistration(
        id: "suizenji-stone-bridge-east", map: "fukuoka",
        latitude: 32.7913618, longitude: 130.7341782,
        sink: 3.56,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.paved,
        ],
        encoded: encoded,
        size: (8.56, 4.60, 3.28))
}

extension Map3DSuizenjiEastBridge {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiEastBridgeMesh.encoded }
}

extension Map3DSuizenjiFujiMound {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiFujiMoundMesh.encoded }
}

extension Map3DSuizenjiNohStage {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiNohStageMesh.encoded }
}

extension Map3DSuizenjiShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiShrineMesh.encoded }
}

extension Map3DSuizenjiTeahouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiTeahouseMesh.encoded }
}

extension Map3DSuizenjiWestBridge {
    static var encoded: [String: String] { Map3DMeshData.Map3DSuizenjiWestBridgeMesh.encoded }
}
