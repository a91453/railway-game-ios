import Map3DMeshData

/// The Old Yau Ma Tei Police Station (舊油麻地警署) at Public Square Street and
/// Canton Road, decision 2545, of 1922: two wings of three storeys that meet
/// at a cut corner with its porch, arcades along both streets, steel windows
/// above them, red tiled roofs and a yard with its old houses behind, from
/// the author's studio's model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 160323973, ODbL 1.0; its fronts from photographs. No
/// writing or badge is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.65 --pack`: the
/// studio's origin is the middle of its footprint already, within 0.2 m.
enum Map3DHKOldYauMaTeiPoliceStation {
    static let latitude = 22.309575495011718, longitude = 114.16869725900487

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-old-yau-ma-tei-police-station", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 0.77,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.rail,
            Map3DPalette.redBrick, Map3DPalette.shutterGrey, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.tunnelLining,
        ],
        glass: [9], floodlit: [2],
        source: .packed(Map3DHKOldYauMaTeiPoliceStationMesh.self),
        replaces: [(1.93, 5.95)],
        // The house to its west.
        keeps: [(-39.06, -10.86)],
        body: [
            (12.04, -29.24), (23.37, 17.15), (17.6, 23.38), (12.19, 29.2), (-23.61, 23.13), (-23.13, 17.64), (-22.38, 13.23), (-21, 7.62),
            (-20.58, 6.65), (-4.1, -25.39), (-4.06, -25.41), (-3.29, -25.67),
        ],
        size: (46.88, 58.33, 17.49),
        clearsProps: true)
}
