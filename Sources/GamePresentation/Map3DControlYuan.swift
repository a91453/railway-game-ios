import Map3DMeshData

/// The Control Yuan (監察院), decision 2539: the former Taihoku Prefecture
/// office of 1915 at the corner of Zhongxiao East and Zhongshan South Roads,
/// its curved porch and tall dome between two turrets, two wings of red brick
/// banded with pale stone, a barrel-roofed gatehouse through each, and the
/// council chamber with its own smaller dome behind, the author's own model.
/// Its outlines and place © OpenStreetMap contributors, ways 225875957 and
/// 1346189078, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DControlYuan {
    static let latitude = 25.04484, longitude = 121.52049

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-control-yuan", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.25,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo,
        ],
        // Its windows, and the pale stone of its porches, bands and cornices.
        glass: [4], floodlit: [3],
        source: .packed(Map3DControlYuanMesh.self),
        // The committee's tower in its court, way 231448079, and the four low
        // buildings against its back, ways 267163240, 1346189082, 1346190729
        // and 1346190726.
        keeps: [(-9.2, -8.2), (87.3, 18.1), (76.8, 5.5), (-13.5, -33.1), (-28.4, -36.9)],
        body: [
            (-31.37, -48.02), (71.68, -3.98), (76.58, 14.2), (54.52, 24.3), (48.97, 25.79), (-41.17, 47.95), (-47.75, 48.02), (-50.41, 47.4),
            (-51.66, 46.81), (-53.65, 45.86), (-56.6, 43.84), (-58.48, 41.84), (-61.47, 35.65), (-62.02, 33.61), (-76.4, -20.72), (-76.57, -26.26),
            (-76.11, -28.65), (-75.6, -29.76), (-74.79, -31.51), (-73.69, -33.08), (-72.98, -34.08), (-71.16, -35.68), (-66.3, -38.57),
            (-33.81, -47.37), (-31.77, -47.92),
        ],
        size: (153.02, 95.92, 23.13),
        clearsProps: true)
}
