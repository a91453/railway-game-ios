import Map3DMeshData

/// Decision 938: Po Lin Monastery (寶蓮禪寺) at Ngong Ping, Lantau, below
/// the Tian Tan Buddha. Decision 2262: the studio's second model, the whole
/// precinct from west to east: the Hall of Skanda with its archway, the bell
/// and drum towers, the Hall of the Great Hero (大雄寶殿), the Grand Hall of
/// Ten Thousand Buddhas (萬佛寶殿) under its four eaves, the refectory, the
/// monks' and guests' houses, the round pond and the walls. Laid to
/// OpenStreetMap's outlines (the two great halls ways 46486825 and
/// 486775882), its levels the Lands Department's 3D Visualisation Map's.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.50`: the model is
/// already turned to the map and centred.
enum Map3DPoLinMonastery {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-po-lin-hall", map: "hongkong",
        latitude: 22.2554586, longitude: 113.9078522,
        // The studio's zero, 442.20 m over the datum, is 2.50 m over the
        // model's foot, and the ground at its middle
        // (``Map3DTianTanBuddha/ground``) 0.75 m over that zero.
        sink: 3.25,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.terracottaTile, Map3DPalette.playerRoof, Map3DPalette.slatGold, Map3DPalette.heritageBrick, Map3DPalette.redBrick,
            Map3DPalette.patinaGreen, Map3DPalette.playerRim, Map3DPalette.platform, Map3DPalette.terrazzo, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.portal, Map3DPalette.bridge, Map3DPalette.timber, Map3DPalette.signBracket,
            Map3DPalette.paneSky, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.trunk, Map3DPalette.arcade,
        ],
        // Decision 2242: the roofs' ribs, the terraces' edges and the columns.
        floodlit: [1, 7, 12],
        encoded: encoded,
        // The Lands Department's houses beside its walls, which the model
        // does not have: north of the refectory, before the western wall,
        // south of the Grand Hall and south-east of it. (The kiosk at its
        // north-western corner is left out: the lane is drawn over it.)
        keeps: [(-43.4, 50.9), (-21.1, 52.6), (-59.3, -20.3), (-56.5, -19.6), (11.0, -37.5), (22.5, -25.8), (61.3, -26.9)],
        body: [(-52.51, -46.26), (55.47, -39.89), (50.06, 51.84), (-57.92, 45.46)],
        size: (113.67, 97.51, 40.10),
        terraces: terraces,
        // It has its own trees.
        clearsProps: true)

    /// Its courts and terraces, for the ground over them to be cut away:
    /// metres east and north of its middle, each with its paving's height
    /// over the model's foot.
    static let terraces: [Map3DLandmarkTerrace] = paved.map { level in .init(level.ring.map { ($0.x, $0.y, level.height) }) }

    private static let paved: [(height: Float, ring: [(x: Float, y: Float)])] = [
        // The western court, before the Hall of the Great Hero.
        (3.50, [(-53.66, -28.70), (-15.12, -26.67), (-18.29, 33.55), (-56.83, 31.52)]),
        // The strip between it and the eastern court.
        (3.50, [(-15.71, -15.49), (-12.71, -15.33), (-15.29, 33.70), (-18.29, 33.55)]),
        // The court round the Hall of the Great Hero.
        (3.50, [(-12.71, -15.33), (14.25, -13.91), (12.22, 24.64), (-14.74, 23.22)]),
        // The planted strips south and north of it.
        (3.65, [(-15.12, -26.67), (14.84, -25.09), (14.25, -13.91), (-15.71, -15.49)]),
        (3.65, [(-14.74, 23.22), (12.22, 24.64), (11.67, 35.12), (-15.29, 33.70)]),
        // The terrace of the Grand Hall of Ten Thousand Buddhas, cut up to
        // 6 m into the hillside.
        (8.80, [(14.50, -18.50), (56.84, -16.27), (54.32, 31.46), (11.98, 29.23)]),
    ]
}

extension Map3DPoLinMonastery {
    static var encoded: [String: String] { Map3DMeshData.Map3DPoLinMonasteryMesh.encoded }
}
