import Map3DMeshData

/// The Bangka Qingshan Temple (艋舺青山宮) on Guiyang Street in Wanhua, decision
/// 2578, of 1856: a gate hall whose roof rises in two tiers with four dragons
/// along its ridges, a pair of dragon columns and stone lions, a main hall
/// across a court between two galleries, and a rear hall of three storeys,
/// the author's own model. Its outline and place © OpenStreetMap contributors,
/// way 545805290, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DBangkaQingshanTemple {
    static let latitude = 25.039812436691854, longitude = 121.49952064313311

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-bangka-qingshan-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.44,
        palette: [
            Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.playerRoof,
            Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.terracottaTile,
        ],
        // The rear hall's windows; the gate hall's stone, the rims of the
        // ridges and the balustrades, and the gilded beams and gables.
        glass: [6], floodlit: [5, 10],
        source: .packed(Map3DBangkaQingshanTempleMesh.self),
        replaces: [(-2.02, 0.54)],
        // The row of three-storey houses to its north-east.
        keeps: [(15.56, 18.06)],
        body: [
            (-7.39, -3.8), (-7.14, -13.39), (-6.59, -23.4), (-6.2, -23.65), (6.59, -22.94), (6.94, -22.65), (7.38, 0.09),
            (7.36, 0.45), (5.53, 23.64), (2.29, 23.46), (-3.83, 23.12), (-5.27, 23.04),
        ],
        size: (14.77, 47.29, 19.04),
        clearsProps: true)
}
