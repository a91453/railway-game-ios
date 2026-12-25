import Map3DMeshData

/// Decision 2129: JR Tokuyama Station (JR 徳山駅) and the city's library at
/// its front, on the Yamaguchi side of the Fukuoka map: the library's 118 m
/// of timber-lined eaves and glass over the north plaza with its white
/// curved canopies, the way over the JR lines, their two platforms, the
/// Sanyo Shinkansen's viaduct with its two 400 m platforms, and the harbour
/// side's curved glass hall. Modelled by the local studio on OpenStreetMap's
/// outlines and tracks (ODbL), the Geospatial Information Authority of
/// Japan's heights, Project PLATEAU's city model of Shunan (its floors'
/// heights) and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.0 --centre`
/// (``encoded``): its feet reach 3 m under its lowest ground.
enum Map3DTokuyamaStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-tokuyama", map: "fukuoka",
        // The middle of the model's footprint: 20.19 m west and 21.145 m
        // north, in the game's metres, of the studio's origin
        // (34.051150, 131.802450).
        latitude: 34.0513374, longitude: 131.8022341,
        // Its 0 at the 4.00 m over the sea the studio measured from: the
        // game's ground is 0.4 m lower than the real one at the origin.
        sink: 4.24,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.cityRoof,
                  Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.playerRoof, Map3DPalette.plaza, Map3DPalette.rail,
                  Map3DPalette.redBrick, Map3DPalette.shopInterior, Map3DPalette.shutterGrey, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.timber,
                  Map3DPalette.trunk],
        // paneSky: upright panes only.
        glass: [5],
        encoded: encoded,
        // The Shinkansen's rails 15.5 m over its lowest ground, on the real
        // tracks: not moved off them, its own platforms kept. The game lays
        // them 3.2 m lower: up to the JR lines' platforms it keeps its
        // heights, so its floors stay on the ground, and the storeys over
        // them are pressed together.
        station: Map3DStationLandmark(railHeight: 18.5, suppressesPlatforms: .all, keepsBelow: 6, maxShift: 0, ownsPlatforms: true),
        // Neighbours a few metres clear of it that the plan's 4 m cells
        // reach (OpenStreetMap ways where they have one).
        keeps: [
            (-42.8, 175.3), (-100.3, 149.3), (-1.8, 109.4), (-69.6, 91.5),  // 311173503, 352907705, 311173007, 352907706
            (-146.3, 127.4), (-145.9, 110.2), (-134.6, 106.9), (-114.6, 70.3), (38.4, 63.4),
            (-115.8, 59.6), (-114.0, 51.9), (-96.4, 43.3), (-93.6, 34.0), (-89.6, 24.0),
            (-76.8, -0.8), (-72.2, -3.6), (-63.5, -10.7),  // 352713342
            (120.8, -33.6), (114.6, -35.2), (29.5, -126.0),  // 1359243272
        ],
        size: (284.16, 388.43, 31.40))
}

extension Map3DTokuyamaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTokuyamaStationMesh.encoded }
}
