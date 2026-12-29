import Map3DMeshData

/// Gongtian Temple (白沙屯拱天宮) in Tongxiao, Miaoli, decision 2321, whose
/// Mazu walks to Beigang and back each spring: the front hall under its three
/// tiers of roof between the two side towers, the galleries either side, the
/// worship pavilion and the rear hall's long roof in three stretches, from
/// the author's studio's model. Its outline and place © OpenStreetMap
/// contributors, way 557132353, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.70`: the studio's
/// origin is the middle of its footprint already. Its gateway over the
/// street from the station, 361 m to the south-east, is a landmark of its own
/// (``Map3DBaishatunGongtianGate``).
enum Map3DBaishatunGongtianTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-baishatun-gongtian-temple", map: "taiwan", latitude: 24.57145065, longitude: 120.709211225,
        sink: 1.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.redBrick, Map3DPalette.limestoneWarm, Map3DPalette.heritageBrick,
            Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.patinaGreen, Map3DPalette.concrete, Map3DPalette.playerRim,
            Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.playerRoof,
        ],
        // Lit at night (decision 2242): the gilding along its ridges, beams
        // and dragons; its tiles are all roof, and stay dark.
        floodlit: [5],
        source: .packed(Map3DBaishatunGongtianTempleMesh.self),
        // It stands askew of the map.
        body: [(-24.61, -0.98), (-5.95, 23.90), (24.13, 1.34), (5.47, -23.54)],
        size: (48.74, 47.14, 20.15),
        clearsProps: true)
}

/// The gateway (牌樓) over the street that leads from Baishatun's station to
/// the temple, decision 2321: four columns under three tiled roofs, the
/// street running through its middle. Way 1384501066; the rest as
/// ``Map3DBaishatunGongtianTemple``.
enum Map3DBaishatunGongtianGate {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-baishatun-gongtian-gate", map: "taiwan", latitude: 24.569069375, longitude: 120.711656275,
        sink: 1.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
            Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.limestoneWarm, Map3DPalette.playerRim, Map3DPalette.patinaGreen,
            Map3DPalette.playerRoof,
        ],
        // Lit at night as the temple is: the gilding.
        floodlit: [2],
        source: .packed(Map3DBaishatunGongtianGateMesh.self),
        body: [(-5.15, -4.27), (0.80, 6.64), (5.15, 4.27), (-0.80, -6.64)],
        size: (10.60, 13.54, 12.75),
        clearsProps: true)
}
