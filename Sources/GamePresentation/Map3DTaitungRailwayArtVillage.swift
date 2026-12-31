import Map3DMeshData

/// Decision 2399: Taitung Railway Art Village (臺東鐵道藝術村), the old
/// Taitung Station in the middle of the town, closed in 2001: the station
/// house on Tiehua Road, its two platforms (one roofed in steel, one in flat
/// concrete), the lawn over the old yard with its tracks, the turntable in
/// its pit, the engine shed to the north-west and three goods sheds to the
/// south-east. Modelled by the local studio on OpenStreetMap's outlines
/// (ODbL), the open elevation model, survey photographs from the air and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 4`: it goes on 4 m
/// under its lawn.
enum Map3DTaitungRailwayArtVillage {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taitung-railway-art-village", map: "taiwan",
        latitude: 22.7520247732, longitude: 121.1469907876,
        sink: 4,
        palette: [Map3DPalette.terrazzo, Map3DPalette.paneSky, Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge,
                  Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.heritageBrick,
                  Map3DPalette.limestoneWarm, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
                  Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.water],
        // paneSky: upright panes only. At night the pale walls are lit: the
        // station house's and one goods shed's.
        glass: [1], floodlit: [0],
        source: .packed(Map3DTaitungRailwayArtVillageMesh.self),
        body: outline.map { corners[$0] },
        size: (440.78, 376.22, 16.52),
        terraces: pieces.map { piece in Map3DLandmarkTerrace(piece.map { (corners[$0].x, corners[$0].y, 4.1) }, open: [0, 1, 2]) },
        clearsProps: true)

    /// The grounds' corners, metres east and north of their middle.
    private static let corners: [(x: Float, y: Float)] = [
        (-133.10, 161.16), (-220.39, 124.59), (-208.09, 151.38), (-163.85, 188.11), (153.86, -152.15), (220.39, -168.03),
        (200.93, -188.11), (113.14, -143.46), (96.53, -152.67), (54.47, -115.84), (34.37, -137.95), (-10.93, -106.01),
        (-73.38, 100.44), (-74.07, -4.41), (135.01, -143.05), (-7.84, -84.71), (28.24, 4.04), (-30.73, -50.44),
    ]

    /// What the track is kept clear of: the corners round them all.
    private static let outline = [6, 10, 11, 1, 2, 3, 0, 5]

    /// The whole of the grounds in triangles, level a little under the
    /// lawns and the ballast: where the map's ground is higher it is cut
    /// away, with no wall round it.
    private static let pieces = [
        [0, 1, 2], [2, 3, 0], [4, 5, 6], [7, 8, 9], [9, 10, 11], [1, 12, 13], [1, 0, 12], [14, 5, 4],
        [14, 7, 9], [9, 11, 15], [16, 13, 12], [5, 14, 16], [16, 15, 17], [13, 16, 17], [9, 16, 14], [15, 16, 9],
    ]
}
