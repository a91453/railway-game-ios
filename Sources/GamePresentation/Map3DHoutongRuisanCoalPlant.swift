import Map3DMeshData

/// The Ruisan coal washery at Houtong (猴硐瑞三整煤廠) and the bridge its coal
/// came over (運煤橋), beside the Yilan Line, decision 2317: the dark wooden
/// washery on its concrete and brick ground floor, the five coal bins and
/// their roof towards the station, the stair tower at the bridge's head, and
/// the concrete arch of 1965 over the Keelung River with the mine cars' rails
/// on it, from the author's studio's model. Its outlines and place ©
/// OpenStreetMap contributors, ways 196627158 and 1080795150, ODbL 1.0; its
/// fronts and heights from photographs and the record of its restoration.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --centre`: the
/// studio's origin is 25.0861932, 121.8276924; it is registered at the middle
/// of its footprint, 0.11 m east and 0.70 m north of that, and every point
/// below is from there. The studio's 0 is the river's low water: 4 m over the
/// model's foot, 9.75 m under the yard and 18.7 m under the bridge's roadway.
enum Map3DHoutongRuisanCoalPlant {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-houtong-ruisan-coal-plant", map: "taiwan", latitude: 25.0861995, longitude: 121.8276935,
        // Its yard, 13.75 m over its foot, on the ground at its middle, which
        // the map lays at 96 to 98.5 m by where the game began, and as low
        // as 93 m once the Yilan Line is bought (its cells keep the world's
        // own heights, decision 737).
        baseHeight: 93.25, sink: 13.75,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.rail,
            Map3DPalette.redBrick, Map3DPalette.shopInterior, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.terrazzo, Map3DPalette.trunk,
        ],
        // The two rows of windows in its gable; lit at night (decision 2242)
        // with the white letters over them.
        glass: [4], floodlit: [11],
        source: .packed(Map3DHoutongRuisanCoalPlantMesh.self),
        // The four houses beside it, by their OpenStreetMap ways: 196959309,
        // 196959310, 196628883 and, at the bridge's far end, 1087099289.
        keeps: [(22.82, 58.18), (-15.73, 64.17), (25.66, 22.80), (24.81, -75.86)],
        // Its own outline: more than half of the box round it, turned as the
        // map is, is the river and the station's side.
        body: [
            (-11.1, -0.3), (-37.9, 17.5), (-17.4, 46.0), (-13.8, 43.6), (-7.5, 54.6), (11.1, 42.2), (7.5, 34.7), (10.9, 31.5),
            (12.1, 20.0), (2.5, 7.0), (3.9, 5.1), (-1.0, 1.5), (37.9, -50.5), (32.4, -54.6), (-8.8, 0.3),
        ],
        size: (75.55, 108.86, 33.00),
        terraces: yard + [bridgeEnd] + gorge,
        clearsProps: true)

    /// The ground over its yard, cut away 5 cm under the paving, open all
    /// round.
    private static let yard: [Map3DLandmarkTerrace] = [
        [(-13.86, 43.45), (-37.77, 17.66), (-17.27, 45.81)],
        [(7.42, 34.68), (-7.32, 54.43), (11.07, 42.17)],
        [(7.42, 34.68), (10.81, 31.51), (12.05, 20.24)],
        [(-11.06, -0.19), (3.11, 7.87), (-1.85, 2.12)],
        [(-37.77, 17.66), (-13.86, 43.45), (-11.06, -0.19)],
        [(-7.32, 54.43), (7.42, 34.68), (-13.86, 43.45)],
        [(3.11, 7.87), (7.42, 34.68), (12.05, 20.24)],
        [(3.11, 7.87), (-11.06, -0.19), (-13.86, 43.45)],
        [(3.11, 7.87), (-13.86, 43.45), (7.42, 34.68)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, 13.70) }, open: [0, 1, 2]) }

    /// The far end of the bridge's roadway, cut clear of the hillside there,
    /// a wall either side, open to the house it ends before.
    private static let bridgeEnd = Map3DLandmarkTerrace([(28.79, -49.65, 22.66), (34.23, -45.57, 22.66), (37.86, -50.41, 22.66), (32.42, -54.49, 22.66)], open: [2])

    // MARK: The river's gorge

    /// Across the Keelung River, metres east and north of the middle and
    /// over the model's foot: the top of the bank on the washery's side, the
    /// water from edge to edge, the top of the far bank, the water's height.
    struct Section: Sendable {
        let left: (x: Float, y: Float, z: Float)
        let water: (x: Float, y: Float)
        let to: (x: Float, y: Float)
        let right: (x: Float, y: Float, z: Float)
        let level: Float
    }

    /// The river is some 10 m under the yard and the bridge's arch springs
    /// from its banks, but the map's 64 m ground knows no gorge: its river
    /// lies as high as the yard, and the arch would stand buried in it. Down
    /// the river's line on the map: at the bridge as low and as wide as the
    /// studio has it, and from there up to the map's river at both ends,
    /// about one metre in eight. The banks' tops are over the highest ground
    /// there wherever the game began, the line bought or not, so they end where
    /// they meet it; under the bridge's far end, under its roadway.
    static let sections: [Section] = [
        .init(left: (-93.11, -124.70, 23.34), water: (-83.11, -130.10), to: (-70.71, -136.70), right: (-60.11, -142.20, 25.83), level: 22.83),
        .init(left: (-68.11, -78.70, 16.82), water: (-58.71, -83.70), to: (-46.51, -90.90), right: (-36.11, -97.70, 23.71), level: 15.53),
        .init(left: (-42.11, -34.70, 17.29), water: (-30.11, -42.70), to: (-14.11, -56.70), right: (-4.11, -66.70, 21.42), level: 8.74),
        .init(left: (-24.11, -9.70, 15.80), water: (-14.11, -25.20), to: (3.89, -51.70), right: (8.89, -64.20, 23.15), level: 5.88),
        .init(left: (-11.31, -0.10, 14.93), water: (-4.91, -17.60), to: (16.09, -45.60), right: (24.39, -56.70, 25.24), level: 4.10),
        .init(left: (-6.40, 0.58, 15.28), water: (1.09, -13.10), to: (22.09, -41.10), right: (31.02, -53.05, 26.08), level: 4.10),
        .init(left: (-6.24, 0.60, 15.29), water: (1.29, -12.95), to: (22.29, -40.95), right: (29.09, -50.05, 22.40), level: 4.10),
        .init(left: (-1.79, 1.22, 15.60), water: (6.73, -8.87), to: (27.73, -36.87), right: (34.53, -45.97, 22.40), level: 4.10),
        .init(left: (-1.62, 1.25, 15.61), water: (6.93, -8.72), to: (27.93, -36.72), right: (37.48, -49.49, 26.91), level: 4.10),
        .init(left: (3.09, 1.90, 15.94), water: (12.69, -4.40), to: (33.69, -32.40), right: (42.89, -46.70, 27.68), level: 4.10),
        .init(left: (23.89, 15.30, 17.63), water: (32.89, 4.30), to: (44.89, -10.70), right: (59.89, -26.70, 26.93), level: 7.11),
        .init(left: (44.89, 35.30, 18.20), water: (52.89, 24.80), to: (62.89, 13.80), right: (79.89, 0.30, 27.95), level: 11.16),
        .init(left: (65.89, 54.30, 21.50), water: (74.49, 43.30), to: (88.39, 37.30), right: (103.89, 32.30, 31.55), level: 15.50),
        .init(left: (70.89, 91.30, 22.77), water: (78.09, 89.80), to: (91.89, 88.80), right: (102.89, 87.30, 26.24), level: 22.27),
    ]

    /// The banks and the bed, a hand's breadth under the water, and the
    /// water, a little into its banks.
    private static var gorge: [Map3DLandmarkTerrace] {
        typealias Corner = (x: Float, y: Float, z: Float)
        let under: Float = 0.3, into: Float = 0.35
        func strip(_ a: [Corner], _ b: [Corner], _ surface: Map3DLandmarkTerrace.Surface) -> [Map3DLandmarkTerrace] {
            (0..<(a.count - 1)).flatMap { at in
                [Map3DLandmarkTerrace([a[at], a[at + 1], b[at + 1]], surface: surface), Map3DLandmarkTerrace([a[at], b[at + 1], b[at]], surface: surface)]
            }
        }
        func ground(_ s: Section) -> [Corner] {
            [s.left, (s.water.x, s.water.y, s.level - under), (s.to.x, s.to.y, s.level - under), s.right]
        }
        func water(_ s: Section) -> [Corner] {
            let way = (x: s.to.x - s.water.x, y: s.to.y - s.water.y), length = (way.x * way.x + way.y * way.y).squareRoot()
            let out = (x: way.x / length * into, y: way.y / length * into)
            return [(s.water.x - out.x, s.water.y - out.y, s.level), (s.to.x + out.x, s.to.y + out.y, s.level)]
        }
        return zip(sections, sections.dropFirst()).flatMap { strip(ground($0), ground($1), .bank) }
            + zip(sections, sections.dropFirst()).flatMap { strip(water($0), water($1), .stream) }
    }
}
