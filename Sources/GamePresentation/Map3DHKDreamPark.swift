import Foundation
import Map3DMeshData

/// Decision 1110 (continued): the fairy-tale park on Lantau's north-east
/// shore, the local studio's models (the private assets repository's
/// `game-art-previews/docs/art/`: `hk-dream-castle-2026-11/revision-2`,
/// `hk-park-main-street-2026-11`, `hk-park-rides-2026-11`,
/// `hk-park-zones-north-2026-11`, `hk-park-zones-south-2026-11`), stood
/// whole as `hk-park-layout-2026-11/revision-1/layout.json` lays them out
/// round its origin (22.31263, 114.04108) and written here by
/// `tools/landmarks/hk_dream_park.py` (``encoded`` in the `…Mesh.swift`
/// files). The rides' platforms and arms turn
/// (``Map3DTurningPart``); the park's ground is one level
/// (``Map3DLevelledSite``). Each registration carries its own two models
/// of its file's ``encoded`` (``models(_:_:)``).
enum Map3DHKDreamPark {
    /// The near and far models of landmark `id` among `encoded`.
    static func models(_ encoded: [String: String], _ id: String) -> [String: String] {
        encoded.filter { $0.key == id || $0.key == id + "-far" }
    }

    /// The park's ground, level from fence to fence and a cell round it:
    /// the surface model under it counts the park's own rockwork and trees
    /// as ground (17 m at the drop tower against 9 m at the gate), which
    /// the models stand on in their own right.
    static let site = Map3DLevelledSite(id: "hk-dream-park", latitude: 22.31263, longitude: 114.04108,
                                        west: -310, east: 380, south: -345, north: 230,
                                        grounds: ["hk-park-paths-trees-west", "hk-park-paths-trees-east"])

    /// The castle on its island in the moat; palette stone, granite, leaf, trunk, leafDark, pink, yellow, roofRed, dark, stoneLavender, blue, gold, wallWhite.
    static let castle = Map3DLandmarkRegistration(
        id: "hk-dream-castle", map: "hongkong", latitude: 22.31263, longitude: 114.04108,
        palette: [Map3DPalette.stone, Map3DPalette.granite, Map3DPalette.crown, Map3DPalette.trunk, Map3DPalette.signs[3], Map3DPalette.signs[0], Map3DPalette.platformEdge, Map3DPalette.lantern, Map3DPalette.dark, Map3DPalette.tunnelWall, Map3DPalette.canopy, Map3DPalette.gold, Map3DPalette.tileWhite],
        floodlit: [12], glowing: [11],
        encoded: models(Map3DHKDreamParkCastle.encoded, "hk-dream-castle"),
        size: (81.16, 93.39, 47.9))
    /// The moat, its stone banks and the plaza before the castle; palette water, stone, leaf, leafDark, trunk, plaza, wallWhite, yellow, blue, stoneLavender.
    static let castleGrounds = Map3DLandmarkRegistration(
        id: "hk-park-castle-grounds", map: "hongkong", latitude: 22.3126434, longitude: 114.0413885,
        // Its lawns and paths a hand's breadth over the drawn ground.
        sink: -0.05,
        palette: [Map3DPalette.water, Map3DPalette.stone, Map3DPalette.crown, Map3DPalette.signs[3], Map3DPalette.trunk, Map3DPalette.plaza, Map3DPalette.tileWhite, Map3DPalette.platformEdge, Map3DPalette.canopy, Map3DPalette.tunnelWall],
        floodlit: [6, 9], glowing: [7],
        encoded: models(Map3DHKDreamParkCastle.encoded, "hk-park-castle-grounds"),
        size: (189.99, 133.32, 15.6))
    /// The paths, lawns and trees of the park's west half; palette plaza, lawn, trunk, leafDark, leaf.
    static let pathsTreesWest = Map3DLandmarkRegistration(
        id: "hk-park-paths-trees-west", map: "hongkong", latitude: 22.3119618, longitude: 114.0405398,
        // Its lawns and paths a hand's breadth over the drawn ground.
        sink: -0.05,
        palette: [Map3DPalette.plaza, Map3DPalette.park, Map3DPalette.trunk, Map3DPalette.signs[3], Map3DPalette.crown],
        encoded: models(Map3DHKDreamParkCastle.encoded, "hk-park-paths-trees-west"),
        size: (500.74, 524, 11.5))
    /// The paths, lawns and trees of the park's east half; palette plaza, lawn, trunk, leafDark, leaf.
    static let pathsTreesEast = Map3DLandmarkRegistration(
        id: "hk-park-paths-trees-east", map: "hongkong", latitude: 22.3121153, longitude: 114.0429136,
        // Its lawns and paths a hand's breadth over the drawn ground.
        sink: -0.05,
        palette: [Map3DPalette.plaza, Map3DPalette.park, Map3DPalette.trunk, Map3DPalette.signs[3], Map3DPalette.crown],
        encoded: models(Map3DHKDreamParkCastle.encoded, "hk-park-paths-trees-east"),
        size: (366.65, 562, 11.5))
    /// The north row of the entrance street's six shops; palette slate, wallWhite, dark, brick, yellow, cream, roofRed, awning, trimBlue, roofTeal.
    static let mainStreetNorth = Map3DLandmarkRegistration(
        id: "hk-park-main-street-north", map: "hongkong", latitude: 22.3130194, longitude: 114.0434499,
        palette: [Map3DPalette.roofSlate, Map3DPalette.tileWhite, Map3DPalette.dark, Map3DPalette.redBrick, Map3DPalette.platformEdge, Map3DPalette.wallCream, Map3DPalette.lantern, Map3DPalette.awningCream, Map3DPalette.trimBlue, Map3DPalette.templeTeal],
        glass: [2], floodlit: [4, 7],
        encoded: models(Map3DHKDreamParkStreet.encoded, "hk-park-main-street-north"),
        size: (239.27, 55.93, 18))
    /// The south row of the entrance street's six shops; palette slate, brick, dark, cream, trimBlue, awning, roofRed, roofTeal, yellow, wallWhite.
    static let mainStreetSouth = Map3DLandmarkRegistration(
        id: "hk-park-main-street-south", map: "hongkong", latitude: 22.3127774, longitude: 114.0434946,
        palette: [Map3DPalette.roofSlate, Map3DPalette.redBrick, Map3DPalette.dark, Map3DPalette.wallCream, Map3DPalette.trimBlue, Map3DPalette.awningCream, Map3DPalette.lantern, Map3DPalette.templeTeal, Map3DPalette.platformEdge, Map3DPalette.tileWhite],
        glass: [2], floodlit: [5, 8],
        encoded: models(Map3DHKDreamParkStreet.encoded, "hk-park-main-street-south"),
        size: (239.27, 55.93, 18))
    /// The station house over the gate; palette stone, cream, dark, brick, slate, gold.
    static let entranceStation = Map3DLandmarkRegistration(
        id: "hk-park-entrance-station", map: "hongkong", latitude: 22.3130988, longitude: 114.0447653,
        palette: [Map3DPalette.stone, Map3DPalette.wallCream, Map3DPalette.dark, Map3DPalette.redBrick, Map3DPalette.roofSlate, Map3DPalette.gold],
        glass: [2], floodlit: [1], glowing: [5],
        encoded: models(Map3DHKDreamParkStreet.encoded, "hk-park-entrance-station"),
        size: (23.01, 46.03, 22))
    /// The carousel's base (its platform turns); palette stone.
    static let carousel = Map3DLandmarkRegistration(
        id: "hk-park-carousel", map: "hongkong", latitude: 22.3124494, longitude: 114.0403712,
        palette: [Map3DPalette.stone],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-carousel"),
        size: (18, 18, 0.8),
        turning: [
            Map3DTurningPart(name: "hk-park-carousel-turntable", palette: [Map3DPalette.stone, Map3DPalette.awningCream, Map3DPalette.gold, Map3DPalette.lantern, Map3DPalette.tileWhite],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (0, 0, 0.84),
                             secondsPerTurn: 18),
        ])
    /// The teacups' floor (the turntable and three cups turn); palette stone.
    static let teacups = Map3DLandmarkRegistration(
        id: "hk-park-teacups", map: "hongkong", latitude: 22.3132891, longitude: 114.0400701,
        palette: [Map3DPalette.stone],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-teacups"),
        size: (24.01, 24.01, 0.68),
        turning: [
            Map3DTurningPart(name: "hk-park-teacups-turntable", palette: [Map3DPalette.stone, Map3DPalette.awningCream],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (0, 0, 0.36),
                             secondsPerTurn: 14),
            Map3DTurningPart(name: "hk-park-teacups-sub1", palette: [Map3DPalette.stone, Map3DPalette.signs[0], Map3DPalette.awningCream, Map3DPalette.gold, Map3DPalette.platformEdge, Map3DPalette.templeTeal, Map3DPalette.canopy],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (-3.82, 3.82, 0.7),
                             secondsPerTurn: -6, carrier: 0),
            Map3DTurningPart(name: "hk-park-teacups-sub2", palette: [Map3DPalette.stone, Map3DPalette.templeTeal, Map3DPalette.awningCream, Map3DPalette.gold, Map3DPalette.canopy, Map3DPalette.signs[0], Map3DPalette.platformEdge],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (-1.4, -5.22, 0.7),
                             secondsPerTurn: -6, carrier: 0),
            Map3DTurningPart(name: "hk-park-teacups-sub3", palette: [Map3DPalette.stone, Map3DPalette.signs[0], Map3DPalette.awningCream, Map3DPalette.gold, Map3DPalette.platformEdge, Map3DPalette.templeTeal, Map3DPalette.canopy],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (5.22, 1.4, 0.7),
                             secondsPerTurn: -6, carrier: 0),
        ])
    /// The arm ride's tower (its arms turn); palette stone, wallWhite, gold, roofRed.
    static let armSpinner = Map3DLandmarkRegistration(
        id: "hk-park-arm-spinner", map: "hongkong", latitude: 22.3123263, longitude: 114.0401408,
        palette: [Map3DPalette.stone, Map3DPalette.tileWhite, Map3DPalette.gold, Map3DPalette.lantern],
        glowing: [2],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-arm-spinner"),
        size: (15.94, 15.94, 9),
        turning: [
            Map3DTurningPart(name: "hk-park-arm-spinner-arms", palette: [Map3DPalette.gold, Map3DPalette.signs[0], Map3DPalette.awningCream, Map3DPalette.platformEdge],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (0, 0, 2.04),
                             secondsPerTurn: 9),
        ])
    /// The rocket ride's tower (its arms turn); palette stone, silver, blue.
    static let rocketSpinner = Map3DLandmarkRegistration(
        id: "hk-park-rocket-spinner", map: "hongkong", latitude: 22.3135961, longitude: 114.0417888,
        palette: [Map3DPalette.stone, Map3DPalette.mtrRoofSilver, Map3DPalette.canopy],
        glowing: [2],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-rocket-spinner"),
        size: (17.99, 17.99, 14),
        turning: [
            Map3DTurningPart(name: "hk-park-rocket-spinner-arms", palette: [Map3DPalette.mtrRoofSilver, Map3DPalette.canopy, Map3DPalette.tileWhite],
                             encoded: Map3DHKDreamParkTurning.encoded, pivot: (0, 0, 2.24),
                             secondsPerTurn: 8),
        ])
    /// The drop tower; palette stone, leafDark, steel, roofRed, awning, yellow.
    static let dropTower = Map3DLandmarkRegistration(
        id: "hk-park-drop-tower", map: "hongkong", latitude: 22.3101921, longitude: 114.0398274,
        palette: [Map3DPalette.stone, Map3DPalette.signs[3], Map3DPalette.steel, Map3DPalette.lantern, Map3DPalette.awningCream, Map3DPalette.platformEdge],
        floodlit: [4], glowing: [5],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-drop-tower"),
        size: (7.88, 9.1, 25))
    /// The small coaster's U-shaped track; palette orange, stone, wallWhite, blue, dark.
    static let uCoaster = Map3DLandmarkRegistration(
        id: "hk-park-u-coaster", map: "hongkong", latitude: 22.3104178, longitude: 114.0392254,
        palette: [Map3DPalette.e500Orange, Map3DPalette.stone, Map3DPalette.tileWhite, Map3DPalette.canopy, Map3DPalette.dark],
        floodlit: [0],
        encoded: models(Map3DHKDreamParkRides.encoded, "hk-park-u-coaster"),
        size: (59.29, 23.06, 25))
    /// The show hall; palette wallWhite, dark, pink, gold, yellow, roofTeal, trimBlue, cream.
    static let showHall = Map3DLandmarkRegistration(
        id: "hk-park-show-hall", map: "hongkong", latitude: 22.3136732, longitude: 114.0389221,
        palette: [Map3DPalette.tileWhite, Map3DPalette.dark, Map3DPalette.signs[0], Map3DPalette.gold, Map3DPalette.platformEdge, Map3DPalette.templeTeal, Map3DPalette.trimBlue, Map3DPalette.wallCream],
        glass: [1], glowing: [3],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-show-hall"),
        size: (66.17, 47.64, 18))
    /// The snowy village and its mountain; palette stone, snow, cream, timber, wallWhite, slate, roofTeal, roofRed.
    static let snowVillage = Map3DLandmarkRegistration(
        id: "hk-park-snow-village", map: "hongkong", latitude: 22.3127203, longitude: 114.0387496,
        palette: [Map3DPalette.stone, Map3DPalette.ground, Map3DPalette.wallCream, Map3DPalette.timber, Map3DPalette.tileWhite, Map3DPalette.roofSlate, Map3DPalette.templeTeal, Map3DPalette.lantern],
        floodlit: [2, 4],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-snow-village"),
        size: (80.64, 119.68, 40))
    /// The space dome; palette blue, wallWhite, silver, dark.
    static let spaceDome = Map3DLandmarkRegistration(
        id: "hk-park-space-dome", map: "hongkong", latitude: 22.3140361, longitude: 114.0411608,
        palette: [Map3DPalette.canopy, Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.dark],
        glass: [3], floodlit: [2],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-space-dome"),
        size: (59.77, 63.23, 26))
    /// The hall of the future; palette steel, silver, dark, blue, wallWhite.
    static let futureHall = Map3DLandmarkRegistration(
        id: "hk-park-future-hall", map: "hongkong", latitude: 22.3143998, longitude: 114.0421578,
        palette: [Map3DPalette.steel, Map3DPalette.mtrRoofSilver, Map3DPalette.dark, Map3DPalette.canopy, Map3DPalette.tileWhite],
        glass: [2], floodlit: [1],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-future-hall"),
        size: (60, 40, 25))
    /// The manor; palette stone, cream, dark, stonePurple, slate, gold, trimBlue, wallWhite.
    static let manor = Map3DLandmarkRegistration(
        id: "hk-park-manor", map: "hongkong", latitude: 22.3097226, longitude: 114.0410023,
        palette: [Map3DPalette.stone, Map3DPalette.wallCream, Map3DPalette.dark, Map3DPalette.stonePink, Map3DPalette.roofSlate, Map3DPalette.gold, Map3DPalette.trimBlue, Map3DPalette.tileWhite],
        glass: [2], floodlit: [7], glowing: [5],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-manor"),
        size: (45, 30, 28))
    /// The red-rock mountain and its mine train; palette stone, rust, ochre, dark, timber, timberDark, slate, leafDark.
    static let rockMountain = Map3DLandmarkRegistration(
        id: "hk-park-rock-mountain", map: "hongkong", latitude: 22.3102261, longitude: 114.0424417,
        palette: [Map3DPalette.stone, Map3DPalette.heritageBrick, Map3DPalette.gold, Map3DPalette.dark, Map3DPalette.timber, Map3DPalette.timberSiding, Map3DPalette.roofSlate, Map3DPalette.signs[3]],
        floodlit: [2],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-rock-mountain"),
        size: (81.14, 71.22, 30))
    /// The tree house on its island; palette stone, ochre, trunk, leaf, leafDark, timber, timberDark.
    static let treeIsland = Map3DLandmarkRegistration(
        id: "hk-park-tree-island", map: "hongkong", latitude: 22.3112575, longitude: 114.0417306,
        palette: [Map3DPalette.stone, Map3DPalette.gold, Map3DPalette.trunk, Map3DPalette.crown, Map3DPalette.signs[3], Map3DPalette.timber, Map3DPalette.timberSiding],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-tree-island"),
        size: (30, 40, 25))
    /// The round theatre; palette stone, cream, timberDark, ochre, dark.
    static let roundTheatre = Map3DLandmarkRegistration(
        id: "hk-park-round-theatre", map: "hongkong", latitude: 22.3117812, longitude: 114.043206,
        palette: [Map3DPalette.stone, Map3DPalette.wallCream, Map3DPalette.timberSiding, Map3DPalette.gold, Map3DPalette.dark],
        glass: [4], floodlit: [1],
        encoded: models(Map3DHKDreamParkZones.encoded, "hk-park-round-theatre"),
        size: (49.7, 49.58, 22))
}

/// Decision 1110 (continued): models of the fairy-tale park (``Map3DHKDreamPark``).
enum Map3DHKDreamParkCastle {}

/// Decision 1110 (continued): models of the fairy-tale park (``Map3DHKDreamPark``).
enum Map3DHKDreamParkStreet {}

/// Decision 1110 (continued): models of the fairy-tale park (``Map3DHKDreamPark``).
enum Map3DHKDreamParkRides {}

/// Decision 1110 (continued): models of the fairy-tale park (``Map3DHKDreamPark``).
enum Map3DHKDreamParkZones {}

/// Decision 1110 (continued): models of the fairy-tale park (``Map3DHKDreamPark``).
enum Map3DHKDreamParkTurning {}

extension Map3DHKDreamParkCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKDreamParkCastleMesh.encoded }
}

extension Map3DHKDreamParkRides {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKDreamParkRidesMesh.encoded }
}

extension Map3DHKDreamParkStreet {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKDreamParkStreetMesh.encoded }
}

extension Map3DHKDreamParkTurning {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKDreamParkTurningMesh.encoded }
}

extension Map3DHKDreamParkZones {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKDreamParkZonesMesh.encoded }
}
