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
}

// Every site, one line each (a new one adds its line at the end).
enum Map3DLevelledSites {
    static let sites: [Map3DLevelledSite] = [
        Map3DHKDreamPark.site,
        Map3DWakayamaCastle.site,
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

    /// Decision 1110 (continued): fixes each site's cells (all the 64 m
    /// cells it reaches into, but those of `snapshot`'s track, whose
    /// ground stays the world's) at the middle (median) of the world's
    /// corners there, and keeps footprints and street houses off it.
    /// Called with the airfields', before anything is laid on the ground.
    mutating func fixLevelledSites(frame: RealWorldFrame, under snapshot: RailwaySnapshot) {
        let world = world, file = fileGround, cell = Double(Land.cellLength)
        let held = shared.samples(of: snapshot).cells
        var levels: [Map3DFixedLevels.Level] = []
        for site in Map3DLevelledSites.sites {
            guard let box = worldBox(of: site, frame: frame) else { continue }
            let columns = Int((box.minX / cell).rounded(.down))...Int((box.maxX / cell).rounded(.down))
            let rows = Int((box.minY / cell).rounded(.down))...Int((box.maxY / cell).rounded(.down))
            var cells = Set<Map3DScene.ChunkKey>()
            var corners: [Float] = []
            for row in rows {
                for column in columns {
                    let key = Map3DScene.ChunkKey(column: column, row: row)
                    guard !held.contains(key) else { continue }
                    cells.insert(key)
                    corners.append(Self.steadyCorner(row: row, column: column, world: world, file: file))
                }
            }
            guard !cells.isEmpty else { continue }
            corners.sort()
            levels.append(.flat(.ground, cells: cells, height: corners[corners.count / 2]))
            let low = point(x: box.minX, y: box.minY, height: 0), high = point(x: box.maxX, y: box.maxY, height: 0)
            state.landmarks.landmarkPlots.append(PlacedSquare(minX: min(low.x, high.x), minZ: min(low.z, high.z),
                                                              maxX: max(low.x, high.x), maxZ: max(low.z, high.z)))
        }
        fix(levels)
        fixSurveyedGrounds(frame: frame, held: held)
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

extension Map3DBaseMap {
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
