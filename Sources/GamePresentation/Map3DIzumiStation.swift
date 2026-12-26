import Map3DMeshData

/// Decision 2234: Izumi Station (出水駅) in Kagoshima, on Kyushu's map: the
/// Kyushu Shinkansen's hall under its seven folded bays, the wings of a
/// crane, with its platforms on the viaduct; and beside it the Hisatsu
/// Orange Railway's office, its two platforms on the ground and their
/// footbridge, the public way over them with its round stair tower, and the
/// bus shelters. Modelled by the local studio on OpenStreetMap's outlines
/// and tracks (ODbL), the Geospatial Information Authority of Japan's
/// heights and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.50`: its feet reach
/// 2.50 m under its western forecourt.
///
/// The game lays the Shinkansen here 4.05 m higher than the model has it,
/// and the hall goes up with the rails (``registration``). In one piece
/// with it the railway's office and footbridge were stretched by a half,
/// and a player's own stop on the railway's tracks had the game's platforms
/// in the model's while the Shinkansen was not bought; so what stands on the
/// ground is a landmark of its own (``grounds``), from the same origin.
/// Its far model has the forecourt's two southern pines of the near one,
/// which the studio's had left out: they reach furthest east.
enum Map3DIzumiStation {
    /// The Shinkansen's hall, platforms and viaduct.
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-izumi", map: "fukuoka",
        latitude: 32.089520, longitude: 130.358080,
        // Its 0 at the western forecourt, 14.60 m over the sea; the game's
        // ground at the origin, between the two railways, is 15.38 m.
        sink: 3.28,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail,
                  Map3DPalette.roof, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.tankSteel],
        // paneSky: upright panes only.
        glass: [3],
        encoded: encoded,
        // The game's two tracks are some 4 m east of the real ones; the hall
        // stays where it is, off the road along its east side.
        station: Map3DStationLandmark(railHeight: 13.80, suppressesPlatforms: .all, keepsBelow: 6.90, maxShift: 0, ownsPlatforms: true,
                                      middle: (13.015, 12.355), clearsBetweenTracks: true),
        size: (111.35, 202.19, 25.14))

    /// What stands on the ground: the Hisatsu Orange Railway's station, the
    /// way over the tracks as far as the hall, the bus shelters and the
    /// eastern forecourt's timber arcade.
    static let grounds = Map3DLandmarkRegistration(
        id: "jp-station-izumi-grounds", map: "fukuoka",
        latitude: 32.089520, longitude: 130.358080,
        sink: 3.28,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete,
                  Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
                  Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.plaza,
                  Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.roof, Map3DPalette.slatGold,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.timber],
        glass: [8],
        encoded: groundsEncoded,
        // A player's own stop on the railway's tracks uses these platforms.
        station: Map3DStationLandmark(suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true, middle: (-25.555, -2.335)),
        // The two buildings north of the bus shelters (OpenStreetMap ways
        // 1536015461 and 1536015460), a few metres clear of it.
        keeps: [(-62.85, 68.61), (-73.39, 94.37)],
        size: (134.99, 137.39, 18.68))
}

extension Map3DIzumiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DIzumiStationMesh.encoded }
    static var groundsEncoded: [String: String] { Map3DMeshData.Map3DIzumiStationGroundsMesh.encoded }
}
