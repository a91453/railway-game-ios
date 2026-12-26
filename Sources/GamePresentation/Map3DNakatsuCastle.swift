import Map3DMeshData

/// Decision 2160: Nakatsu Castle in Oita, on the Kyushu map, whole: the keep
/// and the two-storey turret rebuilt in 1964, straight up from the water of
/// their moat; Okudaira Shrine and the other shrines of the inner bailey,
/// the museum, the park with its pond, and the moats, from the studio's model
/// (outlines © OpenStreetMap contributors, ODbL 1.0; heights from the
/// Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.50 --centre`. The
/// studio measured from 33.6064000, 131.1858500; it is registered at the
/// middle of its whole footprint, 33.30 m west and 30.60 m south of that.
/// The map's ground is all but level there and has no hollow for a moat, so
/// the moats and the pond are cut down to their own water (decision 2041's
/// pond), the shores of the map's own lakes with them.
enum Map3DNakatsuCastle {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-nakatsu-castle", map: "fukuoka",
        latitude: 33.6061275, longitude: 131.1854939,
        // The moats' water, 2.50 m over the foot, at its surveyed height,
        // 1.80 m over the sea: the ground the map draws here is at 4.14 m.
        sink: 4.84,
        // The upright panes, paneSky, are glass.
        palette: [Map3DPalette.concrete, Map3DPalette.ballast, Map3DPalette.water, Map3DPalette.platform, Map3DPalette.embankment,
                  Map3DPalette.shopInterior, Map3DPalette.arcade, Map3DPalette.limestoneWarm, Map3DPalette.portal, Map3DPalette.signBracket,
                  Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.slatGold,
                  Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.patinaGreen, Map3DPalette.terrazzo,
                  Map3DPalette.plaza, Map3DPalette.roof, Map3DPalette.park, Map3DPalette.crown],
        glass: [13], floodlit: [10, 14],
        encoded: encoded,
        // The two houses outside its west side.
        keeps: [(-118.7, 4.5), (-120.8, -23.7)],
        size: (237.49, 185.60, 32.95),
        terraces: moats + pond + turf + coping,
        clearsProps: true)

    /// The water of the moats and of the pond over the model's foot: 5 cm
    /// over the model's own, so that all of it shines as the map's does.
    static let water: Float = 2.55, pondWater: Float = 4.57

    /// The moats, in convex pieces out to the model's stone edge: the eastern
    /// one under the keep (way 210756447) with the ditch that drains into it,
    /// the southern one (210756438) and the short one past the gate's road
    /// (210756441). That road (114785883) keeps its ground between the two.
    /// Their sides have no parapet: the model's own walls stand there.
    static let moats: [Map3DLandmarkTerrace] = [
        [(85.90, -8.30), (87.55, -5.71), (118.75, 60.29), (118.72, 63.30), (94.09, 60.60), (73.30, 18.60), (73.19, -5.44)],
        [(118.72, 63.30), (86.28, 87.80), (75.45, 81.56), (73.90, 80.45), (72.65, 78.00), (72.69, 75.20), (74.09, 73.30), (94.09, 60.60)],
        [(76.19, 81.20), (67.95, 93.68), (66.44, 93.18), (75.19, 78.00)],
        [(-110.61, -37.20), (-110.34, -37.54), (-70.42, -58.80), (-67.70, -48.80), (-105.61, -28.60)],
        [(-70.42, -58.80), (-55.98, -58.65), (-64.11, -42.00), (-67.70, -48.80)],
        [(-55.98, -58.65), (-4.60, -77.40), (-1.30, -68.00), (-1.21, -67.14), (-5.70, -62.30), (-64.11, -42.00)],
        [(1.70, -78.80), (5.10, -80.30), (38.59, -92.95), (41.66, -84.00), (41.66, -82.40), (8.30, -69.20), (5.06, -69.56)],
    ].map { level($0, water) }

    /// The park's pond (way 629142740), under the model's stone rim.
    static let pond: [Map3DLandmarkTerrace] = [
        [(32.09, -32.30), (37.50, -34.10), (47.40, -34.30), (49.90, -27.60), (53.40, -15.60), (49.50, -13.10), (40.09, -12.00), (33.50, -24.00)],
    ].map { level($0, pondWater) }

    /// The grass bank outside the southern moats, on the ground, over the
    /// strip of the map's own lake the model does not reach.
    static let turf: [Map3DLandmarkTerrace] = [
        [(-112.70, -38.40, 4.70), (-110.34, -37.54, 4.70), (-106.01, -29.30, 4.70), (-107.30, -29.70, 4.70)],
        [(-112.70, -38.40, 4.71), (-71.61, -60.30, 4.81), (-70.42, -58.80, 4.81), (-110.34, -37.54, 4.72)],
        [(-71.61, -60.30, 4.80), (-56.91, -60.30, 4.82), (-55.98, -58.65, 4.83), (-70.42, -58.80, 4.80)],
        [(-56.91, -60.30, 4.83), (-5.20, -79.30, 4.91), (-4.60, -77.40, 4.91), (-55.98, -58.65, 4.83)],
        [(4.60, -81.60, 4.91), (38.30, -94.35, 4.94), (38.59, -92.95, 4.94), (5.10, -80.30, 4.91)],
    ].map { .init($0, open: Set($0.indices), surface: .islet) }

    /// The stone coping between the eastern moat and the streets, as well.
    static let coping: [Map3DLandmarkTerrace] = [
        [(87.55, -5.71, 4.83), (88.19, -6.40, 4.83), (119.64, 60.20, 4.65), (118.75, 60.29, 4.65)],
        [(118.75, 60.29, 4.64), (119.64, 60.20, 4.64), (120.14, 63.70, 4.63), (118.72, 63.30, 4.63)],
        [(118.72, 63.30, 4.69), (120.14, 63.70, 4.68), (86.50, 88.70, 4.66), (86.28, 87.80, 4.66)],
        [(86.28, 87.80, 4.65), (86.50, 88.70, 4.64), (75.50, 82.40, 4.74), (75.45, 81.56, 4.75)],
    ].map { .init($0, open: Set($0.indices), surface: .stone) }

    private static func level(_ ring: [(x: Float, y: Float)], _ height: Float) -> Map3DLandmarkTerrace {
        .init(ring.map { ($0.x, $0.y, height) }, open: Set(ring.indices), surface: .water)
    }
}

extension Map3DNakatsuCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DNakatsuCastleMesh.encoded }
}
