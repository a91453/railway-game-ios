import Map3DMeshData

/// Taipei Confucius Temple (臺北市孔廟) at Dalongdong, decision 2402, the
/// whole precinct: the main hall and its cloister, the gates before it, the
/// half-moon pool and the screen wall on the street, the Minglun Hall to the
/// west, the garden and the walls round them, from the author's studio's
/// model. Its outlines © OpenStreetMap contributors, ODbL 1.0; no writing is
/// on it. (Tainan's is ``Map3DTainanConfuciusTemple``.)
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.55 --pack`; the
/// studio's origin is the middle of the precinct.
enum Map3DTaipeiConfuciusTemple {
    static let latitude = 25.072681548688468, longitude = 121.51650784314116

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-confucius-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        // The map's ground is level to 0.3 m here, 0.1 m under its paving.
        sink: 1.55,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.playerRim, Map3DPalette.plaza,
            Map3DPalette.redBrick, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
            Map3DPalette.trunk, Map3DPalette.water,
        ],
        // The walls behind its columns, the stone terrace of the main hall
        // and the bridge over the pool lit at night (decision 2242).
        floodlit: [0, 6],
        source: .packed(Map3DTaipeiConfuciusTempleMesh.self),
        // The houses outside its eastern wall.
        keeps: [(63.9, 37), (58.2, -8.9), (57.4, -24.5), (65.2, -61.9)],
        size: (110.64, 134.72, 18.53),
        clearsProps: true)
}
