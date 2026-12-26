import Map3DMeshData

/// Decision 2253: Two International Finance Centre in Central, Hong Kong:
/// the shaft of blue glass between silver mullions that steps in as it
/// climbs, its cut corners, the bands of its plant floors, the two entrance
/// canopies and the crown of fins that bend inwards, the sky between them.
/// From the studio's model (its outline from OpenStreetMap way 25589595,
/// ODbL 1.0; the ground at its foot from the Lands Department's terrain
/// model). No writing is on it.
///
/// It takes the place of decision 791's tower in ``Map3DHongKongLandmark``.
/// Converted with `glb_to_swift.py --centre --turn 0 --raise 2`, its bearing
/// its own.
enum Map3DHKTwoIFC {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-two-ifc", map: OverseasMap.hongKong.packFolder,
        latitude: 22.2852974845, longitude: 114.1592803037,
        // The studio's 0, the pavement, is 2 m over the model's foot. The
        // ground the map draws under it rises 0.45 m from one side to the
        // other: the 0 is at the lowest of it, so the 0.5 m doorstep stands
        // clear all round and nothing under it shows.
        sink: 2.25,
        palette: [Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.ground, Map3DPalette.tankSteel,
                  Map3DPalette.playerRim, Map3DPalette.tunnelLining, Map3DPalette.steel, Map3DPalette.limestoneWarm, Map3DPalette.cityRoof],
        glass: [0],
        encoded: encoded,
        // The outline of its foot, cut corners and canopies with it.
        body: [(-29.9, 6.1), (-17.0, 26.7), (-14.8, 25.7), (-7.7, 33.2), (2.1, 29.6), (5.5, 31.9), (26.3, 18.9), (25.7, 14.8),
               (33.2, 7.7), (29.6, -2.1), (32.8, -5.9), (19.6, -26.9), (14.8, -25.7), (7.7, -33.2), (-2.1, -29.6), (-3.6, -31.4),
               (-26.7, -17.0), (-25.7, -14.8), (-33.2, -7.7)],
        size: (64.48, 64.48, 417.80))
}

extension Map3DHKTwoIFC {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKTwoIFCMesh.encoded }
}
