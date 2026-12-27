// Decision 2282: Sun Moon Lake's Wenwu Temple (文武廟), the whole precinct up
// its hillside in one landmark: the steps from the road, the archway, the two
// red stone lions, the two hexagonal pavilions, the great stairs, the front
// hall between its bell and drum towers, the three-roofed tower at the
// south-eastern corner, the middle hall (Wusheng Hall) with its side halls,
// the rear hall (Dacheng Hall) with its two lookouts, the wishing pond and
// the stone gate with its two pillars on the hill behind. In the place of
// decision 928's three halls, each of which stood on its own piece of ground
// with nothing between them. Modelled by the local studio from photographs
// and OpenStreetMap's outlines (the private assets repository's
// `game-art-previews/docs/art/tw-landmark-wenwu-temple-2026-12`, lessons
// `docs/studio/lessons/tw-landmark-wenwu-temple.md`), already turned as the
// temple stands (its front to 236 degrees), its middle at the origin, and
// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 7.60`
// (``encoded``). Its woods are ``Map3DWenwuMainHallGrove``.

import Map3DMeshData

enum Map3DWenwuTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-wenwu-temple", map: "taiwan",
        latitude: 23.8699132, longitude: 120.9275982,
        // Its foot 796.45 m over the datum whatever the ground at its middle
        // (815 to 817 m, by where the game began), so that every level is at
        // the height it was measured at: the road 804.05 m, the forecourt
        // 805.40 m, the stone gate 828.35 m.
        baseHeight: 822.00, sink: 25.55,
        // Its materials' names are the palette's own but the last, its walls
        // below the road's level (`arcade`, meant to be in the ground): the
        // map's road there is up to 5 m lower, so they are the stone every
        // base down a slope is (``LandmarkMesh/plinthStone``). It has no
        // glass (`paneSky` is the wishing pond's water).
        palette: [
            Map3DPalette.terracottaTile, Map3DPalette.track, Map3DPalette.playerRoof, Map3DPalette.heritageBrick, Map3DPalette.slatGold,
            Map3DPalette.bracketGreen, Map3DPalette.signBracket, Map3DPalette.patinaGreen, Map3DPalette.tileWhite, Map3DPalette.terrazzo,
            Map3DPalette.stone, Map3DPalette.granite, Map3DPalette.portal, Map3DPalette.rollerDoor, Map3DPalette.slateRoofTile,
            Map3DPalette.limestoneWarm, Map3DPalette.platform, Map3DPalette.schoolWalls, Map3DPalette.paneSky, Map3DPalette.plant,
            Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.trunk, Map3DPalette.stone,
        ],
        // Lit at night (decision 2242): the red walls and lions, the gold of
        // the ridges, the two colours of the bracket bands and the white
        // stone. Its roofs stay dark, so that their outline shows.
        floodlit: [3, 4, 5, 7, 8],
        encoded: encoded,
        // The Matchmaker Temple and the toilets beside it are not its own.
        keeps: [(-9.0, 32.5), (-34.3, 17.6)],
        // Turned with its walls.
        body: [(-68.61, -11.05), (-33.67, -63.47), (66.59, 3.37), (31.65, 55.79)],
        size: (122.63, 106.57, 44.35),
        terraces: terraces,
        // It has its own trees.
        clearsProps: true)

    /// Its levels up the hillside, for the ground over them to be cut away:
    /// metres east and north of its middle and over its foot, a hand under
    /// the model's paving.
    static let terraces: [Map3DLandmarkTerrace] = [
        // The road's edge.
        level(7.72, [(-58.63, -24.95), (-45.99, -43.91), (-45.46, -39.83), (-54.66, -26.03)]),
        // The forecourt.
        level(8.90, [(-61.31, -7.02), (-57.94, -21.11), (-42.18, -44.75), (-30.47, -53.28), (-14.51, -42.64), (-45.35, 3.62)]),
        level(8.90, [(-43.79, 1.28), (-16.07, -40.30), (-7.91, -34.86), (-35.63, 6.72)]),
        // The tower at the corner.
        level(12.20, [(-10.25, -36.42), (-5.25, -43.92), (3.75, -37.92), (-1.25, -30.42)]),
        // The front hall.
        level(13.76, [(-35.63, 6.72), (-7.91, -34.86), (2.74, -27.76), (-24.98, 13.82)]),
        // The yard behind it.
        level(14.40, [(-24.98, 13.82), (2.74, -27.76), (8.05, -24.22), (-19.67, 17.36)]),
        level(14.40, [(-12.41, 6.47), (0.79, -13.33), (2.65, -12.09), (-10.55, 7.71)]),
        // Round the middle hall.
        level(16.90, [(-10.55, 7.71), (2.65, -12.09), (5.14, -10.43), (-8.06, 9.37)]),
        level(16.90, [(-19.67, 17.36), (-12.41, 6.47), (11.74, 22.57), (4.48, 33.46)]),
        level(16.90, [(0.79, -13.33), (8.05, -24.22), (32.20, -8.12), (24.94, 2.77)]),
        level(16.90, [(-8.06, 9.37), (-7.68, 8.80), (12.12, 22.00), (11.74, 22.57)]),
        level(16.90, [(4.76, -9.86), (5.14, -10.43), (24.94, 2.77), (24.56, 3.34)]),
        // The middle hall's terrace.
        level(18.26, [(-7.68, 8.80), (4.76, -9.86), (24.56, 3.34), (12.12, 22.00)]),
        // The rear hall.
        level(20.90, [(4.48, 33.46), (32.20, -8.12), (54.34, 6.64), (26.62, 48.22)]),
        // Beside its right wing.
        level(24.60, [(44.17, -0.14), (48.01, -5.90), (58.18, 0.88), (54.34, 6.64)]),
        // The walk behind it.
        level(27.85, [(26.12, 48.97), (58.18, 0.88), (60.49, 2.42), (28.43, 50.51)]),
        // The stone gate.
        level(31.85, [(28.43, 50.51), (57.15, 7.43), (61.32, 10.21), (32.60, 53.29)]),
    ]

    private static func level(_ height: Float, _ ring: [(x: Float, y: Float)]) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) })
    }
}

extension Map3DWenwuTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenwuTempleMesh.encoded }
}

extension Map3DPalette {
    /// Decision 928: the dark green of a temple's painted bracket band
    /// under its eaves: the green the N700S already wrote for itself, now
    /// the palette's.
    static let bracketGreen = Map3DColor.rgb(0x1D4A44)
}
