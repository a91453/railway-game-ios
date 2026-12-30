import GameCore

// Decision 2428: a real-world map's parks are the base map's own green
// ground, its trees and its real buildings, and nothing of the game's: no
// scene of the park kit's (decision 331 laid one of four at a spot picked in
// each, a square slab on the grass), and no house, corner building or tower
// of the game's city. The park kit stays for the parks a player builds
// (``placedParkModels``) and the schools' yards (``CityKitLayout``).

extension Map3DScene.Builder {
    /// Decision 2428: whether `box`, a building of the game's own city,
    /// reaches a park of the base map's: a corner or its middle in one, or
    /// a park's edge through it. A park over more than half of a 64 m cell
    /// keeps the whole cell clear (``TakenGround/whole``); this is for the
    /// rest: a small park, and a big one's edges. Not a nature reserve or a
    /// national park, which has villages in it.
    func reachesPark(_ box: StreetHouse) -> Bool {
        let corners = box.corners
        return reachesPark(corners + [box.middle], cells: { cells(under: corners) }) { box.distance(from: $0, to: $1) }
    }

    /// The same of a corner building.
    func reachesPark(_ flatiron: Map3DFlatironBuildings.Placement) -> Bool {
        let corners = flatiron.triangleCorners
        return reachesPark(corners + [flatiron.centre], cells: { cells(under: corners) }) { flatiron.distance(from: $0, to: $1) }
    }

    /// The same of a building `side` metres square round `middle`.
    func reachesPark(squareRound middle: Map3DPoint, side: Float) -> Bool {
        reachesPark(StreetHouse(middle: middle, front: Map3DPoint(0, 0, 1), along: Map3DPoint(1, 0, 0), width: side, depth: side))
    }

    private func reachesPark(_ points: [Map3DPoint], cells: () -> Set<Map3DScene.ChunkKey>,
                             distance: (Map3DPoint, Map3DPoint) -> Float) -> Bool {
        let parks = state.baseMap.parkCells
        guard !parks.isEmpty else { return false }
        if points.contains(where: { isInside($0, parks) }) { return true }
        for cell in cells() {
            for ring in (parks[cell] ?? []).joined() where ring.count >= 3 {
                var last = ring[ring.count - 1]
                for point in ring {
                    if distance(Map3DPoint(Float(last.x), 0, Float(last.z)), Map3DPoint(Float(point.x), 0, Float(point.z))) <= 0 { return true }
                    last = point
                }
            }
        }
        return false
    }

    /// Decision 1171: the most the drawn ground may fall under a kit
    /// layout (``cityKitLotHolds(base:lot:)``): none is built on a terrace
    /// wall taller than a person.
    static let parkFall: Float = 2
    /// The least fall a layout takes a wall for: under it the paving's own
    /// lift covers it.
    static let parkWallLeast: Float = 0.05

    /// The highest and lowest drawn ground under `footprint` (a rectangle's
    /// corners in turn), read every 2 m or nearer.
    mutating func parkGround(_ footprint: [Map3DPoint]) -> (high: Float, low: Float) {
        let along = footprint[3] - footprint[0], across = footprint[1] - footprint[0]
        let columns = max(1, Int((along.length / 2).rounded(.up))), rows = max(1, Int((across.length / 2).rounded(.up)))
        var high = -Float.infinity, low = Float.infinity
        for column in 0...columns {
            for row in 0...rows {
                let point = footprint[0] + along * (Float(column) / Float(columns)) + across * (Float(row) / Float(rows))
                let height = drawnGround(x: point.x, z: point.z)
                high = max(high, height)
                low = min(low, height)
            }
        }
        return (high, low)
    }

    /// A wall round `footprint` from `top` down to `bottom`, facing out,
    /// in the kerb's concrete: what holds a layout's paving level on ground
    /// that falls under it.
    static func addParkWall(to mesh: inout Map3DMesh, round footprint: [Map3DPoint], top: Float, bottom: Float) {
        let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
        for index in footprint.indices {
            let a = footprint[index], b = footprint[(index + 1) % footprint.count]
            guard var normal = (b - a).cross(.up).normalized else { continue }
            let outward = (a + b) * 0.5 - middle
            var corners = [Map3DPoint(a.x, bottom, a.z), Map3DPoint(b.x, bottom, b.z), Map3DPoint(b.x, top, b.z), Map3DPoint(a.x, top, a.z)]
            if normal.dot(Map3DPoint(outward.x, 0, outward.z)) < 0 { normal = normal * -1 }
            // Counter-clockwise seen from outside.
            if (corners[1] - corners[0]).cross(corners[2] - corners[0]).dot(normal) < 0 { corners.reverse() }
            let vertices = corners.map { Map3DVertex($0, normal: normal, color: Map3DPalette.concrete) }
            mesh.appendTriangle([vertices[0], vertices[1], vertices[2]])
            mesh.appendTriangle([vertices[0], vertices[2], vertices[3]])
        }
    }
}
