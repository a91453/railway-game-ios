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
//
// Decision 2378: a road that goes in under a building is cut open up to it, and a face across the
// whole of its bed closes the ground there, just outside the building.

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

    /// Decision 2378: how far outside a building's outline the face stands across a road that goes
    /// in under it, metres.
    static let portal: Double = 0.2

    /// Decision 2608: how far round a side what leaves its wall out is looked up, metres: the wall
    /// is asked about ``Map3DRoadBed/step`` on, 0.6 m out and 0.25 m round that.
    static let round: Double = 3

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
        addRoadPortalFaces(colour: colour, look: look)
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
                // The ground is flat between the lines of its grid, and so is the bed: nothing
                // over it at either end of a stretch, nothing between. Decision 2608: looked at
                // first, as most sides have none.
                let lines = splits(from: a, to: b)
                let isOver = lines.map { share in
                    let p = at(share), x = Float(p.x), z = Float(p.z)
                    return drawnGround(x: x, z: z) - floor.height(x: x, z: z) - Self.sidewalkLift > Map3DRoadBed.cutWall
                }
                guard isOver.contains(true) else { continue }
                // The other pieces the side may lie on, looked up once.
                let beside = cuts.pieces(minX: min(a.x, b.x) - Faces.beyond, minZ: min(a.z, b.z) - Faces.beyond,
                                         maxX: max(a.x, b.x) + Faces.beyond, maxZ: max(a.z, b.z) + Faces.beyond).filter { $0 != index }
                // Decision 2608: and the buildings near enough to leave its wall out.
                let buildings = state.roadBed.buildingGuard
                let near = buildings.near(minX: min(a.x, b.x) - Faces.round, minZ: min(a.z, b.z) - Faces.round,
                                          maxX: max(a.x, b.x) + Faces.round, maxZ: max(a.z, b.z) + Faces.round)
                /// ``Map3DRoadBed/BuildingGuard/contains(_:margin:)``, asked only in the box of one of them.
                func isBuilt(_ p: Map3DBaseMap.Point) -> Bool {
                    let margin = 0.25
                    return near.contains { number in
                        let e = buildings.entries[number]
                        return p.x >= e.minX - margin && p.x <= e.maxX + margin && p.z >= e.minZ - margin && p.z <= e.maxZ + margin
                    } && buildings.contains(p, margin: margin)
                }
                /// How high what goes on past the side stands there, and whether it is the ground.
                func height(at p: Map3DBaseMap.Point) -> (height: Float, isGround: Bool)? {
                    let bed = floor.height(x: Float(p.x), z: Float(p.z)) + Self.sidewalkLift
                    let ground = drawnGround(x: Float(p.x), z: Float(p.z))
                    guard ground - bed > Map3DRoadBed.cutWall else { return nil }
                    let past = Map3DBaseMap.Point(x: p.x + out.x * Faces.beyond, z: p.z + out.z * Faces.beyond)
                    guard trackCover.trenches.isEmpty || trackCover.trenches.piece(at: past) == nil,
                          state.roadGrade.cuts.isEmpty || state.roadGrade.cuts.piece(at: past) == nil else { return nil }
                    // The lowest of them there, the first of equals.
                    var lowest: Int?
                    for number in beside where lowest.map({ cuts.pieces[number].floor < cuts.pieces[$0].floor }) ?? true {
                        if Map3DTrenches.holds(cuts.pieces[number].ring, past) { lowest = number }
                    }
                    guard let other = lowest else { return (ground + Faces.crest, true) }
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
                    let back = Double(Map3DRoadBed.wallThickness) / 2
                    func by(_ along: Double, _ across: Double) -> Map3DBaseMap.Point {
                        .init(x: p.x + way.x * along + out.x * across, z: p.z + way.z * along + out.z * across)
                    }
                    /// Whether the wall is left out by what is `along` metres on.
                    func isOpen(_ along: Double) -> Bool {
                        state.roadBed.isOnGroundBed(by(along, 0.6)) || isBuilt(by(along, 0)) || isBuilt(by(along, 0.6))
                    }
                    // (Decision 2378: along a road far over this one its wall stands, perhaps on this side.)
                    if let other = state.roadBed.level(at: by(0, 0.6), along: nil, onDeck: false, beyond: 0) {
                        // (Another road's bed there leaves the wall out.)
                        return other - road.level > Map3DRoadBed.parallelSyncLimit ? .mayStand : .none
                    }
                    if isBuilt(by(0, 0)) || isBuilt(by(0, 0.6)) { return .none }
                    // It is looked at every two metres and left out by lengths of up to two.
                    let reach = Map3DRoadBed.step
                    func soil(_ along: Double) -> Map3DPoint { Map3DPoint(Float(by(along, back).x), 0, Float(by(along, back).z)) }
                    return isOpen(-reach) || isOpen(reach)
                        || !near.isEmpty && buildings.blocksWall(from: soil(-reach), to: soil(reach), halfWidth: Float(back))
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
                    mesh(at: (top + farTop) * 0.5) { $0.addQuad(low, far, farTop, top, color: colour, paint: look.paint) }
                    guard isGround else { return }
                    // Decision 2526: its coping by its own width.
                    if target == .base { sizing = Faces.coping }
                    mesh(at: (top + farTop) * 0.5) {
                        $0.addQuad(top, farTop, farTop + back, top + back, color: Map3DPalette.cityRoof, paint: look.paint)
                    }
                }
                // One face a stretch.
                for stretch in 1..<max(1, lines.count) where isOver[stretch - 1] || isOver[stretch] {
                    let from = lines[stretch - 1], to = lines[stretch]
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

    /// Decision 2378: where a road's middle line goes in under a building from its cutting, a face
    /// across its whole bed, from under the bed up to the ground.
    private mutating func addRoadPortalFaces(colour: UInt32, look: Map3DElevatedLook) {
        typealias Faces = Map3DRoadCutFaces
        typealias Point = Map3DBaseMap.Point
        /// Where one stands, in centimetres (a road may lie in two tiles of the base map).
        struct Place: Hashable { let x: Int, z: Int }
        let buildings = state.roadBed.buildingGuard, cuts = state.roadBed.cuts
        guard !buildings.isEmpty, !cuts.cells.isEmpty else { return }
        // Decision 2608: how far past a stretch's ends its face may stand, and a little.
        let past = Faces.portal + 0.01
        var closed = Set<Place>()
        for piece in state.roadBed.pieces where !piece.onBridge && piece.kind != .motorway && !piece.along.isEmpty {
            for index in 1..<piece.points.count {
                let a = piece.points[index - 1], b = piece.points[index]
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot(), pad = piece.half + Faces.portal
                guard length > 0.01,
                      originX + (max(a.x, b.x) + pad) * Self.metre >= region.minX, originX + (min(a.x, b.x) - pad) * Self.metre <= region.maxX,
                      originY + (max(a.z, b.z) + pad) * Self.metre >= region.minY, originY + (min(a.z, b.z) - pad) * Self.metre <= region.maxY
                else { continue }
                // Decision 2608: only by a cutting, which most roads have none of.
                guard cuts.hasPiece(minX: min(a.x, b.x) - past, minZ: min(a.z, b.z) - past,
                                    maxX: max(a.x, b.x) + past, maxZ: max(a.z, b.z) + past) else { continue }
                for travelled in buildings.crossings(from: a, to: b).map({ $0 * length }) {
                    for sign in [1.0, -1.0] {
                        // Into the building.
                        let way = (x: dx / length * sign, z: dz / length * sign)
                        func on(_ metres: Double) -> Point {
                            Point(x: a.x + dx / length * travelled + way.x * metres, z: a.z + dz / length * travelled + way.z * metres)
                        }
                        let p = on(-Faces.portal)
                        guard buildings.contains(on(Faces.portal), margin: 0), !buildings.contains(p, margin: 0) else { continue }
                        let bed = Map3DRoadBed.level(along: piece.along, levels: piece.levels,
                                                     at: piece.distances[index - 1] + travelled - Faces.portal * sign)
                        // Only where this road's own cutting comes up to it.
                        guard let open = cuts.piece(at: p), abs(cuts.floors[open].height(x: Float(p.x), z: Float(p.z)) - bed) < Map3DRoadBed.wall,
                              closed.insert(Place(x: Int((p.x * 100).rounded()), z: Int((p.z * 100).rounded()))).inserted else { continue }
                        // Seen from the road; the ground is flat between the lines of its grid.
                        let left = Point(x: p.x + way.z * piece.half, z: p.z - way.x * piece.half)
                        let right = Point(x: p.x - way.z * piece.half, z: p.z + way.x * piece.half)
                        let set = Map3DPoint(Float(way.x), 0, Float(way.z)) * Faces.behind, foot = bed - Self.bedDrop
                        let lines = splits(from: left, to: right)
                        for (from, to) in zip(lines, lines.dropFirst()) {
                            func at(_ share: Double) -> (low: Map3DPoint, top: Map3DPoint) {
                                let x = Float(left.x + (right.x - left.x) * share), z = Float(left.z + (right.z - left.z) * share)
                                return (set + Map3DPoint(x, foot, z), set + Map3DPoint(x, max(drawnGround(x: x, z: z), foot), z))
                            }
                            let first = at(from), last = at(to), middle = (from + to) / 2
                            guard max(first.top.y, last.top.y) - bed - Self.sidewalkLift > Map3DRoadBed.cutWall,
                                  contains(x: originX + (left.x + (right.x - left.x) * middle) * Self.metre,
                                           y: originY + (left.z + (right.z - left.z) * middle) * Self.metre) else { continue }
                            if target == .base { sizing = (max(first.top.y, last.top.y) - foot) * Map3DFarDetail.heightSeen }
                            mesh(at: (first.top + last.top) * 0.5) {
                                $0.addQuad(first.low, last.low, last.top, first.top, color: colour, paint: look.paint)
                            }
                        }
                    }
                }
            }
        }
    }
}

extension Map3DRoadBed.BuildingGuard {
    /// Decision 2378: where the way from `a` to `b` crosses a building's outline, as shares of it.
    func crossings(from a: Map3DBaseMap.Point, to b: Map3DBaseMap.Point) -> [Double] {
        let low = Map3DRoadBed.key(min(a.x, b.x), min(a.z, b.z)), high = Map3DRoadBed.key(max(a.x, b.x), max(a.z, b.z))
        // Decision 2608: a building whose box is clear of the way's is not crossed (a metre's room,
        // far more than the rounding of two lines all but side by side).
        let minX = min(a.x, b.x) - 1, maxX = max(a.x, b.x) + 1, minZ = min(a.z, b.z) - 1, maxZ = max(a.z, b.z) + 1
        var seen = Set<Int>(), found: [Double] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let entry = entries[index]
                    guard entry.maxX >= minX, entry.minX <= maxX, entry.maxZ >= minZ, entry.minZ <= maxZ,
                          seen.insert(index).inserted, var c = entry.ring.last else { continue }
                    for d in entry.ring {
                        if let share = Map3DRoadBridges.crossing(a, b, c, d) { found.append(share) }
                        c = d
                    }
                }
            }
        }
        return found.sorted()
    }

    /// Decision 2608: the buildings whose boxes meet the box from (`minX`, `minZ`) to (`maxX`,
    /// `maxZ`).
    func near(minX: Double, minZ: Double, maxX: Double, maxZ: Double) -> [Int] {
        guard !entries.isEmpty else { return [] }
        let low = Map3DRoadBed.key(minX, minZ), high = Map3DRoadBed.key(maxX, maxZ)
        var found: [Int] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let entry = entries[index]
                    guard entry.maxX >= minX, entry.minX <= maxX, entry.maxZ >= minZ, entry.minZ <= maxZ, !found.contains(index) else { continue }
                    found.append(index)
                }
            }
        }
        return found
    }
}

extension Map3DRoadBed {
    /// Decision 2608: whether ``level(at:along:onDeck:beyond:)`` has any road's bed on the ground at
    /// `p`, whichever is nearest.
    func isOnGroundBed(_ p: Point) -> Bool {
        for (number, index) in cells[Self.key(p.x, p.z)] ?? [] {
            let piece = pieces[number]
            guard !piece.onBridge else { continue }
            let a = piece.points[index - 1], b = piece.points[index]
            let dx = b.x - a.x, dz = b.z - a.z
            guard (dx * dx + dz * dz).squareRoot() > 0.01 else { continue }
            if Map3DRoadBridges.nearest(p, a, b).distance <= piece.half { return true }
        }
        return false
    }
}
