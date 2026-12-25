import Map3DMeshData

/// Decision 2133: the Hong Kong Railway Museum, the whole ground of the old
/// Tai Po Market station: the Chinese-roofed station of 1913, its signal arm,
/// two diesel engines, seven old coaches under two long sheds, the brick
/// office and the terrace they stand on, beside the East Rail Line. From the
/// studio's model (the outlines © OpenStreetMap contributors, way 191372999
/// and seventeen more, ODbL 1.0; the heights from the Lands Department's 5 m
/// terrain model). It has no lettering and no operator's mark.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.0 --centre`. The
/// studio measured from 22.448000, 114.164150; it is registered at the middle
/// of its footprint, 24.89 m west and 23.80 m north of that, so every part
/// stands where it was measured.
enum Map3DHKRailwayMuseum {
    static let latitude = 22.4482136, longitude = 114.1639083

    /// The 64 m corners round it, fitted to the 5 m terrain model: levelled,
    /// the map had the street below the terrace as high as the terrace. Once
    /// the East Rail Line is bought its cells keep the world's own ground,
    /// which is near this.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-railway-museum", latitude: latitude, longitude: longitude, corners: [
        (-117.4, 119.1, 7.73), (-53.4, 119.1, 5.60),
        (-117.4, 55.1, 16.69), (-53.4, 55.1, 13.19), (10.6, 55.1, 5.46),
        (-53.4, -8.9, 18.65), (10.6, -8.9, 11.50), (74.6, -8.9, 5.88),
        (10.6, -72.9, 15.52), (74.6, -72.9, 11.77), (138.6, -72.9, 5.47),
        (74.6, -136.9, 13.07), (138.6, -136.9, 6.70),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-railway-museum", map: OverseasMap.hongKong.packFolder,
        latitude: latitude, longitude: longitude,
        // Its terrace 15.2 m over the sea whatever the ground at its middle
        // (the line beside it, bought, changes that by a metre): 1 m over the
        // surveyed one, for the steps to the street to be out of the ground.
        // The terrace is 7.75 m over the model's foot.
        baseHeight: 15.2, sink: 7.75,
        palette: [Map3DPalette.arcade, Map3DPalette.canopy, Map3DPalette.concrete, Map3DPalette.embankment,
                  Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
                  Map3DPalette.playerRoof, Map3DPalette.plaza, Map3DPalette.portal, Map3DPalette.rail,
                  Map3DPalette.shutterGrey, Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
                  Map3DPalette.timber, Map3DPalette.trunk],
        glass: [5],
        encoded: encoded,
        // The neighbours across the street and by the entrance, whose corners
        // or middles are within a cell of it.
        keeps: [(31.0, -7.2), (38.8, -34.4), (76.5, -55.4), (85.9, -75.3), (89.7, -73.3)],
        // Turned with the East Rail Line, which runs along its south-west
        // side and through the box north and east round it.
        body: [(-58.57, 101.02), (88.01, -81.19), (60.23, -103.53), (-86.35, 78.68)],
        size: (171.82, 171.41, 17.45),
        terraces: terraces)

    /// The terrace, whose ground is cut away where it is higher than 0.25 m
    /// under the paving (the studio's note for the game's ground, taken out
    /// 0.32 m to the model's own edge, so that the wall round the cut stands
    /// beside it and not on it), in convex pieces.
    private static let terraces: [Map3DLandmarkTerrace] = [
        [(51.86, -52.84), (39.22, -37.04), (49.81, -54.47)],
        [(24.91, -35.96), (43.08, -82.26), (26.71, -38.21)],
        [(-62.25, 69.78), (-27.10, 29.37), (-27.88, 33.87), (-56.31, 69.41)],
        [(-13.20, 12.32), (24.91, -35.96), (21.86, -21.10), (12.73, -6.00), (4.13, 3.14)],
        [(26.71, -38.21), (43.08, -82.26), (51.70, -79.59), (49.81, -54.47), (39.22, -37.04)],
        [(-85.94, 79.01), (43.08, -82.26), (24.91, -35.96), (-13.20, 12.32), (-27.10, 29.37), (-62.25, 69.78), (-77.56, 85.72)],
        [(66.76, -83.82), (70.87, -80.79), (49.81, -54.47), (51.70, -79.59), (62.12, -85.73)],
    ].map { ring in Map3DLandmarkTerrace(ring.map { ($0.0, $0.1, 7.5) }) }
}

extension Map3DHKRailwayMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKRailwayMuseumMesh.encoded }
}
