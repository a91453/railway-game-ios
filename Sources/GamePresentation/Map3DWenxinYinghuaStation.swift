import Map3DMeshData

/// Decision 2502: the Taichung MRT's Wenxin Yinghua Station (臺中捷運文心櫻花站, G8a)
/// over Wenxin Road at Yinghua Road: a long shallow vault with an open
/// skylight, windows leaning one way on one side and the other way on the
/// other, and the glass bridge to the entrance building. Modelled by the
/// author's studio after the author's own model of it, on OpenStreetMap's
/// tracks and outlines (ODbL) and photographs, with no lettering, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
enum Map3DWenxinYinghuaStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wenxin-yinghua", map: "taiwan",
        latitude: 24.1676132994, longitude: 120.6536360548,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.platform, Map3DPalette.portal, Map3DPalette.roof, Map3DPalette.steel, Map3DPalette.tankSteel,
            Map3DPalette.tunnelWall,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit.
        glass: [3], floodlit: [1],
        source: .packed(Map3DWenxinYinghuaStationMesh.self),
        // Its rails 0.18 m lower than it was drawn with, which puts its
        // platforms 0.49 m over them instead of 0.31.
        station: Map3DStationLandmark(railHeight: 18.5, suppressesPlatforms: .all, keepsBelow: 9.2, minRailHeight: 11.45, maxShift: 0,
                                      ownsPlatforms: true),
        // The one-storey end of the row against its entrance building.
        keeps: [(-21.6, 25.3)],
        size: (79.56, 82.52, 27.41),
        clearsProps: true)
}
