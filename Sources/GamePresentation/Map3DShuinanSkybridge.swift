import Map3DMeshData

/// The skybridge of Shuinan's trade park (水湳經貿園區立體通廊) in Taichung, decision
/// 2515: the walk that bends 256 m from the convention center's terrace over
/// the park and Zhongke Road to the transit hub's first deck, under four waving
/// shells and six round canopies, with three lifts and a stair down to the
/// park, the author's own model. The roads under it and its place ©
/// OpenStreetMap contributors, ODbL 1.0. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.5 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DShuinanSkybridge {
    static let latitude = 24.195949915162444, longitude = 120.653435
    /// Its deck over the sea (metres) at its north end, the transit hub's
    /// (``Map3DShuinanTransitHub/deck``), and over its foot there. Its south
    /// end is 119.12 m up, on the convention center's terrace.
    static let northEnd: Float = 121.9, northDeck: Float = 10.6

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-shuinan-skybridge", map: "taiwan", latitude: latitude, longitude: longitude,
        // It stands on the heights of its two ends, not on the ground at its
        // middle: its foot at 111.3 m, its footings down in the park.
        baseHeight: northEnd, sink: northDeck,
        palette: [
            Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.tankSteel,
            Map3DPalette.tunnelWall,
        ],
        glass: [2],
        // The silver edge of its deck, its round canopies, lifts and stair; its
        // shells stay dark.
        floodlit: [4],
        source: .packed(Map3DShuinanSkybridgeMesh.self),
        // Four boxes the buildings' data still has on the hub's forecourt, its
        // bus road and Jingmao 9th Road, where OpenStreetMap has none.
        replaces: [(15.66, 34.45), (3.91, 34.96), (1.12, 13.99), (55.25, -7.11)],
        size: (88.49, 259.18, 16.65),
        clearsProps: true)
}
