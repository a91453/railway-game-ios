import Map3DMeshData

/// Decision 928: Ci'en Pagoda (慈恩塔) on Shabalan Mountain above Sun Moon
/// Lake. Decision 2294: modelled again by the local studio from photographs
/// and OpenStreetMap's outlines (lessons in the private assets repository's
/// `docs/studio/lessons/tw-landmark-cien-pagoda.md`): nine octagonal storeys
/// of warm brick, each with a dark eave and from the third a white balcony,
/// on three terraces of white stone with 20 steps up from the south, where
/// its door and the path are. Written here by
/// `tools/landmarks/glb_to_swift.py --centre --turn 0 --raise 16.00` (``encoded``).
/// Its woods are ``Map3DCienPagodaGrove``.
enum Map3DCienPagoda {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-cien-pagoda", map: "taiwan",
        // The tower's middle is OpenStreetMap's (way 1198896246,
        // 23.8419725, 120.9208010), 0.3 m north of the footprint's.
        latitude: 23.8419697, longitude: 120.9208010,
        // Its foot 925.00 m over the datum, so that the foot of its steps is
        // at the 941.00 m it was measured at, on ``ground``.
        baseHeight: 944.00, sink: 19.00,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.timber, Map3DPalette.signBracket, Map3DPalette.heritageBrick, Map3DPalette.cityRoofs[2].color, Map3DPalette.tileWhite,
            Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.granite, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen,
            Map3DPalette.paneSky, Map3DPalette.slatGold, Map3DPalette.arcade,
        ],
        // Lit at night (decision 2242): the brick, the white balconies, the
        // brackets under the eaves and the finial; its eaves stay dark.
        floodlit: [0, 4, 9, 11],
        encoded: encoded,
        body: [(-22.30, -21.87), (22.30, -21.87), (22.30, 21.87), (-22.30, 21.87)],
        // The lowest terrace 44.4 m by 41.3 m, the finial 46 m over the foot
        // of the steps; 16 m of it in the hill.
        size: (44.60, 43.74, 62.00),
        // It has its own trees.
        clearsProps: true)

    /// The hilltop, level a hand under the foot of its steps, from the
    /// forecourt to its terraces' back. The map's ground, 64 m corners
    /// levelled again (decision 737), stands anywhere from 923 to 941 m
    /// under it, by where the game began: its foundations would show, or its
    /// steps end in the air.
    static let ground = Map3DSurveyedGround(id: "tw-cien-pagoda", latitude: registration.latitude, longitude: registration.longitude,
                                            corners: [], level: (940.90, [(-24, -30), (24, -30), (24, 23), (-24, 23)]))
}

extension Map3DCienPagoda {
    static var encoded: [String: String] { Map3DMeshData.Map3DCienPagodaMesh.encoded }
}
