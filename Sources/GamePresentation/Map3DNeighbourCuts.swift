import GameCore

// Decision 2395: part of a real building left out. A landmark's model can
// stand in a long building the map draws as one block (Wenxin Zhongqing
// Station's entrance tower, 21 m of a building 80 m long): drawn whole, the
// block goes through the model; left out, the rest of it is missing. The one
// building a landmark lists here is drawn in the pieces beside the model
// instead. Every other building stays as the tiles have it.

/// Decision 2395: the one real building a landmark stands in the middle of,
/// and what of it is still drawn.
struct Map3DNeighbourCut: Sendable {
    /// The landmark, whose origin the points are metres east and north of.
    let landmark: String
    let latitude: Double
    let longitude: Double
    /// A point in the building, as the tiles have it.
    let building: (east: Float, north: Float)
    /// Each piece: what of the building lies beyond the line through `from`
    /// that is square to `toward`, on the side `toward` points to.
    let pieces: [(from: (east: Float, north: Float), toward: (east: Float, north: Float))]
}

// Every cut, one line each (a new one adds its line at the end).
enum Map3DNeighbourCuts {
    static let cuts: [Map3DNeighbourCut] = [
        Map3DWenxinZhongqingStation.cut,
        Map3DWenhuaHighSchoolStation.cut,
        Map3DToujiacuoTRAStation.cut,
    ]

    /// `buildings` of the world laid on the Earth by `frame`, those the cuts
    /// list in their pieces.
    static func applied(to buildings: [Map3DFootprints.Building], frame: RealWorldFrame, region: WorldRegion) -> [Map3DFootprints.Building] {
        var buildings = buildings
        let metre = Double(WorldCoordinate.unitsPerMetre), past = 200 * metre
        for cut in cuts {
            let origin = frame.worldPosition(latitude: cut.latitude, longitude: cut.longitude)
            guard origin.x > region.minX - past, origin.x < region.maxX + past, origin.y > region.minY - past, origin.y < region.maxY + past
            else { continue }
            // The world's y runs south.
            func at(_ point: (east: Float, north: Float)) -> (x: Double, y: Double) {
                (origin.x + Double(point.east) * metre, origin.y - Double(point.north) * metre)
            }
            let spot = at(cut.building)
            guard let index = buildings.firstIndex(where: { building in
                building.rings.first.map { Map3DOceanParkRides.contains($0, x: spot.x, y: spot.y) } ?? false
            }) else { continue }
            let whole = buildings[index]
            let pieces = cut.pieces.compactMap { piece -> Map3DFootprints.Building? in
                let ring = beyond(whole.rings[0], from: at(piece.from), toward: (Double(piece.toward.east), -Double(piece.toward.north)))
                guard ring.count >= 3 else { return nil }
                return Map3DFootprints.Building(storeys: whole.storeys, storeysFrom: whole.storeysFrom, use: whole.use, rings: [ring])
            }
            buildings.replaceSubrange(index...index, with: pieces)
        }
        return buildings
    }

    /// The part of `ring` beyond the line through `from` square to `toward`.
    static func beyond(_ ring: [(x: Double, y: Double)], from: (x: Double, y: Double), toward: (x: Double, y: Double)) -> [(x: Double, y: Double)] {
        func side(_ p: (x: Double, y: Double)) -> Double { (p.x - from.x) * toward.x + (p.y - from.y) * toward.y }
        var kept: [(x: Double, y: Double)] = []
        for (index, a) in ring.enumerated() {
            let b = ring[(index + 1) % ring.count], here = side(a), next = side(b)
            if here >= 0 { kept.append(a) }
            if (here > 0 && next < 0) || (here < 0 && next > 0) {
                let share = here / (here - next)
                kept.append((a.x + (b.x - a.x) * share, a.y + (b.y - a.y) * share))
            }
        }
        return kept
    }
}
