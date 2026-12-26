import Map3DMeshData

/// Decision 1953: Chaotian Temple (北港朝天宮) in Beigang, Yunlin, all of its
/// halls: the front hall and the gates either side, the bell and drum
/// towers, the main hall under its two eaves (18.7 m, read from
/// photographs), the Guanyin hall and the hall of the goddess's parents
/// behind it, the furnace and the two western houses. Modelled by the local
/// studio on aerial photographs, in the place of OpenStreetMap's 22
/// buildings (ways 1274037894 to 1274037915, ODbL), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DBeigangChaotianTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-beigang-chaotian-temple", map: "taiwan",
        // The studio's origin is the sight's own place
        // (``AttractionCatalog``), 23.56811, 120.30467; the footprint's
        // middle 2.07 m east and 1.76 m south of it.
        latitude: 23.56809419, longitude: 120.30469029,
        sink: 0.25,
        // The materials have their slots' names.
        palette: [Map3DPalette.slatGold, Map3DPalette.gold, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.redBrick, Map3DPalette.patinaGreen, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo,
                  Map3DPalette.concrete, Map3DPalette.portal, Map3DPalette.ballast, Map3DPalette.arcade,
                  Map3DPalette.signBracket, Map3DPalette.trainRed],
        floodlit: [1, 6, 13],
        encoded: encoded,
        // The small building across the lane west of the furnace.
        keeps: [(-25.8, -16.4)],
        size: (46.15, 65.24, 18.95))
}

extension Map3DBeigangChaotianTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DBeigangChaotianTempleMesh.encoded }
}
