import Map3DMeshData

/// Decision 2498: the Taichung MRT's Wenxin Chongde Station (臺中捷運文心崇德站,
/// G6) over Wenxin Road at Chongde Road: a waving roof, three slanting
/// brick-red sun screens a side, seven piers on the road's median, and the
/// closed bridge to the grey and white entrance building. Modelled by the
/// author's studio after the author's own model of it, on OpenStreetMap's
/// tracks and outlines (ODbL) and photographs, with no lettering, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Registered 0.15 m north of the studio's point, across the tracks, and moved
/// no more than half a metre further (``Map3DStationLandmark/maxShift``): the
/// line as the game lays it runs 1.3 m from the north platform, whose edge the
/// trains would cut away, and its piers stand on the median.
enum Map3DWenxinChongdeStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wenxin-chongde", map: "taiwan",
        latitude: 24.1720855416, longitude: 120.6847271643,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.roof, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit.
        glass: [4], floodlit: [2],
        source: .packed(Map3DWenxinChongdeStationMesh.self),
        station: Map3DStationLandmark(railHeight: 18.5, suppressesPlatforms: .all, keepsBelow: 8.1, minRailHeight: 11.6, maxShift: 0.5,
                                      ownsPlatforms: true),
        size: (96.66, 65.14, 26.9),
        clearsProps: true)
}
