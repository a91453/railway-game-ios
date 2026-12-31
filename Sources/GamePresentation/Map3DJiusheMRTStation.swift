import Map3DMeshData

/// Decision 2498: the Taichung MRT's Jiushe Station (臺中捷運舊社站, G3) over
/// Songzhu Road: a long roof on slanting columns, V-shaped leaf panels down
/// both sides past the tracks, and the entrance building on Dunfu Road with
/// its white and green leaf screens. Modelled by the author's studio after
/// the author's own model of it, on OpenStreetMap's tracks and outlines
/// (ODbL) and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Its feet reach 3 m under the files' height 0, which stands 0.68 m under
/// the street (``Map3DLandmarkRegistration/sink``). Its piers stand on the
/// median, so it is not moved across (``Map3DStationLandmark/maxShift``).
enum Map3DJiusheMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-jiushe", map: "taiwan",
        latitude: 24.18254847, longitude: 120.70720333,
        sink: 3.68,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail,
            Map3DPalette.roof, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        // paneSky: upright panes only. At night the white leaf screens, the
        // corner pillars and the V-shaped panels are lit.
        glass: [6], floodlit: [4],
        source: .packed(Map3DJiusheMRTStationMesh.self),
        station: Map3DStationLandmark(railHeight: 17.62, suppressesPlatforms: .all, keepsBelow: 7.13, minRailHeight: 10.8, maxShift: 0,
                                      ownsPlatforms: true),
        // The house 4.5 m west of its entrance building.
        keeps: [(-39.54, -5.34)],
        size: (94.04, 87.77, 25.01),
        clearsProps: true)
}
