import Map3DMeshData

/// The National Taiwan Museum of Fine Arts (國立臺灣美術館) in Taichung,
/// decision 2296: the long pale stone galleries in layers, the raked grey
/// glass front leaning out over the lawn, the great stairs of 28 steps up to
/// the walk that runs through the building, the combs of rooflights, the
/// stepped halls of the eastern wing, and the whole forecourt with its lawns
/// and red sculpture, from the author's studio's model. Its outline and place
/// © OpenStreetMap contributors, way 240137720, ODbL 1.0; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.5 --centre`: the
/// studio's origin is the middle of its footprint already.
enum Map3DNTMoFA {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-ntmofa", map: "taiwan", latitude: 24.141325, longitude: 120.663565,
        // The studio's 0, the ground at its middle; its paving is 0.34 m
        // over that.
        sink: 2.5,
        palette: [
            Map3DPalette.ballast, Map3DPalette.steel, Map3DPalette.platform, Map3DPalette.embankment, Map3DPalette.concrete,
            Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.limestoneWarm, Map3DPalette.tankSteel, Map3DPalette.rail,
            Map3DPalette.terrazzo, Map3DPalette.cityRoof, Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.paneSky,
            Map3DPalette.slatGold, Map3DPalette.redBrick, Map3DPalette.paved, Map3DPalette.patinaGreen,
        ],
        // Its upright windows, not the raked front, which is opaque.
        glass: [14],
        // Lit at night (decision 2242): the pale stone of the long upper
        // galleries, the beam under them and the columns before them.
        floodlit: [7, 10],
        source: .packed(Map3DNTMoFAMesh.self),
        size: (240.40, 169.00, 26.41),
        terraces: terraces,
        clearsProps: true)

    /// Its paving, for the ground that climbs over it to the north to be cut
    /// away: metres east and north of its middle, 5 cm under the forecourt.
    /// The grass comes up to it all round, so no parapet stands there.
    static let terraces: [Map3DLandmarkTerrace] = [
        paved(-76.2...(-33.2), -84.5...(-76)),
        paved(-76.2...15.8, -76...(-50)),
        paved(-115.2...15.8, -50...(-47)),
        paved(-115.2...71.8, -47...(-31)),
        paved(-120.2...71.8, -31...(-1)),
        paved(-120.2...89.8, -1...10),
        paved(-120.2...120.2, 10...41),
        paved(-94.2...120.2, 41...51),
        paved(-94.2...115.8, 51...62),
        paved(-94.2...1.8, 62...67.5),
        paved(16.8...115.8, 62...67.5),
        paved(-8.2...1.8, 67.5...69),
        paved(16.8...115.8, 67.5...69),
        paved(-8.2...1.8, 69...71),
        paved(32.8...115.8, 69...71),
        paved(-8.2...1.8, 71...84.5),
        paved(32.8...88.8, 71...84.5),
    ]

    private static func paved(_ x: ClosedRange<Float>, _ y: ClosedRange<Float>) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace([(x.upperBound, y.lowerBound, 2.79), (x.upperBound, y.upperBound, 2.79),
                              (x.lowerBound, y.upperBound, 2.79), (x.lowerBound, y.lowerBound, 2.79)], open: [0, 1, 2, 3])
    }
}
