// Decision 1018: three of Hong Kong's best-known temples on the Hong Kong
// map: Wong Tai Sin Temple (黃大仙祠) with its entrance arch, Chi Lin
// Nunnery (志蓮淨苑) and Che Kung Temple (車公廟) at Tai Wai. Modelled by
// the local studio from photographs with their fronts to the south, and
// written here by `tools/landmarks/glb_to_swift.py --centre --turn`
// (``encoded``), each turned to face the way OpenStreetMap's outlines
// show its entrance. Each model's middle is set from its main hall's
// OpenStreetMap outline and where that hall stands in the model. Decision
// 2243: Wong Tai Sin Temple and its arch from newer models of their own,
// already turned and centred. Decision 2247: Chi Lin Nunnery from a newer
// one too, laid on its outlines as it was built. Decision 2270: Che Kung
// Temple from a newer one of its whole precinct.

import Map3DMeshData

extension Map3DPalette {
    /// Decision 1018: the green-glazed eave bands and tiles of Wong Tai
    /// Sin's and Che Kung's halls (the studio's `teal`, the cable cars'),
    /// and a cream wall (`cream`, the Alishan coaches' band).
    static let templeTeal = Map3DColor.rgb(0x12A08F)
    static let wallCream = Map3DColor.rgb(0xE9E1CF)
}

/// Decision 2243: Sik Sik Yuen Wong Tai Sin Temple (嗇色園黃大仙祠), the whole
/// precinct in one model up its hillside: the main hall over the square of
/// the fortune sticks and the worshipping pavilion, the Three Saints' Hall,
/// the Archives Hall, the Memorial Hall, the Confucian Hall, the Yue Heung
/// Shrine with its fountain, the Nine Dragon Wall over its pond, and the
/// Good Wish Garden with its ponds, bridge and pavilions, from the studio's
/// model (outlines © OpenStreetMap contributors, ODbL 1.0; heights from the
/// map's own height grid). It takes the place of decision 1018's hall and
/// courtyard.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.60`, its bearing its
/// own and its footprint's middle its origin. The studio's zero is 22.00 m
/// over the principal datum.
enum Map3DWongTaiSin {
    static let latitude = 22.3428742, longitude = 114.1936438

    /// The 64 m corners under it. As the map levels its ground (decision
    /// 737) the hill stands some 2 m over the survey here: these are fitted
    /// to the paving of the terraces and the height data together, so the
    /// hill comes up to the paving, no higher than 1.6 m over it, and down
    /// to the temple's own ground at its southern edge.
    static let ground = Map3DSurveyedGround(id: "hk-wong-tai-sin", latitude: latitude, longitude: longitude, corners: [
        (-106.8, 72.9, 33.4), (-42.8, 72.9, 32.2), (21.2, 72.9, 30.9), (85.2, 72.9, 27.7),
        (-106.8, 8.9, 26.7), (-42.8, 8.9, 26.8), (21.2, 8.9, 24.2), (85.2, 8.9, 21.3),
        (-106.8, -55.1, 24.0), (-42.8, -55.1, 23.6), (21.2, -55.1, 21.2), (85.2, -55.1, 19.5),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-wong-tai-sin", map: "hongkong",
        latitude: latitude, longitude: longitude,
        // The studio's zero, 22.00 m over the datum, is 2.60 m over the
        // model's foot, and the drawn ground at its middle (``ground``)
        // 2.65 m over that zero.
        sink: 5.25,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
            Map3DPalette.patinaGreen, Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.limestoneWarm,
            Map3DPalette.plaza, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky, Map3DPalette.bridge,
            Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.trunk, Map3DPalette.arcade,
        ],
        floodlit: [0, 3],
        encoded: encoded,
        // The thin canopy along the arcade south-west of it: a crescent,
        // whose roof's edge the map draws as a square frame, through the
        // forecourt.
        replaces: [(-44.9, -50.7)],
        // Fung Ming Hall (way 264462705), half a metre from its garden, and
        // a small house behind its northern pond.
        keeps: [(52.6, 13.1), (-54, 61)],
        // Its terraces' outer edge: the box round it would hold Fung Ming
        // Hall and the streets at its corners.
        body: [
            (-71.60, 12.85), (-64.30, 13.65), (-63.60, 7.45), (-54.40, 11.05), (-54.60, 41.05), (-48.50, 54.65),
            (3.10, 51.05), (2.02, 48.85), (53.30, 46.65), (53.30, 44.65), (68.00, 48.45), (71.60, 44.65),
            (71.00, 41.05), (66.20, 38.45), (62.00, 40.35), (53.30, 41.25), (53.30, 25.70), (27.20, 18.50),
            (24.58, 20.32), (35.14, -7.75), (13.26, -15.48), (14.60, -19.25), (13.56, -19.62), (18.10, -33.25),
            (16.80, -38.15), (14.00, -41.55), (8.50, -44.32), (-20.72, -54.65), (-22.62, -49.28), (-29.79, -51.81),
            (-32.59, -43.89), (-37.87, -45.76), (-42.67, -32.18), (-37.39, -30.31), (-41.49, -18.72), (-48.60, -21.15),
            (-51.00, -18.05), (-56.00, -17.35), (-62.90, -4.95), (-67.40, -3.75), (-67.90, 6.25), (-70.90, 6.15),
        ],
        size: (143.20, 109.30, 23.24),
        terraces: terraces,
        // It has its own trees.
        clearsProps: true)
}

/// Decision 2243: the arch at Wong Tai Sin Temple's southern entrance, four
/// posts, three openings and five roofs (OSM way 264462878, 13.35 m across
/// its roofs, facing south), from the studio's model.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.40`.
enum Map3DWongTaiSinGate {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-wong-tai-sin-gate", map: "hongkong",
        latitude: 22.3419122, longitude: 114.1935320,
        // The ground the map draws falls 0.4 m across it: its zero, 2.40 m
        // over the model's foot, is on the lowest of it, so its stone bases
        // stand clear and nothing under them shows.
        sink: 2.62,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
            Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.signBracket,
            Map3DPalette.bridge, Map3DPalette.arcade,
        ],
        floodlit: [0, 3],
        encoded: encoded,
        size: (13.35, 4.91, 12.26),
        clearsProps: true)
}

/// Decision 2247: Chi Lin Nunnery with Nan Lian Garden south of it, in place
/// of the nunnery alone of decision 1018: the halls of the Tang style round
/// their two courts, with the lotus ponds and the gate; the garden's golden
/// Pavilion of Absolute Perfection on its islet with the two red bridges; and
/// the footbridge over Fung Tak Road between them. The studio's model, on
/// OpenStreetMap's outlines (© OpenStreetMap contributors, ODbL 1.0) and the
/// Lands Department's 5 m terrain model; its heights are over 16 m above Hong
/// Kong's datum, 3 m over the model's foot.
enum Map3DChiLinNunnery {
    static let latitude = 22.3400245, longitude = 114.2047979

    /// The 64 m corners under it, fitted to the Lands Department's terrain
    /// and to its courts: as the map had it the hill behind reached 12 m over
    /// the halls' floors and the garden's pond.
    static let ground = Map3DSurveyedGround(id: "hk-chi-lin-nunnery", latitude: latitude, longitude: longitude, corners: [
        (-39.1, 134.1, 39.00), (24.9, 134.1, 37.35), (88.9, 134.1, 38.96),
        (-39.1, 70.1, 27.00), (24.9, 70.1, 23.75), (88.9, 70.1, 19.00),
        (-39.1, 6.1, 17.63), (24.9, 6.1, 20.00), (88.9, 6.1, 23.00),
        (-103.1, -57.9, 15.85), (-39.1, -57.9, 15.73), (24.9, -57.9, 18.31), (88.9, -57.9, 18.83),
        (-103.1, -121.9, 16.07), (-39.1, -121.9, 15.72), (24.9, -121.9, 16.23),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-chi-lin-nunnery", map: "hongkong",
        // The middle of its footprint, the nunnery's halls and the garden's
        // pavilion on their outlines (way 109743732 the Main Hall).
        latitude: latitude, longitude: longitude,
        // The fitted ground at its middle, on the steps from the road up to
        // the gate, is 5.92 m over the model's foot at 13 m.
        sink: 5.92,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.arcade, Map3DPalette.limestoneWarm, Map3DPalette.embankment, Map3DPalette.water, Map3DPalette.concrete,
            Map3DPalette.trunk, Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.slateRoofTile, Map3DPalette.heritageBrick,
            Map3DPalette.terracottaTile, Map3DPalette.signBracket, Map3DPalette.crown, Map3DPalette.ground, Map3DPalette.terrazzo,
            Map3DPalette.timber,
        ],
        // Decision 2242: the halls' walls, columns and brackets, and the gold
        // of the garden's pavilion.
        floodlit: [5, 6, 7, 9],
        encoded: encoded,
        // The home beside its eastern wall, the house behind it and the
        // kiosk by the garden's gate are not of it.
        keeps: [(east: 79.3, north: 79.2), (east: 27.0, north: 109.1), (east: -39.0, north: -25.1)],
        size: (145.64, 218.14, 34.90),
        // The Main Hall's terrace, a hand under its paving: the hill behind
        // comes 2 m over its northern corner, and is held by a wall there.
        terraces: [Map3DLandmarkTerrace([
            (22.1, 82.7, 14.80), (61.0, 60.5, 14.80), (73.2, 81.9, 14.80), (73.2, 96.7, 14.80), (51.0, 109.4, 14.80), (37.4, 109.4, 14.80),
        ], open: [0])])
}

/// Decision 2270: Che Kung Temple (車公廟) at Tai Wai, the whole precinct in
/// place of decision 1018's hall and square: the gate with its two stone
/// lions, the red walls with their cloisters on three sides, the bell tower
/// (south-east) and the drum tower (north-west), the worshippers' shed with
/// the incense burner, the eight stone generals, the main hall (OSM way
/// 137331553) and, behind it, the old temple (way 137331575) between its two
/// back houses. From the studio's model (outlines © OpenStreetMap
/// contributors, ODbL 1.0; heights checked against the Lands Department's 3D
/// Visualisation Map); its tablets are blank.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.50`, its bearing its
/// own and its footprint's middle its origin. The studio's zero is 3.70 m
/// over the principal datum.
enum Map3DCheKungTemple {
    static let latitude = 22.3734256, longitude = 114.1829102

    /// The 64 m corners under it at the heights of the map's own terrain
    /// file. The scene's levelling (decision 737) lays them up to 3 m over it
    /// before the Tuen Ma Line is bought, and once it is, its viaduct's cells
    /// have the file's own again: this way the ground round the temple is the
    /// same before and after. The two cells to its north-west, which the
    /// Shing Mun River reaches into, are land, or their corners would be let
    /// down to the river until the line is bought.
    static let ground = Map3DSurveyedGround(id: "hk-che-kung-temple", latitude: latitude, longitude: longitude, corners: [
        (-89.7, 63.8, 5), (-25.7, 63.8, 8), (38.3, 63.8, 11), (102.3, 63.8, 15),
        (-89.7, -0.2, 8), (-25.7, -0.2, 8), (38.3, -0.2, 16), (102.3, -0.2, 33),
        (-89.7, -64.2, 7), (-25.7, -64.2, 7), (38.3, -64.2, 20), (102.3, -64.2, 50),
    ], land: [(-122, 96), (-58, 96)])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-che-kung-temple", map: "hongkong",
        latitude: latitude, longitude: longitude,
        // Its foot 0.20 m over the datum whatever the ground at its middle,
        // so that its courts are at the heights they were measured at.
        baseHeight: 15.0, sink: 14.80,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.timber, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile,
            Map3DPalette.signBracket, Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
            Map3DPalette.portal, Map3DPalette.slatGold, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.trunk, Map3DPalette.arcade,
        ],
        // Lit at night (decision 2242): the red walls and columns, the white
        // ones, the stone generals, and the gold of the ridge. Its roofs stay
        // dark, so that their outline shows.
        floodlit: [0, 6, 10, 11],
        encoded: encoded,
        // Turned with its walls: the square round it on the map would reach
        // the Tuen Ma Line's viaduct.
        body: [(-48.63, 2.93), (-8.19, -50.99), (52.29, -5.63), (11.85, 48.29)],
        size: (83.87, 80.29, 25.05),
        terraces: terraces,
        // It has its own trees.
        clearsProps: true)

    /// Its courts at the foot of the hill, for the ground over them to be cut
    /// away: metres east and north of its middle and over its foot, a hand
    /// under the model's paving. The stone ones are the paving round it that
    /// the model does not have.
    static let terraces: [Map3DLandmarkTerrace] = [
        // The forecourt, the inner court and the ground along the walls.
        level(5.20, [(-41.93, -1.42), (-12.89, -40.14), (-0.57, -39.65), (1.06, -38.99), (36.82, -12.17), (-1.16, 38.47), (-39.16, 9.97)]),
        // Before the gate, where the lions sit.
        level(5.20, [(-35.17, -14.85), (-23.89, -29.89), (-21.77, -28.30), (-33.05, -13.26)]),
        // The old temple's yard, 1.35 m lower.
        level(3.85, [(8.65, 25.39), (27.01, 0.91), (39.97, 10.63), (21.61, 35.11)]),
        // The south-eastern back house and the corner of the walls beside it.
        level(5.20, [(27.01, 0.91), (31.90, -5.61), (41.94, 1.92), (37.05, 8.44)]),
        level(5.20, [(31.90, -5.61), (34.39, -8.93), (39.11, -5.39), (36.62, -2.07)]),
        level(5.20, [(34.39, -8.93), (36.82, -12.17), (39.06, -10.49), (36.63, -7.25)]),
        // The north-western one.
        level(5.20, [(3.76, 31.91), (8.65, 25.39), (18.69, 32.92), (13.80, 39.44)]),
        level(5.20, [(1.27, 35.23), (3.76, 31.91), (8.48, 35.45), (5.99, 38.77)]),
        level(5.20, [(-1.16, 38.47), (1.27, 35.23), (3.51, 36.91), (1.08, 40.15)]),
        // The slope down from the street to the gate.
        Map3DLandmarkTerrace([(-47.97, -24.45, 7.25), (-36.69, -39.49, 7.25), (-23.89, -29.89, 5.20), (-35.17, -14.85, 5.20)], open: [0], surface: .stone),
        // Along the front wall, west and east of the gate.
        level(5.20, [(-44.05, -3.01), (-35.17, -14.85), (-33.05, -13.26), (-41.93, -1.42)], .stone),
        level(5.20, [(-23.89, -29.89), (-15.01, -41.73), (-12.89, -40.14), (-21.77, -28.30)], .stone),
        // Round its two ends.
        level(5.20, [(-48.52, 2.95), (-44.05, -3.01), (-41.93, -1.42), (-39.16, 9.97)], .stone),
        level(5.20, [(-15.01, -41.73), (-10.90, -47.21), (-0.83, -39.66), (-12.89, -40.14)], .stone),
        // Before the drum tower's outer door.
        level(5.20, [(-33.09, 18.21), (-31.32, 15.85), (-25.96, 19.87), (-27.73, 22.23)], .stone),
    ]

    private static func level(_ height: Float, _ ring: [(x: Float, y: Float)], _ surface: Map3DLandmarkTerrace.Surface? = nil) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) }, surface: surface)
    }
}

extension Map3DCheKungTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DCheKungTempleMesh.encoded }
}

extension Map3DChiLinNunnery {
    static var encoded: [String: String] { Map3DMeshData.Map3DChiLinNunneryMesh.encoded }
}

extension Map3DWongTaiSin {
    static var encoded: [String: String] { Map3DMeshData.Map3DWongTaiSinMesh.encoded }
}

extension Map3DWongTaiSinGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DWongTaiSinGateMesh.encoded }
}

extension Map3DWongTaiSin {
    /// Decision 2243: its terraces up the hillside, 22.4 to 29.9 m over the
    /// datum, for the ground over them to be cut away: metres east and north
    /// of its middle.
    static let terraces: [Map3DLandmarkTerrace] = paved.flatMap { level in level.rings.map { .init($0.map { ($0.x, $0.y, level.height) }) } }
        + slope.map { .init($0.map { ($0.x, $0.y, 10.45 - (24.75 - $0.y) * 0.12) }) }
        + ponds.flatMap { pond in pond.rings.map { .init($0.map { ($0.x, $0.y, pond.height - pondBed) }, surface: .water) } }

    /// How far under the model's own water the ponds are cut, so that the
    /// two never lie in one plane.
    static let pondBed: Float = 0.24

    /// The paved terraces, each in convex pieces, with their paving's height
    /// over the model's foot.
    private static let paved: [(height: Float, rings: [[(x: Float, y: Float)]])] = [
        // The main hall and the square of the fortune sticks before it.
        (6.70, [
            [(-31.99, -45.59), (-7.85, -37.05), (-16.72, -11.98), (-41.49, -18.72)],
            [(-42.62, -19.12), (-41.49, -18.72), (-17.12, -1.83), (-21.66, 10.99), (-49.75, 1.06)],
            [(-17.12, -1.83), (-41.49, -18.72), (-16.72, -11.98), (-4.65, -7.71), (-7.88, 1.44)],
        ]),
        // The terrace of the worshipping pavilion, south of it.
        (5.90, [
            [(-29.79, -51.81), (-9.24, -44.54), (-11.43, -38.32), (-31.99, -45.59)],
        ]),
        // The landing of the southern stairs.
        (4.50, [
            [(-20.72, -54.65), (-10.35, -50.98), (-12.25, -45.61), (-22.62, -49.28)],
        ]),
        // Outside the western cloister.
        (4.80, [
            [(-37.87, -45.76), (-32.59, -43.89), (-37.39, -30.31), (-42.67, -32.18)],
        ]),
        // The walk east of the square, its western half and its eastern.
        (5.00, [
            [(-10.95, -28.29), (-0.49, -24.59), (-4.15, -14.22), (-16.72, -11.98)],
            [(-4.65, -7.71), (-16.72, -11.98), (-4.15, -14.22), (-2.55, -13.65)],
        ]),
        (4.30, [
            [(-0.49, -24.59), (14.60, -19.25), (10.93, -8.88), (-4.15, -14.22)],
        ]),
        // The Archives Hall, the Bronze Pavilion and the Memorial Hall.
        (5.90, [
            [(5.60, 6.20), (-5.62, 2.24), (-7.88, 1.44), (-2.55, -13.65), (10.93, -8.88)],
            [(-5.08, 14.52), (-3.95, 11.31), (5.60, 6.20), (16.72, 10.14), (12.92, 20.88)],
            [(-3.95, 11.31), (-8.29, 9.78), (-5.62, 2.24), (5.60, 6.20)],
        ]),
        // The Three Saints' Hall's forecourt.
        (7.80, [
            [(-17.12, -1.83), (-5.62, 2.24), (-8.29, 9.78)],
            [(-8.29, 9.78), (-3.95, 11.31), (-7.98, 22.72)],
            [(-7.98, 22.72), (-23.82, 17.12), (-17.12, -1.83), (-8.29, 9.78)],
        ]),
        // The Confucian Hall.
        (4.70, [
            [(9.73, -5.49), (31.04, 2.04), (16.72, 10.14), (5.60, 6.20)],
            [(24.57, 20.33), (12.92, 20.88), (16.72, 10.14), (31.04, 2.04)],
        ]),
        // South of it, the stone arch and the bronze tripod.
        (3.70, [
            [(13.26, -15.48), (35.14, -7.75), (31.61, 2.24), (9.73, -5.49)],
        ]),
        // The square's south-eastern yard.
        (4.10, [
            [(1.30, -23.95), (-10.95, -28.29), (-7.85, -37.05)],
            [(-7.85, -37.05), (-11.43, -38.32), (-9.24, -44.54)],
            [(-9.24, -44.54), (-12.25, -45.61), (-10.35, -50.98)],
            [(-7.85, -37.05), (-9.24, -44.54), (-10.35, -50.98), (8.50, -44.32), (1.30, -23.95)],
        ]),
        // The Yuk Yik fountain.
        (3.60, [
            [(4.77, -33.76), (17.03, -29.43), (13.56, -19.62), (1.30, -23.95)],
        ]),
        // The Yue Heung Shrine.
        (3.00, [
            [(4.77, -33.76), (8.50, -44.32), (14.00, -41.55), (16.80, -38.15), (18.10, -33.25), (17.03, -29.43)],
        ]),
        // The western pavilion.
        (8.20, [
            [(-71.60, 12.85), (-70.90, 6.15), (-67.90, 6.25), (-63.60, 7.45), (-64.30, 13.65)],
        ]),
        // The octagonal pavilion at the eastern end.
        (5.70, [
            [(53.30, 44.65), (53.30, 41.25), (62.00, 40.35)],
            [(66.20, 38.45), (71.00, 41.05), (71.60, 44.65), (68.00, 48.45), (53.30, 44.65), (62.00, 40.35)],
        ]),
        // The Good Wish Garden, its eastern half and its western.
        (8.50, [
            [(-3.72, 37.34), (1.10, 35.02), (3.69, 40.18)],
            [(14.87, 43.49), (15.90, 39.05), (26.20, 39.45)],
            [(2.01, 48.85), (6.78, 43.14), (14.87, 43.49)],
            [(5.13, 23.25), (-0.08, 28.55), (-7.98, 22.72)],
            [(38.33, 34.60), (38.61, 24.90), (53.30, 25.70)],
            [(24.57, 20.33), (27.20, 18.50), (53.30, 25.70), (38.61, 24.90)],
            [(38.61, 24.90), (5.13, 23.25), (12.92, 20.88), (24.57, 20.33)],
            [(53.30, 25.70), (53.30, 46.65), (32.28, 39.93), (38.33, 34.60)],
            [(-7.98, 22.72), (-5.08, 14.52), (12.92, 20.88), (5.13, 23.25)],
            [(14.87, 43.49), (26.20, 39.45), (32.28, 39.93), (53.30, 46.65), (2.01, 48.85)],
            [(2.01, 48.85), (-3.72, 37.34), (3.69, 40.18), (6.78, 43.14)],
            [(-0.08, 28.55), (0.23, 32.64), (-4.87, 35.02), (-11.64, 21.43), (-7.98, 22.72)],
        ]),
        (10.50, [
            [(-10.03, 40.37), (-3.72, 37.34), (3.10, 51.05)],
            [(-41.23, 52.20), (-32.78, 48.58), (3.10, 51.05)],
            [(-41.81, 35.49), (-45.26, 36.17), (-54.60, 24.75)],
            [(-36.10, 37.25), (-41.81, 35.49), (-54.60, 24.75)],
            [(-24.43, 43.81), (-10.03, 40.37), (3.10, 51.05), (-32.78, 48.58)],
            [(-52.17, 41.61), (-46.29, 52.35), (-48.50, 54.65), (-54.60, 41.05)],
            [(-9.98, 24.75), (-4.87, 35.02), (-10.41, 37.60), (-23.76, 39.99), (-30.67, 39.41), (-36.10, 37.25), (-54.60, 24.75)],
            [(-45.26, 36.17), (-48.23, 39.99), (-52.17, 41.61), (-54.60, 41.05), (-54.60, 24.75)],
            [(-41.23, 52.20), (3.10, 51.05), (-48.50, 54.65), (-46.29, 52.35)],
        ]),
        // Both banks of the pond before the Nine Dragon Wall.
        (7.60, [
            [(-65.93, -2.59), (-67.40, -3.75), (-62.90, -4.95)],
            [(-56.00, -17.35), (-54.89, -16.14), (-58.45, -8.23), (-62.90, -4.95)],
            [(-58.45, -8.23), (-62.10, -3.54), (-65.93, -2.59), (-62.90, -4.95)],
            [(-66.22, 5.14), (-67.90, 6.25), (-67.40, -3.75), (-65.93, -2.59)],
            [(-66.22, 5.14), (-62.67, 6.58), (-63.60, 7.45), (-67.90, 6.25)],
        ]),
        (7.60, [
            [(-49.75, 1.06), (-50.40, 6.00), (-50.25, -0.58)],
            [(-50.25, -0.58), (-44.54, -17.96), (-42.62, -19.12), (-49.75, 1.06)],
            [(-54.40, 11.05), (-63.60, 7.45), (-62.67, 6.58), (-54.51, 9.44)],
            [(-49.00, 6.65), (-54.40, 11.05), (-54.51, 9.44), (-50.40, 6.00)],
            [(-48.27, -19.59), (-48.60, -21.15), (-42.62, -19.12), (-44.54, -17.96)],
            [(-49.75, 1.06), (-48.53, 1.49), (-49.00, 6.65), (-50.40, 6.00)],
            [(-54.89, -16.14), (-56.00, -17.35), (-51.00, -18.05), (-50.38, -16.82)],
            [(-48.27, -19.59), (-50.38, -16.82), (-51.00, -18.05), (-48.60, -21.15)],
        ]),
    ]

    /// The planted slope behind the main hall: 0.12 m up a metre north to
    /// the garden's edge.
    private static let slope: [[(x: Float, y: Float)]] = [
        [(-23.82, 17.12), (-11.64, 21.43), (-9.98, 24.75)],
        [(-54.40, 11.05), (-49.00, 6.65), (-23.82, 17.12), (-9.98, 24.75), (-54.60, 24.75)],
        [(-48.53, 1.49), (-21.66, 10.99), (-23.82, 17.12), (-49.00, 6.65)],
    ]

    /// The ponds, each with its water's height over the model's foot: the
    /// garden's eastern and western and the one before the Nine Dragon Wall.
    private static let ponds: [(height: Float, rings: [[(x: Float, y: Float)]])] = [
        (7.80, [
            [(38.33, 34.60), (32.28, 39.93), (26.20, 39.45)],
            [(15.90, 39.05), (1.10, 35.02), (0.23, 32.64), (-0.08, 28.55), (5.13, 23.25), (38.61, 24.90), (38.33, 34.60), (26.20, 39.45)],
            [(15.90, 39.05), (14.87, 43.49), (6.78, 43.14), (3.69, 40.18), (1.10, 35.02)],
            [(1.10, 35.02), (-3.72, 37.34), (-4.87, 35.02), (0.23, 32.64)],
        ]),
        (9.80, [
            [(-46.29, 52.35), (-52.17, 41.61), (-48.23, 39.99)],
            [(-30.67, 39.41), (-23.76, 39.99), (-24.43, 43.81)],
            [(-23.76, 39.99), (-10.41, 37.60), (-10.03, 40.37), (-24.43, 43.81)],
            [(-45.26, 36.17), (-41.81, 35.49), (-36.10, 37.25), (-30.67, 39.41), (-24.43, 43.81), (-32.78, 48.58), (-41.23, 52.20), (-46.29, 52.35), (-48.23, 39.99)],
            [(-10.41, 37.60), (-4.87, 35.02), (-3.72, 37.34), (-10.03, 40.37)],
        ]),
        (7.10, [
            [(-50.38, -16.82), (-48.27, -19.59), (-44.54, -17.96)],
            [(-66.22, 5.14), (-65.93, -2.59), (-62.10, -3.54)],
            [(-58.45, -8.23), (-54.89, -16.14), (-50.38, -16.82)],
            [(-44.54, -17.96), (-50.25, -0.58), (-58.45, -8.23), (-50.38, -16.82)],
            [(-62.67, 6.58), (-66.22, 5.14), (-62.10, -3.54), (-58.45, -8.23), (-50.25, -0.58), (-50.40, 6.00), (-54.51, 9.44)],
        ]),
    ]
}
