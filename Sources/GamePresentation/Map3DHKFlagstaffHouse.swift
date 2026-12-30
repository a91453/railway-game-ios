import Map3DMeshData

/// Flagstaff House in Hong Kong Park (旗桿屋), decision 2420, now the Museum of
/// Tea Ware: the white two-storey house of 1846 behind its colonnades, with
/// its hipped tile roofs and chimneys, and the long wing south of it.
/// Modelled by the author's studio on OpenStreetMap's outlines (©
/// OpenStreetMap contributors, ODbL 1.0) and photographs, its proportions
/// checked against the Lands Department's 3D Visualisation Map, and written
/// here by `tools/landmarks/glb_to_swift.py --raise 6.2 --deeper-bases=-3:3.2
/// --buried-as arcade:stone --pack`, no `--turn` and no `--centre`: the main
/// house's base goes down 6.2 m rather than the studio's 3, to the ground
/// north-west of it (``ground``), and is of the game's stone. No writing is on it.
enum Map3DHKFlagstaffHouse {
    static let latitude = 22.27833535285636, longitude = 114.16250332865158

    /// The terrace of the park it stands on, 27.9 m over the sea: the map's
    /// 64 m ground ran from 18.7 to 32.7 m under it, over its floors on one
    /// side and under its footings on the other. The park's lake south-west of
    /// it lies on the same level, and the hill goes on up behind both. Its
    /// north-west corner is the south-east one of the ground under the Bank
    /// of China Tower (``Map3DHKBankOfChinaTower/ground``), lower down the
    /// hill: any higher than this the slope between them lies over the
    /// platform south of the tower.
    static let ground = Map3DSurveyedGround(id: registration.id, latitude: latitude, longitude: longitude, corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-36.7, 23.1, 21.8), (27.3, 23.1, 27.9),
        (-100.7, -40.9, 27.9), (-36.7, -40.9, 27.9), (27.3, -40.9, 27.9),
        (-100.7, -104.9, 27.9), (-36.7, -104.9, 27.9), (27.3, -104.9, 30),
        (-100.7, -168.9, 30), (-36.7, -168.9, 30),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has the park's lake in some of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-flagstaff-house", map: "hongkong", latitude: latitude, longitude: longitude,
        baseHeight: 28, sink: 6.2,
        palette: [
            Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.rail, Map3DPalette.ballast,
            // Its base, where it shows down the slope.
            LandmarkMesh.plinthStone,
        ],
        // Its windows light up as rooms do.
        glass: [3],
        // Lit at night (decision 2242): the white walls and columns.
        floodlit: [0],
        source: .packed(Map3DHKFlagstaffHouseMesh.self),
        // Two small houses north-east of it, and the K.S. Lo Gallery (way
        // 114734096) beside the wing.
        keeps: [(25.3, 24.6), (20.2, 17.7), (20, -46)],
        size: (39.08, 69.88, 19.91),
        clearsProps: true)
}
