import Map3DMeshData

/// Decision 2502: the Taichung MRT's Shui-an Temple Station (臺中捷運水安宮站, G10)
/// over Wenxin South Road: a roof of two waves coming down to the south over
/// tall glass, and the bridge to the entrance building beside the temple, its
/// walls planted green. Modelled by the author's studio after the author's own
/// model of it, on OpenStreetMap's tracks and outlines (ODbL) and photographs,
/// with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
enum Map3DShuianTempleStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-shuian-temple", map: "taiwan",
        latitude: 24.1532415, longitude: 120.6465379126,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.roof,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelWall,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit.
        glass: [5], floodlit: [2],
        source: .packed(Map3DShuianTempleStationMesh.self),
        station: Map3DStationLandmark(railHeight: 16.03, suppressesPlatforms: .all, keepsBelow: 5.5, minRailHeight: 11.3, maxShift: 0,
                                      ownsPlatforms: true),
        // The small house 6 m east of its platforms.
        keeps: [(54.9, -0.9)],
        size: (77.64, 96.72, 26.18),
        clearsProps: true)
}
