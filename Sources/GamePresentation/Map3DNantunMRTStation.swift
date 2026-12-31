import Map3DMeshData

/// Decision 2482: the Taichung MRT's Nantun Station (臺中捷運南屯站, G11) over
/// Wenxin South Road at Wuquan West Road: two waves of roof rolled down at
/// their ends, six round piers on the road's median, and the closed bridge to
/// the entrance building east of the road, a yellow band waving along its
/// front between long white panels. Modelled by the author's studio after the
/// author's own model of it, on OpenStreetMap's tracks and outlines (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Its feet reach 3 m under the files' height 0, which stands 0.6 m under the
/// street (``Map3DLandmarkRegistration/sink``): the ground falls that much to
/// its southern end. Its piers stand on the median, so it is not moved across
/// (``Map3DStationLandmark/maxShift``).
enum Map3DNantunMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-nantun", map: "taiwan",
        latitude: 24.14058975, longitude: 120.64702013,
        sink: 3.6,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground,
            Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.roof,
            Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        // paneSky: upright panes only. At night the rolled ends of the roof,
        // the white columns and the canopy's edge are lit.
        glass: [5], floodlit: [6],
        source: .packed(Map3DNantunMRTStationMesh.self),
        station: Map3DStationLandmark(railHeight: 17.4, suppressesPlatforms: .all, keepsBelow: 7.2, minRailHeight: 11.8, maxShift: 0,
                                      ownsPlatforms: true),
        // A house in the bend between the platforms and the entrance building.
        keeps: [(8.04, -0.86)],
        size: (90, 96.28, 27.49),
        clearsProps: true)
}
