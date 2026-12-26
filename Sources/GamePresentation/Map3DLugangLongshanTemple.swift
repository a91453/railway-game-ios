import Map3DMeshData

/// Decision 1943: Lugang Longshan Temple (鹿港龍山寺; no part of Taipei's,
/// ``Map3DLongshanTemple``), the whole walled precinct: the free-standing
/// gate, the hall of five doors, the stage under its double roof, the two
/// banyans, the worship hall, the main hall, the rear hall and the galleries
/// down both sides. Modelled by the local studio on OpenStreetMap's outlines
/// (way 221190489 and those in it, ODbL), its heights read from photographs,
/// and written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre` (``encoded``). A registered landmark (decision 895).
enum Map3DLugangLongshanTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-lugang-longshan-temple", map: "taiwan",
        // The studio's origin is 24.050474599, 120.435588251; the
        // footprint's middle 0.65 m west and 0.38 m north of it.
        latitude: 24.05047801, longitude: 120.43558186,
        // On level ground, its walls 0.25 m down into it.
        sink: 0.25,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.terrazzo, Map3DPalette.concrete,
                  Map3DPalette.limestoneWarm, Map3DPalette.trunk, Map3DPalette.arcade, Map3DPalette.signBracket,
                  Map3DPalette.canopy, Map3DPalette.patinaGreen, Map3DPalette.crown, Map3DPalette.park],
        floodlit: [2],
        encoded: encoded,
        // The house behind the south gallery, 8 m off its wall, in the same
        // 4 m squares as the precinct's plan.
        keeps: [(-13.32, -41.93)],
        // 12.65 m over the ground.
        size: (136.99, 58.65, 12.90))
}

extension Map3DLugangLongshanTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DLugangLongshanTempleMesh.encoded }
}
