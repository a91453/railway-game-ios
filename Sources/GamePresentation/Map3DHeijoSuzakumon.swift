import Map3DMeshData

/// Decision 2045: Suzakumon, the main gate of the Heijo Palace site in Nara
/// (rebuilt in 1998): the two-storey gate on its granite platform and the
/// three stretches of earthen wall either side of it, from the studio's
/// model (the outlines © OpenStreetMap contributors, ways 378251094,
/// 592409737, 592409738 and 592409739, ODbL 1.0; the heights from the
/// Geospatial Information Authority of Japan's elevation data).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.00`: the studio's
/// origin, the middle of the gate, is within 0.2 m of the middle of the
/// footprint. The map draws the whole site as a park, 0.21 m over its
/// ground, which rises 0.14 m to the paving's north-west corner: a quarter
/// of a metre higher than surveyed, all the paving is clear of it.
enum Map3DHeijoSuzakumon {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-heijo-suzakumon", map: OverseasMap.kansai.packFolder,
        latitude: 34.686925, longitude: 135.794284,
        sink: 2.75,
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paved, Map3DPalette.patinaGreen,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.terrazzo,
                  Map3DPalette.concrete, Map3DPalette.ballast, Map3DPalette.plaza],
        floodlit: [0],
        encoded: encoded,
        // The hut (way 592409736) 2 m south of the eastern wall.
        keeps: [(east: 38.9, north: -5.9)],
        size: (171.71, 27.60, 26.31))
}

extension Map3DHeijoSuzakumon {
    static var encoded: [String: String] { Map3DMeshData.Map3DHeijoSuzakumonMesh.encoded }
}
