import Map3DMeshData

/// Decision 2395: the Taichung MRT's Fengle Park Station (臺中捷運豐樂公園站,
/// G12) over Wenxin South Road: two wings of roof set one past the other with
/// the skylight between them, the waved band round the platforms, and the
/// closed bridge to the entrance building east of the road, a green wall with
/// three leaves on it over an open colonnade and its corner of steps. Modelled
/// by the author's studio after the author's own model of it, on
/// OpenStreetMap's tracks and outlines (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Its middle is 14.84 m east of the station's axis, for the entrance
/// building; its piers stand on the road's median, so it is moved across half a
/// metre at most (``Map3DStationLandmark/maxShift``).
enum Map3DFengleParkStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-fengle-park", map: "taiwan",
        latitude: 24.1326104004, longitude: 120.646605479,
        sink: 3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.canopy, Map3DPalette.concrete, Map3DPalette.crown,
            Map3DPalette.embankment, Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform,
            Map3DPalette.portal, Map3DPalette.railTop, Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.trunk, Map3DPalette.tunnelWall,
        ],
        glass: [1, 6], floodlit: [3],
        source: .packed(Map3DFengleParkStationMesh.self),
        station: Map3DStationLandmark(railHeight: 19.06, suppressesPlatforms: .all, keepsBelow: 5, maxShift: 0.5, ownsPlatforms: true),
        size: (56.08, 92.72, 29.33),
        clearsProps: true)
}
