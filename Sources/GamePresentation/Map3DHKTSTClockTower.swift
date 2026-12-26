import Map3DMeshData

/// Decision 2220: the Clock Tower of the old Kowloon-Canton Railway terminus
/// at Tsim Sha Tsui, Hong Kong, with the long pool before it: red brick with
/// granite quoins standing out in 19 courses, a dial on each of its four
/// sides at half past ten, a gallery of eight free columns under a white
/// dome, and the pool with its curb and walk. From the studio's model (the
/// tower's outline, its bearing and the pool from OpenStreetMap ways
/// 37664321 and 184574179, ODbL 1.0; its heights solved from photographs,
/// scaled by the Lands Department's 3D Visualisation Map). No writing is on
/// it, and the dials carry no numerals.
///
/// It takes the place of the open shell decision 791 stood here in
/// ``Map3DHongKongLandmark``. Converted with `glb_to_swift.py --turn 0
/// --raise 2.50`, not `--centre`: it is registered at the middle of the box
/// round tower and pool, in the pool; the tower's middle, at 22.2935934,
/// 114.1695386, is 12.77 m west and 11.13 m north of that. The way from the
/// tower to the pool, bearing 131°, is already in the mesh.
enum Map3DHKTSTClockTower {
    static let latitude = 22.2934929, longitude = 114.1696626

    /// The 64 m corners round the pool at the paving's surveyed 4.32 m, and
    /// the cells round them land. The world's coarse water has the harbour's
    /// cells reach up to the pool, so the ground ran down to the sea along
    /// it: one end of the pool was under the ground, the foundation of the
    /// other 1.5 m out of it. The quay is where the corners to the south are.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-tst-clock-tower", latitude: latitude, longitude: longitude, corners: [
        (-5.8, 0.55, 4.32), (58.2, 0.55, 4.32),
        (-5.8, -63.45, 4.32), (58.2, -63.45, 4.32),
    ], land: [
        (26, 32), (90, 32),
        (-38, -31), (26, -31), (90, -31),
        (-38, -95), (26, -95), (90, -95),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-tst-clock-tower", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 0, the paving at the tower's foot, is 2.5 m over the
        // model's foot.
        sink: 2.50,
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.ground, Map3DPalette.signBracket, Map3DPalette.tankSteel,
                  Map3DPalette.water, Map3DPalette.slateRoofTile, Map3DPalette.arcade],
        floodlit: [2, 5],
        encoded: encoded,
        // The strip aslant they stand on: the box round it, east and north,
        // reaches over a corner of the raised walk by the harbour (way 184574181).
        body: [(-18.59, 10.73), (13.26, -17.06), (18.68, -10.85), (-13.17, 16.95)],
        size: (37.16, 33.88, 51.80),
        // The map's street trees keep out of the pool.
        clearsProps: true)
}

extension Map3DHKTSTClockTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKTSTClockTowerMesh.encoded }
}
