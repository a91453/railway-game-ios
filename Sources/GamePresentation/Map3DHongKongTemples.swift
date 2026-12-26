// Decision 1018: three of Hong Kong's best-known temples on the Hong Kong
// map: Wong Tai Sin Temple (黃大仙祠) with its entrance arch, Chi Lin
// Nunnery (志蓮淨苑) and Che Kung Temple (車公廟) at Tai Wai. Modelled by
// the local studio from photographs with their fronts to the south, and
// written here by `tools/landmarks/glb_to_swift.py --centre --turn`
// (``encoded``), each turned to face the way OpenStreetMap's outlines
// show its entrance. Each model's middle is set from its main hall's
// OpenStreetMap outline and where that hall stands in the model. Chi Lin
// Nunnery's is the later one of decision 2247, laid on its outlines as it
// was built.

import Map3DMeshData

extension Map3DPalette {
    /// Decision 1018: the green-glazed eave bands and tiles of Wong Tai
    /// Sin's and Che Kung's halls (the studio's `teal`, the cable cars'),
    /// and a cream wall (`cream`, the Alishan coaches' band).
    static let templeTeal = Map3DColor.rgb(0x12A08F)
    static let wallCream = Map3DColor.rgb(0xE9E1CF)
}

/// Wong Tai Sin Temple's main hall and its courtyard, turned 19°
/// anticlockwise to face south-south-east as the hall does.
enum Map3DWongTaiSin {
    /// granite, stone, tileWhite, lantern, dark, teal, templeRidge,
    /// templeRoof.
    static let palette: [UInt32] = [Map3DPalette.granite, Map3DPalette.stone, Map3DPalette.tileWhite, Map3DPalette.lantern,
                                    Map3DPalette.dark, Map3DPalette.templeTeal, Map3DPalette.templeRidge, Map3DPalette.templeRoof]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-wong-tai-sin", map: "hongkong",
        // 15 m south-south-east of the main hall's outline middle (OSM way
        // 264463013, 28.6 m by 20.8 m; the model's hall 30 m by 20 m stands
        // 15 m behind its middle).
        latitude: 22.3427105, longitude: 114.1933774,
        palette: palette,
        encoded: encoded,
        size: (57.38, 66.92, 16.00))
}

/// The arch at Wong Tai Sin Temple's entrance.
enum Map3DWongTaiSinGate {
    /// stone, lantern, teal, dark, templeRidge, templeRoof.
    static let palette: [UInt32] = [Map3DPalette.stone, Map3DPalette.lantern, Map3DPalette.templeTeal, Map3DPalette.dark,
                                    Map3DPalette.templeRidge, Map3DPalette.templeRoof]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-wong-tai-sin-gate", map: "hongkong",
        // OSM way 264462878 (the arch, 13.3 m wide, facing south).
        latitude: 22.3419123, longitude: 114.1935320,
        palette: palette,
        encoded: encoded,
        size: (13.48, 4.86, 9.80))
}

/// Decision 2247: Chi Lin Nunnery with Nan Lian Garden south of it, in place
/// of the nunnery alone of decision 1018: the halls of the Tang style round
/// their two courts, with the lotus ponds and the gate; the garden's golden
/// Pavilion of Absolute Perfection on its islet with the two red bridges; and
/// the footbridge over Fung Tak Road between them. The studio's model, on
/// OpenStreetMap's outlines (© OpenStreetMap contributors, ODbL 1.0) and the
/// Lands Department's 5 m terrain model; its heights are over 16 m above Hong
/// Kong's datum, 3 m over the model's foot.
enum Map3DChiLinNunnery {
    static let latitude = 22.3400245, longitude = 114.2047979

    /// The 64 m corners under it, fitted to the Lands Department's terrain
    /// and to its courts: as the map had it the hill behind reached 12 m over
    /// the halls' floors and the garden's pond.
    static let ground = Map3DSurveyedGround(id: "hk-chi-lin-nunnery", latitude: latitude, longitude: longitude, corners: [
        (-39.1, 134.1, 39.00), (24.9, 134.1, 37.35), (88.9, 134.1, 38.96),
        (-39.1, 70.1, 27.00), (24.9, 70.1, 23.75), (88.9, 70.1, 19.00),
        (-39.1, 6.1, 17.63), (24.9, 6.1, 20.00), (88.9, 6.1, 23.00),
        (-103.1, -57.9, 15.85), (-39.1, -57.9, 15.73), (24.9, -57.9, 18.31), (88.9, -57.9, 18.83),
        (-103.1, -121.9, 16.07), (-39.1, -121.9, 15.72), (24.9, -121.9, 16.23),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-chi-lin-nunnery", map: "hongkong",
        // The middle of its footprint, the nunnery's halls and the garden's
        // pavilion on their outlines (way 109743732 the Main Hall).
        latitude: latitude, longitude: longitude,
        // The fitted ground at its middle, on the steps from the road up to
        // the gate, is 5.92 m over the model's foot at 13 m.
        sink: 5.92,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.arcade, Map3DPalette.limestoneWarm, Map3DPalette.embankment, Map3DPalette.water, Map3DPalette.concrete,
            Map3DPalette.trunk, Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.slateRoofTile, Map3DPalette.heritageBrick,
            Map3DPalette.terracottaTile, Map3DPalette.signBracket, Map3DPalette.crown, Map3DPalette.ground, Map3DPalette.terrazzo,
            Map3DPalette.timber,
        ],
        encoded: encoded,
        // The home beside its eastern wall, the house behind it and the
        // kiosk by the garden's gate are not of it.
        keeps: [(east: 79.3, north: 79.2), (east: 27.0, north: 109.1), (east: -39.0, north: -25.1)],
        size: (145.64, 218.14, 34.90),
        // The Main Hall's terrace, a hand under its paving: the hill behind
        // comes 2 m over its northern corner, and is held by a wall there.
        terraces: [Map3DLandmarkTerrace([
            (22.1, 82.7, 14.80), (61.0, 60.5, 14.80), (73.2, 81.9, 14.80), (73.2, 96.7, 14.80), (51.0, 109.4, 14.80), (37.4, 109.4, 14.80),
        ], open: [0])])
}

/// Che Kung Temple's main hall and its square, turned 53° clockwise to
/// face south-west, where the square and the paths in are.
enum Map3DCheKungTemple {
    /// granite, stone, templeWall, dark, templeRoof, teal, slate.
    static let palette: [UInt32] = [Map3DPalette.granite, Map3DPalette.stone, Map3DPalette.templeWall, Map3DPalette.dark,
                                    Map3DPalette.templeRoof, Map3DPalette.templeTeal, Map3DPalette.roofSlate]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-che-kung-temple", map: "hongkong",
        // 20 m south-west of the hall's outline middle (OSM way 137331553,
        // 45.1 m along its front; the model's hall stands 20 m behind its
        // middle).
        latitude: 22.3733565, longitude: 114.1828640,
        palette: palette,
        encoded: encoded,
        size: (103.78, 101.54, 22.00))
}

extension Map3DCheKungTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DCheKungTempleMesh.encoded }
}

extension Map3DChiLinNunnery {
    static var encoded: [String: String] { Map3DMeshData.Map3DChiLinNunneryMesh.encoded }
}

extension Map3DWongTaiSin {
    static var encoded: [String: String] { Map3DMeshData.Map3DWongTaiSinMesh.encoded }
}

extension Map3DWongTaiSinGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DWongTaiSinGateMesh.encoded }
}
