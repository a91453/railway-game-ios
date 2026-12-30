import Map3DMeshData

/// Decision 2399: Taiwan Railway's Tanzi (臺鐵潭子站) on its viaduct north of
/// Taichung: two island platforms between four tracks under a double-arched
/// roof of grey-green, triangles of dark louvres down both sides, a glazed
/// hall across the station with the town's footpath through it, and two
/// flights of open stairs at either end. Modelled by the local studio on
/// the owner's own model of it, OpenStreetMap's tracks and outlines (ODbL)
/// and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3
/// --deeper-bases=-1.8:1.2,-1.46:1.2,0:1.2`: the piers' feet reach 3 m under
/// the street and the stairs' 1.2 m, for the ground along the station falls
/// some 2 m to the south.
enum Map3DTanziTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-tanzi", map: "taiwan",
        latitude: 24.212560285013, longitude: 120.705882577459,
        sink: 3,
        palette: [Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.tunnelWall, Map3DPalette.tunnelLining, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.railTop,
                  Map3DPalette.roof, Map3DPalette.slatGold, Map3DPalette.paved, Map3DPalette.platform],
        // paneSky: upright panes only. At night the pale concrete is lit:
        // the piers, the platforms' edges and the stairs.
        glass: [1], floodlit: [0],
        source: .packed(Map3DTanziTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 16.6, suppressesPlatforms: .all, keepsBelow: 3, maxShift: 0,
                                      ownsPlatforms: true),
        // Four small buildings beside the viaduct, clear of the model but
        // within the reach that empties a landmark's plot.
        keeps: [(31.5, 123.3), (37.0, 71.9), (31.4, 9.4), (-32.5, -7.8)],
        size: (61.60, 288.02, 27.66))
}
