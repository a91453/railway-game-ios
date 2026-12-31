import Map3DMeshData

/// The Kwai Tsing Container Terminals (葵青貨櫃碼頭) in Hong Kong, decision
/// 2299: the southern berth, which the Airport Express and the Tung Chung
/// Line look over to: five blue quay cranes with their booms out over the
/// water, the stacks of coloured containers under six yard gantries, the
/// control tower and the long warehouse behind. From the author's studio's
/// model, its outline and place © OpenStreetMap contributors (way
/// 230401302), ODbL 1.0, its heights and proportions checked against the
/// Lands Department's 3D Visualisation Map. No company's name, mark or
/// livery is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 6.5 --centre`: the
/// studio's origin is 22.3399125, 114.1254756; it is registered at the
/// middle of its box, 2.40 m east and 10.60 m north of that.
enum Map3DHKKwaiTsingTerminals {
    static let latitude = 22.3400076583, longitude = 114.1254989533

    /// The 64 m corners under the berth and round it a hand under its paving,
    /// 5 m over the datum, as the terrain model has the reclaimed land: the
    /// scene's levelling lays them 1 to 3 m lower towards the sea and up to
    /// 1.8 m higher towards the hill behind, and the coarse cells of the
    /// harbour along the quay, here land, pull them down to the water. The
    /// corners off the quay stay the harbour's.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-kwai-tsing-container-terminals", latitude: latitude, longitude: longitude, corners: [
        (61.0, 263.9, 4.9), (125.0, 263.9, 4.9), (189.0, 263.9, 4.9), (253.0, 263.9, 5),
        (-131.0, 199.9, 4.9), (-67.0, 199.9, 4.9), (-3.0, 199.9, 4.9), (61.0, 199.9, 4.9), (125.0, 199.9, 4.9), (189.0, 199.9, 4.9),
        (253.0, 199.9, 5),
        (-259.0, 135.9, 4.9), (-195.0, 135.9, 4.9), (-131.0, 135.9, 4.9), (-67.0, 135.9, 4.9), (-3.0, 135.9, 4.9), (61.0, 135.9, 4.9),
        (125.0, 135.9, 4.9), (189.0, 135.9, 4.9), (253.0, 135.9, 4.9),
        (-259.0, 71.9, 4.9), (-195.0, 71.9, 4.9), (-131.0, 71.9, 4.9), (-67.0, 71.9, 4.9), (-3.0, 71.9, 4.9), (61.0, 71.9, 4.9),
        (125.0, 71.9, 4.9), (189.0, 71.9, 4.9), (253.0, 71.9, 4.9),
        (-259.0, 7.9, 4.9), (-195.0, 7.9, 4.9), (-131.0, 7.9, 4.9), (-67.0, 7.9, 4.9), (-3.0, 7.9, 4.9), (61.0, 7.9, 4.9),
        (125.0, 7.9, 4.9), (189.0, 7.9, 4.9), (253.0, 7.9, 4.9),
        (-259.0, -56.1, 4.9), (-195.0, -56.1, 4.9), (-131.0, -56.1, 4.9), (-67.0, -56.1, 4.9), (-3.0, -56.1, 4.9), (61.0, -56.1, 4.9),
        (125.0, -56.1, 4.9), (189.0, -56.1, 4.9), (253.0, -56.1, 4.9),
        (-259.0, -120.1, 4.9), (-195.0, -120.1, 4.9), (-131.0, -120.1, 4.9), (-67.0, -120.1, 4.9), (-3.0, -120.1, 4.9), (61.0, -120.1, 4.9),
        (-195.0, -184.1, 4.9),
    ], land: [(-291, -152), (-291, -88), (-291, -24), (-227, -216), (29, -152), (93, -152), (221, -88), (285, -88)])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kwai-tsing-container-terminals", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0, the quay, 5 m over the datum as surveyed; its
        // foundations and the quay wall go 6.5 m down from there.
        baseHeight: 5, sink: 6.5,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.slateRoofTile,
            Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.canopy, Map3DPalette.paneSky,
            Map3DPalette.playerRim, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.patinaGreen, Map3DPalette.slatGold,
            Map3DPalette.limestoneWarm,
        ],
        glass: [9],
        floodlit: [0],
        source: .packed(Map3DHKKwaiTsingTerminalsMesh.self),
        // Turned with the quay, the booms over the water with it.
        body: [(-158.45, -243.78), (269.27, -108.71), (161.47, 232.66), (-266.25, 97.59)],
        size: (501.83, 455.77, 74.00),
        clearsProps: true)
}
