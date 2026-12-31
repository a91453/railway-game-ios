import Map3DMeshData

/// The Taichung office of the Imperial Sugar Company (帝國製糖廠臺中營業所), decision
/// 2477: the long office of 1935 by the lake in Taichung's East District, its
/// slate hipped roof with six copper ventilators, the porch under three
/// stepped cornices, the pergola and deck west of it and the glazed annex
/// behind, the author's own model. Its outline and place © OpenStreetMap
/// contributors, way 405953516, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaichungSugarFactory {
    static let latitude = 24.137727280734726, longitude = 120.69215219556091

    /// The lakeside round it is level at 73 m. The map's ground there runs
    /// from 73 m to 77 m, otherwise wherever a game begins, as one or
    /// another of its 64 m cells falls on the lake.
    static let ground = Map3DSurveyedGround(id: "tw-landmark-taichung-imperial-sugar-factory", latitude: latitude, longitude: longitude, corners: [],
                                            level: (height: 73, outline: [(-40, -21), (40, -21), (40, 21), (-40, 21)]))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-imperial-sugar-factory", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.05,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen,
            Map3DPalette.platform, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.timber,
            Map3DPalette.trunk,
        ],
        // Its panes are painted dark slate; the roof is `rail`.
        glass: [7],
        floodlit: [0],
        source: .packed(Map3DTaichungSugarFactoryMesh.self),
        size: (78.10, 39.90, 13.22),
        clearsProps: true)
}
