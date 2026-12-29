import Foundation
import GameCore

// ARCHITECTURE decision 322 stood a row of made-up shops on the plaza
// beside each station's building. Decision 2388 took them down: a station's
// commerce shows on the real buildings round it instead
// (``Map3DScene/Builder/planStationQuarters(_:)``). What other layers use of
// it stays here: the shop colours, and whether a piece of ground is clear.

extension Map3DPalette {
    /// Decision 322: the shops' main colours, the signs' four and three
    /// more of the game's.
    static let shopColours: [UInt32] = signs + [shopAwnings[0], counters[1], Map3DColor.rgb(0x9A3E52)]
    /// The awnings' second stripe (`main.js` `addAwning`, `0xf1ebe0`).
    static let awningCream = Map3DColor.rgb(0xF1EBE0)
}

extension Map3DScene.Builder {
    /// Decision 2388: lays nothing. ``addShopStreets()`` still asks for each
    /// station's street here: its file is one the Android app's is checked
    /// against, so the call stays and the shops do not.
    mutating func addShopStreet(_ station: Map3DStationKit.Station, centre: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float,
                                cells: Set<Map3DScene.ChunkKey>) {}

    /// The 64 m cell scene point `p` lies on.
    func chunk(of p: Map3DPoint) -> Map3DScene.ChunkKey {
        let cell = Double(Land.cellLength)
        return Map3DScene.ChunkKey(column: Int(((originX + Double(p.x) * Self.metre) / cell).rounded(.down)),
                                   row: Int(((originY + Double(p.z) * Self.metre) / cell).rounded(.down)))
    }

    /// Whether no track or platform comes within 4 m of `footprint`, nor
    /// any road or its pavement within a metre.
    func isClear(_ footprint: [Map3DPoint], facing: Map3DPoint) -> Bool {
        let side = facing.cross(.up)
        let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * 0.25
        let length = abs((footprint[2] - footprint[1]).dot(facing)) / 2, width = abs((footprint[1] - footprint[0]).dot(side)) / 2
        func near(_ p: Map3DPoint, _ margin: Float) -> Bool {
            let d = p - middle
            return abs(d.dot(facing)) < length + margin && abs(d.dot(side)) < width + margin
        }
        let reach = length + width
        if state.track.trackLines.contains(where: { $0.points.contains { near($0, 4) } }) { return false }
        if state.platforms.laidPlatforms.contains(where: { platform in platform.line.contains { near($0, abs(platform.offset) + platform.width / 2 + 1) } }) {
            return false
        }
        for road in state.baseMap.roadLines {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let span = Map3DPoint(b.x - a.x, 0, b.z - a.z), steps = max(1, Int((span.length / 2).rounded(.up)))
                guard (a - middle).length < span.length + reach + road.half + 4 else { continue }
                for step in 0...steps where near(a + span * (Float(step) / Float(steps)), road.half + 1) { return false }
            }
        }
        return true
    }
}
