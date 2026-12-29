import Map3DMeshData

/// Decision 2395: the Taichung MRT's Wenxin Zhongqing Station (臺中捷運文心中清站,
/// G7) over Wenxin Road: two shells set end past end over the platforms, the
/// louvred concourse under them on its five spread columns, and the closed
/// bridge to the grey tower south of the road, open under its corner over the
/// stairs and escalators. Modelled by the author's studio after the author's
/// own model of it, on OpenStreetMap's tracks and outlines (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3 --pack`.
///
/// Its piers stand on Wenxin Road's median, so it is not moved across
/// (``Map3DStationLandmark/maxShift``).
enum Map3DWenxinZhongqingStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wenxin-zhongqing", map: "taiwan",
        latitude: 24.17362213375438, longitude: 120.67058785,
        sink: 3,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.roof, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
        ],
        // At night the soffit over the entrance is lit, not the roofs.
        glass: [0, 3], floodlit: [5],
        source: .packed(Map3DWenxinZhongqingStationMesh.self),
        station: Map3DStationLandmark(railHeight: 17.75, suppressesPlatforms: .all, keepsBelow: 6, maxShift: 0, ownsPlatforms: true),
        // The two ends left of the building its tower stands in (``cut``).
        keeps: [(-26.52, -24.72), (29.24, -15.54)],
        size: (85.62, 56.84, 30.37),
        clearsProps: true)

    /// The long building south of the road, whose entrance tower the model
    /// is: its west end up to the tower's wall, and its east end from 12 m
    /// in front of the tower, for the square its stairs come down to.
    static let cut = Map3DNeighbourCut(
        landmark: registration.id, latitude: registration.latitude, longitude: registration.longitude,
        building: (15.04, -16.22),
        pieces: [(from: (-16.58, -22.92), toward: (-0.984, -0.178)), (from: (16.81, -17.08), toward: (0.984, 0.178))])
}
