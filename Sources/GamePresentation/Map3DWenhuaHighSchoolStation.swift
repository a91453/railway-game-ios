import Map3DMeshData

/// Decision 2502: the Taichung MRT's Wenhua Senior High School Station
/// (臺中捷運文華高中站, G8) over Wenxin Road at Henan Road: a long roof of two waves
/// with the skylight between them, a green frame round either end, and the
/// closed bridge over the road to the granite entrance building. Modelled by
/// the author's studio after the author's own model of it, on OpenStreetMap's
/// tracks and outlines (ODbL) and photographs, with no lettering, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
enum Map3DWenhuaHighSchoolStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wenhua-senior-high", map: "taiwan",
        latitude: 24.1714732156, longitude: 120.6603128216,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.paneSky,
            Map3DPalette.platform, Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
            Map3DPalette.tunnelWall,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit.
        glass: [4], floodlit: [1],
        source: .packed(Map3DWenhuaHighSchoolStationMesh.self),
        // Its rails 0.23 m lower than it was drawn with, which puts its
        // platforms 0.29 m over them instead of 0.06.
        station: Map3DStationLandmark(railHeight: 19.2, suppressesPlatforms: .all, keepsBelow: 9.23, minRailHeight: 11.4, maxShift: 0,
                                      ownsPlatforms: true),
        // The four-storey block 5 m west of its entrance building, and what is
        // left of the tower north of it (``cut``).
        keeps: [(-22.8, 22.1), (30, 42)],
        size: (96.74, 67.3, 28.14),
        clearsProps: true)

    /// The tower on the corner, which the map draws over the entrance
    /// building's place too: from the entrance building's east wall on.
    static let cut = Map3DNeighbourCut(
        landmark: registration.id, latitude: registration.latitude, longitude: registration.longitude,
        building: (30, 42), pieces: [(from: (14.31, 30.11), toward: (0.9487, 0.3162))])
}
