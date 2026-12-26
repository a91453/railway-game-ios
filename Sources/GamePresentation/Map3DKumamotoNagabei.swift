// Decision 2118: Kumamoto Castle's Nagabei (熊本城長塀), the 234 m wall of
// white plaster and black boards on its stone wall (ishigaki) above the
// north bank of the Tsuboi River, on Fukuoka's map. The local studio's
// model, along OpenStreetMap's way 375783919; it takes the place of decision
// 1018's (continued 7). Written by `tools/landmarks/glb_to_swift.py
// --turn 0` (``encoded``; decision 2118 has the command).

import Map3DMeshData

/// Kumamoto Castle's Nagabei (long wall and stone wall) along the Tsuboi River.
enum Map3DKumamotoNagabei {
    static let registration = Map3DLandmarkRegistration(
        id: "kumamoto-nagabei", map: "fukuoka",
        // The middle of the way, the studio's origin; the footprint's middle
        // is 0.14 m from it.
        latitude: 32.8035708, longitude: 130.7062753,
        // Its base goes 8 m under the studio's 0. The map's smoothed ground
        // rises and falls 6 m along it: set so that the plaster wall is in
        // the ground nowhere.
        sink: 5.50,
        // plaster, plasterShade, boardBlack, tile, tileEdge, ridge, boardOld,
        // boardGrey, stone.
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.arcade, Map3DPalette.shopInterior, Map3DPalette.ballast,
        ],
        floodlit: [0],
        encoded: encoded,
        // The harness turret (馬具櫓) 2 m past its west end is drawn.
        keeps: [(-123.4, -41.0)],
        // The wall itself, 5 m wide on the slant, not the 90 m deep box
        // round it, which reaches over the river to the tram.
        body: [(-108.21, -45.17), (110.11, 40.28), (108.31, 44.88), (-110.01, -40.57)],
        size: (220.06, 89.99, 13.40))
}

extension Map3DKumamotoNagabei {
    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoNagabeiMesh.encoded }
}
