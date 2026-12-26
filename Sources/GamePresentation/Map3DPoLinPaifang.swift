import Map3DMeshData

/// Decision 2262: the stone arch (牌坊) of Po Lin Monastery on Ngong Ping's
/// piazza, four posts, three openings and three roofs, over the path to the
/// Buddha's stairs (OSM way 1445426650), with the round altar behind it (way
/// 114127017) in three tiers and its arc of thirteen stone posts. From the
/// studio's model; the tablet over the arch is blank.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.60`: the model is
/// already turned to the map and centred.
enum Map3DPoLinPaifang {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-po-lin-paifang", map: "hongkong",
        latitude: 22.2551597, longitude: 113.9063324,
        // The studio's zero, 441.00 m over the datum, is 2.60 m over the
        // model's foot, and the ground at its middle
        // (``Map3DTianTanBuddha/ground``) 0.49 m over that zero.
        sink: 3.09,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.platform, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.portal,
            Map3DPalette.slatGold, Map3DPalette.arcade,
        ],
        // Decision 2242: the arch, and the altar's edges.
        floodlit: [1, 3, 5],
        encoded: encoded,
        body: [(-4.91, -28.58), (21.35, -15.53), (-0.14, 27.70), (-26.39, 14.65)],
        size: (42.50, 45.27, 16.15),
        terraces: terraces,
        clearsProps: true)

    /// The altar's foot, 3.38 m over the model's, for the piazza over it to
    /// be cut away.
    static let terraces: [Map3DLandmarkTerrace] = [
        Map3DLandmarkTerrace([
            (5.80, 0.43), (7.79, 5.81), (7.57, 11.54), (5.17, 16.75), (0.96, 20.65), (-4.42, 22.64), (-10.15, 22.42),
            (-15.36, 20.02), (-19.26, 15.81), (-21.25, 10.43), (-21.03, 4.70), (-18.63, -0.51), (-14.42, -4.41), (-9.04, -6.40),
            (-3.31, -6.18), (1.90, -3.78),
        ].map { ($0.0, $0.1, 3.38) }),
    ]
}

extension Map3DPoLinPaifang {
    static var encoded: [String: String] { Map3DMeshData.Map3DPoLinPaifangMesh.encoded }
}
