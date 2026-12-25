import GameCore

// Decision 2061: ground a survey corrects. The world's ground is a surface
// model of whole metres on 64 m corners (decision 124), which the scene
// levels again (decision 737): round a hillside temple it can stand 5 m over
// or under the real ground, so halls at their surveyed heights would sink
// into it or stand on tall bases. The corners listed here are fixed at
// heights fitted to a survey, and everything on the ground (houses, roads,
// trees) follows them as it follows any other corner. Unlike a level
// (``Map3DLevelledSite``) the ground keeps its slopes, its streets and its
// houses. The game's own ground, the saves and the track are untouched.

/// Decision 2061: a place whose 64 m corners have surveyed heights.
struct Map3DSurveyedGround: Sendable {
    let id: String
    let latitude: Double
    let longitude: Double
    /// Each corner, metres east and north of the place, and its height over
    /// the sea.
    let corners: [(east: Float, north: Float, height: Float)]
    /// Decision 2155: points, metres east and north of the place, whose 64 m
    /// cell is land though the world's coarse water has it: a pond smaller
    /// than the cell, which held the listed corners round it at the lowest of
    /// its shore. The base map draws the pond itself on the surveyed ground
    /// (as on a levelled site, ``Map3DLevelledSite/height``).
    var land: [(east: Float, north: Float)] = []
    /// How far a corner of the grid may lie from where it is listed, metres
    /// either way: on a map laid out otherwise none is moved.
    static let near = 2.0
}

// Every place, one line each (a new one adds its line at the end).
enum Map3DSurveyedGrounds {
    static let grounds: [Map3DSurveyedGround] = [
        Map3DIwashimizuHachimangu.ground,
        Map3DHKRailwayMuseum.ground,
        Map3DTofukuji.ground,
        Map3DYamazakiDistillery.ground,
        Map3DTsuiSingLau.ground,
        Map3DKyotoFushimiInari.ground,
        Map3DRovaniemiArcticVillage.ground,
        Map3DKyotoKiyomizuDera.ground,
        Map3DHoryujiSaiin.ground,
        Map3DIsahayaMeganebashi.ground,
    ]
}

extension Map3DScene.Builder {
    /// Decision 2061: the grid's corners `ground` lists on this map, by row
    /// and column; none when the place is off the map.
    func surveyedCorners(of ground: Map3DSurveyedGround, frame: RealWorldFrame) -> [(row: Int, column: Int, height: Float)] {
        let place = frame.worldPosition(latitude: ground.latitude, longitude: ground.longitude), bounds = world.bounds
        guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height) else { return [] }
        let cell = Double(Land.cellLength), off = Map3DSurveyedGround.near * Self.metre
        return ground.corners.compactMap { corner in
            // The world's y runs south.
            let x = place.x + Double(corner.east) * Self.metre, y = place.y - Double(corner.north) * Self.metre
            let column = (x / cell).rounded(), row = (y / cell).rounded()
            guard abs(column * cell - x) <= off, abs(row * cell - y) <= off else { return nil }
            return (Int(row), Int(column), corner.height)
        }
    }

    /// Decision 2155: the cells `ground` keeps as land (``Map3DSurveyedGround/land``)
    /// on this map; none when the place is off the map.
    func surveyedLand(of ground: Map3DSurveyedGround, frame: RealWorldFrame) -> [Map3DScene.ChunkKey] {
        let place = frame.worldPosition(latitude: ground.latitude, longitude: ground.longitude), bounds = world.bounds
        guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height) else { return [] }
        let cell = Double(Land.cellLength)
        // The world's y runs south.
        return ground.land.map { point in
            Map3DScene.ChunkKey(column: Int(((place.x + Double(point.east) * Self.metre) / cell).rounded(.down)),
                                row: Int(((place.y - Double(point.north) * Self.metre) / cell).rounded(.down)))
        }
    }

    /// Decision 2061: fixes the surveyed corners, whatever the region built,
    /// so regions built apart agree on them; but not those of the cells
    /// `held` by track, whose ground stays the world's.
    mutating func fixSurveyedGrounds(frame: RealWorldFrame, held: Set<Map3DScene.ChunkKey>) {
        var found = false
        for ground in Map3DSurveyedGrounds.grounds {
            for corner in surveyedCorners(of: ground, frame: frame) {
                let round = [(0, 0), (0, -1), (-1, 0), (-1, -1)].map { Map3DScene.ChunkKey(column: corner.column + $0.1, row: corner.row + $0.0) }
                guard !round.contains(where: held.contains) else { continue }
                state.levels.fix(row: corner.row, column: corner.column, height: corner.height)
                found = true
            }
        }
        guard found else { return }
        levelling?.fixed = state.levels
        corners = CornerHeights(region: region)
    }
}
