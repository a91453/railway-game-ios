import Foundation
import GameCore

// Decision 1110 (continued): a place a group of landmarks makes level, a
// fenced park on reclaimed land. The world's ground there is the surface
// model on 64 m corners (decision 124), which counts the real park's
// rockwork and trees as ground: under Hong Kong's fairy-tale park it rose
// from 8.7 m at its south-west corner to 14 m south-west of the castle, so
// a lawn 500 m across (one landmark, one foot) was buried at one end or
// floated at the other.
// Each site's 64 m cells are one fixed level (decision 1054, as an
// airfield's, decision 1056) at the middle of the world's corners there;
// the real map's service roads inside it (the park's own back lanes,
// which its models draw as paths) are left out, and no footprint or
// street house is drawn on it.
//
// Every site of the map is fixed whatever the region built, as the
// airfields are, so regions built apart agree on its corners.

/// Decision 1110 (continued): a rectangle of the map whose ground is one
/// level, metres west, east, south and north of a middle.
struct Map3DLevelledSite: Sendable {
    let id: String
    let latitude: Double
    let longitude: Double
    let west: Float, east: Float, south: Float, north: Float
    /// The landmarks that are the site's own ground (its lawns and paths,
    /// laid on the level): the one place a landmark may carry a ground
    /// plate (`Map3DLandmarkGroundPlateTests`), since the map's ground
    /// under them is the site's level, not a slope they would bury or
    /// float over.
    var grounds: [String] = []
    /// Decision 2022: the site's level over the map's datum, metres, where
    /// it is surveyed; its cells are then this high even where the world's
    /// coarse water has one of them as water (a pond's 64 m cell, at the
    /// lowest of its shore's corners), and the base map draws the pond on
    /// that level. `nil` for the middle of the world's corners there.
    var height: Float?
    /// Decision 2022: for an island that is a landmark's own model, the
    /// line round it in the water, metres east and north of the middle: the
    /// base map's lake runs on under it (``Map3DBaseMap/runningLakes(under:)``),
    /// so no strip of ground shows between the model's shore and the
    /// tiles' coarser one.
    var island: [(east: Float, north: Float)] = []
}

// Every site, one line each (a new one adds its line at the end).
enum Map3DLevelledSites {
    static let sites: [Map3DLevelledSite] = [
        Map3DHKDreamPark.site,
        Map3DByodoinPhoenixHall.site,
        Map3DWakayamaCastle.site,
        Map3DSuizenjiShrine.site,
        Map3DDragonTigerPagodas.site,
        Map3DLaluIsland.site,
        Map3DNMNSRainforestConservatory.site,
    ]
}

extension Map3DScene.Builder {
    /// Decision 1110 (continued): the world rectangle of `site` on this
    /// map, world units (minX, minY, maxX, maxY); `nil` when its middle is
    /// off the map.
    func worldBox(of site: Map3DLevelledSite, frame: RealWorldFrame) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        let middle = frame.worldPosition(latitude: site.latitude, longitude: site.longitude)
        let bounds = world.bounds
        guard middle.x >= 0, middle.y >= 0, middle.x < Double(bounds.width), middle.y < Double(bounds.height) else { return nil }
        let metre = Self.metre
        // The world's y runs south (``RealWorldFrame/worldPosition(east:south:)``).
        return (middle.x + Double(site.west) * metre, middle.y - Double(site.north) * metre,
                middle.x + Double(site.east) * metre, middle.y - Double(site.south) * metre)
    }

    /// The 64 m cells `box` (world units) reaches into.
    private static func cells(in box: (minX: Double, minY: Double, maxX: Double, maxY: Double)) -> [Map3DScene.ChunkKey] {
        let cell = Double(Land.cellLength)
        let columns = Int((box.minX / cell).rounded(.down))...Int((box.maxX / cell).rounded(.down))
        let rows = Int((box.minY / cell).rounded(.down))...Int((box.maxY / cell).rounded(.down))
        return rows.flatMap { row in columns.map { Map3DScene.ChunkKey(column: $0, row: row) } }
    }

    /// Decision 2022: the cells of a site with a surveyed ``Map3DLevelledSite/height``
    /// are land whatever the world's water says, as a runway's are
    /// (``keepRunwaysDry(_:frame:under:)``): called after that and before
    /// ``levelGround(under:)``, of every scene and block alike. Decision
    /// 2155: so are the cells a surveyed ground lists (``Map3DSurveyedGround/land``).
    mutating func keepLevelledSitesDry(frame: RealWorldFrame, under snapshot: RailwaySnapshot) {
        let boxes = Map3DLevelledSites.sites.filter { $0.height != nil }.compactMap { worldBox(of: $0, frame: frame) }
        let cells = Set(boxes.flatMap(Self.cells) + Map3DSurveyedGrounds.grounds.flatMap { surveyedLand(of: $0, frame: frame) })
        guard !cells.isEmpty else { return }
        state.water.dry.formUnion(cells.subtracting(shared.samples(of: snapshot).cells))
    }

    /// Decision 1110 (continued): fixes each site's cells (all the 64 m
    /// cells it reaches into, but those of `snapshot`'s track, whose
    /// ground stays the world's) at its ``Map3DLevelledSite/height``, or at
    /// the middle (median) of the world's corners there, and keeps
    /// footprints and street houses off it.
    /// Called with the airfields', before anything is laid on the ground.
    mutating func fixLevelledSites(frame: RealWorldFrame, under snapshot: RailwaySnapshot) {
        let world = world, file = fileGround
        let samples = shared.samples(of: snapshot), held = samples.cells
        var levels: [Map3DFixedLevels.Level] = []
        for site in Map3DLevelledSites.sites {
            guard let box = worldBox(of: site, frame: frame) else { continue }
            let cells = Self.cells(in: box).filter { !held.contains($0) }
            guard !cells.isEmpty else { continue }
            let corners = cells.map { Self.steadyCorner(row: $0.row, column: $0.column, world: world, file: file) }.sorted()
            levels.append(.flat(.ground, cells: Set(cells), height: site.height ?? corners[corners.count / 2]))
            let low = point(x: box.minX, y: box.minY, height: 0), high = point(x: box.maxX, y: box.maxY, height: 0)
            state.landmarks.landmarkPlots.append(PlacedSquare(minX: min(low.x, high.x), minZ: min(low.z, high.z),
                                                              maxX: max(low.x, high.x), maxZ: max(low.z, high.z)))
        }
        fix(levels)
        fixSurveyedGrounds(frame: frame, held: held, open: samples.openCells)
    }

    /// Decision 1110 (continued): the sites' rectangles in the scene
    /// (minimum and maximum x and z, metres).
    func levelledSiteSquares(frame: RealWorldFrame) -> [PlacedSquare] {
        Map3DLevelledSites.sites.compactMap { site in
            guard let box = worldBox(of: site, frame: frame) else { return nil }
            let low = point(x: box.minX, y: box.minY, height: 0), high = point(x: box.maxX, y: box.maxY, height: 0)
            return PlacedSquare(minX: min(low.x, high.x), minZ: min(low.z, high.z), maxX: max(low.x, high.x), maxZ: max(low.z, high.z))
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 2022: the sites' islands in the scene.
    func levelledSiteIslands(frame: RealWorldFrame) -> [[Map3DBaseMap.Point]] {
        Map3DLevelledSites.sites.filter { !$0.island.isEmpty && worldBox(of: $0, frame: frame) != nil }.map { site in
            let at = frame.worldPosition(latitude: site.latitude, longitude: site.longitude)
            let middle = point(x: at.x, y: at.y, height: 0)
            return site.island.map { Map3DBaseMap.Point(x: Double(middle.x + $0.east), z: Double(middle.z - $0.north)) }
        }
    }
}

extension Map3DBaseMap {
    /// Decision 2022: the map with its lakes running on under `islands`: a
    /// lake's outline without its corners inside one (the island's own
    /// shore) and without its holes there.
    func runningLakes(under islands: [[Point]]) -> Map3DBaseMap {
        guard !islands.isEmpty else { return self }
        func onIsland(_ p: Point) -> Bool {
            islands.contains { Map3DOceanParkRides.contains($0.map { (x: $0.x, y: $0.z) }, x: p.x, y: p.z) }
        }
        var map = self
        for index in map.areas.indices where map.areas[index].isLake {
            let area = map.areas[index]
            guard let outer = area.rings.first, area.rings.contains(where: { $0.contains(where: onIsland) }) else { continue }
            let shore = outer.filter { !onIsland($0) }
            guard shore.count >= 3 else { continue }
            map.areas[index] = Area(cover: area.cover, rings: [shore] + area.rings.dropFirst().filter { !$0.allSatisfy(onIsland) },
                                    bounds: area.bounds, isLake: true)
        }
        return map
    }

    /// Decision 1110 (continued): the map without the service roads
    /// (a park's back lanes) wholly inside one of `squares`.
    func leavingOutServiceRoads(within squares: [Map3DScene.Builder.PlacedSquare]) -> Map3DBaseMap {
        guard !squares.isEmpty else { return self }
        var map = self
        map.roads.removeAll { road in
            road.kind == .service && road.bridgeLevel == 0 && squares.contains { square in
                road.points.allSatisfy { p in
                    Float(p.x) >= square.minX && Float(p.x) <= square.maxX && Float(p.z) >= square.minZ && Float(p.z) <= square.maxZ
                }
            }
        }
        return map
    }
}
