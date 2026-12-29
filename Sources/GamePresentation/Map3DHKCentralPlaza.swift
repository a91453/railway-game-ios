import Map3DMeshData

/// Decision 2390: Central Plaza in Wan Chai, Hong Kong: the three-sided shaft
/// with its corners cut, gold between silver-blue wings, the stepped crown,
/// the three golden arches up to the glass pyramid, the lantern whose bars
/// tell the time and the mast, over a base of dark granite columns. From the
/// studio's model, as tall and wide as the Lands Department's 3D
/// Visualisation Map has it; its outline from OpenStreetMap way 27087018,
/// ODbL 1.0. No writing is on it.
///
/// It takes the place of decision 1339's tower in ``Map3DHongKongLandmark``.
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`, its bearing
/// its own.
enum Map3DHKCentralPlaza {
    static let latitude = 22.2801147, longitude = 114.1735806

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-central-plaza", map: OverseasMap.hongKong.packFolder, latitude: latitude, longitude: longitude,
        // The studio's 0, the pavement, is 3 m over the foot, on the ground at
        // its middle.
        sink: 3,
        palette: [
            Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.plaza, Map3DPalette.slatGold, Map3DPalette.tankSteel,
            Map3DPalette.slateRoofTile, Map3DPalette.limestoneWarm, Map3DPalette.steel, Map3DPalette.cityRoof, Map3DPalette.arcade,
        ],
        glass: [0],
        // Lit at night (decision 2242): the golden arches, ribs and lantern.
        floodlit: [3],
        source: .packed(Map3DHKCentralPlazaMesh.self),
        // The outline of the old map building, whose middle is off the model.
        replaces: [(-5, -8)],
        // The two small plant houses beside its north-western wing.
        keeps: [(-39, 12), (-45.03, 10.75)],
        size: (78.70, 82.98, 377.50))
}
