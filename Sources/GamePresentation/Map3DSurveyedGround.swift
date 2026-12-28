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
    /// Decision 2211: a level place that lies askew of the map, whose grid
    /// is laid otherwise in each game: the line round it, metres east and
    /// north of the place, and its height over the sea. The corners of every
    /// triangle of the ground that reaches inside the line are at that
    /// height, and no other, so the hills beside it are cut as little as the
    /// grid can; the cells round them are land, as ``land``'s are. `nil` for
    /// a place whose ``corners`` are listed.
    var level: (height: Float, outline: [(east: Float, north: Float)])?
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
        Map3DFoGuangShan.ground,
        Map3DHKTSTClockTower.ground,
        Map3DSaidaijiNara.ground,
        Map3DHKCulturalCentre.ground,
        Map3DChiLinNunnery.ground,
        Map3DOkaCastle.ground,
        Map3DHKCoastalDefence.ground,
        Map3DWongTaiSin.ground,
        Map3DHKBankOfChinaTower.ground,
        Map3DTianTanBuddha.ground,
        Map3DCheKungTemple.ground,
        Map3DCienPagoda.ground,
        Map3DNagaiStadium.ground,
        Map3DUsukiCastle.ground,
        Map3DShinAsoOhashi.ground,
        Map3DHyogoMuseumOfArt.ground,
        Map3DHKTsangTaiUk.ground,
        Map3DHKKwaiTsingTerminals.ground,
        Map3DHepingPowerPlant.ground,
        Map3DTamsuiLoversBridge.ground,
        Map3DNijoCastle.ground,
        Map3DOtoriTaisha.ground,
    ]
}

extension Map3DScene.Builder {
    /// Decision 2061: the grid's corners `ground` lists on this map, by row
    /// and column; none when the place is off the map.
    func surveyedCorners(of ground: Map3DSurveyedGround, frame: RealWorldFrame) -> [(row: Int, column: Int, height: Float)] {
        let place = frame.worldPosition(latitude: ground.latitude, longitude: ground.longitude), bounds = world.bounds
        guard place.x >= 0, place.y >= 0, place.x < Double(bounds.width), place.y < Double(bounds.height) else { return [] }
        if let level = ground.level {
            return levelCorners(inside: level.outline, round: place).map { ($0.row, $0.column, level.height) }
        }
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
        if let level = ground.level {
            // Every cell round a corner it fixes, or a pond's beside it would
            // hold that corner at its water.
            return Array(Set(levelCorners(inside: level.outline, round: place).flatMap { corner in
                [(0, 0), (0, -1), (-1, 0), (-1, -1)].map { Map3DScene.ChunkKey(column: corner.column + $0.0, row: corner.row + $0.1) }
            }))
        }
        let cell = Double(Land.cellLength)
        // The world's y runs south.
        return ground.land.map { point in
            Map3DScene.ChunkKey(column: Int(((place.x + Double(point.east) * Self.metre) / cell).rounded(.down)),
                                row: Int(((place.y - Double(point.north) * Self.metre) / cell).rounded(.down)))
        }
    }

    /// Decision 2211: the grid's corners, by column and row, of the triangles
    /// of the drawn ground (two a 64 m cell, ``drawnGround(x:z:)``) that
    /// reach inside `outline`, metres east and north of the world point
    /// `place`.
    private func levelCorners(inside outline: [(east: Float, north: Float)], round place: (x: Double, y: Double)) -> [Map3DScene.ChunkKey] {
        let cell = Double(Land.cellLength)
        // In cells of the grid; the world's y runs south.
        let ring = outline.map { (x: (place.x + Double($0.east) * Self.metre) / cell, y: (place.y - Double($0.north) * Self.metre) / cell) }
        let xs = ring.map(\.x), ys = ring.map(\.y)
        guard let west = xs.min(), let east = xs.max(), let north = ys.min(), let south = ys.max() else { return [] }
        var found = Set<Map3DScene.ChunkKey>()
        for row in Int(north.rounded(.down))...Int(south.rounded(.down)) {
            for column in Int(west.rounded(.down))...Int(east.rounded(.down)) {
                for lower in [true, false] {
                    // From its cell's corner, a point is in the lower one
                    // where 0 <= x <= y <= 1, in the upper where 0 <= y <= x <= 1.
                    func edges(_ x: Double, _ y: Double) -> [Double] {
                        let (small, large) = lower ? (x - Double(column), y - Double(row)) : (y - Double(row), x - Double(column))
                        return [small, large - small, 1 - large]
                    }
                    let crossed = zip(ring, ring.dropFirst() + ring.prefix(1)).contains { a, b in
                        // The stretch of the line's side inside all three.
                        var from = 0.0, to = 1.0
                        for (start, end) in zip(edges(a.x, a.y), edges(b.x, b.y)) {
                            if start < 0, end < 0 { return false }
                            if start < 0 { from = max(from, start / (start - end)) }
                            if end < 0 { to = min(to, start / (start - end)) }
                        }
                        return from <= to
                    }
                    let third = 1.0 / 3, middle = (x: Double(column) + (lower ? third : 2 * third), y: Double(row) + (lower ? 2 * third : third))
                    guard crossed || Map3DOceanParkRides.contains(ring, x: middle.x, y: middle.y) else { continue }
                    found.formUnion([(0, 0), lower ? (0, 1) : (1, 0), (1, 1)].map { Map3DScene.ChunkKey(column: column + $0.0, row: row + $0.1) })
                }
            }
        }
        return found.sorted()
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
