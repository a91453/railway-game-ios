import Map3DMeshData

/// Decision 2366: the Taichung MRT's Taichung City Hall Station (臺中捷運
/// 市政府站, G9) over Wenxin Road: two lengths of cream shell in waves, their
/// lower edges turned out over silver louvres, the pale roof open in two
/// places over white trusses and the two bridges that cross the tracks, and
/// the two exits' buildings on either side of the road, all upright fins and
/// corner glass, each with its closed bridge to the platforms. Modelled by
/// the local studio on OpenStreetMap's outlines and tracks (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6`: its feet reach
/// 1.6 m under the street.
///
/// Its piers stand on Wenxin Road's median, 6 cm from the lanes, so it is
/// not moved across (``Map3DStationLandmark/maxShift``): with the Green Line
/// bought the eastern track is laid up to 1.6 m nearer the western one than
/// the real one, and the gap to the eastern platform is wider than the
/// western one's.
enum Map3DTaichungCityHallMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-taichung-city-hall", map: "taiwan",
        latitude: 24.161934745, longitude: 120.649073465,
        sink: 1.6,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground,
                  Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo],
        // paneSky: upright panes only. At night the waves are lit.
        glass: [6], floodlit: [13],
        source: .packed(Map3DTaichungCityHallMRTStationMesh.self),
        station: Map3DStationLandmark(railHeight: 11.8, suppressesPlatforms: .all, keepsBelow: 1.6, maxShift: 0,
                                      ownsPlatforms: true, middle: (-0.015, -0.005)),
        // Four neighbours closer than 6 m that it does not touch.
        keeps: [(-16.8, 77.77), (-60.31, 71.77), (34.53, 6.94), (74.97, -38.01)],
        size: (177.29, 173.05, 26.80),
        // A street tree of the map's stood in one of its piers.
        clearsProps: true)
}
