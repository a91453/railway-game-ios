import Map3DMeshData

/// Nijo Castle in Kyoto (元離宮二条城), decision 2324, the whole of it inside
/// its outer moat: the Ninomaru palace's six halls stepping back from the
/// south-east to the north-west behind the Karamon, the garden's pond, the
/// Honmaru palace on its stone platform in the inner moat with the base of
/// the lost keep, the Higashi-Otemon and the north gate, the two corner
/// turrets and the wooded banks, from the author's studio's model. Its
/// outlines and place © OpenStreetMap contributors, way 57111281, ODbL 1.0;
/// its ground from the Geospatial Information Authority of Japan's elevation
/// tiles; its palace's roofs measured against Project PLATEAU's Kyoto (2025),
/// PDL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn -2.862405226111748 --raise 4
/// --centre`. The studio measured from 35.01396608, 135.74843542; it is
/// registered at the middle of its footprint, 2.28 m east and 3.23 m south
/// of that.
enum Map3DNijoCastle {
    static let latitude = 35.01393708, longitude = 135.74846042

    /// The castle's 64 m corners and those round it, fitted to the elevation
    /// tiles' paths, courts and streets (half of them within 7 cm): the map
    /// had the Honmaru's platform as a hill and the moats as hollows 3 m
    /// deep under the gates. Those round the garden's pond are 0.2 to 0.4 m
    /// higher, over the model's water.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-nijo-castle", latitude: latitude, longitude: longitude, corners: [
        (-299.7, 223.5, 39.74), (-235.7, 223.5, 40.00), (-171.7, 223.5, 40.18), (-107.7, 223.5, 40.26), (-43.7, 223.5, 40.33),
        (20.3, 223.5, 40.40), (84.3, 223.5, 40.47), (148.3, 223.5, 40.53), (212.3, 223.5, 40.59), (276.3, 223.5, 40.65),
        (-299.7, 159.5, 39.38), (-235.7, 159.5, 39.35), (-171.7, 159.5, 39.32), (-107.7, 159.5, 39.29), (-43.7, 159.5, 39.74),
        (20.3, 159.5, 40.00), (84.3, 159.5, 40.00), (148.3, 159.5, 40.00), (212.3, 159.5, 40.00), (276.3, 159.5, 40.06),
        (-299.7, 95.5, 39.03), (-235.7, 95.5, 39.18), (-171.7, 95.5, 39.33), (-107.7, 95.5, 39.24), (-43.7, 95.5, 39.15),
        (20.3, 95.5, 39.15), (84.3, 95.5, 39.14), (148.3, 95.5, 39.22), (212.3, 95.5, 39.31), (276.3, 95.5, 39.47),
        (-299.7, 31.5, 38.67), (-235.7, 31.5, 39.04), (-171.7, 31.5, 39.35), (-107.7, 31.5, 39.24), (-43.7, 31.5, 39.14),
        (20.3, 31.5, 39.15), (84.3, 31.5, 39.10), (148.3, 31.5, 38.89), (212.3, 31.5, 38.96), (276.3, 31.5, 39.08),
        (-299.7, -32.5, 38.39), (-235.7, -32.5, 38.92), (-171.7, -32.5, 39.15), (-107.7, -32.5, 39.14), (-43.7, -32.5, 39.13),
        (20.3, -32.5, 39.25), (84.3, -32.5, 39.25), (148.3, -32.5, 39.00), (212.3, -32.5, 38.92), (276.3, -32.5, 38.69),
        (-299.7, -96.5, 38.11), (-235.7, -96.5, 38.96), (-171.7, -96.5, 38.94), (-107.7, -96.5, 39.02), (-43.7, -96.5, 39.11),
        (20.3, -96.5, 39.20), (84.3, -96.5, 39.20), (148.3, -96.5, 38.95), (212.3, -96.5, 38.88), (276.3, -96.5, 38.36),
        (-299.7, -160.5, 37.98), (-235.7, -160.5, 38.38), (-171.7, -160.5, 38.66), (-107.7, -160.5, 38.88), (-43.7, -160.5, 39.10),
        (20.3, -160.5, 38.82), (84.3, -160.5, 38.82), (148.3, -160.5, 38.81), (212.3, -160.5, 38.78), (276.3, -160.5, 37.93),
        (-299.7, -224.5, 37.04), (-235.7, -224.5, 37.68), (-171.7, -224.5, 37.72), (-107.7, -224.5, 37.05), (-43.7, -224.5, 36.79),
        (20.3, -224.5, 36.64), (84.3, -224.5, 36.86), (148.3, -224.5, 37.07), (212.3, -224.5, 37.29), (276.3, -224.5, 37.49),
    ], land: land)

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has some of them for the outer moat.
    private static let land: [(east: Float, north: Float)] = stride(from: Float(-331.7), through: 308.3, by: 64).flatMap { east in
        stride(from: Float(-256.5), through: 255.5, by: 64).map { (east, $0) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-nijo-castle", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // Its foot 32 m over the sea wherever the ground at its middle, as
        // surveyed: the inner moat's water at 38.16 m, the Honmaru at 42.88 m.
        baseHeight: 44, sink: 12,
        palette: [
            Map3DPalette.arcade, Map3DPalette.shopInterior, Map3DPalette.ballast, Map3DPalette.park, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen,
            Map3DPalette.water, Map3DPalette.trunk, Map3DPalette.embankment, Map3DPalette.paved, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.ground, Map3DPalette.crown,
        ],
        // Lit at night (decision 2242): the white walls of the two gates and
        // the two turrets with the short walls beside them, and the gilt of
        // the Karamon's and the carriage porch's gables. The palace is dark.
        floodlit: [14, 15],
        source: .packed(Map3DNijoCastleMesh.self),
        // Four sheds inside the eastern bank the model leaves out.
        keeps: [(234.5, 114.7), (233.8, 94.7), (234.1, 80.7), (221.6, -150.7)],
        size: (512.46, 386.93, 28.34),
        terraces: moat.map { pond($0, 6.30) } + garden.map { pond($0, 7.06) } + northPool.map { pond($0, 7.06) } + [causeway],
        clearsProps: true)

    /// The causeway over the outer moat to the Higashi-Otemon, the way in,
    /// 14 m wide, which the map's moat runs on through: laid 10 cm over the
    /// surveyed ground there, the map's water with it (measured on the
    /// Geospatial Information Authority of Japan's aerial photographs).
    private static let causeway = Map3DLandmarkTerrace([
        (243.6, -125.5, 6.531),
        (255.8, -125.5, 6.432),
        (255.8, -111.5, 6.526),
        (243.6, -111.5, 6.625),
    ], surface: .gravel)

    /// Its waters, cut down from the ground round them and laid 10 to 15 cm
    /// over the model's own, so that all of each shines alike out to the
    /// bank the map has for it.
    private static func pond(_ ring: [(x: Float, y: Float)], _ height: Float) -> Map3DLandmarkTerrace {
        Map3DLandmarkTerrace(ring.map { ($0.x, $0.y, height) }, open: Set(ring.indices), surface: .water)
    }

    /// The inner moat with the Honmaru's platform in it, in convex pieces:
    /// the middle of one in each of the parts the map's tiles have it in, or
    /// ducks would swim over that part at the ground's height
    /// (``Map3DBaseMap/sinkingLakes(in:)``).
    private static let moat: [[(x: Float, y: Float)]] = [
        [(-164.1, 112.5), (-166.6, 112.7), (-172.8, -10.9)],
        [(-105.7, -87.9), (-106.2, -93.3), (-180.7, -88.8), (-179.9, -70.0), (-121.3, -70.0)],
        [(-177.2, -10.9), (-172.8, -10.9), (-121.3, -70.0), (-179.9, -70.0)],
        [(-164.1, 112.5), (-172.8, -10.9), (-105.7, -87.9), (20.5, -93.8), (32.3, 103.6), (-163.5, 113.9)],
    ]

    /// The Ninomaru garden's pond.
    private static let garden: [[(x: Float, y: Float)]] = [
        [(87.8, -35.0), (86.4, -30.1), (79.7, -31.8)],
        [(58.1, -63.0), (82.7, -56.6), (53.9, -54.5)],
        [(90.3, -40.2), (86.2, -39.8), (82.7, -56.6), (91.8, -44.5)],
        [(87.8, -35.0), (79.7, -31.8), (75.0, -30.6), (86.2, -39.8)],
        [(63.7, -77.1), (58.4, -70.8), (53.4, -77.8), (61.3, -79.9)],
        [(82.7, -56.6), (54.0, -48.2), (51.5, -48.6), (49.8, -52.7), (53.9, -54.5)],
        [(61.3, -88.8), (61.3, -79.9), (53.4, -77.8), (55.2, -83.3)],
        [(85.0, -88.4), (89.4, -85.7), (91.6, -81.2), (91.6, -72.2), (77.2, -84.1), (80.0, -89.0)],
        [(61.3, -88.8), (55.2, -83.3), (39.4, -91.0), (39.4, -95.8), (50.1, -95.8), (58.9, -91.2)],
        [(54.0, -48.2), (75.0, -30.6), (69.4, -23.9), (63.2, -24.5), (56.6, -27.8)],
        [(71.9, -83.1), (77.2, -84.1), (91.6, -72.2), (86.7, -66.6), (79.1, -64.7), (67.8, -78.3)],
        [(86.2, -39.8), (75.0, -30.6), (54.0, -48.2), (82.7, -56.6)],
        [(67.8, -78.3), (79.1, -64.7), (82.7, -56.6), (58.1, -63.0), (58.4, -70.8), (63.7, -77.1)],
    ]

    /// The pool by the tea house on the north.
    private static let northPool: [[(x: Float, y: Float)]] = [
        [(-28.0, 144.0), (-24.2, 142.6), (-19.5, 149.9), (-24.6, 147.4)],
        [(-18.1, 158.7), (-25.0, 152.7), (-24.6, 147.4), (-19.5, 149.9)],
        [(32.0, 149.0), (20.1, 148.6), (16.7, 137.8), (30.4, 146.5)],
        [(-18.1, 158.7), (-25.3, 165.3), (-29.7, 163.8), (-25.0, 152.7)],
        [(34.2, 144.8), (30.4, 146.5), (16.7, 137.8), (23.0, 132.9), (28.3, 132.3), (34.2, 140.4)],
        [(-3.0, 152.0), (6.3, 137.1), (16.7, 137.8), (20.1, 148.6)],
        [(-24.2, 142.6), (-21.3, 138.3), (0.0, 134.8), (6.3, 137.1), (-3.0, 152.0), (-19.5, 149.9)],
    ]
}
