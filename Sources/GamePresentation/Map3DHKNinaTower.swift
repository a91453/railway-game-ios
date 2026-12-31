import Map3DMeshData

/// Nina Tower (如心廣場) in Tsuen Wan, Hong Kong, decision 2299: the 320 m
/// tower of blue glass between white ribs under its two open arches, the
/// lower tower with its curved, rising roof, the bent bridge on its truss
/// between the two 150 m up, and the podium with its garden over the bus
/// station. From the author's studio's model, its outline and place ©
/// OpenStreetMap contributors (ways 492365420, 112284790 and 112284860),
/// ODbL 1.0, its heights and proportions checked against the Lands
/// Department's 3D Visualisation Map. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --centre`: the
/// studio's origin is 22.3683963, 114.1127339; it is registered at the
/// middle of its footprint, 2.10 m east and 0.10 m north of that.
enum Map3DHKNinaTower {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-nina-tower", map: OverseasMap.hongKong.packFolder,
        latitude: 22.3683971475, longitude: 114.1127543035,
        // The studio's 0, the street, is 2 m over the model's foot.
        sink: 2,
        palette: [
            Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.tunnelLining, Map3DPalette.tankSteel, Map3DPalette.slateRoofTile,
            Map3DPalette.ground, Map3DPalette.steel, Map3DPalette.cityRoof, Map3DPalette.paved, Map3DPalette.rail,
            Map3DPalette.park, Map3DPalette.water, Map3DPalette.embankment, Map3DPalette.ballast, Map3DPalette.plaza,
        ],
        glass: [0],
        // Lit at night (decision 2242): the white ribs, ledges and arches of
        // the tall tower; the windows of the bridge between the two glow.
        floodlit: [5], glowing: [11],
        source: .packed(Map3DHKNinaTowerMesh.self),
        // The kiosk by its southern wall.
        keeps: [(5.7, -55.2)],
        size: (187.01, 136.69, 322.40),
        clearsProps: true)
}
