// The Kanmon Bridge (関門橋, 1973), the expressway's suspension bridge
// over the Kanmon Strait between Shimonoseki and Moji, on the Japan map
// (the `fukuoka` pack, decision 1115): its two light grey H-shaped steel
// towers 140.8 m high, the two main cables and their hangers, the Warren
// stiffening truss under the six-lane road and the concrete anchorages on
// the two shores, 1,068 m from anchorage to anchorage (a main span of
// 712 m and side spans of 178 m). Modelled by the local studio from
// photographs, OSM way 1116301427 and GSI's 5 m DEM
// (the private assets repository's
// `game-art-previews/docs/art/yamaguchi-landmarks-kanmon-yume-2026-12/revision-2`,
// #1009; lessons in `docs/studio/lessons/yamaguchi-landmarks-kanmon-yume.md`).
//
// Decision 1133: a landmark's mesh holds centimetres in 16 bits (±327.67
// m from its middle), so the studio built one half, 534 m, from the
// Shimonoseki anchorage to the middle of the main span, and the game
// stands it twice: as it is on the Shimonoseki side, its +x along the
// outline's long side (122.0° east of north), and turned round on the
// Moji side, each `glb_to_swift.py --centre --raise 8.0` (``encoded``)
// with `--turn -32.0` and `--turn 148.0`. The road, the studio's
// `mtrCharcoal`, is drawn in `roofSlate`, the review's lighter grey
// nearer the photographs (`compose_glb.py --rename mtrCharcoal=roofSlate`).

import Map3DMeshData

/// The Kanmon Bridge, in two halves that meet over the strait.
enum Map3DYamaguchiKanmonBridge {
    /// trackPaving (the foundations under the ground), stone (the piers
    /// and anchorages), shedWalls[3] (the towers and the truss), steel
    /// (the truss's underside), mtrRoofSilver (the cables, hangers and
    /// rails), roofSlate (the road): all existing colours, as the
    /// studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.stone,
        Map3DPalette.shedWalls[3],
        Map3DPalette.steel,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.roofSlate,
    ]

    /// Its road 70 m over the sea (the studio's: the truss's foot 61 m
    /// up, the navigation clearance), 78 m over the foot of its
    /// foundations; both halves at one height: the mean ground at a
    /// half's two ends (a shore and the strait) is lower than that, so
    /// its 0 stays on the sea (the map's datum, ``baseHeight`` 0), the
    /// foundations 8 m below (BRIDGE-LANDMARK-DECK; the map's own
    /// bridge, under the two together, left out).
    static let deck: Float = 78.0

    /// 534 m by 32 m turned 32°; 140.8 m to the towers' tops over the
    /// 8 m foundations.
    static let size: (x: Float, y: Float, z: Float) = (469.06, 308.83, 148.80)

    /// The Shimonoseki half: from the anchorage on the Honshu shore,
    /// over its tower, to the middle of the main span.
    static let shimonoseki = Map3DLandmarkRegistration(
        id: "yamaguchi-kanmon-bridge-shimonoseki", map: "fukuoka",
        // 267 m north-west of the middle of OSM way 1116301427 (33.9621673,
        // 130.9577921) along its long side, in the map's own metres (its
        // Mercator is 1.3% longer here than on the ground, so the halves
        // meet), and the `--centre` shift: 0.27 m west, 0.47 m north.
        latitude: 33.9634264, longitude: 130.9553677,
        sink: 8.0, deck: deck,
        palette: palette,
        floodlit: [2],
        encoded: Shimonoseki.encoded,
        size: size)

    /// The Moji half: the same, turned round, from the middle of the main
    /// span to the anchorage on the Kyushu shore.
    static let moji = Map3DLandmarkRegistration(
        id: "yamaguchi-kanmon-bridge-moji", map: "fukuoka",
        // 267 m south-east of the outline's middle, and the shift turned
        // round: 0.27 m east, 0.47 m south.
        latitude: 33.9609081, longitude: 130.9602165,
        sink: 8.0, deck: deck,
        palette: palette,
        floodlit: [2],
        encoded: Moji.encoded,
        size: size)

    /// The Shimonoseki half's meshes.
    enum Shimonoseki {}
    /// The Moji half's meshes.
    enum Moji {}
}

extension Map3DYamaguchiKanmonBridge.Moji {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiKanmonBridgeMojiMesh.encoded }
}

extension Map3DYamaguchiKanmonBridge.Shimonoseki {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiKanmonBridgeShimonosekiMesh.encoded }
}
