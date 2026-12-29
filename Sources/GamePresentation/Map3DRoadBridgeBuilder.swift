import GameCore

extension Map3DScene.Builder {
    /// Decision 391: `map`'s bridges joined into decks, each deck's height
    /// over the drawn ground and what it must clear of the track
    /// (``trackCover``), and where each ends; `frame` places the tallest
    /// freeway bridges.
    mutating func bridgeDecks(of map: Map3DBaseMap, frame: RealWorldFrame?) -> Map3DRoadBridges {
        var result = Map3DRoadBridges()
        let bridges = map.bridges.filter { $0.points.count >= 2 }
        typealias Point = Map3DBaseMap.Point
        // Each bridge's segments by the squares they touch.
        var cells: [Map3DScene.ChunkKey: [(piece: Int, index: Int)]] = [:]
        for (number, bridge) in bridges.enumerated() {
            for index in 1..<bridge.points.count {
                let a = bridge.points[index - 1], b = bridge.points[index], pad = Map3DRoadBridges.join
                let low = Map3DRoadBridges.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad)
                let high = Map3DRoadBridges.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
                for row in low.row...high.row {
                    for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append((number, index)) }
                }
            }
        }
        func others(near p: Point, besides number: Int) -> [Int] {
            var found = Set<Int>()
            for (piece, index) in cells[Map3DRoadBridges.key(p.x, p.z)] ?? [] where piece != number && !found.contains(piece) {
                let points = bridges[piece].points
                if Map3DRoadBridges.nearest(p, points[index - 1], points[index]).distance <= Map3DRoadBridges.join { found.insert(piece) }
            }
            return found.sorted()
        }
        // Bridges whose end meets another join it; an end that meets none
        // is the deck's.
        var parent = Array(bridges.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        var openEnds: [(piece: Int, last: Bool)] = []
        for (number, bridge) in bridges.enumerated() {
            for last in [false, true] {
                let near = others(near: last ? bridge.points[bridge.points.count - 1] : bridge.points[0], besides: number)
                for other in near { parent[root(other)] = root(number) }
                if near.isEmpty { openEnds.append((number, last)) }
            }
        }
        // Decision 822: bridges of a level running side by side (a bridge's
        // carriageways, its scooter lane, mapped apart), their edges
        // ``Map3DRoadBridges/alongside`` apart or less for 30 m or more,
        // are one deck too: the owner's IMG_5324 (華江橋's scooter lane, its
        // ends 4 m from the carriageway's, flat on the river beside its
        // raised deck) and IMG_5323 (parallel decks at different heights).
        for (number, bridge) in bridges.enumerated() {
            let half = Double(Map3DRoadBridges.half(bridge.kind))
            var runs: [Int: Int] = [:]
            var travelled = 0.0
            for (a, b) in zip(bridge.points, bridge.points.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                var along = (10 - travelled.truncatingRemainder(dividingBy: 10)).truncatingRemainder(dividingBy: 10)
                while along <= length {
                    let p = Point(x: a.x + dx * along / length, z: a.z + dz * along / length)
                    let reach = half + Double(Map3DRoadBridges.half(.motorway)) + Map3DRoadBridges.alongside
                    let low = Map3DRoadBridges.key(p.x - reach, p.z - reach), high = Map3DRoadBridges.key(p.x + reach, p.z + reach)
                    var seen = Set<Int>()
                    for row in low.row...high.row {
                        for column in low.column...high.column {
                            for (other, index) in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? []
                            where other > number && bridges[other].level == bridge.level && !seen.contains(other) {
                                let c = bridges[other].points[index - 1], d = bridges[other].points[index]
                                let ex = d.x - c.x, ez = d.z - c.z, span = (ex * ex + ez * ez).squareRoot()
                                guard span > 0.01, abs(ex * dx + ez * dz) / (span * length) >= 0.9 else { continue }
                                let gap = Map3DRoadBridges.nearest(p, c, d).distance - half - Double(Map3DRoadBridges.half(bridges[other].kind))
                                if gap <= Map3DRoadBridges.alongside {
                                    seen.insert(other)
                                    runs[other, default: 0] += 1
                                }
                            }
                        }
                    }
                    along += 10
                }
                travelled += length
            }
            for (other, count) in runs where count >= 4 { parent[root(other)] = root(number) }
        }
        var deckOf: [Int: Int] = [:]
        var members: [[Int]] = []
        for number in bridges.indices {
            let top = root(number)
            if deckOf[top] == nil {
                deckOf[top] = members.count
                members.append([])
            }
            members[deckOf[top]!].append(number)
        }
        // What each deck must clear: the track it crosses, and the tallest
        // freeway bridges' decks.
        var bounds = [[Map3DRoadBridges.Bound]](repeating: [], count: members.count)
        // Decision 391 (後來, HK-ROADS): where each deck spans the track in
        // a cutting. It lies on the ground within ``Map3DRoadBridges/plateau``
        // of one, not all along it: a deck is every bridge joined to it,
        // and 青馬大橋's, with its interchanges at both ends, spans the
        // railway's cutting once on 青衣; the whole of it lost its lifts,
        // and the bridge lay on the sea.
        var overCutting = [[Point]](repeating: [], count: members.count)
        // Where it crosses over something, the track or a lower road: a
        // bridge over nothing else stays at the ground (over water, held
        // up by its own bounds below).
        // One a ``Map3DRoadBridges/liftSpacing`` square, the least of
        // them, whatever order they are found in.
        var crossings = [[Map3DScene.ChunkKey: Point]](repeating: [:], count: members.count)
        func cross(_ deck: Int, at p: Point) {
            let spacing = Map3DRoadBridges.liftSpacing
            let key = Map3DScene.ChunkKey(column: Int((p.x / spacing).rounded(.down)), row: Int((p.z / spacing).rounded(.down)))
            if let kept = crossings[deck][key], (kept.x, kept.z) <= (p.x, p.z) { return }
            crossings[deck][key] = p
        }
        var alongTrack = [[Map3DScene.ChunkKey: Map3DRoadBridges.Bound]](repeating: [:], count: members.count)
        // Decision 2256: where a deck passes under a viaduct (its bound,
        // the height riding over it asks, the bridge's level).
        var passesUnder = [[(bound: Int, over: Float, level: Int)]](repeating: [], count: members.count)
        for (number, bridge) in bridges.enumerated() where !trackCover.isEmpty {
            let deck = deckOf[root(number)]!
            for index in 1..<bridge.points.count {
                let a = bridge.points[index - 1], b = bridge.points[index]
                var seen = Set<Int>()
                // Its width round it: the track it runs along beside its line.
                let pad = Map3DRoadBridges.half(bridge.kind)
                let low = Map3DTrackCover.key(x: Float(min(a.x, b.x)) - pad, z: Float(min(a.z, b.z)) - pad)
                let high = Map3DTrackCover.key(x: Float(max(a.x, b.x)) + pad, z: Float(max(a.z, b.z)) + pad)
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for track in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(track).inserted {
                            let piece = trackCover.pieces[track]
                            // Decision 391 (後來, HK-ROADS): over a viaduct's
                            // track it runs along and rides over, it clears
                            // the track all along, not only where their
                            // lines meet: one hold a ``liftSpacing`` square.
                            if piece.isViaduct, !piece.isTunnel {
                                let middle = Point(x: Double(piece.a.x + piece.b.x) / 2, z: Double(piece.a.z + piece.b.z) / 2)
                                let on = Map3DRoadBridges.nearest(middle, a, b)
                                let bed = (piece.a.y + piece.b.y) / 2 - Self.bedDrop
                                let room = bed - piece.underViaduct - Self.lift(of: bridge.kind) - drawnGround(x: Float(on.point.x), z: Float(on.point.z))
                                if on.distance <= Double(Map3DRoadBridges.half(bridge.kind)),
                                   Map3DRoadBridges.ridesOver(from: a, to: b, level: bridge.level, track: piece, room: room) {
                                    let spacing = Map3DRoadBridges.liftSpacing
                                    let key = Map3DScene.ChunkKey(column: Int((on.point.x / spacing).rounded(.down)), row: Int((on.point.z / spacing).rounded(.down)))
                                    var hold = Map3DRoadBridges.Bound(point: on.point, height: bed + Map3DRoadBridges.overTrack, isFloor: true)
                                    let kept = alongTrack[deck][key]
                                    // The least level of those riding there.
                                    let least = min(kept?.level ?? bridge.level, bridge.level)
                                    if let kept, (kept.height, kept.point.x, kept.point.z) >= (hold.height, hold.point.x, hold.point.z) { hold = kept }
                                    hold.level = least
                                    alongTrack[deck][key] = hold
                                    cross(deck, at: on.point)
                                }
                            }
                            guard !piece.isTunnel,
                                  let share = Map3DRoadBridges.crossing(a, b, Point(x: Double(piece.a.x), z: Double(piece.a.z)),
                                                                        Point(x: Double(piece.b.x), z: Double(piece.b.z))) else { continue }
                            let at = Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
                            // The bed's top there.
                            let length = (piece.b - piece.a).length
                            let t = length > 0 ? Float(((at.x - Double(piece.a.x)) * Double(piece.b.x - piece.a.x) + (at.z - Double(piece.a.z)) * Double(piece.b.z - piece.a.z))
                                / Double(length * length)) : 0
                            let bed = piece.a.y + (piece.b.y - piece.a.y) * min(max(t, 0), 1) - Self.bedDrop
                            let ground = drawnGround(x: Float(at.x), z: Float(at.z))
                            if bed <= ground - Map3DRoadBridges.overTrack {
                                // Decision 375: a cutting it spans at the ground.
                                overCutting[deck].append(at)
                            } else if piece.isViaduct, bed - piece.underViaduct - Self.lift(of: bridge.kind) >= ground,
                                      !Map3DRoadBridges.ridesOver(from: a, to: b, level: bridge.level, track: piece,
                                                                  room: bed - piece.underViaduct - Self.lift(of: bridge.kind) - ground) {
                                // Under a viaduct with room for it over the
                                // ground, it passes under, its surface clear
                                // of the girder, as at both tracks of a pair.
                                passesUnder[deck].append((bounds[deck].count, bed + Map3DRoadBridges.overTrack, bridge.level))
                                bounds[deck].append(.init(point: at, height: bed - piece.underViaduct - Self.lift(of: bridge.kind), isFloor: false))
                            } else {
                                bounds[deck].append(.init(point: at, height: bed + Map3DRoadBridges.overTrack, isFloor: true,
                                                          level: piece.isViaduct ? bridge.level : nil))
                                cross(deck, at: at)
                            }
                        }
                    }
                }
            }
        }
        for deck in members.indices {
            bounds[deck] += alongTrack[deck].sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }.map(\.value)
            // Decision 2256: a bridge riding over one viaduct's track with
            // no room to come down under the next at its grade (the other
            // track of a pair, a hair higher) rides over that too: the
            // ceiling had won, through the first one's trains. And what
            // passes under holds down no bridge of a level riding over.
            let grade = members[deck].map { Map3DRoadBridges.grade(bridges[$0].kind) }.min() ?? 0
            var under = passesUnder[deck]
            var rides = bounds[deck].filter { $0.isFloor && $0.level != nil }
            while let index = under.firstIndex(where: { pass in
                let held = bounds[deck][pass.bound]
                return pass.level > 1 && rides.contains { ride in
                    let dx = ride.point.x - held.point.x, dz = ride.point.z - held.point.z
                    return ride.level! <= pass.level && held.height + grade * Float((dx * dx + dz * dz).squareRoot()) < ride.height
                }
            }) {
                let pass = under.remove(at: index)
                bounds[deck][pass.bound] = .init(point: bounds[deck][pass.bound].point, height: pass.over, isFloor: true, level: pass.level)
                rides.append(bounds[deck][pass.bound])
                cross(deck, at: bounds[deck][pass.bound].point)
            }
            for pass in under { bounds[deck][pass.bound].level = rides.compactMap(\.level).filter { $0 > pass.level }.min() }
        }
        // The lower roads it crosses: a road on the ground or a bridge of a
        // lower level, not where either ends (a junction at its end).
        var ground: [Map3DScene.ChunkKey: [(road: Int, index: Int)]] = [:]
        for (number, road) in map.groundRoads.enumerated() where road.points.count >= 2 {
            let line = road.points, pad = Double(Map3DRoadBridges.half(road.kind))
            for index in 1..<line.count {
                let a = line[index - 1], b = line[index]
                let low = Map3DRoadBridges.key(min(a.x, b.x), min(a.z, b.z)), high = Map3DRoadBridges.key(max(a.x, b.x), max(a.z, b.z))
                for row in low.row...high.row {
                    for column in low.column...high.column { ground[Map3DScene.ChunkKey(column: column, row: row), default: []].append((number, index)) }
                }
                let wide = (low: Map3DRoadBridges.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad), high: Map3DRoadBridges.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad))
                for row in wide.low.row...wide.high.row {
                    for column in wide.low.column...wide.high.column { result.groundCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append((number, index)) }
                }
            }
        }
        result.grounds = map.groundRoads
        for (number, road) in map.groundRoads.enumerated() where road.points.count >= 2 {
            for (index, p) in road.points.enumerated() {
                let pad = Map3DRoadBridges.join
                let low = Map3DRoadBridges.key(p.x - pad, p.z - pad), high = Map3DRoadBridges.key(p.x + pad, p.z + pad)
                for row in low.row...high.row {
                    for column in low.column...high.column { result.groundPoints[Map3DScene.ChunkKey(column: column, row: row), default: []].append((number, index)) }
                }
            }
        }
        let opens = Set(openEnds.map { "\($0.piece) \($0.last)" })
        func apart(_ p: Point, from line: [Point], ends: (first: Bool, last: Bool) = (true, true)) -> Bool {
            func far(_ q: Point) -> Bool { (p.x - q.x) * (p.x - q.x) + (p.z - q.z) * (p.z - q.z) > 4 }
            return (!ends.first || far(line[0])) && (!ends.last || far(line[line.count - 1]))
        }
        for (number, bridge) in bridges.enumerated() {
            let deck = deckOf[root(number)]!
            let ends = (first: opens.contains("\(number) false"), last: opens.contains("\(number) true"))
            for index in 1..<bridge.points.count {
                let a = bridge.points[index - 1], b = bridge.points[index]
                let low = Map3DRoadBridges.key(min(a.x, b.x), min(a.z, b.z)), high = Map3DRoadBridges.key(max(a.x, b.x), max(a.z, b.z))
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        let key = Map3DScene.ChunkKey(column: column, row: row)
                        var lines: [(points: [Point], index: Int)] = (ground[key] ?? []).map { (map.groundRoads[$0.road].points, $0.index) }
                        lines += (cells[key] ?? []).filter { bridges[$0.piece].level < bridge.level }.map { (bridges[$0.piece].points, $0.index) }
                        for (line, at) in lines {
                            guard let share = Map3DRoadBridges.crossing(a, b, line[at - 1], line[at]) else { continue }
                            let p = Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
                            // Decision 607: a road ending under it, not at
                            // one of its points (a junction of the roads
                            // under it), is crossed over all the same.
                            let joined = bridge.points.contains { ($0.x - p.x) * ($0.x - p.x) + ($0.z - p.z) * ($0.z - p.z) <= 4 }
                            if apart(p, from: line) || !joined, apart(p, from: bridge.points, ends: ends) { cross(deck, at: p) }
                        }
                    }
                }
            }
        }
        // Decision 607: over a road running under it, along it (a viaduct
        // over the street it follows), for 30 m or more: lifted all along
        // it, not dipping onto it between its crossings.
        for (number, bridge) in bridges.enumerated() {
            let deck = deckOf[root(number)]!
            let half = Double(bridge.kind.width(ramp: false)) / 2
            var run: [Point] = []
            var travelled = 0.0
            for (a, b) in zip(bridge.points, bridge.points.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                var along = (10 - travelled.truncatingRemainder(dividingBy: 10)).truncatingRemainder(dividingBy: 10)
                while along <= length {
                    let p = Point(x: a.x + dx * along / length, z: a.z + dz * along / length)
                    let key = Map3DRoadBridges.key(p.x, p.z)
                    var lines: [(points: [Point], index: Int, half: Double)] = (ground[key] ?? []).map {
                        (map.groundRoads[$0.road].points, $0.index, Double(map.groundRoads[$0.road].kind.width(ramp: false)) / 2)
                    }
                    lines += (cells[key] ?? []).filter { bridges[$0.piece].level < bridge.level }.map {
                        (bridges[$0.piece].points, $0.index, Double(bridges[$0.piece].kind.width(ramp: false)) / 2)
                    }
                    let under = lines.contains { line, index, other in
                        let c = line[index - 1], d = line[index]
                        let ex = d.x - c.x, ez = d.z - c.z, span = (ex * ex + ez * ez).squareRoot()
                        return span > 0.01 && abs(ex * dx + ez * dz) / (span * length) >= 0.9
                            && Map3DRoadBridges.nearest(p, c, d).distance <= max(half, other)
                    }
                    if under {
                        run.append(p)
                    } else {
                        if run.count >= 4 { run.forEach { cross(deck, at: $0) } }
                        run = []
                    }
                    along += 10
                }
                travelled += length
            }
            if run.count >= 4 { run.forEach { cross(deck, at: $0) } }
        }
        // Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): over water (a sea,
        // a river, a lake, a canal) ``Map3DRoadBridges/overWater`` up, but
        // only over the water: a hold a ``Map3DRoadBridges/wetSquare`` square,
        // level within ``Map3DRoadBridges/wetFlat`` of it, then down at
        // the deck's grade from the bank (a lift held it up 150 m past
        // each bank, over the riverside streets: 台中's interchange over
        // 筏子溪 met its streets at twice as many places). A bridge over a
        // river had lain on the water, in every map.
        var overWater = [[Map3DScene.ChunkKey: (point: Point, level: Int)]](repeating: [:], count: members.count)
        for (number, bridge) in bridges.enumerated() {
            let deck = deckOf[root(number)]!, spacing = Map3DRoadBridges.wetSquare
            for p in Map3DRoadBridges.wideWater(bridge.wet) {
                let key = Map3DScene.ChunkKey(column: Int((p.x / spacing).rounded(.down)), row: Int((p.z / spacing).rounded(.down)))
                if let kept = overWater[deck][key], (kept.level, -kept.point.x, -kept.point.z) >= (bridge.level, -p.x, -p.z) { continue }
                overWater[deck][key] = (p, bridge.level)
            }
        }
        addChannels(under: bridges, others: others, into: &result)
        addJoins(of: map, into: &result)
        if let frame {
            for tall in Map3DRoadBridges.tallestFreewayBridges {
                let world = frame.worldPosition(latitude: tall.latitude, longitude: tall.longitude)
                let p = Point(x: (world.x - originX) / Self.metre, z: (world.y - originY) / Self.metre)
                // The motorway's bridges over it, of the highest level there.
                var near: [(piece: Int, point: Point)] = []
                for (piece, index) in cells[Map3DRoadBridges.key(p.x, p.z)] ?? [] where bridges[piece].kind == .motorway {
                    let points = bridges[piece].points
                    let on = Map3DRoadBridges.nearest(p, points[index - 1], points[index])
                    if on.distance <= 40 { near.append((piece, on.point)) }
                }
                let top = near.map { bridges[$0.piece].level }.max()
                for (piece, point) in near where bridges[piece].level == top {
                    bounds[deckOf[root(piece)]!].append(.init(point: point, height: tall.deck, isFloor: true))
                }
            }
        }
        // Decision 873: a cable-stayed bridge's deck at its real height
        // where its stays carry it (a bridge over a river stands only 6 m up,
        // RIVER-BRIDGE-CLEARANCE, and 淡江大橋 had lain on the water): a hold every 25 m along its middle,
        // level across the bridge and between them, on every deck with a
        // bridge within its corridor. From the bridge's own stations, so a
        // chunk built apart raises it as the whole scene does (its last
        // hold gives way to the ground within ``Map3DBaseMap/bridgeReach``).
        for landmark in suspensionBridges() {
            guard let clearance = landmark.bridge.stays?.road else { continue }
            let channel = landmark.point(along: landmark.span / 2, across: 0)
            let height = drawnGround(x: channel.x, z: channel.z) + clearance
            let reach = Double(Map3DSuspensionBridge.corridor), spacing: Float = 25
            var holds: [Point] = [], raised = Set<Int>()
            var station = landmark.hung.lowerBound
            while station <= landmark.hung.upperBound + 0.01 {
                let at = landmark.point(along: station, across: 0)
                let p = Point(x: Double(at.x), z: Double(at.z))
                holds.append(p)
                let low = Map3DRoadBridges.key(p.x - reach, p.z - reach), high = Map3DRoadBridges.key(p.x + reach, p.z + reach)
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (piece, index) in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                            let points = bridges[piece].points
                            if Map3DRoadBridges.nearest(p, points[index - 1], points[index]).distance <= reach { raised.insert(deckOf[root(piece)]!) }
                        }
                    }
                }
                station += spacing
            }
            for deck in raised.sorted() {
                bounds[deck] += holds.map { .init(point: $0, height: height, isFloor: true, flat: Float(reach) + spacing / 2) }
            }
        }
        // Decision 944: a landmark bridge's deck (關渡大橋's arches) carries
        // the road a little over its top, as decision 873 holds 淡江大橋's:
        // holds every 25 m along its middle, each level for 42.5 m round
        // it, so the last stands at the model's ends; then the road gives
        // way at its grade. Over the water at the model's middle, where the
        // landmark is set (``Map3DLandmarkRegistration/sink``), so a chunk
        // built apart finds the same height.
        let arches = archBridges()
        for arch in arches {
            let reach = Double(Map3DSuspensionBridge.corridor), spacing: Float = 25
            let flat = Float(reach) + spacing / 2, last = arch.deck.half - flat
            // Decision 1033: a long bridge's on the lowest ground under its piers.
            let water = foot(of: arch)
            var holds: [Point] = [], raised: [Int: Map3DBaseMap.RoadKind] = [:]
            let count = Int((2 * last / spacing).rounded(.up))
            for step in 0...count {
                let at = arch.point(along: -last + 2 * last * Float(step) / Float(max(count, 1)))
                let p = Point(x: Double(at.x), z: Double(at.z))
                holds.append(p)
                let low = Map3DRoadBridges.key(p.x - reach, p.z - reach), high = Map3DRoadBridges.key(p.x + reach, p.z + reach)
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (piece, index) in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                            let points = bridges[piece].points
                            guard Map3DRoadBridges.nearest(p, points[index - 1], points[index]).distance <= reach else { continue }
                            let deck = deckOf[root(piece)]!, kind = bridges[piece].kind
                            if (raised[deck]?.rawValue ?? -1) < kind.rawValue { raised[deck] = kind }
                        }
                    }
                }
            }
            for (deck, kind) in raised.sorted(by: { $0.key < $1.key }) {
                // The road's top is its rise over the ground and its kind's lift.
                let height = water + arch.deck.top + Map3DArchBridgeDeck.roadOver - Self.lift(of: kind)
                bounds[deck] += holds.map { .init(point: $0, height: height, isFloor: true, flat: flat) }
            }
        }
        // Decision 2256: the reference deck points of Taiwan's elevated
        // roads by its bridges (``Map3DRoadOverpassControlPoints``): on a
        // main road's bridge of the highest level there, at most as high
        // as its own level, the highest one a ``liftSpacing`` square.
        var carried = [[Map3DScene.ChunkKey: (point: Point, rise: Float)]](repeating: [:], count: members.count)
        if let frame, let around = Self.coordinates(of: bridges.map(\.points), frame: frame, originX: originX, originY: originY) {
            for control in Map3DRoadOverpassControlPoints.points(latitudes: around.latitudes, longitudes: around.longitudes) {
                let world = frame.worldPosition(latitude: control.latitude, longitude: control.longitude)
                let p = Point(x: (world.x - originX) / Self.metre, z: (world.y - originY) / Self.metre)
                var best: (level: Int, distance: Double, piece: Int, point: Point)?
                for (piece, index) in cells[Map3DRoadBridges.key(p.x, p.z)] ?? [] {
                    let points = bridges[piece].points
                    let on = Map3DRoadBridges.nearest(p, points[index - 1], points[index])
                    guard on.distance <= Map3DRoadBridges.controlReach else { continue }
                    if let best, (-best.level, best.distance, best.piece) <= (-bridges[piece].level, on.distance, piece) { continue }
                    best = (bridges[piece].level, on.distance, piece, on.point)
                }
                guard let best, !bridges[best.piece].isRamp else { continue }
                let rise = min(control.rise, Map3DRoadBridges.rise(ofLevel: best.level)), spacing = Map3DRoadBridges.liftSpacing
                let key = Map3DScene.ChunkKey(column: Int((best.point.x / spacing).rounded(.down)), row: Int((best.point.z / spacing).rounded(.down)))
                let deck = deckOf[root(best.piece)]!
                if let kept = carried[deck][key], (kept.rise, kept.point.x, kept.point.z) >= (rise, best.point.x, best.point.z) { continue }
                carried[deck][key] = (best.point, rise)
            }
        }
        for (deck, numbers) in members.enumerated() {
            let length = numbers.reduce(0.0) { total, number in
                zip(bridges[number].points, bridges[number].points.dropFirst()).reduce(total) { sum, step in
                    sum + ((step.1.x - step.0.x) * (step.1.x - step.0.x) + (step.1.z - step.0.z) * (step.1.z - step.0.z)).squareRoot()
                }
            }
            let level = numbers.map { bridges[$0].level }.max() ?? 1
            let kind = numbers.map { bridges[$0].kind }.max { $0.rawValue < $1.rawValue } ?? .minor
            let rise = Map3DRoadBridges.rise(ofLevel: level)
            let cuttings = overCutting[deck], near = Double(Map3DRoadBridges.plateau) * Double(Map3DRoadBridges.plateau)
            if length >= Map3DRoadBridges.culvert {
                for (_, wet) in overWater[deck].sorted(by: { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) })
                    where !arches.contains(where: { $0.covers(x: Float(wet.point.x), z: Float(wet.point.z)) }) {
                    let ground = drawnGround(x: Float(wet.point.x), z: Float(wet.point.z))
                    bounds[deck].append(.init(point: wet.point, height: ground + Map3DRoadBridges.overWater, isFloor: true,
                                              flat: Map3DRoadBridges.wetFlat))
                }
            }
            let lifts = length < Map3DRoadBridges.culvert ? [] : crossings[deck].sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }
                .filter { lift in !cuttings.contains { ($0.x - lift.value.x) * ($0.x - lift.value.x) + ($0.z - lift.value.z) * ($0.z - lift.value.z) <= near } }
                .map { (point: $0.value, rise: rise, base: drawnGround(x: Float($0.value.x), z: Float($0.value.z))) }
                // Decision 1033: on a landmark bridge the deck's own
                // height holds, not a crossing's (西螺大橋's 8.5 m over the
                // riverside road at its north bank).
                .filter { lift in !arches.contains { $0.covers(x: Float(lift.point.x), z: Float(lift.point.z)) } }
            // Decision 2256: nor a reference point on either.
            let controls = length < Map3DRoadBridges.culvert ? [] : carried[deck].sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }
                .map { (point: $0.value.point, rise: $0.value.rise, base: drawnGround(x: Float($0.value.point.x), z: Float($0.value.point.z))) }
                .filter { held in !cuttings.contains { ($0.x - held.point.x) * ($0.x - held.point.x) + ($0.z - held.point.z) * ($0.z - held.point.z) <= near } }
                .filter { held in !arches.contains { $0.covers(x: Float(held.point.x), z: Float(held.point.z)) } }
            result.decks.append(.init(lifts: lifts, grade: Map3DRoadBridges.grade(kind), bounds: bounds[deck], controls: controls))
        }
        result.pieces = bridges.enumerated().map { number, bridge in
            .init(kind: bridge.kind, points: bridge.points, deck: deckOf[root(number)]!, isRamp: bridge.isRamp,
                  level: min(max(bridge.level, 1), Map3DRoadBridges.maxLevel))
        }
        result.segments = cells
        for (number, last) in openEnds {
            if last { result.pieces[number].opens.last = true } else { result.pieces[number].opens.first = true }
        }
        // Decision 822 (後來三): a bridge of a lower level than a higher
        // one of its deck, ending on the higher one's surface (三重's
        // approaches to 忠孝橋 and 台北橋: the scooter lane's and the
        // street's bridges, `layer` 1, end beside the trunk's viaduct,
        // `layer` 2–4, which goes on), comes down inside itself as a link
        // road does: it ramped on from its end at the deck's height, over
        // the streets under the viaduct, 1–6 m beneath it.
        var turned = Set<Int>()
        for (number, last) in openEnds where !bridges[number].isRamp {
            let bridge = bridges[number], deck = deckOf[root(number)]!
            let end = last ? bridge.points[bridge.points.count - 1] : bridge.points[0]
            let half = Double(Map3DRoadBridges.half(bridge.kind))
            let reach = half + Double(Map3DRoadBridges.half(.motorway))
            let low = Map3DRoadBridges.key(end.x - reach, end.z - reach), high = Map3DRoadBridges.key(end.x + reach, end.z + reach)
            var under = false
            for row in low.row...high.row where !under {
                for column in low.column...high.column where !under {
                    for (other, index) in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                        let higher = bridges[other]
                        guard higher.level > bridge.level, !higher.isRamp, deckOf[root(other)] == deck else { continue }
                        let a = higher.points[index - 1], b = higher.points[index]
                        let dx = b.x - a.x, dz = b.z - a.z, span = dx * dx + dz * dz
                        guard span > 1e-6 else { continue }
                        // Beside it, not past one of its ends.
                        let share = ((end.x - a.x) * dx + (end.z - a.z) * dz) / span
                        guard share >= 0, share <= 1 else { continue }
                        if Map3DRoadBridges.nearest(end, a, b).distance < half + Double(Map3DRoadBridges.half(higher.kind)) {
                            under = true
                            break
                        }
                    }
                }
            }
            // ROAD-LAYER-HEIGHT: one crossing under a higher bridge of its
            // deck where it comes down (忠孝橋's east end under 市民大道's
            // viaduct) does so too: it stands at its own level there, a
            // storey under the higher one (``levelHeights(into:others:)``).
            if under {
                result.pieces[number].isRamp = true
                turned.insert(number)
            }
        }
        for (number, last) in openEnds {
            let piece = result.pieces[number]
            let end = last ? piece.points[piece.points.count - 1] : piece.points[0]
            // Over the drawn ground or the bed the road on from it runs on,
            // the lower: it is asked for over either.
            var ground = drawnGround(x: Float(end.x), z: Float(end.z))
            if !state.roadBed.isEmpty { ground = min(ground, roadGround(at: end, onDeck: false)) }
            result.decks[piece.deck].limits.append((end, max(ground, Self.liftedHeights(result.decks[piece.deck], at: end, ground: ground).relative)))
        }
        // And where it stands as high as it may, the lowest a
        // ``Map3DRoadBridges/liftSpacing`` square.
        var capped = [[Map3DScene.ChunkKey: (point: Point, height: Float)]](repeating: [:], count: result.decks.count)
        for piece in result.pieces where !result.decks[piece.deck].lifts.isEmpty || !result.decks[piece.deck].controls.isEmpty {
            let length = zip(piece.points, piece.points.dropFirst()).reduce(0.0) { $0 + (($1.1.x - $1.0.x) * ($1.1.x - $1.0.x) + ($1.1.z - $1.0.z) * ($1.1.z - $1.0.z)).squareRoot() }
            var along = 0.0
            while along <= length {
                defer { along += Map3DRoadBridges.wetSquare }
                let p = piece.point(along: along), ground = drawnGround(x: Float(p.x), z: Float(p.z)), height = ground + Map3DRoadBridges.absoluteCap
                let lifted = Self.liftedHeights(result.decks[piece.deck], at: p, ground: ground)
                guard lifted.absolute > height, lifted.relative < height else { continue }
                let spacing = Map3DRoadBridges.liftSpacing
                let key = Map3DScene.ChunkKey(column: Int((p.x / spacing).rounded(.down)), row: Int((p.z / spacing).rounded(.down)))
                if let kept = capped[piece.deck][key], (kept.height, kept.point.x, kept.point.z) <= (height, p.x, p.z) { continue }
                capped[piece.deck][key] = (p, height)
            }
        }
        for deck in capped.indices {
            result.decks[deck].limits += capped[deck].sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }.map(\.value)
        }
        rampDistances(into: &result, turned: turned, others: others)
        // ELEVATED-ROAD-HEIGHT: the ends of each deck's highest bridges
        // first, whose heights the lower ones are lifted to meet, then
        // the lower ones' own.
        var highest: [Int: Int] = [:]
        for piece in result.pieces { highest[piece.deck] = max(highest[piece.deck] ?? 0, piece.level) }
        endDips(into: &result, ends: openEnds.filter { result.pieces[$0.piece].level == highest[result.pieces[$0.piece].deck] }, others: others)
        levelHeights(into: &result, others: others)
        endDips(into: &result, ends: openEnds.filter { result.pieces[$0.piece].level != highest[result.pieces[$0.piece].deck] }, others: others)
        levelLinks(into: &result, others: others)
        for (number, last) in openEnds {
            let points = bridges[number].points
            let end = last ? points[points.count - 1] : points[0], inner = last ? points[points.count - 2] : points[1]
            let dx = end.x - inner.x, dz = end.z - inner.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 1e-6 else { continue }
            let groundBed = state.roadBed.isEmpty ? drawnGround(x: Float(end.x), z: Float(end.z)) : roadGround(at: end, onDeck: false)
            let rise = pieceRise(result, piece: number, at: end, ground: groundBed)
            guard rise > 0.05 else { continue }
            let kind = bridges[number].kind
            // RAMP-GRADE: a link road's at its ramp's grade.
            let grade = result.pieces[number].isRamp ? Map3DRoadBridges.rampGrade(kind) : Map3DRoadBridges.grade(kind)
            let outward = Point(x: dx / length, z: dz / length)
            // Decision 822: a road running on from the end under a deck at
            // the end's height stays at it while it lies there, as one
            // leaving a raised road at a junction does (decision 607): it
            // ramped down under the deck, a slab 1–4 m beneath it (the
            // owner's IMG_5323, 忠孝橋's east end and 台北橋's in 三重).
            let level = Double(levelRun(from: end, outward: outward, rise: rise, reach: Double(rise / grade), in: result))
            let reach = Double(min(rise / grade, Map3DRoadBridges.longestRamp) + Map3DRoadBridges.half(kind)) + 4 + level
            let low = Map3DRoadBridges.key(end.x - reach, end.z - reach), high = Map3DRoadBridges.key(end.x + reach, end.z + reach)
            for row in low.row...high.row {
                for column in low.column...high.column { result.endCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(result.ends.count) }
            }
            // ROAD-STACK-RAMP: by the way along them, round their bends.
            let (ways, merge) = result.rampWays(from: end, axis: outward, reach: reach)
            var made = Map3DRoadBridges.End(point: end, outward: outward, half: Map3DRoadBridges.half(kind), rise: rise,
                                            grade: Map3DRoadBridges.merged(grade, rise: rise, plateau: Float(level), merge: merge),
                                            plateau: Float(level), roads: ways.map { ($0.road, $0.index) })
            made.ways = ways.map { ($0.from, $0.to) }
            result.ends.append(made)
        }
        spreadRamps(into: &result)
        joinSideStreets(into: &result)
        // Decision 2342 (ELEVATED-ROAD-PARAPET-LAMPS): the lights on the
        // decks' parapets, each deck now at its height.
        state.roadBridges = result
        addRoadParapetLamps(map.roads)
        return result
    }

    /// Decision 2256: the latitudes and longitudes `lines` of a scene reach
    /// over, `nil` with no points.
    static func coordinates(of lines: [[Map3DBaseMap.Point]], frame: RealWorldFrame, originX: Double, originY: Double)
        -> (latitudes: ClosedRange<Double>, longitudes: ClosedRange<Double>)? {
        let points = lines.joined()
        guard let first = points.first else { return nil }
        var low = first, high = first
        for p in points {
            low = .init(x: min(low.x, p.x), z: min(low.z, p.z))
            high = .init(x: max(high.x, p.x), z: max(high.z, p.z))
        }
        let corners = [(low.x, low.z), (low.x, high.z), (high.x, low.z), (high.x, high.z)].map {
            frame.coordinate(worldX: originX + $0.0 * metre, worldY: originY + $0.1 * metre)
        }
        let latitudes = corners.map(\.latitude), longitudes = corners.map(\.longitude)
        return (latitudes.min()!...latitudes.max()!, longitudes.min()!...longitudes.max()!)
    }

    /// Decision 2384: the narrow water under `bridges`
    /// (``Map3DRoadBridges/channels``): each run from half a spacing before
    /// its first point over water to half a spacing past its last. A run
    /// cut where a tile ends is counted whole: what a bridge joined end to
    /// end (`others`) has of the same water is added to it, so a river's
    /// piers beside a tile's edge stay.
    func addChannels(under bridges: [Map3DBaseMap.Bridge], others: (Map3DBaseMap.Point, Int) -> [Int], into result: inout Map3DRoadBridges) {
        typealias Point = Map3DBaseMap.Point
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        let step = Map3DBaseMap.wetSpacing
        /// How far the water at `end` goes on along the bridges met there,
        /// metres, no further than makes it wide.
        func goesOn(past end: Point, of number: Int, seen: Set<Int>) -> Double {
            var most = 0.0
            for other in others(end, number) where !seen.contains(other) {
                let points = bridges[other].points, runs = Map3DRoadBridges.waterRuns(bridges[other].wet)
                let first = distance(points[0], end) <= Map3DRoadBridges.join, last = distance(points[points.count - 1], end) <= Map3DRoadBridges.join
                guard first || last, let run = first ? runs.first : runs.last,
                      distance(first ? run[0] : run[run.count - 1], end) < step else { continue }
                var length = Double(run.count) * step
                let far = first ? points[points.count - 1] : points[0]
                if length <= Map3DRoadBridges.narrowWater, distance(first ? run[run.count - 1] : run[0], far) < step {
                    length += goesOn(past: far, of: other, seen: seen.union([other]))
                }
                most = max(most, length)
            }
            return most
        }
        for (number, bridge) in bridges.enumerated() {
            let points = bridge.points
            for run in Map3DRoadBridges.waterRuns(Map3DRoadBridges.narrowWater(bridge.wet)) {
                var length = Double(run.count) * step
                for (wet, end) in [(run[0], points[0]), (run[run.count - 1], points[points.count - 1])] where distance(wet, end) < step {
                    length += goesOn(past: end, of: number, seen: [number])
                }
                guard length <= Map3DRoadBridges.narrowWater else { continue }
                // Along the bridge's own line, round its bends.
                let piece = Map3DRoadBridges.Piece(kind: bridge.kind, points: points, deck: 0)
                let from = piece.travelled(to: run[0]) - step / 2, to = piece.travelled(to: run[run.count - 1]) + step / 2
                var travelled = 0.0
                for (a, b) in zip(points, points.dropFirst()) {
                    let span = distance(a, b)
                    defer { travelled += span }
                    let low = max(from - travelled, 0), high = min(to - travelled, span)
                    guard span > 1e-6, high > low else { continue }
                    func at(_ along: Double) -> Point { Point(x: a.x + (b.x - a.x) * along / span, z: a.z + (b.z - a.z) * along / span) }
                    let channel = Map3DRoadBridges.Channel(a: at(low), b: at(high))
                    let pad = Map3DRoadBridges.channelSide + Double(Map3DRoadBridgePiers.widestReach)
                    let west = Map3DRoadBridges.key(min(channel.a.x, channel.b.x) - pad, min(channel.a.z, channel.b.z) - pad)
                    let east = Map3DRoadBridges.key(max(channel.a.x, channel.b.x) + pad, max(channel.a.z, channel.b.z) + pad)
                    for row in west.row...east.row {
                        for column in west.column...east.column {
                            result.channels[Map3DScene.ChunkKey(column: column, row: row), default: []].append(channel)
                        }
                    }
                }
            }
        }
    }

    /// Decision 822: how far out from a deck's end at `end`, along level
    /// unit `outward`, the line lies on a deck of `bridges` standing
    /// within ``levelGap`` of `rise` over the ground, metres, looked at
    /// every 2 m up to `reach` and given up 20 m past the last found; 0
    /// where it leaves the decks at once, and where it runs on along one
    /// past ``Map3DRoadBridges/longestLevel`` (a street under a viaduct
    /// the end's ramp meets, not a road leaving it).
    mutating func levelRun(from end: Map3DBaseMap.Point, outward: Map3DBaseMap.Point, rise: Float, reach: Double,
                           in bridges: Map3DRoadBridges) -> Float {
        var last = 0.0
        var out = 2.0
        while out <= min(reach, Map3DRoadBridges.longestLevel + 2), out - last <= 20 {
            defer { out += 2 }
            let p = Map3DBaseMap.Point(x: end.x + outward.x * out, z: end.z + outward.z * out)
            for (number, index) in bridges.segments[Map3DRoadBridges.key(p.x, p.z)] ?? [] {
                let piece = bridges.pieces[number]
                let a = piece.points[index - 1], b = piece.points[index]
                guard Map3DRoadBridges.nearest(p, a, b).distance <= Double(Map3DRoadBridges.half(piece.kind)) + 0.5 else { continue }
                let dx = b.x - a.x, dz = b.z - a.z, length = dx * dx + dz * dz
                let share = length > 0 ? ((p.x - a.x) * dx + (p.z - a.z) * dz) / length : 0.5
                if share < 0 && index == 1 && piece.opens.first || share > 1 && index == piece.points.count - 1 && piece.opens.last { continue }
                guard abs(pieceRise(bridges, piece: number, at: p, ground: roadGround(at: p, onDeck: false)) - rise) < Map3DRoadBridges.levelGap else { continue }
                last = out
                break
            }
        }
        return last > Map3DRoadBridges.longestLevel ? 0 : Float(last)
    }

    /// Decision 391 (續篇二, HANDOFF §4.12 第 6 點): where each road on the
    /// ground of `map` crosses the track out of a tunnel more than 30° off it, on an
    /// embankment or in a cutting, the road lifted over it: its way the
    /// height a deck over the track takes (``Map3DRoadBridges/overTrack``
    /// over the bed), across the bed or the cutting and a little more,
    /// then down at its grade. Over a cutting deep enough already (decision
    /// 375), under a viaduct and on the level, it stays.
    mutating func addJoins(of map: Map3DBaseMap, into result: inout Map3DRoadBridges) {
        typealias Point = Map3DBaseMap.Point
        guard !trackCover.isEmpty else { return }
        var found: [Map3DRoadBridges.Join] = []
        var openings: [(point: Point, half: Float)] = []
        for (number, road) in map.groundRoads.enumerated() where road.points.count >= 2 {
            let line = road.points
            for index in 1..<line.count {
                let a = line[index - 1], b = line[index]
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                var seen = Set<Int>()
                let low = Map3DTrackCover.key(x: Float(min(a.x, b.x)), z: Float(min(a.z, b.z)))
                let high = Map3DTrackCover.key(x: Float(max(a.x, b.x)), z: Float(max(a.z, b.z)))
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for track in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(track).inserted {
                            let piece = trackCover.pieces[track]
                            guard !piece.isTunnel else { continue }
                            let c = Point(x: Double(piece.a.x), z: Double(piece.a.z)), d = Point(x: Double(piece.b.x), z: Double(piece.b.z))
                            guard let share = Map3DRoadBridges.crossing(a, b, c, d) else { continue }
                            let at = Point(x: a.x + dx * share, z: a.z + dz * share)
                            // Not where the road ends: it meets the track there.
                            func far(_ q: Point) -> Bool { (at.x - q.x) * (at.x - q.x) + (at.z - q.z) * (at.z - q.z) > 4 }
                            guard far(line[0]), far(line[line.count - 1]) else { continue }
                            let trackLength = (piece.b - piece.a).length
                            let sine = trackLength > 0
                                ? Float(abs(dx * Double(piece.b.z - piece.a.z) - dz * Double(piece.b.x - piece.a.x)) / length) / trackLength : 0
                            let t = trackLength > 0 ? Float(((at.x - c.x) * (d.x - c.x) + (at.z - c.z) * (d.z - c.z)) / Double(trackLength * trackLength)) : 0
                            let rail = piece.a.y + (piece.b.y - piece.a.y) * min(max(t, 0), 1), bed = rail - Self.bedDrop
                            // Decision 1196: embedded ground tram tracks within
                            // flush range of the roadbed flush directly onto the
                            // street surface, so crossing roads stay at grade
                            // rather than building cutting/embankment overpasses.
                            if piece.isEmbedded && !piece.isViaduct && !state.roadBed.isEmpty {
                                let roadTop = roadGround(at: at, onDeck: false) + Self.lift(of: road.kind)
                                if abs(rail - roadTop) < Self.embeddedFlushReach {
                                    result.crossings[.level, default: 0] += 1
                                    continue
                                }
                            }
                            // Decision 1051: ruled in ``Map3DCrossings``.
                            let surface = sine >= 0.5 ? drawnGround(x: Float(at.x), z: Float(at.z)) : .nan
                            var crossing = Map3DCrossings.roadMeetsTrack(sine: sine, viaduct: piece.isViaduct, bed: bed, ground: surface,
                                                                         roadLift: Self.lift(of: road.kind)) {
                                trackCover.trenches.piece(at: at) != nil
                            }
                            defer {
                                result.crossings[crossing, default: 0] += 1
                                if crossing != .alongside { result.meetings.append(.init(crossing: crossing, point: at, rail: rail, ground: surface)) }
                            }
                            // How far across the track's ground it takes,
                            // metres, either side of its middle.
                            let across: Float
                            switch crossing {
                            case .alongside, .underViaduct, .overDeepCutting, .level: continue
                            case .overCutting: across = Map3DCrossings.trenchRim(bed: bed, ground: surface)
                            case .overEmbankment: across = Self.bedBottom / 2 + min(bed - surface, 4.7)
                            case .underEmbankment:
                                // Room under it: the bank opens over the
                                // road's width (its slant across the
                                // bank's) and a metre each side.
                                let bank = Self.bedBottom / 2 + min(bed - surface, 4.7)
                                let cosine = (1 - sine * sine).squareRoot()
                                let middle = Map3DRoadBridges.nearest(at, c, d).point
                                openings.append((middle, (Map3DRoadBridges.half(road.kind) + 1) / sine + bank * cosine / sine))
                                continue
                            }
                            let half = Map3DRoadBridges.half(road.kind), grade = Map3DRoadBridges.grade(road.kind)
                            // Its deck clear of the track's ground, its own
                            // width's slant included.
                            let plateau = (across + 2) / sine + half * (1 - sine * sine).squareRoot() / sine
                            // Never a reach backwards (the cells below would
                            // run from high to low and trap).
                            guard plateau.isFinite, plateau > 0 else { crossing = .level; continue }
                            // Clear of the rails all under it: the line's
                            // highest within the plateau, as it climbs.
                            var highest = bed
                            let reachLow = Map3DTrackCover.key(x: Float(at.x) - plateau, z: Float(at.z) - plateau)
                            let reachHigh = Map3DTrackCover.key(x: Float(at.x) + plateau, z: Float(at.z) + plateau)
                            for row in reachLow.row...reachHigh.row {
                                for column in reachLow.column...reachHigh.column {
                                    for other in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                                        let near = trackCover.pieces[other]
                                        guard !near.isTunnel, !near.isViaduct,
                                              Map3DRoadBridges.nearest(at, Point(x: Double(near.a.x), z: Double(near.a.z)),
                                                                       Point(x: Double(near.b.x), z: Double(near.b.z))).distance <= Double(plateau) else { continue }
                                        for y in [near.a.y, near.b.y] where abs(y - Self.bedDrop - bed) < 2 { highest = max(highest, y - Self.bedDrop) }
                                    }
                                }
                            }
                            let height = highest + Map3DRoadBridges.overTrack
                            var join = Map3DRoadBridges.Join(point: at, along: Point(x: dx / length, z: dz / length), half: half, height: height,
                                                             plateau: plateau, grade: grade,
                                                             reach: plateau + min((height - surface) / grade, Map3DRoadBridges.longestRamp))
                            join.roads = result.runOn(from: at, axis: join.along, reach: Double(join.reach), first: [number])
                            // Decision 1059: no deck where its way up or down
                            // would pass under a viaduct with less than a
                            // road's room: the bank opens over the road
                            // instead, and the road stays on the ground.
                            if crossing == .overEmbankment, liftedUnderViaduct(join, of: map) {
                                crossing = .underEmbankment
                                let bank = Self.bedBottom / 2 + min(bed - surface, 4.7)
                                let cosine = (1 - sine * sine).squareRoot()
                                let middle = Map3DRoadBridges.nearest(at, c, d).point
                                openings.append((middle, (Map3DRoadBridges.half(road.kind) + 1) / sine + bank * cosine / sine))
                                continue
                            }
                            found.append(join)
                        }
                    }
                }
            }
        }
        // In one order whatever order the roads came in (a road's highest
        // join wins where they meet, so the order changes nothing drawn).
        for join in found.sorted(by: { ($0.point.x, $0.point.z, $0.height) < ($1.point.x, $1.point.z, $1.height) }) {
            let reach = Double(join.reach + join.half) + 4
            let low = Map3DRoadBridges.key(join.point.x - reach, join.point.z - reach), high = Map3DRoadBridges.key(join.point.x + reach, join.point.z + reach)
            for row in low.row...high.row {
                for column in low.column...high.column { result.joinCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(result.joins.count) }
            }
            result.joins.append(join)
        }
        result.openings = openings.sorted { ($0.point.x, $0.point.z, $0.half) < ($1.point.x, $1.point.z, $1.half) }
    }

    /// Decision 1059: whether a road lifted by `join` over the track would
    /// pass under a viaduct of the company's with less than a road's room
    /// (``Map3DTrackCover/Piece/underViaduct``) anywhere it is still off
    /// the ground: on its plateau or on its way down at its grade.
    mutating func liftedUnderViaduct(_ join: Map3DRoadBridges.Join, of map: Map3DBaseMap) -> Bool {
        typealias Point = Map3DBaseMap.Point
        for (road, index) in join.roads {
            let line = map.groundRoads[road].points
            guard line.indices.contains(index), index > 0 else { continue }
            let a = line[index - 1], b = line[index]
            let low = Map3DTrackCover.key(x: Float(min(a.x, b.x)), z: Float(min(a.z, b.z)))
            let high = Map3DTrackCover.key(x: Float(max(a.x, b.x)), z: Float(max(a.z, b.z)))
            for row in low.row...high.row {
                for column in low.column...high.column {
                    for track in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                        let piece = trackCover.pieces[track]
                        guard piece.isViaduct, !piece.isTunnel else { continue }
                        let c = Point(x: Double(piece.a.x), z: Double(piece.a.z)), d = Point(x: Double(piece.b.x), z: Double(piece.b.z))
                        guard let share = Map3DRoadBridges.crossing(a, b, c, d) else { continue }
                        let at = Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
                        let away = Float(((at.x - join.point.x) * (at.x - join.point.x) + (at.z - join.point.z) * (at.z - join.point.z)).squareRoot())
                        let ground = drawnGround(x: Float(at.x), z: Float(at.z))
                        let lifted = join.height - join.grade * max(0, away - join.plateau)
                        guard lifted > ground + 0.3 else { continue }
                        let length = (piece.b - piece.a).length
                        let t = length > 0 ? Float(((at.x - c.x) * (d.x - c.x) + (at.z - c.z) * (d.z - c.z)) / Double(length * length)) : 0
                        let rail = piece.a.y + (piece.b.y - piece.a.y) * min(max(t, 0), 1)
                        if rail - Self.bedDrop - piece.underViaduct - Self.lift(of: map.groundRoads[road].kind) < lifted { return true }
                    }
                }
            }
        }
        return false
    }

    /// Decision 391: how far `deck` stands over the drawn ground at `p`,
    /// metres: lifted where it crosses over, up to what it must clear and
    /// under what it must keep, giving way at its grade; never under the
    /// ground.
    /// Decision 865: over `ground` when given, the deck's bed there.
    /// Decision 2384: over the bed when not, not the ground drawn there: held
    /// at a height over the sea it stands another height over each. A road
    /// running on from its end asks over its own bed; planned over the drawn
    /// ground it started 2.2 m under the deck in a cutting (熊本).
    /// Decision 2256: as a bridge of `level` of it stands, not held down
    /// by what the lower ones pass under (``Map3DRoadBridges/Bound/level``).
    /// Decision 2384: what lifts it holds it at its height over the sea,
    /// from the ground at the lift itself (`absolute`), so a viaduct on a
    /// hillside runs level and does not climb and fall with the ground
    /// under it (`relative`, its height until then). It stands no more than
    /// ``Map3DRoadBridges/absoluteCap`` over the ground where it did not
    /// before, and where it stood on its own height it comes down no lower
    /// than ``Map3DRoadBridges/absoluteKeep``. On level ground the two are one.
    /// Where a bridge of it ends it stands no higher than it did, and it
    /// leaves the cap at its grade (``Map3DRoadBridges/Deck/limits``). `overGround` asks for its height
    /// until then alone.
    mutating func deckRise(_ deck: Map3DRoadBridges.Deck, at p: Map3DBaseMap.Point, level: Int, ground known: Float? = nil, overGround: Bool = false) -> Float {
        let ground = known ?? roadGround(at: p, onDeck: true)
        var (relative, absolute) = Self.liftedHeights(deck, at: p, ground: ground)
        for limit in deck.limits {
            let distance = Float(((p.x - limit.point.x) * (p.x - limit.point.x) + (p.z - limit.point.z) * (p.z - limit.point.z)).squareRoot())
            absolute = min(absolute, max(relative, limit.height + deck.grade * distance))
        }
        var height = max(ground, min(absolute, ground + max(Map3DRoadBridges.absoluteCap, relative - ground)))
        height = max(height, min(relative, ground + Map3DRoadBridges.absoluteKeep))
        if overGround { height = max(ground, relative) }
        for bound in deck.bounds where bound.isFloor {
            let distance = Float(((p.x - bound.point.x) * (p.x - bound.point.x) + (p.z - bound.point.z) * (p.z - bound.point.z)).squareRoot())
            height = max(height, bound.height - deck.grade * max(0, distance - bound.flat))
        }
        for bound in deck.bounds where !bound.isFloor && level < bound.level ?? .max {
            let distance = Float(((p.x - bound.point.x) * (p.x - bound.point.x) + (p.z - bound.point.z) * (p.z - bound.point.z)).squareRoot())
            height = min(height, bound.height + deck.grade * distance)
        }
        return max(0, height - ground)
    }

    /// Decision 2384: how high what lifts `deck` holds it at `p`, metres over
    /// the sea: by its height over the `ground` there, and by its height over
    /// the ground at each lift; minus infinity where nothing does.
    static func liftedHeights(_ deck: Map3DRoadBridges.Deck, at p: Map3DBaseMap.Point, ground: Float) -> (relative: Float, absolute: Float) {
        var relative = -Float.infinity, absolute = -Float.infinity
        for lift in deck.lifts {
            let distance = Float(((p.x - lift.point.x) * (p.x - lift.point.x) + (p.z - lift.point.z) * (p.z - lift.point.z)).squareRoot())
            let give = deck.grade * max(0, distance - Map3DRoadBridges.plateau)
            relative = max(relative, ground + lift.rise - give)
            absolute = max(absolute, lift.base + lift.rise - give)
        }
        for control in deck.controls {
            let distance = Float(((p.x - control.point.x) * (p.x - control.point.x) + (p.z - control.point.z) * (p.z - control.point.z)).squareRoot())
            let give = deck.grade * max(0, distance - Map3DRoadBridges.controlFlat)
            relative = max(relative, ground + control.rise - give)
            absolute = max(absolute, control.base + control.rise - give)
        }
        return (relative, absolute)
    }

    /// ROAD-RAMP-HEIGHT: how far piece `number` of `bridges` stands over
    /// the drawn ground at `p`, metres: its deck's height (``deckRise(_:at:)``),
    /// but on a link road's bridge joined to a deck's main road no higher
    /// than its way along the link roads from where they reach the ground
    /// allows at its grade (slop-taipei's `build-elevated.mjs`, MIT: "the
    /// height function itself is the ramp"), steeper where the link is too
    /// short to reach the main road's height at its grade, so it meets
    /// the main road at the main road's height; never under what it must
    /// clear of the track.
    mutating func pieceRise(_ bridges: Map3DRoadBridges, piece number: Int, at p: Map3DBaseMap.Point, ground: Float? = nil) -> Float {
        pieceRise(bridges, piece: number, at: p, deckRise: deckRise(bridges.decks[bridges.pieces[number].deck], at: p, level: bridges.pieces[number].level, ground: ground), along: nil,
                  ground: ground)
    }

    /// The same, given its deck's ``deckRise(_:at:)`` at `p` and, when
    /// known, how far along it `p` is (``levelHeights(into:others:)``
    /// asks again and again at the same points).
    /// ELEVATED-ROAD-HEIGHT: less what it comes down by towards a deck's
    /// end (``Map3DRoadBridges/Piece/dips``), never under what it must
    /// clear of the track.
    mutating func pieceRise(_ bridges: Map3DRoadBridges, piece number: Int, at p: Map3DBaseMap.Point, deckRise full: Float, along known: Double?,
                            ground: Float? = nil) -> Float {
        // Decision 2342: never under the road it lies on.
        if !bridges.pieces[number].held.isEmpty {
            let piece = bridges.pieces[number], along = known ?? piece.travelled(to: p)
            return max(dippedRise(bridges, piece: number, at: p, deckRise: full, along: along, ground: ground), min(full, piece.hold(at: along)))
        }
        return dippedRise(bridges, piece: number, at: p, deckRise: full, along: known, ground: ground)
    }

    /// ``pieceRise(_:piece:at:deckRise:along:ground:)`` before what holds it
    /// up on another road (``Map3DRoadBridges/Piece/held``).
    mutating func dippedRise(_ bridges: Map3DRoadBridges, piece number: Int, at p: Map3DBaseMap.Point, deckRise full: Float, along known: Double?,
                             ground: Float? = nil) -> Float {
        let rise = levelRise(bridges, piece: number, at: p, deckRise: full, along: known, ground: ground)
        guard rise > 0, !bridges.pieces[number].dips.isEmpty else { return rise }
        let piece = bridges.pieces[number], deck = bridges.decks[piece.deck]
        let along = known ?? piece.travelled(to: p)
        let dip = piece.dip(at: along)
        guard dip > 0 else { return rise }
        return max(rise - dip, min(rise, floorRise(deck, at: p, level: piece.level, ground: ground)), 0)
    }

    /// ``pieceRise(_:piece:at:deckRise:along:ground:)`` before its
    /// ``Map3DRoadBridges/Piece/dips``.
    mutating func levelRise(_ bridges: Map3DRoadBridges, piece number: Int, at p: Map3DBaseMap.Point, deckRise full: Float, along known: Double?,
                            ground: Float? = nil) -> Float {
        let piece = bridges.pieces[number], deck = bridges.decks[piece.deck]
        var rise = full
        var along = known
        // ROAD-LAYER-HEIGHT: a lower level's bridge no higher than its own
        // level, or what lifts it to a higher one it joins; never under
        // what it must clear of the track.
        if let ceiling = piece.ceiling, rise > ceiling {
            var cap = ceiling
            if !piece.lifted.isEmpty {
                let s = along ?? piece.travelled(to: p)
                along = s
                cap = piece.levelCap(at: s)
            }
            if cap < rise { rise = max(cap, min(rise, floorRise(deck, at: p, level: piece.level, ground: ground))) }
        }
        guard let ramp = piece.ramp, rise > 0, ramp.samples.count >= 2 else { return rise }
        let s = along ?? piece.travelled(to: p)
        var index = 1
        while index < ramp.samples.count - 1, ramp.samples[index].along < s { index += 1 }
        let before = ramp.samples[index - 1], after = ramp.samples[index]
        let t = after.along > before.along ? min(max((s - before.along) / (after.along - before.along), 0), 1) : 0
        func mix(_ a: Double, _ b: Double) -> Double { a.isFinite && b.isFinite ? a + (b - a) * t : min(a, b) }
        let down = mix(before.down, after.down), up = mix(before.up, after.up)
        guard down.isFinite, up.isFinite else { return rise }
        let grade = Map3DRoadBridges.grade(piece.kind)
        // RAMP-GRADE: the share of the most it reaches along it (where it
        // is lifted to a higher level), not of its height here, which
        // already comes down where its lift does: the two came down
        // together, at twice the grade or more (天神's links, 19–23 %).
        let top = (piece.lifted.isEmpty ? rise : max(rise, min(full, piece.lifted.map(\.rise).max() ?? rise)))
            + before.slack + (after.slack - before.slack) * Float(t)
        let cap = down + up > 0 ? max(Float(down) * grade, top * Float(down / (down + up))) : 0
        guard cap < rise else { return rise }
        return min(rise, max(cap, floorRise(deck, at: p, level: piece.level, ground: ground)))
    }

    /// What `deck` must clear of the track at `p`: how far over the drawn
    /// ground it must stand there, metres (0 where nothing holds it up).
    /// Decision 2256: a bridge of `level` of it (``Map3DRoadBridges/Bound/level``).
    mutating func floorRise(_ deck: Map3DRoadBridges.Deck, at p: Map3DBaseMap.Point, level: Int, ground known: Float? = nil) -> Float {
        guard deck.bounds.contains(where: \.isFloor) else { return 0 }
        let ground = known ?? roadGround(at: p, onDeck: true)
        var floor: Float = 0
        for bound in deck.bounds where bound.isFloor && level >= bound.level ?? 0 {
            let distance = Float(((p.x - bound.point.x) * (p.x - bound.point.x) + (p.z - bound.point.z) * (p.z - bound.point.z)).squareRoot())
            floor = max(floor, bound.height - deck.grade * max(0, distance - bound.flat) - ground)
        }
        return floor
    }

    /// Decision 391 (後來, ELEVATED-ROAD-HEIGHT): a bridge's end with no
    /// bridge going on (`ends`) comes down inside the bridge by the 3 m
    /// the first level gained (``Map3DRoadBridges/firstLevel``), over its
    /// last 60 m at the deck's grade, so the ramp on along the road from
    /// it starts as high and lands where it did at 6 m a level. Left at
    /// 9 m, each ramp ran 60 m further into the streets past it (高雄's
    /// 中正交流道: 31 streets met a ramp's wall, then 64). An end nearer
    /// what its deck crosses comes down by what the way from
    /// ``Map3DRoadBridges/dipClear`` past it allows at the grade, so the
    /// deck stands at its full height over everything it crosses, and
    /// nowhere lower than before. One further from what the deck crosses
    /// than ``Map3DRoadBridges/plateau``, where the deck is already on
    /// its way down, is as much lower all that way and comes down to it
    /// inside the plateau, so nothing is steeper than the grade. Bridges
    /// joined end to end
    /// and those ending on its side within those metres come down with
    /// it, by as much where they meet; where the way back ends on another
    /// bridge's side it comes down by no more than is gone by there, and
    /// the other keeps its height. One running on under a deck at its
    /// height (decision 822) and one held up by the track alone keep
    /// theirs. `others` gives the pieces within ``Map3DRoadBridges/join``
    /// of a point.
    mutating func endDips(into result: inout Map3DRoadBridges, ends: [(piece: Int, last: Bool)], others: (Map3DBaseMap.Point, Int) -> [Int]) {
        typealias Point = Map3DBaseMap.Point
        let gain = Map3DRoadBridges.firstLevel - Map3DRoadBridges.levelRise
        guard gain > 0, !ends.isEmpty else { return }
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        func length(_ number: Int) -> Double {
            let points = result.pieces[number].points
            return zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
        }
        // Each end's drop, from the heights before any of them comes down.
        var planned: [(piece: Int, last: Bool, drop: Float, flat: Double)] = []
        for (number, last) in ends {
            let piece = result.pieces[number], deck = result.decks[piece.deck], points = piece.points
            guard points.count >= 2, !deck.lifts.isEmpty else { continue }
            let end = last ? points[points.count - 1] : points[0], inner = last ? points[points.count - 2] : points[1]
            let dx = end.x - inner.x, dz = end.z - inner.z, span = (dx * dx + dz * dz).squareRoot()
            guard span > 1e-6 else { continue }
            let bed = roadGround(at: end, onDeck: false), rise = pieceRise(result, piece: number, at: end, ground: bed)
            let nearest = deck.lifts.reduce(Double.infinity) { min($0, distance(end, $1.point)) }
            let drop = min(gain, deck.grade * Float(max(nearest - Map3DRoadBridges.dipClear, 0)), rise - floorRise(deck, at: end, level: piece.level, ground: bed))
            guard drop > 0.05 else { continue }
            let run = levelRun(from: end, outward: Point(x: dx / span, z: dz / span), rise: rise,
                               reach: Double(rise / Map3DRoadBridges.grade(piece.kind)), in: result)
            if run == 0 { planned.append((number, last, drop, max(nearest - Double(Map3DRoadBridges.plateau), 0))) }
        }
        guard !planned.isEmpty else { return }
        // The pieces' ends lying on another's line: by the other.
        var touching: [Int: [(piece: Int, last: Bool, point: Point)]] = [:]
        for (number, piece) in result.pieces.enumerated() where piece.points.count >= 2 {
            for (last, end) in [(false, piece.points[0]), (true, piece.points[piece.points.count - 1])] {
                for other in others(end, number) where result.pieces[other].deck == piece.deck { touching[other, default: []].append((number, last, end)) }
            }
        }
        let join = Map3DRoadBridges.join
        // Decision 2256 (LINK-DECK-DIP): how much lower than a main road
        // of its deck a link road's bridge `drop` lower at `along` would
        // stand where its middle still lies on that road's surface, the two at one
        // height before either comes down; 0 off it. Not of `besides`,
        // which come down with it.
        func step(_ number: Int, along: Double, drop: Float, besides: Set<Int>) -> Float {
            let piece = result.pieces[number], deck = result.decks[piece.deck], q = piece.point(along: along)
            let reach = Double(Map3DRoadBridges.half(.motorway))
            let low = Map3DRoadBridges.key(q.x - reach, q.z - reach), high = Map3DRoadBridges.key(q.x + reach, q.z + reach)
            var seen = Set<Int>(), most: Float = 0, own: Float?
            for row in low.row...high.row {
                for column in low.column...high.column {
                    for (other, index) in result.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                        let main = result.pieces[other]
                        guard main.deck == piece.deck, !main.isRamp, !besides.contains(other), !seen.contains(other) else { continue }
                        let a = main.points[index - 1], b = main.points[index]
                        let dx = b.x - a.x, dz = b.z - a.z, squared = dx * dx + dz * dz
                        guard squared > 1e-6, Map3DRoadBridges.nearest(q, a, b).distance < Double(Map3DRoadBridges.half(main.kind)) else { continue }
                        // Beside it, not past one of its ends.
                        let share = ((q.x - a.x) * dx + (q.z - a.z) * dz) / squared
                        if share < 0 && index == 1 || share > 1 && index == main.points.count - 1 { continue }
                        seen.insert(other)
                        if own == nil { own = levelRise(result, piece: number, at: q, deckRise: deckRise(deck, at: q, level: piece.level), along: along) }
                        let mine = own ?? 0
                        let there = main.travelled(to: q)
                        let theirs = levelRise(result, piece: other, at: q, deckRise: deckRise(deck, at: q, level: main.level), along: there)
                        guard abs(mine - theirs) < Map3DRoadBridges.levelGap else { continue }
                        most = max(most, drop - main.dip(at: there))
                    }
                }
            }
            return most
        }
        // The main roads' ends first: a link road ending beside one comes
        // down with it.
        planned = planned.filter { !result.pieces[$0.piece].isRamp } + planned.filter { result.pieces[$0.piece].isRamp }
        for plan in planned {
            let piece = result.pieces[plan.piece], deck = result.decks[piece.deck]
            // RAMP-GRADE: one already coming down towards its end (a link
            // road's ramp, a lift to a higher level) came down by both at
            // once, at their two grades added (天神's links, 12 %): it comes
            // down by the rest of its steepest, over as much further, and
            // by nothing when it already comes down at that.
            let whole = length(plan.piece), inward: Double = plan.last ? -1 : 1
            let from = plan.last ? whole : 0, turn = from + inward * min(plan.flat, whole)
            let far = from + inward * min(plan.flat + Double(plan.drop / deck.grade), whole)
            var grade = deck.grade
            if abs(far - turn) > 1 {
                let near = piece.point(along: turn), away = piece.point(along: far)
                // Decision 2384: by its height over the ground alone: held
                // level over a slope it is no nearer the ground's height.
                let falling = (levelRise(result, piece: plan.piece, at: away, deckRise: deckRise(deck, at: away, level: piece.level, overGround: true), along: far)
                    - levelRise(result, piece: plan.piece, at: near, deckRise: deckRise(deck, at: near, level: piece.level, overGround: true), along: turn))
                    / Float(abs(far - turn))
                if falling > 0.002 {
                    grade = (piece.isRamp ? Map3DRoadBridges.rampGrade(piece.kind) : deck.grade) - falling
                    guard grade >= 0.005 else { continue }
                }
            }
            var drop = plan.drop
            var marks: [(piece: Int, from: Double, drop: Float, flat: Double)] = []
            // Again with a smaller drop while the way back still ends on
            // another bridge's side with some of it left.
            while drop > 0.05 {
                marks = []
                var left: Float = 0
                var seen = Set<Int>()
                var queue: [(piece: Int, from: Double, drop: Float, flat: Double)] = [(plan.piece, plan.last ? length(plan.piece) : 0, drop, plan.flat)]
                // What is left of a drop that far on, and of its level stretch.
                func rest(_ item: (piece: Int, from: Double, drop: Float, flat: Double), _ along: Double) -> (drop: Float, flat: Double) {
                    let gone = abs(along - item.from)
                    return (min(item.drop, item.drop - grade * Float(gone - item.flat)), max(item.flat - gone, 0))
                }
                while !queue.isEmpty {
                    let index = queue.indices.max { (queue[$0].drop, -queue[$0].piece) < (queue[$1].drop, -queue[$1].piece) }!
                    let item = queue.remove(at: index)
                    guard seen.insert(item.piece).inserted else { continue }
                    marks.append(item)
                    let piece = result.pieces[item.piece], total = length(item.piece)
                    // On from its ends: a bridge met end to end comes
                    // down with it; one met on its side stays.
                    for (at, point) in [(0.0, piece.points[0]), (total, piece.points[piece.points.count - 1])] {
                        let rest = rest(item, at)
                        guard rest.drop > 0.01 else { continue }
                        for other in others(point, item.piece) where result.pieces[other].deck == piece.deck && !seen.contains(other) {
                            let along = result.pieces[other].travelled(to: point), whole = length(other)
                            if along <= join {
                                queue.append((other, 0, rest.drop, rest.flat))
                            } else if along >= whole - join {
                                queue.append((other, whole, rest.drop, rest.flat))
                            } else {
                                left = max(left, rest.drop)
                            }
                        }
                    }
                    // The bridges ending on its side.
                    for touch in touching[item.piece] ?? [] where !seen.contains(touch.piece) {
                        let along = piece.travelled(to: touch.point)
                        guard along > join, along < total - join else { continue }
                        let rest = rest(item, along)
                        if rest.drop > 0.01 { queue.append((touch.piece, touch.last ? length(touch.piece) : 0, rest.drop, rest.flat)) }
                    }
                }
                // Decision 2256: nor may any of the link roads coming down
                // stand under the main road they lie on.
                for mark in marks where result.pieces[mark.piece].isRamp {
                    let total = length(mark.piece), way: Double = mark.from > 0 ? -1 : 1
                    var out = 0.0
                    while out <= total {
                        let rest = rest(mark, mark.from + way * out)
                        guard rest.drop > Map3DRoadBridges.linkStep else { break }
                        let under = step(mark.piece, along: mark.from + way * out, drop: rest.drop, besides: seen)
                        if under > Map3DRoadBridges.linkStep { left = max(left, under) }
                        out += Map3DRoadBridges.rampSample
                    }
                }
                guard left > 0 else { break }
                drop -= left
            }
            guard drop > 0.05 else { continue }
            for mark in marks { result.pieces[mark.piece].dips.append((mark.from, mark.drop, mark.flat, grade)) }
        }
    }

    /// ROAD-LAYER-HEIGHT: each bridge of a lower level than its deck's
    /// highest (decision 391 stood the whole deck at the highest level's
    /// height: 忠孝橋, `layer` 1, at 三重's viaduct's 24 m, `layer` 4) gets
    /// its own level's height as its ``Map3DRoadBridges/Piece/ceiling``,
    /// and is lifted over it (``Map3DRoadBridges/Piece/lifted``) only to
    /// meet another bridge of its deck standing higher: where an end of
    /// one meets the other's line (``Map3DRoadBridges/join``), and where
    /// it runs along the other's surface (their lines under 20° apart,
    /// ``Map3DRoadBridges/crossingSine``, their drawn widths overlapping:
    /// a road's two carriageways, a link beside its main road), coming
    /// down from there at a ramp's grade at most
    /// (``Map3DRoadBridges/rampGrade(_:)``). Lifting one may lift another,
    /// so it is done again until nothing moves. One crossing another at a
    /// wider angle passes under it at its own level. `others` gives the
    /// pieces within ``Map3DRoadBridges/join`` of a point.
    mutating func levelHeights(into result: inout Map3DRoadBridges, others: (Map3DBaseMap.Point, Int) -> [Int]) {
        typealias Point = Map3DBaseMap.Point
        var top: [Int: Int] = [:]
        for piece in result.pieces { top[piece.deck] = max(top[piece.deck] ?? 0, piece.level) }
        let lower = result.pieces.indices.filter { result.pieces[$0].level < top[result.pieces[$0].deck]! && result.pieces[$0].points.count >= 2 }
        guard !lower.isEmpty else { return }
        for number in lower { result.pieces[number].ceiling = Map3DRoadBridges.rise(ofLevel: result.pieces[number].level) }
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        // Each lower piece's samples every ``rampSample`` metres along it,
        // and where it meets another end to line, exactly.
        var looked: [Int: [(along: Double, point: Point, direction: Point)]] = [:]
        for number in lower {
            let piece = result.pieces[number]
            var found: [(along: Double, point: Point, direction: Point)] = []
            var travelled = 0.0
            for (a, b) in zip(piece.points, piece.points.dropFirst()) {
                let length = distance(a, b)
                defer { travelled += length }
                guard length > 1e-6 else { continue }
                let direction = Point(x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                var along = found.isEmpty ? 0 : Map3DRoadBridges.rampSample - travelled.truncatingRemainder(dividingBy: Map3DRoadBridges.rampSample)
                while along < length {
                    found.append((travelled + along, Point(x: a.x + direction.x * along, z: a.z + direction.z * along), direction))
                    along += Map3DRoadBridges.rampSample
                }
            }
            if let last = found.last, travelled > last.along + 1e-9 { found.append((travelled, piece.points[piece.points.count - 1], last.direction)) }
            if !found.isEmpty { looked[number] = found }
        }
        // Where pieces of a deck meet end to line, either way: (the piece,
        // the other, the point).
        var touches: [(piece: Int, other: Int, point: Point)] = []
        for (number, piece) in result.pieces.enumerated() where piece.points.count >= 2 {
            for end in [piece.points[0], piece.points[piece.points.count - 1]] {
                for other in others(end, number) where result.pieces[other].deck == piece.deck {
                    if looked[number] != nil { touches.append((number, other, end)) }
                    if looked[other] != nil { touches.append((other, number, end)) }
                }
            }
        }
        for touch in touches {
            let along = result.pieces[touch.piece].travelled(to: touch.point)
            guard var samples = looked[touch.piece], !samples.contains(where: { abs($0.along - along) < 0.05 }) else { continue }
            let at = samples.firstIndex { $0.along > along } ?? samples.count
            let direction = samples[max(at - 1, 0)].direction
            samples.insert((along, touch.point, direction), at: at)
            looked[touch.piece] = samples
        }
        // Where each crosses another of its deck (20° or more apart, not
        // by either one's ends): an exact sample there too.
        var crossings: [(piece: Int, other: Int, point: Point, along: Double)] = []
        for number in lower {
            let piece = result.pieces[number]
            var travelled = 0.0
            for (a, b) in zip(piece.points, piece.points.dropFirst()) {
                let length = distance(a, b)
                defer { travelled += length }
                guard length > 1e-6 else { continue }
                let low = Map3DRoadBridges.key(min(a.x, b.x), min(a.z, b.z)), high = Map3DRoadBridges.key(max(a.x, b.x), max(a.z, b.z))
                var seen = Set<Int>()
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (other, at) in result.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where other != number {
                            let them = result.pieces[other]
                            guard them.deck == piece.deck, seen.insert(other * 100_000 + at).inserted else { continue }
                            let c = them.points[at - 1], d = them.points[at], span = distance(c, d)
                            guard span > 1e-6, let share = Map3DRoadBridges.crossing(a, b, c, d),
                                  abs((b.x - a.x) * (d.z - c.z) - (b.z - a.z) * (d.x - c.x)) / (length * span) >= Map3DRoadBridges.crossingSine else { continue }
                            let p = Point(x: a.x + (b.x - a.x) * share, z: a.z + (b.z - a.z) * share)
                            let ends = [piece.points[0], piece.points[piece.points.count - 1], them.points[0], them.points[them.points.count - 1]]
                            guard !ends.contains(where: { distance($0, p) < 2 }) else { continue }
                            crossings.append((number, other, p, travelled + share * length))
                        }
                    }
                }
            }
        }
        for crossing in crossings {
            guard var samples = looked[crossing.piece], !samples.contains(where: { abs($0.along - crossing.along) < 0.05 }) else { continue }
            let at = samples.firstIndex { $0.along > crossing.along } ?? samples.count
            samples.insert((crossing.along, crossing.point, samples[max(at - 1, 0)].direction), at: at)
            looked[crossing.piece] = samples
        }
        // What may hold each up: (its sample, the other piece, the point
        // on it, the other's deck height there, how far along the other
        // it is, whether it crosses it, its own deck height there): the
        // touches, the pieces of its deck whose surface it runs along,
        // and those it crosses.
        var holds: [Int: [(sample: Int, other: Int, point: Point, deck: Float, along: Double, crossing: Bool, own: Float)]] = [:]
        func hold(_ number: Int, _ index: Int, _ other: Int, _ point: Point, crossing: Bool = false) {
            let deck = result.decks[result.pieces[other].deck]
            holds[number, default: []].append((index, other, point, deckRise(deck, at: point, level: result.pieces[other].level),
                                               result.pieces[other].travelled(to: point), crossing,
                                               crossing ? deckRise(deck, at: point, level: result.pieces[number].level) : 0))
        }
        for touch in touches {
            let along = result.pieces[touch.piece].travelled(to: touch.point)
            guard let index = looked[touch.piece]!.firstIndex(where: { abs($0.along - along) < 0.05 }) else { continue }
            hold(touch.piece, index, touch.other, touch.point)
        }
        for crossing in crossings {
            guard let index = looked[crossing.piece]!.firstIndex(where: { abs($0.along - crossing.along) < 0.05 }) else { continue }
            hold(crossing.piece, index, crossing.other, crossing.point, crossing: true)
        }
        // Where two pieces meet (a fork, a T), each one's points there.
        var meets: [Int: [Int: [Point]]] = [:]
        for touch in touches { meets[touch.piece, default: [:]][touch.other, default: []].append(touch.point) }
        for number in lower {
            guard let samples = looked[number] else { continue }
            let piece = result.pieces[number]
            let half = Double(Map3DRoadBridges.half(piece.kind, ramp: piece.isRamp))
            let reach = half + Double(Map3DRoadBridges.half(.motorway))
            for (index, sample) in samples.enumerated() {
                let q = sample.point
                let low = Map3DRoadBridges.key(q.x - reach, q.z - reach), high = Map3DRoadBridges.key(q.x + reach, q.z + reach)
                var seen: Set<Int> = [number]
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (other, at) in result.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                            let beside = result.pieces[other]
                            guard beside.deck == piece.deck, !seen.contains(other) else { continue }
                            let c = beside.points[at - 1], d = beside.points[at], span = distance(c, d)
                            let on = Map3DRoadBridges.nearest(q, c, d)
                            let width = half + Double(Map3DRoadBridges.half(beside.kind, ramp: beside.isRamp))
                            guard span > 1e-6, on.distance < width else { continue }
                            // Along it, or by where the two meet (their
                            // surfaces overlap round a fork or a T at any
                            // angle); not one crossing it elsewhere.
                            let along = abs(sample.direction.x * (d.z - c.z) - sample.direction.z * (d.x - c.x)) / span < Map3DRoadBridges.crossingSine
                            guard along || (meets[number]?[other] ?? []).contains(where: { distance($0, q) < width + Map3DRoadBridges.rampSample }) else { continue }
                            seen.insert(other)
                            hold(number, index, other, on.point)
                        }
                    }
                }
            }
        }
        // Lifted until nothing moves (each pass can only raise, and no
        // higher than the deck's own height).
        for _ in 0..<12 {
            var changed = false
            for number in lower {
                guard let samples = looked[number], let found = holds[number] else { continue }
                let piece = result.pieces[number], ceiling = piece.ceiling!
                var need = [Float](repeating: 0, count: samples.count)
                for hold in found {
                    let rise = pieceRise(result, piece: hold.other, at: hold.point, deckRise: hold.deck, along: hold.along)
                    if hold.crossing {
                        // Decision 607: a storey apart or at one height. One
                        // that cannot come down far enough under the other
                        // crosses it at its height, as the whole deck did.
                        let mine = pieceRise(result, piece: number, at: hold.point, deckRise: hold.own, along: samples[hold.sample].along)
                        guard rise - mine > 0.3, rise - mine < 4.8 else { continue }
                    }
                    if rise > ceiling, rise > need[hold.sample] { need[hold.sample] = rise }
                }
                guard need.contains(where: { $0 > ceiling + 0.01 }) || !piece.lifted.isEmpty else { continue }
                // Coming down from each, either way.
                // RAMP-GRADE: at a ramp's grade, no steeper.
                let slope = Map3DRoadBridges.rampGrade(piece.kind)
                for index in samples.indices.dropFirst() {
                    need[index] = max(need[index], need[index - 1] - slope * Float(samples[index].along - samples[index - 1].along))
                }
                for index in samples.indices.dropLast().reversed() {
                    need[index] = max(need[index], need[index + 1] - slope * Float(samples[index + 1].along - samples[index].along))
                }
                var lifted = zip(samples, need).map { (along: $0.along, rise: max($1, ceiling)) }
                if !lifted.contains(where: { $0.rise > ceiling + 0.01 }) { lifted = [] }
                // Never lower than it was: a pass only raises.
                if lifted.count == piece.lifted.count { lifted = zip(lifted, piece.lifted).map { ($0.along, max($0.rise, $1.rise)) } }
                if lifted.count != piece.lifted.count || zip(lifted, piece.lifted).contains(where: { $0.rise > $1.rise + 0.05 }) {
                    result.pieces[number].lifted = lifted
                    changed = true
                }
            }
            if !changed { break }
        }
    }

    /// Decision 2342 (LINK-ON-LINK): a link road's bridge whose middle lies
    /// on the lanes of another road of its deck running the same way, a
    /// little under them, is held at that road's height while it lies there
    /// (``Map3DRoadBridges/Piece/held``) and comes down from it past them at
    /// a ramp's grade: two links leaving one junction side by side, one
    /// coming down before the other, were a step in one surface. The lower
    /// is lifted to the higher, never the other way; one whose own end meets
    /// it is lifted with it. Not one that goes on so to its open end: it
    /// comes down there beside the other (a diamond interchange's, decision
    /// 2256), and lifted it would never reach the ground. `others` gives
    /// the pieces within ``Map3DRoadBridges/join`` of a point.
    mutating func levelLinks(into result: inout Map3DRoadBridges, others: (Map3DBaseMap.Point, Int) -> [Int]) {
        typealias Point = Map3DBaseMap.Point
        let links = result.pieces.indices.filter { result.pieces[$0].isRamp && result.pieces[$0].points.count >= 2 && !result.decks[result.pieces[$0].deck].lifts.isEmpty }
        guard !links.isEmpty else { return }
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        // Each link road's samples every ``rampSample`` metres along it, and
        // how high it stands there before any of them is held.
        var samples: [Int: [(along: Double, point: Point, direction: Point)]] = [:]
        var rises: [Int: [Float]] = [:]
        for number in links {
            let piece = result.pieces[number]
            var found: [(along: Double, point: Point, direction: Point)] = [], travelled = 0.0
            for (a, b) in zip(piece.points, piece.points.dropFirst()) {
                let length = distance(a, b)
                defer { travelled += length }
                guard length > 1e-6 else { continue }
                let direction = Point(x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                var along = found.isEmpty ? 0 : Map3DRoadBridges.rampSample - travelled.truncatingRemainder(dividingBy: Map3DRoadBridges.rampSample)
                while along < length {
                    found.append((travelled + along, Point(x: a.x + direction.x * along, z: a.z + direction.z * along), direction))
                    along += Map3DRoadBridges.rampSample
                }
            }
            guard let last = found.last else { continue }
            if travelled > last.along + 1e-9 { found.append((travelled, piece.points[piece.points.count - 1], last.direction)) }
            guard found.count >= 2 else { continue }
            samples[number] = found
            let deck = result.decks[piece.deck]
            rises[number] = found.map { pieceRise(result, piece: number, at: $0.point, deckRise: deckRise(deck, at: $0.point, level: piece.level), along: $0.along) }
        }
        // How high piece `number` stands `along` metres from its first point.
        func rise(_ number: Int, along: Double) -> Float? {
            guard let found = samples[number], let rises = rises[number] else { return nil }
            var index = 1
            while index < found.count - 1, found[index].along < along { index += 1 }
            let before = found[index - 1].along, after = found[index].along
            let t = after > before ? Float(min(max((along - before) / (after - before), 0), 1)) : 0
            return rises[index - 1] + (rises[index] - rises[index - 1]) * t
        }
        // What may hold each: (its sample, the other, how far along that,
        // its height where it is a main road's), where it lies on the other
        // and where their ends meet.
        var holds: [Int: [(sample: Int, other: Int, along: Double, main: Float?)]] = [:]
        for number in links {
            guard let found = samples[number], let own = rises[number] else { continue }
            let piece = result.pieces[number], whole = found[found.count - 1].along
            var on: [Int: [(sample: Int, along: Double, main: Float?, gap: Float)]] = [:]
            let reach = Double(Map3DBaseMap.RoadKind.motorway.width(ramp: false)) / 2
            for (index, sample) in found.enumerated() {
                let q = sample.point
                let low = Map3DRoadBridges.key(q.x - reach, q.z - reach), high = Map3DRoadBridges.key(q.x + reach, q.z + reach)
                var best: [Int: (distance: Double, index: Int)] = [:]
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        for (other, at) in result.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where other != number {
                            let them = result.pieces[other]
                            guard them.deck == piece.deck else { continue }
                            let off = Map3DRoadBridges.nearest(q, them.points[at - 1], them.points[at]).distance
                            guard off < Double(them.kind.width(ramp: them.isRamp)) / 2 else { continue }
                            if let kept = best[other], (kept.distance, kept.index) <= (off, at) { continue }
                            best[other] = (off, at)
                        }
                    }
                }
                for (other, near) in best.sorted(by: { $0.key < $1.key }) {
                    let them = result.pieces[other], a = them.points[near.index - 1], b = them.points[near.index], span = distance(a, b)
                    guard span > 1e-6, abs(sample.direction.x * (b.z - a.z) - sample.direction.z * (b.x - a.x)) / span < Map3DRoadBridges.crossingSine else { continue }
                    let along = them.travelled(to: q)
                    let main = samples[other] == nil
                        ? pieceRise(result, piece: other, at: q, deckRise: deckRise(result.decks[them.deck], at: q, level: them.level), along: along) : nil
                    guard let theirs = main ?? rise(other, along: along) else { continue }
                    on[other, default: []].append((index, along, main, theirs - own[index]))
                }
            }
            for (other, lying) in on.sorted(by: { $0.key < $1.key }) {
                // Not one it lies on to its own open end.
                let ways = lying.map { found[$0.sample].along }
                if piece.opens.first, ways.min()! <= Map3DRoadBridges.linkLands { continue }
                if piece.opens.last, ways.max()! >= whole - Map3DRoadBridges.linkLands { continue }
                for item in lying where item.gap > Map3DRoadBridges.linkStep && item.gap < Map3DRoadBridges.linkStorey {
                    holds[number, default: []].append((item.sample, other, item.along, item.main))
                }
            }
            for (index, end) in [(0, piece.points[0]), (found.count - 1, piece.points[piece.points.count - 1])] {
                for other in others(end, number) where samples[other] != nil && result.pieces[other].deck == piece.deck {
                    holds[number, default: []].append((index, other, result.pieces[other].travelled(to: end), nil))
                }
            }
        }
        // And a link another's end meets on its side.
        for number in links {
            guard let found = samples[number] else { continue }
            let piece = result.pieces[number]
            for (index, end) in [(0, piece.points[0]), (found.count - 1, piece.points[piece.points.count - 1])] {
                for other in others(end, number) where result.pieces[other].deck == piece.deck {
                    guard let theirs = samples[other] else { continue }
                    let along = result.pieces[other].travelled(to: end)
                    guard let nearest = theirs.indices.min(by: { abs(theirs[$0].along - along) < abs(theirs[$1].along - along) }) else { continue }
                    holds[other, default: []].append((nearest, number, found[index].along, nil))
                }
            }
        }
        // Lifted until nothing moves (each pass can only raise).
        var moved = Set<Int>()
        for _ in 0..<12 {
            var changed = false
            for number in links {
                guard let found = samples[number], let list = holds[number], var need = rises[number] else { continue }
                let before = need
                for hold in list {
                    guard let theirs = hold.main ?? rise(hold.other, along: hold.along), theirs - need[hold.sample] < Map3DRoadBridges.linkStorey else { continue }
                    need[hold.sample] = max(need[hold.sample], theirs)
                }
                guard zip(need, before).contains(where: { $0 > $1 + 0.05 }) else { continue }
                let slope = Map3DRoadBridges.rampGrade(result.pieces[number].kind)
                for index in found.indices.dropFirst() {
                    need[index] = max(need[index], need[index - 1] - slope * Float(found[index].along - found[index - 1].along))
                }
                for index in found.indices.dropLast().reversed() {
                    need[index] = max(need[index], need[index + 1] - slope * Float(found[index + 1].along - found[index].along))
                }
                rises[number] = need
                moved.insert(number)
                changed = true
            }
            if !changed { break }
        }
        for number in moved.sorted() { result.pieces[number].held = zip(samples[number]!, rises[number]!).map { ($0.along, $1) } }
    }

    /// ROAD-RAMP-HEIGHT: each link road's bridge joined end to end to a
    /// deck's main road (a bridge not a link) gets its ``Map3DRoadBridges/Piece/ramp``:
    /// shortest ways along the link roads' bridges of the deck, end to
    /// end, from their open ends (where they come down to the ground) and
    /// from where they leave the main road: their ends that meet it, and
    /// where they still lie on its surface with room enough to come down
    /// (slop-taipei's `build-elevated.mjs`, MIT: Dijkstra from the
    /// portals). `turned` are the ramp pieces that are no link roads
    /// (decision 822's lower ends), `others` gives the pieces within
    /// ``Map3DRoadBridges/join`` of a point.
    mutating func rampDistances(into result: inout Map3DRoadBridges, turned: Set<Int>, others: (Map3DBaseMap.Point, Int) -> [Int]) {
        typealias Point = Map3DBaseMap.Point
        let pieces = result.pieces
        var mains = Set<Int>()
        for piece in pieces where !piece.isRamp { mains.insert(piece.deck) }
        let ramps = pieces.indices.filter {
            pieces[$0].isRamp && mains.contains(pieces[$0].deck) && pieces[$0].points.count >= 2 && !result.decks[pieces[$0].deck].lifts.isEmpty
        }
        guard !ramps.isEmpty else { return }
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        // Whether `q` on a link road of `deck` `half` wide lies on one of
        // the deck's main roads' surfaces.
        // ROAD-LAYER-HEIGHT: the highest level of them, `nil` on none.
        func onMain(_ q: Point, deck: Int, half: Double) -> Int? {
            var found: Int?
            let reach = half + Double(Map3DRoadBridges.half(.motorway))
            let low = Map3DRoadBridges.key(q.x - reach, q.z - reach), high = Map3DRoadBridges.key(q.x + reach, q.z + reach)
            for row in low.row...high.row {
                for column in low.column...high.column {
                    for (number, index) in result.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                        let piece = pieces[number]
                        guard piece.deck == deck, !piece.isRamp else { continue }
                        if Map3DRoadBridges.nearest(q, piece.points[index - 1], piece.points[index]).distance < half + Double(Map3DRoadBridges.half(piece.kind)) {
                            found = max(found ?? piece.level, piece.level)
                        }
                    }
                }
            }
            return found
        }
        // Each ramp piece looked at every sample, the samples nodes joined
        // along it, and its ends to the ends of the deck's other ramp
        // pieces they meet.
        var first: [Int: Int] = [:], final: [Int: Int] = [:]
        var samples: [(piece: Int, along: Double, point: Point)] = []
        for number in ramps {
            first[number] = samples.count
            let points = pieces[number].points
            var travelled = 0.0
            samples.append((number, 0, points[0]))
            for (a, b) in zip(points, points.dropFirst()) {
                let length = distance(a, b)
                var along = Map3DRoadBridges.rampSample - travelled.truncatingRemainder(dividingBy: Map3DRoadBridges.rampSample)
                while along < length {
                    samples.append((number, travelled + along, Point(x: a.x + (b.x - a.x) * along / length, z: a.z + (b.z - a.z) * along / length)))
                    along += Map3DRoadBridges.rampSample
                }
                travelled += length
            }
            if travelled > samples[samples.count - 1].along + 1e-9 || samples.count - first[number]! < 2 {
                samples.append((number, travelled, points[points.count - 1]))
            }
            final[number] = samples.count - 1
        }
        var edges = [[(node: Int, length: Double)]](repeating: [], count: samples.count)
        var portals: [Int] = [], junctions: [Int] = []
        for number in ramps {
            let low = first[number]!, high = final[number]!
            for node in low..<high {
                let length = samples[node + 1].along - samples[node].along
                edges[node].append((node + 1, length))
                edges[node + 1].append((node, length))
            }
            if pieces[number].opens.first { portals.append(low) }
            if pieces[number].opens.last { portals.append(high) }
            for node in [low, high] {
                let p = samples[node].point
                for other in others(p, number) where pieces[other].deck == pieces[number].deck {
                    if pieces[other].isRamp, let low = first[other], let high = final[other] {
                        let ends = [low, high].filter { distance(samples[$0].point, p) <= Map3DRoadBridges.join }
                        for otherNode in ends { edges[node].append((otherNode, 0)) }
                        // Decision 822 (後來三): an end meeting the other's
                        // side (三重's link from 忠孝橋 meets a loop's
                        // middle): joined to its nearest sample.
                        if ends.isEmpty, let nearest = (low...high).min(by: { distance(samples[$0].point, p) < distance(samples[$1].point, p) }) {
                            let length = distance(samples[nearest].point, p)
                            edges[node].append((nearest, length))
                            edges[nearest].append((node, length))
                        }
                    } else if !pieces[other].isRamp {
                        junctions.append(node)
                    }
                }
            }
        }
        guard !portals.isEmpty else { return }
        // Dijkstra from `sources` (a binary heap of distance, node).
        func distances(from sources: [Int], starting start: [Int: Double] = [:]) -> [Double] {
            var found = [Double](repeating: .infinity, count: samples.count)
            var heap: [(distance: Double, node: Int)] = []
            func less(_ a: Int, _ b: Int) -> Bool { (heap[a].distance, heap[a].node) < (heap[b].distance, heap[b].node) }
            func push(_ item: (distance: Double, node: Int)) {
                heap.append(item)
                var child = heap.count - 1
                while child > 0, less(child, (child - 1) / 2) {
                    heap.swapAt(child, (child - 1) / 2)
                    child = (child - 1) / 2
                }
            }
            func pop() -> (distance: Double, node: Int) {
                let top = heap[0]
                heap[0] = heap[heap.count - 1]
                heap.removeLast()
                var parent = 0
                while true {
                    var smallest = parent
                    for child in [2 * parent + 1, 2 * parent + 2] where child < heap.count && less(child, smallest) { smallest = child }
                    guard smallest != parent else { break }
                    heap.swapAt(parent, smallest)
                    parent = smallest
                }
                return top
            }
            for source in Set(sources).sorted() { push((start[source] ?? 0, source)) }
            while !heap.isEmpty {
                let next = pop()
                guard next.distance < found[next.node] else { continue }
                found[next.node] = next.distance
                for edge in edges[next.node] where next.distance + edge.length < found[edge.node] { push((next.distance + edge.length, edge.node)) }
            }
            return found
        }
        var down = distances(from: portals)
        // Decision 2256 (LINK-DECK-DIP): the way to the nearest open end
        // of a link road that leaves its main road: not one going on
        // beside it, which lands there (a diamond interchange's, at the
        // street under the main road), nor one ending where the main
        // road's own bridge does, which comes down with it.
        let mainEnds = pieces.filter { !$0.isRamp }.flatMap { piece in
            (piece.opens.first ? [(piece.deck, piece.points[0])] : []) + (piece.opens.last ? [(piece.deck, piece.points[piece.points.count - 1])] : [])
        }
        let leaving = portals.filter { node in
            let piece = pieces[samples[node].piece], inner = node == first[samples[node].piece]! ? node + 1 : node - 1
            let p = samples[node].point, q = samples[inner].point, length = distance(p, q)
            guard length > 1e-6 else { return true }
            let on = Point(x: p.x + (p.x - q.x) / length * Map3DRoadBridges.linkLands, z: p.z + (p.z - q.z) / length * Map3DRoadBridges.linkLands)
            return onMain(on, deck: piece.deck, half: Double(piece.kind.width(ramp: true)) / 2) == nil
                && !mainEnds.contains { $0.0 == piece.deck && distance($0.1, p) <= Map3DRoadBridges.linkLands }
        }
        let away = leaving.count == portals.count ? down : distances(from: leaving)
        // Where a link road still lies on its main road's surface with
        // room to come down from there at a ramp's grade at most, it
        // leaves the main road there.
        // ROAD-LAYER-HEIGHT: the main road's own level's height, not the
        // deck's highest (a link beside a `layer` 2 road came down past
        // it only where it had room to come down from a `layer` 4's).
        // Decision 2256 (LINK-DECK-DIP): one whose middle is still on a
        // main road of its own level it goes on away from always leaves
        // it there: with too little room past it, it came down on that
        // road, 1–4 m under it (their edges alone may overlap,
        // ``underHigherDeck(_:along:rise:)``). It stands higher at its
        // open end instead (below), and the road on from it comes down
        // the rest.
        for (node, sample) in samples.enumerated() where down[node].isFinite {
            let piece = pieces[sample.piece]
            guard let level = onMain(sample.point, deck: piece.deck, half: Double(piece.kind.width(ramp: true)) / 2) else { continue }
            let rise = min(Double(result.decks[piece.deck].lifts.map(\.rise).max() ?? 0), Double(Map3DRoadBridges.rise(ofLevel: level)))
            // RAMP-GRADE: room at a ramp's grade, not twice its own.
            if down[node] * Double(Map3DRoadBridges.rampGrade(piece.kind)) >= rise
                || away[node] == down[node] && !turned.contains(sample.piece)
                && onMain(sample.point, deck: piece.deck, half: 0) == piece.level { junctions.append(node) }
        }
        guard !junctions.isEmpty else { return }
        let up = distances(from: junctions)
        // RAMP-GRADE: an open end nearer where its link leaves the main
        // road than its rise at ``Map3DRoadBridges/rampGrade(_:)`` is
        // looked at as that much further from the ground, so it comes down
        // at that grade and stands as high as is left at its end.
        var start: [Int: Double] = [:]
        for portal in portals where up[portal].isFinite {
            let piece = pieces[samples[portal].piece]
            // The deck's height: what it may be lifted to later
            // (``levelHeights(into:others:)``).
            let rise = result.decks[piece.deck].lifts.map(\.rise).max() ?? 0
            let short = Double(rise / Map3DRoadBridges.rampGrade(piece.kind)) - up[portal]
            if short > 1 { start[portal] = min(short, Double(Map3DRoadBridges.longestRamp)) }
        }
        if !start.isEmpty { down = distances(from: portals, starting: start) }
        // Decision 2384: what the decks are held higher by than over their
        // own ground, going on along the link roads
        // (``Map3DRoadBridges/slackMost``).
        let most = Map3DRoadBridges.slackMost
        var higher: [Float] = []
        for sample in samples {
            let piece = pieces[sample.piece], deck = result.decks[piece.deck]
            higher.append(min(max(deckRise(deck, at: sample.point, level: piece.level) - deckRise(deck, at: sample.point, level: piece.level, overGround: true), 0), most))
        }
        let held = higher.indices.filter { higher[$0] > 0 }
        var from: [Int: Double] = [:]
        for node in held { from[node] = Double(most - higher[node]) / Map3DRoadBridges.slackGrade }
        let past = distances(from: held, starting: from)
        for number in ramps {
            let nodes = first[number]!...final[number]!
            guard nodes.contains(where: { down[$0].isFinite }), nodes.contains(where: { up[$0].isFinite }) else { continue }
            result.pieces[number].ramp = .init(samples: nodes.map { node in
                let slack = past[node].isFinite ? max(most - Float(past[node] * Map3DRoadBridges.slackGrade) - higher[node], 0) : 0
                return (samples[node].along, down[node], up[node], slack)
            })
        }
    }

    /// RAMP-EDGE-OVERLAP: whether level point `p`, on a bridge's road
    /// `rise` metres over the drawn ground running along `along`, lies
    /// under another bridge's drawn surface (its width with its
    /// pavements) running within 25° of it and standing 0.5–4.5 m higher
    /// there: a link road coming down beside its main road, the map's
    /// widths overlapping.
    mutating func underHigherDeck(_ p: Map3DBaseMap.Point, along: (x: Double, z: Double), rise: Float) -> Bool {
        let bridges = state.roadBridges
        let reach = Double(Map3DRoadBridges.half(.motorway))
        let low = Map3DRoadBridges.key(p.x - reach, p.z - reach), high = Map3DRoadBridges.key(p.x + reach, p.z + reach)
        var seen = Set<Int>()
        for row in low.row...high.row {
            for column in low.column...high.column {
                for (number, index) in bridges.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where !seen.contains(number) {
                    let piece = bridges.pieces[number]
                    let a = piece.points[index - 1], b = piece.points[index]
                    guard Map3DRoadBridges.nearest(p, a, b).distance <= Double(Map3DRoadBridges.half(piece.kind, ramp: piece.isRamp)) else { continue }
                    let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                    guard length >= 1, abs(dx * along.x + dz * along.z) / length >= 0.9 else { continue }
                    let share = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (length * length)
                    if share < 0 && index == 1 && piece.opens.first || share > 1 && index == piece.points.count - 1 && piece.opens.last { continue }
                    seen.insert(number)
                    let over = pieceRise(bridges, piece: number, at: p) - rise
                    // A little wider than 0.5–4.5 m: the two roads' own
                    // lifts over their decks differ, and a strip is drawn
                    // straight between its cuts.
                    if over > 0.3, over < 4.8 { return true }
                }
            }
        }
        return false
    }

    /// Decision 391: how far a road at level point `p`, running along
    /// `along` (or any way, when `nil`), lies over the drawn ground,
    /// metres, and whether it is on a bridge's deck there: on one, the
    /// deck's height; on a road running on from a bridge's end, its ramp
    /// down; else 0. Only a road `onDeck` (a bridge's) is on a deck: one
    /// on the ground under it is not.
    /// Decision 1790: when `level` (`1...maxLevel`) is supplied for a deck
    /// road, candidates at that level take precedence so stacked multi-level
    /// decks (L1–L5) sharing a plan alignment keep their own elevations.
    mutating func roadRise(at p: Map3DBaseMap.Point, along: (x: Double, z: Double)?, onDeck: Bool, level requestedLevel: Int? = nil) -> (rise: Float, onBridge: Bool) {
        guard !state.roadBridges.isEmpty || !state.roadGrade.isEmpty else { return (0, false) }
        let key = Map3DRoadBridges.key(p.x, p.z)
        // Decision 876 (later, PERF-3D-BLOCK-FIXED): the bridges copied
        // (the ground below changes `self`) only where a cell holds one
        // of them: copying them was most of what this cost elsewhere.
        let bridges = Self.bridgesNear(state.roadBridges, key: key, decks: onDeck, ends: true, joins: !onDeck)
        var best: (rise: Float, onBridge: Bool) = (0, false)
        // Decision 865: over the road's bed there, which whoever asks
        // stands the road on (``roadGround(at:along:onDeck:beyond:)``).
        var bed: Float?
        func ground() -> Float {
            if let bed { return bed }
            let found = roadGround(at: p, along: along, onDeck: onDeck)
            bed = found
            return found
        }
        // ROAD-RAMP-HEIGHT: on each deck, the piece whose line is nearest:
        // a link road coming down beside or under its main road is at its
        // own height, the main road at the deck's.
        // ROAD-STACK-RAMP (the road audit of 2026-11-29, P0-1): and only
        // the pieces of the level of the nearest of all: a deck of
        // another level drawn over the same ground (泰山林口雙層橋's two
        // storeys, 7 m apart in plan) is another road over or under this
        // one. The highest of them all was taken, and 五楊高架's lower
        // storey rose 43 m in 2 m wherever its line came within the
        // upper one's width.
        var candidates: [(deck: Int, distance: Double, piece: Int)] = []
        for (number, index) in onDeck ? bridges.segments[key] ?? [] : [] {
            let piece = bridges.pieces[number]
            let a = piece.points[index - 1], b = piece.points[index]
            let distance = Map3DRoadBridges.nearest(p, a, b).distance
            guard distance <= Double(Map3DRoadBridges.half(piece.kind)) + 0.5 else { continue }
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            // Past a deck's end is off it: a road running on ramps down.
            let share = length > 0 ? ((p.x - a.x) * dx + (p.z - a.z) * dz) / (length * length) : 0.5
            if share < 0 && index == 1 && piece.opens.first || share > 1 && index == piece.points.count - 1 && piece.opens.last { continue }
            if let along {
                guard length < 1 || abs(dx * along.x + dz * along.z) / length >= 0.9 else { continue }
            }
            candidates.append((piece.deck, distance, number))
        }
        var nearest: [Int: (distance: Double, piece: Int)] = [:]
        let matched: [(deck: Int, distance: Double, piece: Int)]? = requestedLevel.flatMap { want in
            guard want > 0 else { return nil }
            let clamped = min(want, Map3DRoadBridges.maxLevel)
            let exact = candidates.filter { bridges.pieces[$0.piece].level == clamped }
            return exact.isEmpty || Self.handsOver(exact, of: candidates, in: bridges, at: p) ? nil : exact
        }
        if let closest = (matched ?? candidates).min(by: { ($0.distance, $0.piece) < ($1.distance, $1.piece) }) {
            let level = bridges.pieces[closest.piece].level
            // But every level's on a deck a suspension bridge's cables
            // carry (decision 869): that is one deck at one height, the
            // cables hung from its road, and the lower deck's roads
            // (青馬大橋's sheltered carriageways, `layer` 2 under its
            // `layer` 3) lie in it. Which bridges are one deck depends on
            // which of their ends a scene holds, so a scene amid the span
            // stood them at their own level, 15 m under the deck with no
            // pier to stand on, and one holding the ends lifted them into
            // it: a chunk built apart finds what the whole scene does.
            let hung = candidates.contains { bridges.pieces[$0.piece].level != level } && hangsFromCables(x: Float(p.x), z: Float(p.z))
            let pool = hung ? candidates : (matched ?? candidates.filter { bridges.pieces[$0.piece].level == level })
            for found in pool {
                if let kept = nearest[found.deck], (kept.distance, kept.piece) <= (found.distance, found.piece) { continue }
                nearest[found.deck] = (found.distance, found.piece)
            }
        }
        for (_, found) in nearest.sorted(by: { $0.key < $1.key }) {
            best = (max(best.rise, pieceRise(bridges, piece: found.piece, at: p, ground: ground())), true)
        }
        for number in bridges.endCells[key] ?? [] {
            let end = bridges.ends[number]
            // ROAD-STACK-RAMP: by the way along the roads running on.
            if !end.ways.isEmpty {
                guard let out = bridges.rampWay(end, at: p, along: along) else { continue }
                let fall = Float(max(out, 0)) - end.plateau
                let rise = end.rise - end.grade * max(fall, 0)
                guard fall <= Map3DRoadBridges.longestRamp, rise > 0 else { continue }
                best.rise = max(best.rise, rise)
                continue
            }
            let vx = p.x - end.point.x, vz = p.z - end.point.z
            let out = vx * end.outward.x + vz * end.outward.z
            guard out >= -1 else { continue }
            let lateral = abs(vx * end.outward.z - vz * end.outward.x)
            guard lateral <= Double(end.half) + 0.15 * max(out, 0) else { continue }
            if let along, abs(along.x * end.outward.x + along.z * end.outward.z) < 0.9 { continue }
            let fall = Float(max(out, 0)) - end.plateau
            let rise = end.rise - end.grade * max(fall, 0)
            // A ramp longer than the longest stands as the deck's end.
            // Review H4: only on a road running on from it.
            guard fall <= Map3DRoadBridges.longestRamp, rise > 0, bridges.isOn(p, end.roads) else { continue }
            best.rise = max(best.rise, rise)
        }
        // Decision 391 (續篇二): a road on the ground lifted over the
        // track, on its deck across the track's ground.
        // Decision 1065: or a side street meeting a ramp (`!join.ways.isEmpty`),
        // following its own bends back to the ground at 15 %.
        for number in onDeck ? [] : bridges.joinCells[key] ?? [] {
            let join = bridges.joins[number]
            if !join.ways.isEmpty {
                guard let out = bridges.wayAlong(join.roads, ways: join.ways, at: p, along: along) else { continue }
                let distance = Float(out)
                guard distance <= join.reach else { continue }
                let rise = join.height - join.grade * max(0, distance - join.plateau)
                guard rise > 0 else { continue }
                best = (max(best.rise, rise), best.onBridge || (join.isBridge && distance <= join.plateau))
                continue
            }
            let vx = p.x - join.point.x, vz = p.z - join.point.z
            let out = Float(abs(vx * join.along.x + vz * join.along.z))
            guard out <= join.reach, Float(abs(vx * join.along.z - vz * join.along.x)) <= join.half + 0.5 + 0.1 * max(0, out - join.plateau) else { continue }
            if let along, abs(along.x * join.along.x + along.z * join.along.z) < 0.9 { continue }
            let rise = join.height - join.grade * max(0, out - join.plateau) - ground()
            guard rise > 0, bridges.isOn(p, join.roads) else { continue }
            best = (max(best.rise, rise), best.onBridge || (join.isBridge && out <= join.plateau))
        }
        // Decision 834: a motorway on its profile: a deck no lower, a road
        // on the ground lifted over it (a deck once its girder is clear)
        // or down in its cutting.
        if !state.roadGrade.isEmpty, let graded = state.roadGrade.profile(at: p, along: along, onDeck: onDeck) {
            let rise = graded.height - ground()
            if onDeck {
                best = (max(best.rise, rise), true)
            } else if graded.inCut, best.rise <= 0 {
                best.rise = rise
            } else if rise > best.rise {
                best = (rise, best.onBridge || rise >= Map3DElevatedLook.roadBridge.girderDepth + 0.5)
            }
        }
        return best
    }

    /// Decision 1846: whether the decks of a road's own level over `p`
    /// (`own`, of the `candidates` there) hand it over to another level's:
    /// `p` at or past the end of the one piece of that level, where a
    /// piece of another level joins it end to end. Both roads take one
    /// height there, the nearest deck's, as before decision 1790: at its
    /// own level each ended on its own side of the step between them, the
    /// upper one's road out over the lower's first metres and their lanes
    /// too far apart in height to be one way (Hong Kong Mid-Levels, a link
    /// road of `layer` 4 running on as one of `layer` 2). Where the level
    /// goes on past the end (a tile's edge), it holds.
    static func handsOver(_ own: [(deck: Int, distance: Double, piece: Int)], of candidates: [(deck: Int, distance: Double, piece: Int)],
                          in bridges: Map3DRoadBridges, at p: Map3DBaseMap.Point) -> Bool {
        guard own.count < candidates.count, let one = own.min(by: { $0.distance < $1.distance }), own.allSatisfy({ $0.piece == one.piece })
        else { return false }
        func apart(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        func ends(_ piece: Int) -> [Map3DBaseMap.Point] { [bridges.pieces[piece].points.first, bridges.pieces[piece].points.last].compactMap { $0 } }
        // The end nothing of its piece is nearer `p` than, to a centimetre.
        return ends(one.piece).contains { end in
            apart(p, end) <= one.distance + 0.01 && candidates.contains { other in
                other.deck == one.deck && bridges.pieces[other.piece].level != bridges.pieces[one.piece].level
                    && ends(other.piece).contains { apart($0, end) <= Map3DRoadBridges.join }
            }
        }
    }

    /// Decision 391 (the owner, 2026-10-24: too many parapets): whether
    /// another road's surface (a deck, or a road on the ground or ramping
    /// onto a deck) covers level point `probe` within `within` metres of
    /// `height` over the sea: a road beside the one along `centre`, at its
    /// height, so no parapet or wall stands between them.
    mutating func roadBeside(_ probe: Map3DBaseMap.Point, of centre: Map3DBaseMap.Point, at height: Float, within: Float) -> Bool {
        let key = Map3DRoadBridges.key(probe.x, probe.z)
        // Decision 876 (later): copied only where a cell holds one.
        let bridges = state.roadBridges.segments[key] == nil && state.roadBridges.groundCells[key] == nil ? Map3DRoadBridges() : state.roadBridges
        // Over the probe, and not the road along `centre` itself
        // (BRIDGE-MIDDLE-PARAPET: one through its very middle, however
        // near another overlaps it).
        func covers(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point, half: Float) -> Bool {
            Map3DRoadBridges.nearest(probe, a, b).distance <= Double(half)
                && Map3DRoadBridges.nearest(centre, a, b).distance > Map3DRoadBridges.sameLine
        }
        for (number, index) in bridges.segments[key] ?? [] {
            let piece = bridges.pieces[number]
            let a = piece.points[index - 1], b = piece.points[index]
            guard covers(a, b, half: Map3DRoadBridges.half(piece.kind)) else { continue }
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            let share = length > 0 ? ((probe.x - a.x) * dx + (probe.z - a.z) * dz) / (length * length) : 0.5
            if share < 0 && index == 1 && piece.opens.first || share > 1 && index == piece.points.count - 1 && piece.opens.last { continue }
            // Decision 865: on its own bed.
            let ground = roadGround(at: probe, along: length > 0.01 ? (dx / length, dz / length) : nil, onDeck: true)
            let top = ground + Self.lift(of: piece.kind) + pieceRise(bridges, piece: number, at: probe, ground: ground)
            if abs(top - height) < within { return true }
        }
        for (number, index) in bridges.groundCells[key] ?? [] {
            let road = bridges.grounds[number]
            let a = road.points[index - 1], b = road.points[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01, covers(a, b, half: Map3DRoadBridges.half(road.kind, ramp: road.isRamp)) else { continue }
            let top = roadGround(at: probe, along: (dx / length, dz / length), onDeck: false) + Self.lift(of: road.kind)
                + roadRise(at: probe, along: (dx / length, dz / length), onDeck: false).rise
            if abs(top - height) < within { return true }
        }
        return false
    }

    /// Decision 876 (later): `bridges`, or none where cell `key` holds
    /// none of what ``roadRise(at:along:onDeck:)`` reads by cell: the
    /// decks' segments (with `decks`), the ends, the joins (with `joins`).
    static func bridgesNear(_ bridges: Map3DRoadBridges, key: Map3DScene.ChunkKey, decks: Bool, ends: Bool, joins: Bool) -> Map3DRoadBridges {
        if decks, bridges.segments[key] != nil { return bridges }
        if ends, bridges.endCells[key] != nil { return bridges }
        if joins, bridges.joinCells[key] != nil { return bridges }
        return Map3DRoadBridges()
    }

    /// Decision 391: whether a road from `a` to `b` may come near a
    /// raised road (a bridge or a ramp onto one).
    func nearRaisedRoad(from a: Map3DBaseMap.Point, to b: Map3DBaseMap.Point) -> Bool {
        guard !state.roadBridges.isEmpty || !state.roadGrade.isEmpty else { return false }
        let low = Map3DRoadBridges.key(min(a.x, b.x), min(a.z, b.z)), high = Map3DRoadBridges.key(max(a.x, b.x), max(a.z, b.z))
        for row in low.row...high.row {
            for column in low.column...high.column {
                let key = Map3DScene.ChunkKey(column: column, row: row)
                if state.roadBridges.segments[key] != nil || state.roadBridges.endCells[key] != nil || state.roadBridges.joinCells[key] != nil { return true }
                // Decision 834: a motorway off its ground.
                if state.roadGrade.cells[key] != nil { return true }
            }
        }
        return false
    }
}
