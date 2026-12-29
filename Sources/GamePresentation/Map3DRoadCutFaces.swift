import GameCore

// Decision 2360 (HK-ROAD-CUTS): the faces of a road's cutting that its walls leave open.
//
// A cutting is taken out of the ground along `Map3DRoadBed.cuts`' pieces, narrowed beside a
// building (`Map3DRoadBed.BuildingGuard`), while its retaining wall (decisions 1182 and 1430)
// stands on the road's own edge and is left out where that edge lies in a building or in another
// road's bed. A road that ends in the hillside has no wall across its end at all. In each of those
// the ground stopped with nothing under it, and one looked in under the hill: 23 % of the length
// of Hong Kong's Mid-Levels' cut edges.
//
// Here the outline of what is really cut away is followed, so nothing it opens stays open: along
// each piece's sides, where the ground (or a higher road's own cutting) goes on over the road and
// no wall stands, a face goes down to the road's bed. A face has no thickness, only a coping
// narrower than the room the cutting leaves beside a building, so it touches none.

enum Map3DRoadCutFaces {
    /// How finely a side is looked along, metres.
    static let step: Double = 0.5
    /// How far beyond a side what stands there is looked up, metres.
    static let beyond: Double = 0.05
    /// How far a face reaches under the bed and over the ground, metres (as a cut's wall).
    static let foot: Float = 0.15
    static let crest: Float = 0.08
    /// Its coping's width, metres: under the 0.20 m a cutting keeps from a building.
    static let coping: Float = 0.15
    /// How near a road's edge a side lies that its wall stands on, metres.
    static let onEdge: Double = 0.03
    /// How far behind the side a face stands where the wall may or may not reach, metres: with the
    /// wall there, inside it.
    static let behind: Float = 0.03

    /// Whether a road's own wall stands along a side: yes, no, or perhaps, near where it stops.
    enum Wall { case stands, mayStand, none }
}

extension Map3DScene.Builder {
    /// Decision 2360: closes the road cuttings' sides and ends that no wall stands along.
    mutating func addRoadCutFaces(look: Map3DElevatedLook = .roadBridge) {
        typealias Faces = Map3DRoadCutFaces
        let cuts = state.roadBed.cuts
        guard !cuts.isEmpty else { return }
        let colour = self.look.streets == .hongKong ? Map3DPalette.paved : look.colour
        let outerSizing = sizing
        defer { sizing = outerSizing }
        for index in cuts.pieces.indices {
            let ring = cuts.pieces[index].ring, along = cuts.pieces[index].along, floor = cuts.floors[index]
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                guard originX + max(a.x, b.x) * Self.metre >= region.minX, originX + min(a.x, b.x) * Self.metre <= region.maxX,
                      originY + max(a.z, b.z) * Self.metre >= region.minY, originY + min(a.z, b.z) * Self.metre <= region.maxY
                else { continue }
                let way = (x: dx / length, z: dz / length), out = (x: dz / length, z: -dx / length)
                let isSide = abs(way.x * Double(along.x) + way.z * Double(along.z)) > 0.7
                func at(_ share: Double) -> Map3DBaseMap.Point { .init(x: a.x + dx * share, z: a.z + dz * share) }
                // The other pieces the side may lie on, looked up once.
                let beside = cuts.pieces(minX: min(a.x, b.x) - Faces.beyond, minZ: min(a.z, b.z) - Faces.beyond,
                                         maxX: max(a.x, b.x) + Faces.beyond, maxZ: max(a.z, b.z) + Faces.beyond).filter { $0 != index }
                /// How high what goes on past the side stands there, and whether it is the ground.
                func height(at p: Map3DBaseMap.Point) -> (height: Float, isGround: Bool)? {
                    let bed = floor.height(x: Float(p.x), z: Float(p.z)) + Self.sidewalkLift
                    let ground = drawnGround(x: Float(p.x), z: Float(p.z))
                    guard ground - bed > Map3DRoadBed.cutWall else { return nil }
                    let past = Map3DBaseMap.Point(x: p.x + out.x * Faces.beyond, z: p.z + out.z * Faces.beyond)
                    guard trackCover.trenches.isEmpty || trackCover.trenches.piece(at: past) == nil,
                          state.roadGrade.cuts.isEmpty || state.roadGrade.cuts.piece(at: past) == nil else { return nil }
                    guard let other = beside.filter({ Map3DTrenches.holds(cuts.pieces[$0].ring, past) }).min(by: { cuts.pieces[$0].floor < cuts.pieces[$1].floor }) else { return (ground + Faces.crest, true) }
                    let higher = cuts.floors[other].height(x: Float(past.x), z: Float(past.z))
                    return higher + Self.sidewalkLift - bed > Map3DRoadBed.wall ? (higher, false) : nil
                }
                /// Whether the road's own wall stands along the side round `p`.
                func wall(at p: Map3DBaseMap.Point) -> Faces.Wall {
                    let inside = Map3DBaseMap.Point(x: p.x - out.x * Faces.beyond, z: p.z - out.z * Faces.beyond)
                    guard isSide, let road = state.roadBed.found(at: inside, along: way, onDeck: false) else { return .none }
                    let piece = state.roadBed.pieces[road.piece]
                    guard Map3DRoadBridges.nearest(p, piece.points[road.index - 1], piece.points[road.index]).distance >= piece.half - Faces.onEdge
                    else { return .none }
                    let buildings = state.roadBed.buildingGuard, back = Double(Map3DRoadBed.wallThickness) / 2
                    func by(_ along: Double, _ across: Double) -> Map3DBaseMap.Point {
                        .init(x: p.x + way.x * along + out.x * across, z: p.z + way.z * along + out.z * across)
                    }
                    /// Whether the wall is left out by what is `along` metres on.
                    func isOpen(_ along: Double) -> Bool {
                        state.roadBed.level(at: by(along, 0.6), along: nil, onDeck: false, beyond: 0) != nil
                            || buildings.contains(by(along, 0), margin: 0.25) || buildings.contains(by(along, 0.6), margin: 0.25)
                    }
                    if isOpen(0) { return .none }
                    // It is looked at every two metres and left out by lengths of up to two.
                    let reach = Map3DRoadBed.step
                    func soil(_ along: Double) -> Map3DPoint { Map3DPoint(Float(by(along, back).x), 0, Float(by(along, back).z)) }
                    return isOpen(-reach) || isOpen(reach) || buildings.blocksWall(from: soil(-reach), to: soil(reach), halfWidth: Float(back))
                        ? .mayStand : .stands
                }
                /// The face from `from` to `to` of the way along the side.
                func lay(from: Double, to: Double, isGround: Bool, behind: Float) {
                    let p = at(from), q = at(to), inner = at(from + (to - from) * 1e-3), last = at(to - (to - from) * 1e-3)
                    // (Its ends may lie at a corner, where another cutting begins: the height there is
                    // still that of what goes on along the stretch.)
                    func top(_ end: Map3DBaseMap.Point) -> Float? {
                        if isGround { return drawnGround(x: Float(end.x), z: Float(end.z)) + Faces.crest }
                        return height(at: end).flatMap { $0.isGround ? nil : $0.height }
                    }
                    guard let first = top(inner) ?? top(last), let end = top(last) ?? top(inner) else { return }
                    // (Each part of a map built on its own lays its own.)
                    guard contains(x: originX + (p.x + q.x) / 2 * Self.metre, y: originY + (p.z + q.z) / 2 * Self.metre) else { return }
                    let soil = Map3DPoint(Float(out.x), 0, Float(out.z)), set = soil * behind
                    let low = set + Map3DPoint(Float(p.x), floor.height(x: Float(p.x), z: Float(p.z)) - Faces.foot, Float(p.z))
                    let far = set + Map3DPoint(Float(q.x), floor.height(x: Float(q.x), z: Float(q.z)) - Faces.foot, Float(q.z))
                    let top = Map3DPoint(low.x, first, low.z), farTop = Map3DPoint(far.x, end, far.z)
                    if target == .base { sizing = max(top.y - low.y, farTop.y - far.y) * Map3DFarDetail.heightSeen }
                    let back = soil * (Faces.coping - behind)
                    mesh(at: (top + farTop) * 0.5) {
                        $0.addQuad(low, far, farTop, top, color: colour, paint: look.paint)
                        if isGround { $0.addQuad(top, farTop, farTop + back, top + back, color: Map3DPalette.cityRoof, paint: look.paint) }
                    }
                }
                // The ground is flat between the lines of its grid: one face a stretch.
                let lines = splits(from: a, to: b)
                for (from, to) in zip(lines, lines.dropFirst()) {
                    // (So is the bed: nothing over it at either end, nothing between.)
                    guard [from, to].contains(where: { share in
                        let p = at(share), x = Float(p.x), z = Float(p.z)
                        return drawnGround(x: x, z: z) - floor.height(x: x, z: z) - Self.sidewalkLift > Map3DRoadBed.cutWall
                    }) else { continue }
                    let count = max(1, Int(((to - from) * length / Faces.step).rounded(.up)))
                    var begun: (share: Double, isGround: Bool, behind: Float)?
                    for number in 0..<count {
                        let share = from + (to - from) * Double(number) / Double(count)
                        let p = at(share + (to - from) * 0.5 / Double(count))
                        var next: (share: Double, isGround: Bool, behind: Float)?
                        if let found = height(at: p) {
                            switch wall(at: p) {
                            case .stands: break
                            case .mayStand: next = (share, found.isGround, Faces.behind)
                            case .none: next = (share, found.isGround, 0)
                            }
                        }
                        if let begun, let next, begun.isGround == next.isGround, begun.behind == next.behind { continue }
                        if let begun { lay(from: begun.share, to: share, isGround: begun.isGround, behind: begun.behind) }
                        begun = next
                    }
                    if let begun { lay(from: begun.share, to: to, isGround: begun.isGround, behind: begun.behind) }
                }
            }
        }
    }
}
