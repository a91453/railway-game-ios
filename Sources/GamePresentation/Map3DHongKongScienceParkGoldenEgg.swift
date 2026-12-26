import Map3DMeshData

/// Decision 2146: the "Golden Egg" of Hong Kong's Science Park at Pak Shek
/// Kok, the Charles K. Kao Auditorium: a golden shell lying aslant on nine
/// leaning columns over a glazed foyer, with its stair tower, its bridge to
/// the building beside it, three low steps round the plaza and the end of a
/// pool. From the studio's model (its place from OpenStreetMap ways
/// 135716424 and 1345790055, ODbL 1.0; its shape measured from the Lands
/// Department's 3D Visualisation Map). No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.0 --centre`. The
/// studio measured from 22.426512, 114.211241; it is registered at the
/// middle of its footprint, 4.55 m west and 4.20 m north of that, so every
/// part stands where it was measured.
enum Map3DHongKongScienceParkGoldenEgg {
    static let latitude = 22.4265497, longitude = 114.2111968

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-science-park-golden-egg", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0 is 2 m over the model's foot, and the lowest of its
        // steps and its water 0.18 and 0.24 m over that: 15 cm more keeps the
        // map's own ground and lake from showing through them.
        sink: 1.85,
        palette: [Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.plaza, Map3DPalette.timber,
                  Map3DPalette.trunk, Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.concrete,
                  Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.water,
                  Map3DPalette.park],
        glass: [9], floodlit: [0],
        encoded: encoded,
        size: (64.72, 68.04, 25.95))
}

extension Map3DHongKongScienceParkGoldenEgg {
    static var encoded: [String: String] { Map3DMeshData.Map3DHongKongScienceParkGoldenEggMesh.encoded }
}
