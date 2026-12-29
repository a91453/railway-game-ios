import Map3DMeshData

/// Sojiji (総持寺) in Ibaraki, Osaka, decision 2309, the twenty-second
/// temple of the Saigoku pilgrimage: the Niomon at the head of its long
/// southern stairs, the main hall and the Yakushi Kondo on the upper court,
/// the founder's hall on its posts over the slope, the bell tower, the pond
/// and the walls round them, 330 m from the Hankyu Kyoto Main Line, from the
/// author's studio's model. Its outlines and place © OpenStreetMap
/// contributors, way 547065624, ODbL 1.0; its ground from the Geospatial
/// Information Authority of Japan's elevation tiles; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2`: the studio's origin
/// is the middle of its footprint already.
enum Map3DSojijiIbaraki {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-sojiji-ibaraki", map: OverseasMap.kansai.packFolder,
        latitude: 34.8292316, longitude: 135.58121582,
        // Its foot 8 m over the sea wherever the ground at its middle: its
        // lower court is at 13.55 m and its upper one at 17.75 m, as
        // surveyed.
        baseHeight: 19, sink: 11,
        palette: [
            Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.paved, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.rail,
            Map3DPalette.water, Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.patinaGreen, Map3DPalette.slatGold,
            Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.redBrick,
        ],
        // Lit at night (decision 2242): the timbers of the Niomon and the
        // halls' porches, and the white plaster of their gables. It has no
        // glass.
        floodlit: [3, 4],
        source: .packed(Map3DSojijiIbarakiMesh.self),
        // The houses inside the bends of its wall.
        keeps: [
            (41.3, 21.5), (41.5, 34.3), (29.4, 67.5),
        ],
        size: (106.60, 102.60, 24.90),
        terraces: terraces,
        clearsProps: true)

    /// Its two courts, for the hill over them to be cut away: metres east
    /// and north of its middle, 10 cm under the paving, the upper court and
    /// then the lower. The ground comes up to its walls all round.
    static let terraces: [Map3DLandmarkTerrace] = upper.map { court($0, 9.65) } + lower.map { court($0, 5.45) }

    private static func court(_ ring: [(x: Float, y: Float)], _ height: Float) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) }, open: [0, 1, 2])
    }

    private static let upper: [[(x: Float, y: Float)]] = [
        [(-38.60, -33.96), (-52.20, -36.08), (-38.60, -36.08)], [(-7.21, -27.53), (-51.84, 21.40), (-52.95, 3.40)],
        [(-51.84, 21.40), (26.20, 49.20), (-51.10, 50.90)], [(26.20, 49.20), (31.92, 12.00), (30.10, 48.20)],
        [(31.92, 12.00), (51.00, -13.70), (50.90, 12.00)], [(-4.61, -27.53), (52.35, -36.08), (52.35, -20.00)],
        [(52.35, -36.08), (-4.61, -27.53), (-4.61, -36.08)], [(-17.40, -33.96), (-17.40, -36.08), (-7.21, -36.08)],
        [(-52.95, 3.40), (-52.20, -36.08), (-38.60, -33.96)], [(-51.84, 21.40), (31.92, 12.00), (26.20, 49.20)],
        [(-4.61, -27.53), (52.35, -20.00), (51.00, -13.70)], [(-7.21, -36.08), (-7.21, -27.53), (-17.40, -33.96)],
        [(-52.95, 3.40), (-38.60, -33.96), (-17.40, -33.96)], [(51.00, -13.70), (31.92, 12.00), (-4.61, -27.53)],
        [(-52.95, 3.40), (-17.40, -33.96), (-7.21, -27.53)], [(-7.21, -27.53), (-4.61, -27.53), (31.92, 12.00)],
        [(31.92, 12.00), (-51.84, 21.40), (-7.21, -27.53)],
    ]

    private static let lower: [[(x: Float, y: Float)]] = [
        [(52.35, -36.08), (26.40, -50.82), (40.40, -48.40)], [(-52.20, -36.08), (-52.40, -38.60), (-48.60, -41.00)],
        [(-52.20, -36.08), (-52.95, 3.40), (-53.30, 3.40)], [(-38.60, -36.08), (-17.40, -33.96), (-38.60, -33.96)],
        [(-7.21, -36.08), (-4.61, -27.53), (-7.21, -27.53)], [(-52.20, 21.40), (-53.30, 3.40), (-52.95, 3.40)],
        [(-4.61, -36.08), (-3.60, -51.30), (26.40, -50.82)], [(-53.30, 3.40), (-52.40, -38.60), (-52.20, -36.08)],
        [(-38.60, -36.08), (-17.40, -36.08), (-17.40, -33.96)], [(-7.21, -36.08), (-4.61, -36.08), (-4.61, -27.53)],
        [(-52.95, 3.40), (-51.84, 21.40), (-52.20, 21.40)], [(-48.60, -41.00), (-3.60, -51.30), (-38.60, -36.08)],
        [(-48.60, -41.00), (-38.60, -36.08), (-52.20, -36.08)], [(-51.10, 50.90), (-52.20, 21.40), (-51.84, 21.40)],
        [(-17.40, -36.08), (-38.60, -36.08), (-3.60, -51.30)], [(-51.10, 50.90), (-51.40, 51.30), (-52.20, 21.40)],
        [(-7.21, -36.08), (-17.40, -36.08), (-3.60, -51.30)], [(26.40, 49.50), (-51.40, 51.30), (-51.10, 50.90)],
        [(-4.61, -36.08), (-7.21, -36.08), (-3.60, -51.30)], [(-51.10, 50.90), (26.20, 49.20), (26.40, 49.50)],
        [(26.40, -50.82), (52.35, -36.08), (-4.61, -36.08)], [(30.10, 48.20), (26.40, 49.50), (26.20, 49.20)],
        [(40.40, -48.40), (53.30, -43.30), (52.35, -36.08)], [(30.10, 48.20), (30.40, 48.40), (26.40, 49.50)],
        [(53.30, -19.60), (52.35, -36.08), (53.30, -43.30)], [(32.20, 12.40), (30.40, 48.40), (30.10, 48.20)],
        [(53.30, -19.60), (52.35, -20.00), (52.35, -36.08)], [(30.10, 48.20), (31.92, 12.00), (32.20, 12.40)],
        [(51.00, -13.70), (52.35, -20.00), (53.30, -19.60)], [(50.90, 12.00), (32.20, 12.40), (31.92, 12.00)],
        [(53.30, -19.60), (51.40, -13.60), (51.00, -13.70)], [(50.90, 12.00), (51.30, 12.40), (32.20, 12.40)],
        [(50.90, 12.00), (51.00, -13.70), (51.40, -13.60)], [(51.40, -13.60), (51.30, 12.40), (50.90, 12.00)],
    ]
}
