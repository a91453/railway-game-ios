import Map3DMeshData

/// Decision 2502: the Taichung MRT's Wenxin Forest Park Station (臺中捷運文心森林公園站,
/// G10a) over Wenxin South Road: two wings of roof set one past the other, a
/// waving white eave round the concourse, and the bridge to the entrance
/// building on the park's side, a green wall with round beds of plants in it.
/// Modelled by the author's studio after the author's own model of it, on
/// OpenStreetMap's tracks and outlines (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
enum Map3DWenxinForestParkStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wenxin-forest-park", map: "taiwan",
        latitude: 24.1454051505, longitude: 120.6465518938,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.paneSky,
            Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.roof, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelWall, Map3DPalette.yard,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit.
        glass: [4], floodlit: [1],
        source: .packed(Map3DWenxinForestParkStationMesh.self),
        station: Map3DStationLandmark(railHeight: 18.18, suppressesPlatforms: .all, keepsBelow: 5, minRailHeight: 11.4, maxShift: 0,
                                      ownsPlatforms: true),
        size: (59.68, 92.72, 27.38),
        clearsProps: true)
}
