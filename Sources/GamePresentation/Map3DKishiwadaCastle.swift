import Map3DMeshData

/// Decision 2075: Kishiwada Castle in Osaka, beside the Nankai Main Line:
/// the keep of three storeys (rebuilt in 1954) and the small keep, the stone
/// garden of eight formations before them, the galleries, the corner turret
/// and the gate on the west, on their stone walls in the moat, from the
/// studio's model (outlines © OpenStreetMap contributors, ODbL 1.0; heights
/// from the Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 11.00 --centre`. The
/// studio measured from the middle of the keep's outline (34.4587898,
/// 135.3707662); it is registered at the middle of its whole footprint,
/// 22.25 m west and 12.25 m north of that. The map's ground is all but level
/// there, with no mound and no hollow for the moat: the castle stands with
/// its gate's sill on the land before it, and the moat is cut down to its own
/// water (decision 2041's pond).
enum Map3DKishiwadaCastle {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kishiwada-castle", map: OverseasMap.kansai.packFolder,
        latitude: 34.4589005, longitude: 135.3705223,
        // The studio's 0 is 4.95 m over the ground at this middle: the
        // gate's sill, 5.8 m under it, is then 0.15 m over the land bridge
        // that comes up to it.
        sink: 6.05,
        // white, tile, ridge, wood, stone, grey, concrete, sand, gravel,
        // turf, water, gold and its upright windows' glass.
        palette: [Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.arcade, Map3DPalette.limestoneWarm,
                  Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.terrazzo, Map3DPalette.plaza, Map3DPalette.embankment,
                  Map3DPalette.water, Map3DPalette.slatGold, Map3DPalette.signBracket],
        glass: [12], floodlit: [0, 11],
        encoded: encoded,
        size: (129.50, 125.50, 36.39),
        terraces: moat)

    /// The moat's water over the model's foot: just over the strip of it
    /// that the model has along its own walls (1.85), so that the whole moat
    /// shines alike, and under the grass foot of the walls (2.55).
    static let water: Float = 2

    /// The moat (the map's own lake, way 242226323) out to its far bank, and
    /// the ground inside it under the castle, in convex pieces; the land
    /// bridge to the gate, from the north-west, is left as it is.
    static let moat: [Map3DLandmarkTerrace] = [
        .init(level([(56.1, -82.5), (-32.3, 38.2), (-50.1, 54.5), (-69.2, 33.0), (51.2, -80.6)]), surface: .water),
        .init(level([(93.3, 23.2), (16.0, 80.4), (-14.4, 91.2), (-42.7, 63.3), (-24.0, 46.5), (96.7, 8.5), (96.7, 17.3)]), surface: .water),
        .init(level([(-13.4, -62.0), (-72.1, 34.9), (-95.1, 13.4), (-49.1, -42.4), (-40.8, -50.7), (-15.3, -65.4)]), surface: .water),
        .init(level([(-72.1, 34.9), (-13.4, -62.0), (-0.2, -69.3), (48.3, -86.9), (51.2, -80.6), (-69.2, 33.0)]), surface: .water),
        // Its side under the gate's sill has no parapet.
        .init(level([(56.1, -82.5), (96.7, 8.5), (-24.0, 46.5), (-32.3, 38.2)]), open: [2], surface: .water),
    ]

    private static func level(_ ring: [(x: Float, y: Float)]) -> [(x: Float, y: Float, z: Float)] { ring.map { ($0.x, $0.y, water) } }
}

extension Map3DKishiwadaCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DKishiwadaCastleMesh.encoded }
}
