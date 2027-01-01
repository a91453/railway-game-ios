import Map3DMeshData

/// Decision 2536: the Taichung MRT's Jiude Station (臺中捷運九德站, G15) in
/// Wuri: two waves of roof over the tracks, a wall of planting down either
/// side with a slanting band of windows, the footbridge arched over Taiwan
/// Railway's tracks to the southern entrance, and the northern entrance
/// building behind its orange porch. Modelled by the author's studio after the
/// author's own model of it, on OpenStreetMap's tracks and outlines (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.45 --pack`.
///
/// Its feet reach 0.45 m under the files' height 0, which stands 0.97 m under
/// the street (``Map3DLandmarkRegistration/sink``).
enum Map3DJiudeMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-jiude", map: "taiwan",
        latitude: 24.11074299825251, longitude: 120.63438465231191,
        sink: 1.42,
        palette: [
            Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground,
            Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.roof, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        // paneSky: upright panes only. At night the pale rim of the roof, the
        // planted walls and the orange porch are lit.
        glass: [5], floodlit: [3, 4, 9, 13],
        source: .packed(Map3DJiudeMRTStationMesh.self),
        station: Map3DStationLandmark(railHeight: 16.64, suppressesPlatforms: .all, keepsBelow: 5.8, minRailHeight: 9.9, maxShift: 0,
                                      ownsPlatforms: true),
        // Beside it, not under it: a shed.
        keeps: [(16.2, 55)],
        size: (87.1, 130, 30.9),
        clearsProps: true)
}
