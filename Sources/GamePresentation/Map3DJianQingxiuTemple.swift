import Map3DMeshData

/// Qingxiu Temple (吉安慶修院) in Ji'an, Hualien, decision 2309: the
/// Japanese settlers' Shingon temple of 1917: the square wooden hall under
/// its pyramid roof with the porch before it, the gate, the wash basin's
/// pavilion, the corridor of eighty-eight stone Buddhas along the garden
/// wall, the pond and its bridge, from the author's studio's model. Its
/// outline and place © OpenStreetMap contributors, way 164663941, ODbL 1.0;
/// its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2`: the studio's origin
/// is the middle of its footprint already.
enum Map3DJianQingxiuTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-jian-qingxiu-temple", map: "taiwan", latitude: 23.97359838, longitude: 121.56463664,
        // Its foot 33.75 m over the datum wherever the game began, so that
        // its paving, 3.40 m over that, is at 37.15 m, level with the lanes.
        baseHeight: 38.25, sink: 4.5,
        palette: [
            Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.paved, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.rail,
            Map3DPalette.paneSky, Map3DPalette.water, Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.patinaGreen, Map3DPalette.slatGold,
            Map3DPalette.playerRim,
        ],
        // Its upright windows.
        glass: [11],
        // Lit at night (decision 2242): the main hall's timbers and gilding,
        // on every side.
        floodlit: [3, 16],
        source: .packed(Map3DJianQingxiuTempleMesh.self),
        // The houses beside its walls.
        keeps: [
            (-8.5, -33.1), (-32.4, 2.4), (-35.0, -10.9), (10.5, 28.3), (16.7, 32.2), (-20.4, -46.9), (43.5, 2.3),
        ],
        size: (79.94, 70.87, 11.45),
        terraces: terraces,
        clearsProps: true)

    /// Its court, for the ground over it to be cut away: metres east and
    /// north of its middle, 5 cm under the paving; open where the ground
    /// comes up to its walls.
    static let terraces: [Map3DLandmarkTerrace] = [
        court([(39.97, 19.43), (21.13, 30.01), (15.08, 18.61)], open: [0, 1]),
        court([(0.45, 26.97), (2.56, 31.15), (-4.93, 35.43)], open: [0, 1]),
        court([(0.45, 26.97), (-4.93, 35.43), (-21.73, 6.68)], open: [1]),
        court([(15.08, 18.61), (0.45, 26.97), (-21.73, 6.68)], open: [0]),
        court([(39.97, 19.43), (15.08, 18.61), (-21.73, 6.68)]),
        court([(39.97, 19.43), (-21.73, 6.68), (-17.95, 4.52)], open: [1, 2]),
        court([(39.97, 19.43), (-17.95, 4.52), (-30.17, -17.84)], open: [0, 1]),
        court([(-30.17, -17.84), (-34.37, -15.44), (-39.97, -25.24)], open: [0, 1]),
        court([(39.97, 19.43), (-30.17, -17.84), (-39.97, -25.24)]),
        court([(-39.97, -25.24), (-22.12, -35.44), (-10.04, -18.20)], open: [0, 1]),
        court([(39.97, 19.43), (-39.97, -25.24), (-10.04, -18.20)]),
        court([(-10.04, -18.20), (11.63, -28.54), (39.97, 19.43)], open: [0, 1]),
    ]

    private static func court(_ ring: [(x: Float, y: Float)], open: Set<Int> = []) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, 3.35) }, open: open)
    }
}
