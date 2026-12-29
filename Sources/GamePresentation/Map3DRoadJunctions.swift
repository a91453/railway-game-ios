import GameCore

// Decision 607: the junctions of raised roads at one height.
//
// The owner's screenshot (2026-11-05, a motorway interchange over the
// railway beside a river): link roads leaving a deck from its side at the
// ground, so the two surfaces crossed in a V; a ramp down from a bridge's
// end running on past the side streets meeting it, landing on them; and the
// parapets between them in pieces. A raised road's height was worked out
// road by road: the deck's own, and a ramp down along the road running on
// from its end (decision 391). Where another road met either, it lay at the
// ground.
//
// The slop-taipei elevated decks (`build-elevated.mjs`, MIT, Copyright (c)
// 2026 Mr.doob) give each node of
// the raised roads one height, a Dijkstra over the roads' shared nodes, so
// whatever meets at a node meets at one height. The tiles keep no node ids
// (a junction is where one road's point lies on another, within
// ``Map3DRoadBridges/join``), and the ramps here climb from the ground to
// the deck (a bridge keeps its clearance over the track) rather than fall
// from the deck to the ground, so the same idea runs the other way: from
// each deck the height spreads to the roads on the ground leaving it at
// one of its points (its link roads), each falling at its own grade from
// the junction until it is down. The streets meeting a ramp on the ground
// stay on the ground, as they are in the real world (game planning,
// 2026-11-06: their bus stops stay). The road meeting it keeps the raised one's height while it still
// lies on its surface (a link road's taper along a deck's side), so the two
// surfaces are one there.

/// Decision 607: one raised road a junction's height comes from.
enum Map3DRaisedRoad: Hashable, Sendable {
    /// A ramp down from a bridge's end, or a junction's (``Map3DRoadBridges/ends``).
    case end(Int)
    /// A road lifted over the track (``Map3DRoadBridges/joins``).
    case join(Int)
    /// A bridge's piece (``Map3DRoadBridges/pieces``).
    case piece(Int)
}

extension Map3DRoadBridges {
    /// Decision 607: the least height a junction's road is ramped from,
    /// metres over the ground: lower meets the ground road at a step a
    /// kerb's height.
    static let spreadRise: Float = 0.25
    /// How far a road meeting a raised one keeps its height at most while
    /// it lies on its surface, metres.
    static let longestTaper: Double = 150
    /// How far under another deck a road ramping from a junction keeps,
    /// metres (its girder, and a lorry under it), and the steepest it
    /// falls to keep under one; steeper, it is not ramped at all.
    static let underDeck: Float = 5.5
    static let steepestSpread: Float = 0.12
    /// Decision 1065: the band of heights over the ground (metres) where a
    /// side street meeting a ramp gets its own join: lower is flush enough,
    /// higher passes under.
    static let sideStreetRise: ClosedRange<Float> = 0.5...4.5

    /// Decision 1764: the step over another street on the ground, metres,
    /// past which a side street is not lifted to meet a ramp after all and
    /// keeps decision 607's step at the ramp instead (2 m measured best of
    /// 0.5 to 3 m on the high-speed demo's interchanges and the bus audit).
    static let sideStreetStep: Float = 2

    /// Decision 1065: the grade each road class falls back to the ground at
    /// from a ramp junction: steep enough to land quickly without taking away
    /// street trees or bus stops, yet within each class's D11 grade limit
    /// (5–12 %).
    static func sideStreetGrade(_ kind: Map3DBaseMap.RoadKind) -> Float {
        switch kind {
        case .motorway, .trunk: 0.05
        case .primary, .secondary: 0.06
        case .tertiary: 0.08
        case .minor, .service: 0.11
        }
    }

    /// The points of `road` from its point at fractional index `at` (a
    /// point `i` is `i`, a share `t` of the way to the next `i + t`) on to
    /// its end `forward` or its start.
    func points(of road: Int, from at: Double, forward: Bool) -> [Map3DBaseMap.Point] {
        let line = grounds[road].points
        let low = Int(at.rounded(.down)), share = at - Double(low)
        let start: Map3DBaseMap.Point
        if low + 1 < line.count, share > 0 {
            let a = line[low], b = line[low + 1]
            start = Map3DBaseMap.Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
        } else {
            start = line[min(low, line.count - 1)]
        }
        let rest = forward ? Array(line[min(low + 1, line.count)...]) : Array(line[...min(low, line.count - 1)].reversed().dropFirst(share > 0 ? 0 : 1))
        return [start] + rest
    }
}

extension Map3DScene.Builder {
    /// Decision 607: each road on the ground meeting a raised one
    /// (``Map3DRaisedRoad``) at its height, ramping down from the
    /// junction at its own grade, each one met in turn the same way: new
    /// ``Map3DRoadBridges/ends``.
    mutating func spreadRamps(into result: inout Map3DRoadBridges) {
        typealias Point = Map3DBaseMap.Point
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        let grounds = result.grounds
        guard !grounds.isEmpty, !result.pieces.isEmpty || !result.joins.isEmpty else { return }
        // A raised road's height over the ground at `q`, if it reaches it.
        func rise(of raised: Map3DRaisedRoad, at q: Point) -> Float? {
            switch raised {
            case .end(let number):
                let end = result.ends[number]
                // ROAD-STACK-RAMP: by the way along its roads, round their bends.
                let way = end.ways.isEmpty ? nil : result.rampWay(end, at: q, along: nil)
                if !end.ways.isEmpty, way == nil { return nil }
                let out = way ?? (q.x - end.point.x) * end.outward.x + (q.z - end.point.z) * end.outward.z
                guard out >= -1 else { return nil }
                let fall = Float(max(out, 0)) - end.plateau
                guard fall <= Map3DRoadBridges.longestRamp else { return nil }
                return end.rise - end.grade * max(fall, 0)
            case .join(let number):
                let join = result.joins[number]
                let out = Float(abs((q.x - join.point.x) * join.along.x + (q.z - join.point.z) * join.along.z))
                guard out <= join.reach else { return nil }
                return join.height - join.grade * max(0, out - join.plateau) - roadGround(at: q, onDeck: false)
            case .piece(let number):
                // Decision 2384: over the road's bed, as an end's.
                return pieceRise(result, piece: number, at: q, ground: roadGround(at: q, onDeck: false))
            }
        }
        // Its surface's segments (a line, half its width) near `q`.
        func surface(of raised: Map3DRaisedRoad) -> [(a: Point, b: Point, half: Double)] {
            func ground(_ roads: [(road: Int, index: Int)]) -> [(a: Point, b: Point, half: Double)] {
                roads.map { segment in
                    let line = grounds[segment.road].points
                    return (line[segment.index - 1], line[segment.index], Double(grounds[segment.road].kind.width(ramp: false)) / 2)
                }
            }
            switch raised {
            case .end(let number): return ground(result.ends[number].roads)
            case .join(let number): return ground(result.joins[number].roads)
            case .piece(let number):
                let piece = result.pieces[number]
                return zip(piece.points, piece.points.dropFirst()).map { ($0.0, $0.1, Double(piece.kind.width(ramp: false)) / 2) }
            }
        }
        // The roads a raised road already lifts.
        func own(_ raised: Map3DRaisedRoad) -> Set<Int> {
            switch raised {
            case .end(let number): Set(result.ends[number].roads.map(\.road))
            case .join(let number): Set(result.joins[number].roads.map(\.road))
            case .piece: []
            }
        }
        // ROAD-STACK-RAMP: whether `p` lies at one of a piece's open ends.
        func openEnd(of raised: Map3DRaisedRoad, at p: Point) -> Bool {
            guard case .piece(let number) = raised else { return false }
            let piece = result.pieces[number]
            return piece.opens.first && distance(p, piece.points[0]) <= Map3DRoadBridges.join
                || piece.opens.last && distance(p, piece.points[piece.points.count - 1]) <= Map3DRoadBridges.join
        }
        // Where roads on the ground meet `raised`: a road's point within
        // ``Map3DRoadBridges/join`` of its line, or a road crossing it, as
        // (road, fractional index).
        func junctions(of raised: Map3DRaisedRoad) -> [(road: Int, at: Double, point: Point)] {
            let skip = own(raised)
            let isPiece: Bool
            if case .piece = raised { isPiece = true } else { isPiece = false }
            var found: [String: (road: Int, at: Double, point: Point)] = [:]
            for line in surface(of: raised) {
                let pad = Map3DRoadBridges.join
                let low = Map3DRoadBridges.key(min(line.a.x, line.b.x) - pad, min(line.a.z, line.b.z) - pad)
                let high = Map3DRoadBridges.key(max(line.a.x, line.b.x) + pad, max(line.a.z, line.b.z) + pad)
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        let key = Map3DScene.ChunkKey(column: column, row: row)
                        for (road, index) in result.groundPoints[key] ?? [] where !skip.contains(road) {
                            let p = grounds[road].points[index]
                            // A road meets a bridge's deck only at its end:
                            // one passing under it is no junction.
                            // ROAD-STACK-RAMP: or at the deck's own open end
                            // (熊本's 新代継橋 ends on a link road's point):
                            // its deck stood 8 m over it there.
                            if isPiece, index != 0, index != grounds[road].points.count - 1, !openEnd(of: raised, at: p) { continue }
                            guard Map3DRoadBridges.nearest(p, line.a, line.b).distance <= pad else { continue }
                            // And at one of the deck's own points (the
                            // node they share), not under its span.
                            if isPiece, distance(p, line.a) > pad, distance(p, line.b) > pad { continue }
                            found["\(road) \(index)"] = (road, Double(index), p)
                        }
                        for (road, index) in isPiece ? [] : result.groundCells[key] ?? [] where !skip.contains(road) {
                            let points = grounds[road].points
                            guard let share = Map3DRoadBridges.crossing(points[index - 1], points[index], line.a, line.b) else { continue }
                            let at = Double(index - 1) + share
                            let p = Point(x: points[index - 1].x + (points[index].x - points[index - 1].x) * share,
                                          z: points[index - 1].z + (points[index].z - points[index - 1].z) * share)
                            found["\(road) \(Int((at * 100).rounded()))"] = found["\(road) \(Int((at * 100).rounded()))"] ?? (road, at, p)
                        }
                    }
                }
            }
            return found.values.sorted { ($0.road, $0.at) < ($1.road, $1.at) }
        }
        // Only a deck's own junctions: the link road leaving it is raised
        // down to the ground, the streets meeting that link or a ramp on
        // the ground stay on the ground, as they are.
        let queue: [Map3DRaisedRoad] = result.pieces.indices.map { .piece($0) }
        var best: [String: Float] = [:]
        var next = 0
        // Bounded: each new end is lower than the road it meets.
        while next < queue.count, result.ends.count < 200_000 {
            let raised = queue[next]
            next += 1
            let lines = surface(of: raised)
            for junction in junctions(of: raised) {
                guard let height = rise(of: raised, at: junction.point), height >= Map3DRoadBridges.spreadRise else { continue }
                let kind = grounds[junction.road].kind
                for forward in [true, false] {
                    let way = result.points(of: junction.road, from: junction.at, forward: forward)
                    guard way.count > 1, let away = way.dropFirst().first(where: { distance($0, junction.point) >= 5 }) ?? way.last,
                          distance(away, junction.point) > 0.5 else { continue }
                    let length = distance(away, junction.point)
                    let outward = Point(x: (away.x - junction.point.x) / length, z: (away.z - junction.point.z) / length)
                    let key = "\(junction.road) \(Int((junction.point.x * 2).rounded())) \(Int((junction.point.z * 2).rounded())) \(forward)"
                    guard (best[key] ?? -1) < height - 0.05 else { continue }
                    best[key] = height
                    // How far out along it its middle still lies on the
                    // raised road's surface, every 2 m.
                    var taper = 0.0, travelled = 0.0
                    walk: for (a, b) in zip(way, way.dropFirst()) {
                        let step = distance(a, b)
                        var done = 0.0
                        while done < step, travelled + done <= Map3DRoadBridges.longestTaper {
                            let p = Point(x: a.x + (b.x - a.x) * done / step, z: a.z + (b.z - a.z) * done / step)
                            guard lines.contains(where: { Map3DRoadBridges.nearest(p, $0.a, $0.b).distance <= $0.half }) else { break walk }
                            taper = travelled + done
                            done += 2
                        }
                        travelled += step
                    }
                    // Decision 607: under another deck it keeps clear:
                    // falling faster when it must, else not raised.
                    var grade = Map3DRoadBridges.grade(kind)
                    let source: Int?
                    if case .piece(let number) = raised { source = result.pieces[number].deck } else { source = nil }
                    var fits = false
                    for _ in 0..<4 {
                        var needed: Float?
                        var travelled = 0.0
                        scan: for (a, b) in zip(way, way.dropFirst()) {
                            let step = distance(a, b)
                            var done = 0.0
                            while done < step {
                                let d = travelled + done
                                let r = height - grade * max(Float(d - taper), 0)
                                if r < Map3DRoadBridges.spreadRise || d > Double(Map3DRoadBridges.longestRamp) + taper { break scan }
                                let q = Point(x: a.x + (b.x - a.x) * done / step, z: a.z + (b.z - a.z) * done / step)
                                for (number, index) in result.segments[Map3DRoadBridges.key(q.x, q.z)] ?? [] where result.pieces[number].deck != source || d > taper + 10 {
                                    let piece = result.pieces[number]
                                    guard Map3DRoadBridges.nearest(q, piece.points[index - 1], piece.points[index]).distance <= Double(piece.kind.width(ramp: false)) / 2
                                    else { continue }
                                    let over = pieceRise(result, piece: number, at: q, ground: roadGround(at: q, onDeck: false))
                                    // Only a deck over it: one under it (a bridge at the
                                    // ground's height it runs on to) is passed over.
                                    guard over - r > 0.5, over - r < Map3DRoadBridges.underDeck else { continue }
                                    needed = (height - max(over - Map3DRoadBridges.underDeck, 0)) / max(Float(d - taper), 1)
                                    break scan
                                }
                                done += 4
                            }
                            travelled += step
                        }
                        guard let steeper = needed else { fits = true; break }
                        guard steeper <= Map3DRoadBridges.steepestSpread, steeper > grade else { break }
                        grade = steeper
                    }
                    guard fits else { continue }
                    let reach = Double(min(height / grade, Map3DRoadBridges.longestRamp)) + taper + Double(Map3DRoadBridges.half(kind)) + 4
                    // Only those ahead of it: one leaving the junction
                    // the other way is not lifted, so is met there in
                    // turn. ROAD-STACK-RAMP: by the way along them, round
                    // their bends (``Map3DRoadBridges/rampWays(from:axis:reach:first:)``
                    // leaves it only ahead).
                    let (ways, merge) = result.rampWays(from: junction.point, axis: outward, reach: reach, first: [junction.road])
                    var end = Map3DRoadBridges.End(point: junction.point, outward: outward, half: Map3DRoadBridges.half(kind), rise: height,
                                                   grade: Map3DRoadBridges.merged(grade, rise: height, plateau: Float(taper), merge: merge),
                                                   roads: ways.map { ($0.road, $0.index) })
                    end.ways = ways.map { ($0.from, $0.to) }
                    end.plateau = Float(taper)
                    let low = Map3DRoadBridges.key(junction.point.x - reach, junction.point.z - reach)
                    let high = Map3DRoadBridges.key(junction.point.x + reach, junction.point.z + reach)
                    for row in low.row...high.row {
                        for column in low.column...high.column { result.endCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(result.ends.count) }
                    }
                    result.ends.append(end)
                }
            }
        }
    }

    /// Decision 1065 (amending decision 607): where a side street on the
    /// ground meets a ramp (an ``Map3DRoadBridges/End`` or a track-crossing
    /// ``Map3DRoadBridges/Join``) standing 0.5–4.5 m over the ground, lift
    /// that side street alone at the junction to the ramp's height and drop
    /// it back to the ground at 15 % (``Map3DRoadBridges/sideStreetGrade``)
    /// once past the ramp's half-width, following its own bends via ``Map3DRoadBridges/Join/ways``.
    mutating func joinSideStreets(into result: inout Map3DRoadBridges) {
        typealias Point = Map3DBaseMap.Point
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        let grounds = result.grounds
        guard !grounds.isEmpty, !result.ends.isEmpty || !result.joins.isEmpty else { return }
        let pad = Map3DRoadBridges.join
        let band = Map3DRoadBridges.sideStreetRise
        let hasEmbedded = trackCover.pieces.contains(where: \.isEmbedded)
        func hasEmbeddedTrack(_ segments: [(road: Int, index: Int)]) -> Bool {
            guard hasEmbedded else { return false }
            for segment in segments {
                let road = grounds[segment.road]
                let a = road.points[segment.index - 1], b = road.points[segment.index]
                let reach = Double(road.kind.width(ramp: road.isRamp) / 2 + Map3DTrackKind.embeddedWidth / 2)
                let low = Map3DTrackCover.key(x: Float(min(a.x, b.x) - reach), z: Float(min(a.z, b.z) - reach))
                let high = Map3DTrackCover.key(x: Float(max(a.x, b.x) + reach), z: Float(max(a.z, b.z) + reach))
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for track in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                            let piece = trackCover.pieces[track]
                            guard piece.isEmbedded else { continue }
                            let c = Point(x: Double(piece.a.x), z: Double(piece.a.z)), d = Point(x: Double(piece.b.x), z: Double(piece.b.z))
                            if Map3DRoadBridges.nearest(c, a, b).distance <= reach || Map3DRoadBridges.nearest(d, a, b).distance <= reach
                                || Map3DRoadBridges.crossing(a, b, c, d) != nil {
                                return true
                            }
                        }
                    }
                }
            }
            return false
        }
        var best: [String: Map3DRoadBridges.Join] = [:]
        func record(road: Int, at: Double, point: Point, rampRise: Float, rampHalf: Float) {
            guard band.contains(rampRise) else { return }
            let key = "\(road) \(Int((point.x * 2).rounded())) \(Int((point.z * 2).rounded()))"
            if let existing = best[key], existing.height >= rampRise { return }
            let line = grounds[road].points
            guard line.count >= 2 else { return }
            let half = Map3DRoadBridges.half(grounds[road].kind, ramp: grounds[road].isRamp)
            let grade = Map3DRoadBridges.sideStreetGrade(grounds[road].kind)
            let plateau = rampHalf
            let reach = plateau + rampRise / grade
            let limit = Double(reach)
            var segments: [(road: Int, index: Int)] = []
            var ways: [(from: Double, to: Double)] = []
            var visited = Set([road])
            let low = Int(at.rounded(.down)), share = at - Double(low)
            func continueFrom(point endPoint: Point, dir: Point, start: Double) {
                guard start < limit else { return }
                let lowCell = Map3DRoadBridges.key(endPoint.x - pad, endPoint.z - pad)
                let highCell = Map3DRoadBridges.key(endPoint.x + pad, endPoint.z + pad)
                for row in lowCell.row...highCell.row {
                    for column in lowCell.column...highCell.column {
                        for (other, otherIndex) in result.groundPoints[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where !visited.contains(other) {
                            let otherLine = grounds[other].points
                            guard distance(otherLine[otherIndex], endPoint) <= pad else { continue }
                            var aligned = false
                            for neighbor in [otherIndex - 1, otherIndex + 1] where neighbor >= 0 && neighbor < otherLine.count {
                                let dx = otherLine[neighbor].x - otherLine[otherIndex].x
                                let dz = otherLine[neighbor].z - otherLine[otherIndex].z
                                let len = (dx * dx + dz * dz).squareRoot()
                                if len > 0.01, abs((dx * dir.x + dz * dir.z) / len) >= 0.9 { aligned = true; break }
                            }
                            guard aligned else { continue }
                            visited.insert(other)
                            walkBackward(of: other, from: otherIndex, start: start, allowContinue: false)
                            walkForward(of: other, from: otherIndex + 1, start: start, allowContinue: false)
                        }
                    }
                }
            }
            func walkBackward(of current: Int, from index: Int, start: Double, allowContinue: Bool) {
                let pts = grounds[current].points
                var travelled = start
                var i = index
                var lastDir: Point?
                while i >= 1, travelled < limit {
                    let length = distance(pts[i - 1], pts[i])
                    if length > 0.01 { lastDir = Point(x: (pts[i - 1].x - pts[i].x) / length, z: (pts[i - 1].z - pts[i].z) / length) }
                    segments.append((current, i))
                    ways.append((-(travelled + length), -travelled))
                    travelled += length
                    i -= 1
                }
                if allowContinue, i == 0, travelled < limit, let dir = lastDir {
                    continueFrom(point: pts[0], dir: dir, start: travelled)
                }
            }
            func walkForward(of current: Int, from index: Int, start: Double, allowContinue: Bool) {
                let pts = grounds[current].points
                var travelled = start
                var i = index
                var lastDir: Point?
                while i < pts.count, travelled < limit {
                    let length = distance(pts[i - 1], pts[i])
                    if length > 0.01 { lastDir = Point(x: (pts[i].x - pts[i - 1].x) / length, z: (pts[i].z - pts[i - 1].z) / length) }
                    segments.append((current, i))
                    ways.append((travelled, travelled + length))
                    travelled += length
                    i += 1
                }
                if allowContinue, i == pts.count, travelled < limit, let dir = lastDir {
                    continueFrom(point: pts[pts.count - 1], dir: dir, start: travelled)
                }
            }
            if share > 1e-6, low + 1 < line.count {
                let length = distance(line[low], line[low + 1])
                segments.append((road, low + 1))
                ways.append((-share * length, (1 - share) * length))
                walkBackward(of: road, from: low, start: share * length, allowContinue: true)
                walkForward(of: road, from: low + 2, start: (1 - share) * length, allowContinue: true)
            } else {
                let vertex = min(max(Int(at.rounded()), 0), line.count - 1)
                walkBackward(of: road, from: vertex, start: 0, allowContinue: true)
                walkForward(of: road, from: vertex + 1, start: 0, allowContinue: true)
            }
            guard !segments.isEmpty, !hasEmbeddedTrack(segments) else { return }
            var join = Map3DRoadBridges.Join(point: point, along: Point(x: 1, z: 0), half: half, height: rampRise,
                                             plateau: plateau, grade: grade, reach: reach, roads: segments)
            join.ways = ways
            join.isBridge = false
            best[key] = join
        }
        func scan(a: Point, b: Point, rampHalf: Float, skip: Set<Int>, riseAt: (Point) -> Float?) {
            let low = Map3DRoadBridges.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad)
            let high = Map3DRoadBridges.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
            var seenPoints = Set<String>()
            var seenCrossings = Set<String>()
            for row in low.row...high.row {
                for column in low.column...high.column {
                    let key = Map3DScene.ChunkKey(column: column, row: row)
                    for (road, index) in result.groundPoints[key] ?? [] where !skip.contains(road) {
                        let tag = "\(road) \(index)"
                        guard seenPoints.insert(tag).inserted else { continue }
                        let p = grounds[road].points[index]
                        guard Map3DRoadBridges.nearest(p, a, b).distance <= pad, let r = riseAt(p) else { continue }
                        record(road: road, at: Double(index), point: p, rampRise: r, rampHalf: rampHalf)
                    }
                    for (road, index) in result.groundCells[key] ?? [] where !skip.contains(road) {
                        let tag = "\(road) \(index)"
                        guard seenCrossings.insert(tag).inserted else { continue }
                        let points = grounds[road].points
                        guard let share = Map3DRoadBridges.crossing(points[index - 1], points[index], a, b) else { continue }
                        let p = Point(x: points[index - 1].x + (points[index].x - points[index - 1].x) * share,
                                      z: points[index - 1].z + (points[index].z - points[index - 1].z) * share)
                        guard let r = riseAt(p) else { continue }
                        record(road: road, at: Double(index - 1) + share, point: p, rampRise: r, rampHalf: rampHalf)
                    }
                }
            }
        }
        for end in result.ends {
            let skip = Set(end.roads.map(\.road))
            let hasWays = end.ways.count == end.roads.count
            for (slot, segment) in end.roads.enumerated() {
                let rampRoad = grounds[segment.road]
                let a = rampRoad.points[segment.index - 1], b = rampRoad.points[segment.index]
                let dx = b.x - a.x, dz = b.z - a.z, squared = dx * dx + dz * dz
                guard squared > 1e-9 else { continue }
                let rampHalf = Map3DRoadBridges.half(rampRoad.kind, ramp: rampRoad.isRamp)
                let way = hasWays ? end.ways[slot] : nil
                scan(a: a, b: b, rampHalf: rampHalf, skip: skip) { p in
                    let out: Double
                    if let way {
                        let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / squared, 0), 1)
                        out = way.from + (way.to - way.from) * t
                    } else {
                        out = (p.x - end.point.x) * end.outward.x + (p.z - end.point.z) * end.outward.z
                    }
                    guard out >= -1 else { return nil }
                    let fall = Float(max(out, 0)) - end.plateau
                    guard fall <= Map3DRoadBridges.longestRamp else { return nil }
                    return end.rise - end.grade * max(fall, 0)
                }
            }
        }
        let existingJoins = result.joins
        for join in existingJoins {
            let skip = Set(join.roads.map(\.road))
            for segment in join.roads {
                let rampRoad = grounds[segment.road]
                let a = rampRoad.points[segment.index - 1], b = rampRoad.points[segment.index]
                let rampHalf = Map3DRoadBridges.half(rampRoad.kind, ramp: rampRoad.isRamp)
                scan(a: a, b: b, rampHalf: rampHalf, skip: skip) { p in
                    let out = Float(abs((p.x - join.point.x) * join.along.x + (p.z - join.point.z) * join.along.z))
                    guard out <= join.reach else { return nil }
                    return join.height - join.grade * max(0, out - join.plateau) - roadGround(at: p, onDeck: false)
                }
            }
        }
        var joins = best.values.sorted(by: { ($0.point.x, $0.point.z, $0.height) < ($1.point.x, $1.point.z, $1.height) })
        // Decision 1764: a side street lifted where it meets another street
        // on the ground stands a step over it (Taipei Main Station's buses,
        // 3.5 m over a street they turn into, 28 points off after decision
        // 1065). Where the step would be more than
        // ``Map3DRoadBridges/sideStreetStep`` it stays on the ground, as
        // decision 607 had it; other side streets lifted there count at
        // their own height.
        var lifted: [String: [(join: Int, way: (from: Double, to: Double))]] = [:]
        for (number, join) in joins.enumerated() {
            for (segment, way) in zip(join.roads, join.ways) { lifted["\(segment.road) \(segment.index)", default: []].append((number, way)) }
        }
        // Roads a ramp or a deck lifts on its own: their height here is not
        // known yet, so they are not judged.
        var ramps = Set(result.ends.flatMap { $0.roads.map(\.road) })
        ramps.formUnion(existingJoins.flatMap { $0.roads.map(\.road) })
        func rise(of join: Map3DRoadBridges.Join, at out: Double) -> Float {
            max(0, join.height - join.grade * max(0, Float(abs(out)) - join.plateau))
        }
        var kept: [Map3DRoadBridges.Join] = []
        for (number, join) in joins.enumerated() {
            let own = Set(join.roads.map(\.road))
            var steps = false
            for (segment, way) in zip(join.roads, join.ways) {
                let line = grounds[segment.road].points
                let a = line[segment.index - 1], b = line[segment.index]
                guard distance(a, b) > 0.01 else { continue }
                let low = Map3DRoadBridges.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad)
                let high = Map3DRoadBridges.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (other, index) in result.groundCells[Map3DScene.ChunkKey(column: column, row: row)] ?? []
                        where !own.contains(other) && !ramps.contains(other) {
                            let points = grounds[other].points
                            let c = points[index - 1], d = points[index]
                            // Where they meet: shares of this segment and of the other.
                            var meets: [(Double, Double)] = []
                            if let share = Map3DRoadBridges.crossing(a, b, c, d), let there = Map3DRoadBridges.crossing(c, d, a, b) {
                                meets.append((share, there))
                            }
                            // A street ending on it (a T junction).
                            for (end, there) in [(c, 0.0), (d, 1.0)] {
                                let on = Map3DRoadBridges.nearest(end, a, b)
                                if on.distance <= 1 { meets.append((distance(on.point, a) / distance(a, b), there)) }
                            }
                            for (share, there) in meets {
                                let out = way.from + (way.to - way.from) * share
                                guard Float(abs(out)) > join.plateau + 1 else { continue }
                                let otherRise = (lifted["\(other) \(index)"] ?? []).filter { $0.join != number }
                                    .map { rise(of: joins[$0.join], at: $0.way.from + ($0.way.to - $0.way.from) * there) }.max() ?? 0
                                if abs(rise(of: join, at: out) - otherRise) > Map3DRoadBridges.sideStreetStep { steps = true }
                            }
                        }
                    }
                }
            }
            if !steps { kept.append(join) }
        }
        joins = kept
        for join in joins {
            let reach = Double(join.reach + join.half) + 4
            let low = Map3DRoadBridges.key(join.point.x - reach, join.point.z - reach)
            let high = Map3DRoadBridges.key(join.point.x + reach, join.point.z + reach)
            for row in low.row...high.row {
                for column in low.column...high.column {
                    result.joinCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(result.joins.count)
                }
            }
            result.joins.append(join)
        }
    }
}
