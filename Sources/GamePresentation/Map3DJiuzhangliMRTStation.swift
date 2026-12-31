import Map3DMeshData

/// Decision 2498: the Taichung MRT's Jiuzhangli Station (臺中捷運九張犁站,
/// G14) beside the fields of Wuri: two waves of roof, one high and one low, a
/// long green band under tall panes, five piers, and the entrance building
/// with its orange corner across a covered bridge. Modelled by the author's
/// studio after the author's own model of it, on OpenStreetMap's tracks and
/// outlines (ODbL) and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Its feet reach 3 m under the files' height 0, which stands 1.3 m under the
/// street (``Map3DLandmarkRegistration/sink``).
enum Map3DJiuzhangliMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-jiuzhangli", map: "taiwan",
        latitude: 24.11446623476, longitude: 120.639913360076,
        sink: 4.3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.railTop, Map3DPalette.roof,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        // paneSky: upright panes only. At night the green band and the
        // entrance building's orange corner are lit.
        glass: [3], floodlit: [4, 13],
        source: .packed(Map3DJiuzhangliMRTStationMesh.self),
        station: Map3DStationLandmark(railHeight: 24.47, suppressesPlatforms: .all, keepsBelow: 4.91, minRailHeight: 12.45, maxShift: 0,
                                      ownsPlatforms: true),
        size: (96.84, 71.44, 33.88),
        clearsProps: true)
}
