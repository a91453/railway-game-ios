import Map3DMeshData

/// Decision 2482: the Taichung MRT's Sihwei Elementary School Station (臺中捷運
/// 四維國小站, G5) over Wenxin Road: a long silver roof raised in its middle
/// over a sunken skylight and white trusses, amber fins leaning across the
/// glass of both long fronts, seven piers on the road's median, and the
/// closed bridge to the pale entrance building south of the road, an amber
/// line folding round its cut corner. Modelled by the author's studio after
/// the author's own model of it, on OpenStreetMap's tracks and outlines (ODbL)
/// and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --pack`.
///
/// The files' height 0 is 1.35 m under the street already, below the lowest
/// ground at any wall, so they are raised 0.25 m for feet that reach 1.6 m
/// under it (``Map3DLandmarkRegistration/sink``): the two are not one number.
/// Its piers stand on the median, so it is not moved across
/// (``Map3DStationLandmark/maxShift``).
enum Map3DSiweiElementarySchoolStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-siwei-elementary-school", map: "taiwan",
        latitude: 24.171064841, longitude: 120.693171169,
        sink: 1.6,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.ground,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.platform, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelLining, Map3DPalette.tunnelWall,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit: the
        // piers, the bridge's bands and the entrance building's lower walls.
        glass: [6], floodlit: [2],
        source: .packed(Map3DSiweiElementarySchoolStationMesh.self),
        station: Map3DStationLandmark(railHeight: 17.1, suppressesPlatforms: .all, keepsBelow: 5.8, minRailHeight: 10.3, maxShift: 0,
                                      ownsPlatforms: true),
        // The two houses against the entrance building's south wall.
        keeps: [(23.89, -50.25), (13.87, -41.53)],
        size: (109.84, 82.32, 26.63),
        // The street's trees grew up through its concourse floor.
        clearsProps: true)
}
