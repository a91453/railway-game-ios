import Map3DMeshData

/// Decision 2253: The Center in Central, Hong Kong: the tower of two
/// squares turned across each other, an eight-pointed star of blue glass
/// that starts 30 m up on its braces, the stepped crown with its open mast,
/// and the stone podium whose foot follows the hillside down. From the
/// studio's model (its outlines from OpenStreetMap ways 148228888 and
/// 148461575, ODbL 1.0; the ground along its walls from the Lands
/// Department's terrain model). No writing is on it.
///
/// It takes the place of decision 791's tower in ``Map3DHongKongLandmark``.
/// Converted with `glb_to_swift.py --centre --turn 0 --raise 2`, its bearing
/// its own.
enum Map3DHKTheCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-the-center", map: OverseasMap.hongKong.packFolder,
        latitude: 22.284675523607383, longitude: 114.15471804141286,
        // The studio's 0 is 2 m over the model's foot and under the lowest
        // ground the map draws round it. Its stone foot reaches up to
        // the real hillside at each wall, and the map's slope is not quite
        // that: half way round it shows a little more stone than the real
        // one, half way a little less, and nowhere what is under the stone.
        sink: 4.30,
        palette: [Map3DPalette.paneSky, Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.ground, Map3DPalette.tunnelLining, Map3DPalette.limestoneWarm, Map3DPalette.steel],
        glass: [0],
        encoded: encoded,
        // The eight buildings that share its block, half a metre to 3 m from
        // its podium.
        keeps: [(0.2, 52.9), (-23.5, 47.6), (13.6, 40.0), (39.3, 32.9), (53.2, -0.9), (43.3, 12.1), (55.4, -27.9), (48.8, -37.7)],
        // Its podium's outline, for the track to keep clear of.
        body: [(-42.29, 0.58), (-39.48, 1.12), (-40.32, 5.34), (-52.55, 14.43), (-30.33, 45.44), (-17.80, 36.26), (-11.55, 45.30),
               (-1.89, 38.96), (-3.32, 36.55), (17.29, 22.55), (19.43, 25.71), (25.50, 21.79), (28.94, 26.94), (37.62, 20.94),
               (33.15, 13.70), (45.03, 5.98), (39.68, -2.20), (43.70, -5.19), (52.55, -16.41), (40.70, -27.28), (43.50, -30.51),
               (32.33, -39.16), (27.79, -39.74), (24.79, -45.59), (15.62, -34.14), (24.29, -27.75), (26.61, -24.23), (14.59, -26.67),
               (7.96, -37.75), (-2.98, -30.58), (-16.02, -33.25), (-18.49, -20.40), (-23.94, -26.43), (-36.25, -17.68),
               (-39.30, -13.83), (-42.57, -3.37)],
        size: (103.45, 89.20, 348.00))
}

extension Map3DHKTheCenter {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKTheCenterMesh.encoded }
}
