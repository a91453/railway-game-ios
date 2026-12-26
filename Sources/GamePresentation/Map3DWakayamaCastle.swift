import Map3DMeshData

/// Decision 2031: the keep of Wakayama Castle on the top of Torafusuyama,
/// where the Hanwa Line ends: the great keep of three storeys, the small
/// keep, the kitchen, the two turrets, the Kusunoki Gate and the galleries
/// that join them in a ring round their court, on their stone walls, from
/// the studio's model (outlines © OpenStreetMap contributors, ODbL 1.0;
/// heights from the Geospatial Information Authority of Japan's elevation
/// tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 13.00 --centre
/// --deeper-bases=-6:7,-5.8:7,-5.6:7`. The studio measured from the middle of
/// the ring (34.227573, 135.171196); it is registered at the middle of its
/// whole footprint, 1.20 m west and 0.35 m north of that.
enum Map3DWakayamaCastle {
    /// The hilltop the ring stands on, its two 64 m cells at one level. The
    /// drawn ground made a ridge of it, 34 m high in the middle and 10 m
    /// lower under the north-western turret; the real one is level within
    /// 2 m round the walls. The level is that of the world's own corner in
    /// the middle of the hill, 38 m.
    static let site = Map3DLevelledSite(id: "jp-wakayama-castle", latitude: 34.2275762, longitude: 135.1711829,
                                        west: -49.89, east: 49.89, south: -32, north: 22)

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-wakayama-castle", map: OverseasMap.kansai.packFolder,
        latitude: 34.2275762, longitude: 135.1711829,
        // The ground is 2 m under the studio's datum (13 m over the model's
        // foot), so the ramp up to the Kusunoki Gate starts on it, as the
        // real one does from its forecourt 1.9 m under the datum. The walls
        // go on 11 m into the ground: they still reach it where track in the
        // hill keeps the ground under them as the world has it.
        sink: 11,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.arcade, Map3DPalette.ballast,
                  Map3DPalette.portal, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.embankment],
        floodlit: [0, 6],
        encoded: encoded,
        // 31.61 m over the ground, to the dolphins on the great keep's ridge.
        size: (99.78, 64.01, 42.61))
}

extension Map3DWakayamaCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DWakayamaCastleMesh.encoded }
}
