import Map3DMeshData

/// Decision 1931: the Taipei Performing Arts Center (臺北表演藝術中心,
/// 63.9 m) beside Jiantan station: the glass cube behind its rippled
/// curtain wall with the garden on its roof, the Globe Playhouse, a ball
/// on two raking legs, out of its east side towards the metro, the Grand
/// Theatre out of its south side and the Blue Box out of its north one,
/// all over open air, and the two dark towers behind them. Modelled by
/// the local studio on OpenStreetMap's outline (way 449040993, ODbL),
/// its shape read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre
/// --slope 0,0 --feet-deeper 1.75` (``encoded``). Decision 895: a
/// registered landmark.
enum Map3DTaipeiPerformingArtsCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-performing-arts-center", map: "taiwan",
        // The studio's origin is 25.0851095, 121.5242091; the footprint's
        // middle 2.53 m east and 0.67 m south of it.
        latitude: 25.0851035, longitude: 121.5242342,
        // The map's ground falls up to 1.6 m to the west and north under
        // it: its floor is on the ground at its middle, and its walls,
        // columns and legs go 2 m down. No `plinth`: that is a base over
        // the open ground under its three theatres too.
        sink: 2,
        // glassCrest, glassFlank, floorBand, shellPanel, shellSeam,
        // theatrePanel, theatrePanelB, theatreSeam, soffit, slotGlass,
        // towerClad, towerRib, legSteel, stairShaft, lobbyGlass, roofDeck,
        // roofGarden, roofCourt: all existing slots.
        palette: [Map3DPalette.slateRoofTile, Map3DPalette.playerRim, Map3DPalette.tankSteel, Map3DPalette.shutterGrey,
                  Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.concreteWalls[0], Map3DPalette.steel,
                  Map3DPalette.steel, Map3DPalette.playerRim, Map3DPalette.signBracket, Map3DPalette.playerRim,
                  Map3DPalette.slateRoofTile, Map3DPalette.arcade, Map3DPalette.tunnelLining, Map3DPalette.concrete,
                  Map3DPalette.embankment, Map3DPalette.houseWalls[6].color],
        glass: [0, 1, 9, 14],
        encoded: encoded,
        // 63.9 m over its floor.
        size: (99.69, 125.74, 65.90))
}

extension Map3DTaipeiPerformingArtsCenter {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiPerformingArtsCenterMesh.encoded }
}
