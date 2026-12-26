import Map3DMeshData

/// Decision 2253: the Bank of China Tower in Central, Hong Kong: four
/// three-sided shafts of glass that end one after another in sloping roofs,
/// the silver braces that cross them, the granite base with its deep
/// arcades, the water courts that step down beside it and the two masts.
/// From the studio's model (its outline from OpenStreetMap way 25604760,
/// ODbL 1.0; the levels round it from the 2020 LiDAR survey of the Civil
/// Engineering and Development Department). No writing is on it.
///
/// It takes the place of decision 791's tower in ``Map3DHongKongLandmark``.
/// Converted with `glb_to_swift.py --centre --turn 0 --raise 3`, its bearing
/// its own.
enum Map3DHKBankOfChinaTower {
    static let latitude = 22.2792528079, longitude = 114.1615687373

    /// The 64 m corners under it. The real ground climbs 7.4 m from the foot
    /// of its northern wall to the platform at its south; the map levels its
    /// ground (decision 737) into a slope that climbs from much further
    /// north and would cover the water courts and half its base. These give
    /// it the real climb, some 1.7 m higher over the sea than the real one,
    /// as the map's streets to the north are.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-bank-of-china-tower", latitude: latitude, longitude: longitude, corners: [
        (-68.5, 49, 8.2), (-4.5, 49, 8.2), (59.5, 49, 8.2),
        (-68.5, -15, 13.4), (-4.5, -15, 13.4), (59.5, -15, 13.4),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-bank-of-china-tower", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0, the ground at its northern wall, is 3 m over the
        // model's foot, and the drawn ground at its middle (``ground``)
        // 3.28 m over that 0.
        sink: 6.28,
        palette: [Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.ground, Map3DPalette.tankSteel,
                  Map3DPalette.tunnelLining, Map3DPalette.steel, Map3DPalette.concrete, Map3DPalette.water, Map3DPalette.patinaGreen,
                  Map3DPalette.embankment, Map3DPalette.paved],
        glass: [0],
        encoded: encoded,
        // Its base, the courts beside it and the platform at its south.
        body: [(-32.28, -17.45), (-41.97, -14.53), (-27.08, 37.58), (41.97, 17.85), (27.08, -34.26), (17.31, -31.62),
               (15.61, -37.57), (-33.98, -23.40)],
        size: (82.46, 73.67, 370.40),
        terraces: terraces,
        // It has its own trees.
        clearsProps: true)

    /// The water courts along its two long sides, at the bed their pools,
    /// planting, stairs and falls stand on, for the ground over them to be
    /// cut away. Metres east and north of its middle and over its foot.
    static let terraces: [Map3DLandmarkTerrace] = [
        .init([(-17.57, 34.24, 3.36), (-26.32, 36.74, 3.36), (-37.92, -3.86, 3.36), (-29.17, -6.36, 3.36)]),
        .init([(32.13, 20.04, 3.36), (40.88, 17.54, 3.36), (29.28, -23.06, 3.36), (20.53, -20.56, 3.36)]),
    ]
}

extension Map3DHKBankOfChinaTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKBankOfChinaTowerMesh.encoded }
}
