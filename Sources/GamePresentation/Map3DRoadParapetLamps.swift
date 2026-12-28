import GameCore

// Decision 2342 (ELEVATED-ROAD-PARAPET-LAMPS): street lights on the parapets
// of the elevated main roads.
//
// The street lights (decision 244) stand on a street's pavement and leave
// every raised road out (``Map3DScene/Builder/propRise``), so an expressway's
// viaduct crossed a lit city in the dark. Here its lights stand on the
// parapet itself, where a real viaduct bolts them: one over each pier
// (``Map3DElevatedLook/pierSpacing``), on a one-way carriageway along its
// outer side, on a two-way road by turns on either side.
//
// Drawn as part of the chunk in full, not as instances of the street
// light's model: the pass that lays the instances' pools
// (``Map3DScene/Builder/addLampPools()``) lays each on the ground, 9 m and
// more under these. Nothing of them but their light is drawn from afar.

/// Decision 2342: the street lights on the elevated roads' parapets.
enum Map3DRoadParapetLamps {
    /// A light on a parapet.
    struct Lamp: Sendable {
        /// Its foot, on the middle of the parapet's top.
        let foot: Map3DPoint
        /// The level way its road runs, a metre long.
        let along: Map3DPoint
        /// The level way its arm reaches, over the road, a metre long.
        let inward: Map3DPoint
        /// The road's surface under its head, and round that where its
        /// light ends, none of it past the parapets.
        let pool: Map3DPoint
        let ring: [Map3DPoint]
        let light: Map3DLampLight
        /// Its bridge's level (the tiles' `layer`).
        let level: Int
        /// Where it is on the map, half metres: which of two too near each
        /// other stays, the same however the scene is cut.
        let place: (x: Int32, z: Int32)
    }

    /// A light over each pier, metres.
    static let spacing = Double(Map3DElevatedLook.roadBridge.pierSpacing)
    /// The least its road stands over the ground, metres: a first level's
    /// 9 m and what is left of it at a bridge's end (6 m), not a ramp on
    /// its way down or a bridge at its banks' height.
    static let lowest: Float = 5
    /// The shortest a deck reaches across the map, metres: some three
    /// spans; a shorter one is an overpass lit from the street.
    static let shortest = 120.0
    /// How far each way along the road its parapet must go on, metres: none
    /// at the gap where a ramp joins.
    static let clearRun = 6.0
    /// The least along one parapet between two lights, metres: where the
    /// map cuts a viaduct into roads, each counted from its own first point.
    static let apart = 24.0
    /// Its mast's height over the parapet: its head 8.6 m over the road, as
    /// the street's lights.
    static let mast: Float = 7.6
    /// How far over the road its head is from the mast, metres.
    static let reach: Float = 2
    /// The room it keeps under what passes over it, metres.
    static let headroom: Float = 1.5

    /// The roads whose decks have them: the expressways and main roads, not
    /// their link roads, where the lanes part and meet.
    static func lights(_ road: Map3DBaseMap.Road) -> Bool {
        guard road.bridgeLevel > 0, !road.isRamp, road.points.count >= 2 else { return false }
        switch road.kind {
        case .motorway, .trunk, .primary: return true
        case .secondary, .tertiary, .minor, .service: return false
        }
    }

    /// `lamps` without those nearer than ``apart`` to another along the same
    /// parapet: of two, the one further south-east on the map goes.
    static func spaced(_ lamps: [Lamp]) -> [Lamp] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        func key(_ p: Map3DPoint) -> Map3DScene.ChunkKey { Map3DRoadBridges.key(Double(p.x), Double(p.z)) }
        for (number, lamp) in lamps.enumerated() { cells[key(lamp.foot), default: []].append(number) }
        return lamps.enumerated().filter { number, lamp in
            let at = key(lamp.foot)
            for row in at.row - 1...at.row + 1 {
                for column in at.column - 1...at.column + 1 {
                    for other in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where other != number {
                        let them = lamps[other]
                        let off = Map3DPoint(them.foot.x - lamp.foot.x, 0, them.foot.z - lamp.foot.z)
                        guard them.level == lamp.level, abs(them.along.dot(lamp.along)) >= 0.9, abs(off.dot(lamp.inward)) < 3,
                              abs(off.dot(lamp.along)) < Float(apart) else { continue }
                        if (them.place.x, them.place.z, other) < (lamp.place.x, lamp.place.z, number) { return false }
                    }
                }
            }
            return true
        }.map(\.element)
    }
}

extension Map3DMesh {
    /// Decision 2342: a light on a parapet: a foot on its top, a tapering
    /// mast, an arm over the road and a flat head, lit on its sides and
    /// underneath after dark.
    mutating func addParapetLamp(_ lamp: Map3DRoadParapetLamps.Lamp) {
        let steel = Map3DPalette.steel, up = Map3DPoint(0, 1, 0)
        let top = lamp.foot + up * Map3DRoadParapetLamps.mast, head = top + lamp.inward * Map3DRoadParapetLamps.reach
        addBox(base: lamp.foot, forward: lamp.along, length: 0.4, width: 0.26, height: 0.3, top: steel, side: steel)
        addShaft(low: lamp.foot, lowHalf: (0.1, 0.1), high: top, highHalf: (0.06, 0.06), along: lamp.along, across: lamp.inward, color: steel, capped: true)
        addBar(from: top + up * -0.1, to: head + up * 0.05, thick: 0.1, color: steel)
        addBox(base: head, forward: lamp.inward, length: 0.8, width: 0.34, height: 0.08, top: steel, side: steel)
        let first = vertices.count
        addBox(base: head + up * -0.1, forward: lamp.inward, length: 0.7, width: 0.28, height: 0.1, top: lamp.light.head, side: lamp.light.head,
               capped: false, shaded: false)
        let half = (lamp.inward * 0.35, lamp.along * 0.14), low = head + up * -0.1
        addFace([low + half.0 + half.1, low + half.0 - half.1, low - half.0 - half.1, low - half.0 + half.1], awayFrom: head, color: lamp.light.head)
        makeGlowing(from: first)
    }
}

extension Map3DScene.Builder {
    /// Decision 2342: the lights on the parapets of `roads`' elevated decks
    /// (``Map3DRoadParapetLamps``), each on its deck as
    /// ``addRoadBridges(_:look:)`` lays it: none where another road lies
    /// beside the deck at its height (no parapet stands there), where
    /// anything passes close over it, nor on a landmark's or a suspension
    /// bridge, which have their own.
    mutating func roadParapetLamps(_ roads: [Map3DBaseMap.Road]) -> [Map3DRoadParapetLamps.Lamp] {
        typealias Point = Map3DBaseMap.Point
        typealias Lamps = Map3DRoadParapetLamps
        let bridges = state.roadBridges, look = Map3DElevatedLook.roadBridge
        guard !bridges.pieces.isEmpty else { return [] }
        // How far each deck reaches across the map.
        var low = [Point](repeating: .init(x: .infinity, z: .infinity), count: bridges.decks.count)
        var high = [Point](repeating: .init(x: -.infinity, z: -.infinity), count: bridges.decks.count)
        for piece in bridges.pieces {
            for p in piece.points {
                low[piece.deck] = .init(x: min(low[piece.deck].x, p.x), z: min(low[piece.deck].z, p.z))
                high[piece.deck] = .init(x: max(high[piece.deck].x, p.x), z: max(high[piece.deck].z, p.z))
            }
        }
        func isLong(_ deck: Int) -> Bool {
            let dx = high[deck].x - low[deck].x, dz = high[deck].z - low[deck].z
            return dx * dx + dz * dz >= Lamps.shortest * Lamps.shortest
        }
        let east = originX / Self.metre, south = originY / Self.metre
        var found: [Lamps.Lamp] = []
        for road in roads where Lamps.lights(road) {
            let line = road.points
            let width = road.kind.width(ramp: false) + 2 * Self.sidewalk(of: road.kind), lift = Self.lift(of: road.kind)
            let edge = width / 2 - 0.15, inside = edge - 0.15
            var starts = [0.0]
            for (a, b) in zip(line, line.dropFirst()) { starts.append(starts[starts.count - 1] + ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()) }
            // The deck `way` metres along the road, between the points
            // ``addRoadBridges(_:look:)`` lays it by; `nil` off it.
            func deck(_ way: Double) -> (top: Map3DPoint, along: Map3DPoint, at: Point, rise: Float)? {
                guard way >= 0, way <= starts[starts.count - 1],
                      let index = line.indices.dropFirst().first(where: { starts[$0] >= way && starts[$0] - starts[$0 - 1] > 0.01 }) else { return nil }
                let a = line[index - 1], b = line[index], length = starts[index] - starts[index - 1]
                let along = (x: (b.x - a.x) / length, z: (b.z - a.z) / length)
                let steps = max(1, Int((length / Self.raisedStep).rounded(.up)))
                let place = (way - starts[index - 1]) / length * Double(steps), step = min(Int(place), steps - 1)
                var ends: [(top: Map3DPoint, rise: Float)] = []
                for number in [step, step + 1] {
                    let t = Double(number) / Double(steps), p = Point(x: a.x + (b.x - a.x) * t, z: a.z + (b.z - a.z) * t)
                    let raised = roadRise(at: p, along: along, onDeck: true, level: road.bridgeLevel)
                    guard raised.onBridge else { return nil }
                    ends.append((Map3DPoint(Float(p.x), roadGround(at: p, along: along, onDeck: true) + lift + raised.rise, Float(p.z)), raised.rise))
                }
                let share = Float(place - Double(step)), top = ends[0].top + (ends[1].top - ends[0].top) * share
                return (top, Map3DPoint(Float(along.x), 0, Float(along.z)), Point(x: Double(top.x), z: Double(top.z)), min(ends[0].rise, ends[1].rise))
            }
            // Whether the deck has a parapet on its side `out`, as
            // ``addRoadBridges(_:look:)`` asks.
            func hasParapet(_ on: (top: Map3DPoint, along: Map3DPoint, at: Point, rise: Float), _ side: Float) -> Bool {
                let probe = on.top + Map3DPoint(-on.along.z, 0, on.along.x) * (side * (width / 2 + Map3DRoadBridges.beside))
                return !roadBeside(Point(x: Double(probe.x), z: Double(probe.z)), of: on.at, at: on.top.y, within: look.parapet)
            }
            for number in 0..<max(Int((starts[starts.count - 1] / Lamps.spacing + 0.5).rounded(.down)), 0) {
                let way = (Double(number) + 0.5) * Lamps.spacing
                guard let on = deck(way), on.rise >= Lamps.lowest, Map3DRoadMarkings.inside(on.at, road.bounds) else { continue }
                let piece = (bridges.segments[Map3DRoadBridges.key(on.at.x, on.at.z)] ?? []).first {
                    let piece = bridges.pieces[$0.piece]
                    return piece.level == min(road.bridgeLevel, Map3DRoadBridges.maxLevel)
                        && Map3DRoadBridges.nearest(on.at, piece.points[$0.index - 1], piece.points[$0.index]).distance <= Map3DRoadBridges.sameLine
                }
                guard let piece, isLong(bridges.pieces[piece.piece].deck), !standsOnArchBridge(x: on.top.x, z: on.top.z),
                      !onSuspensionBridge(on.top) else { continue }
                // The right of the way is 1: the outer side of traffic
                // that keeps right.
                let outer = self.look.streets.trafficSide
                let first: Float = road.oneway || number % 2 == 0 ? outer : -outer
                let beside = [deck(way - Lamps.clearRun), on, deck(way + Lamps.clearRun)].compactMap { $0 }
                guard let side = [first, -first].first(where: { side in beside.allSatisfy { hasParapet($0, side) } }) else { continue }
                let out = Map3DPoint(-on.along.z, 0, on.along.x) * side
                let foot = on.top + out * edge + Map3DPoint(0, look.parapet, 0)
                guard isOpenAbove(foot, level: road.bridgeLevel) else { continue }
                let place = (x: Int32(truncatingIfNeeded: Int(((Double(foot.x) + east) * 2).rounded())), z: Int32(truncatingIfNeeded: Int(((Double(foot.z) + south) * 2).rounded())))
                // Its light on the deck, no wider than the deck is.
                let radius = Self.lampPoolRadius, across = edge - Lamps.reach
                let ends = [deck(way - Double(radius)), deck(way + Double(radius))].map { $0.map { ($0.top.y - on.top.y) / radius } }
                func surface(_ forward: Float, _ outward: Float) -> Map3DPoint {
                    let climb = forward < 0 ? ends[0] ?? ends[1].map { -$0 } : ends[1] ?? ends[0].map { -$0 }
                    return on.top + on.along * forward + out * outward + Map3DPoint(0, abs(forward) * (climb ?? 0) + Map3DShadow.lift, 0)
                }
                // Round it the way the street lights' go, seen from above.
                let ring = Map3DProp.poolRing.map { surface($0.x * radius, min(max(across + $0.z * side * radius, -inside), inside)) }
                found.append(.init(foot: foot, along: on.along, inward: out * -1, pool: surface(0, across), ring: ring,
                                   light: self.look.streets.lampLight(road.kind, at: place), level: road.bridgeLevel, place: place))
            }
        }
        return Lamps.spaced(found)
    }

    /// Decision 2342: the elevated roads' lights, and their light on the
    /// decks after dark, as strong as a street light's.
    mutating func addRoadParapetLamps(_ roads: [Map3DBaseMap.Road]) {
        let kept = target
        target = .near
        defer { target = kept }
        for lamp in roadParapetLamps(roads) {
            mesh(at: lamp.foot) { $0.addParapetLamp(lamp) }
            shadow(at: key(of: lamp.foot), size: 4 * Self.lampPoolRadius) {
                $0.addPool(centre: lamp.pool, ring: lamp.ring, colour: lamp.light.colour, strength: Self.lampPoolStrength)
            }
        }
    }

    /// Whether `p` is on a suspension bridge, from one anchorage to the other.
    private mutating func onSuspensionBridge(_ p: Map3DPoint) -> Bool {
        suspensionBridges().contains { bridge in
            let from = Map3DPoint(p.x - bridge.first.x, 0, p.z - bridge.first.z)
            return bridge.ends.contains(from.dot(bridge.along)) && abs(from.dot(bridge.across)) <= Map3DSuspensionBridge.corridor
        }
    }

    /// Whether a light standing at `foot`, on a deck of `level`, has nothing
    /// over it that it would reach: no road of a higher level, and no track
    /// on a viaduct.
    private mutating func isOpenAbove(_ foot: Map3DPoint, level: Int) -> Bool {
        let p = Map3DBaseMap.Point(x: Double(foot.x), z: Double(foot.z)), reach = Double(Map3DRoadParapetLamps.reach)
        let bridges = state.roadBridges, wide = Double(Map3DRoadBridges.half(.motorway)) + reach
        let low = Map3DRoadBridges.key(p.x - wide, p.z - wide), high = Map3DRoadBridges.key(p.x + wide, p.z + wide)
        for row in low.row...high.row {
            for column in low.column...high.column {
                for (number, index) in bridges.segments[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = bridges.pieces[number]
                    guard piece.level > level else { continue }
                    if Map3DRoadBridges.nearest(p, piece.points[index - 1], piece.points[index]).distance <= Double(Map3DRoadBridges.half(piece.kind, ramp: piece.isRamp)) + reach { return false }
                }
            }
        }
        let top = foot.y + Map3DRoadParapetLamps.mast + Map3DRoadParapetLamps.headroom
        let near = Float(reach) + Self.deckWidth / 2
        let first = Map3DTrackCover.key(x: foot.x - near, z: foot.z - near), last = Map3DTrackCover.key(x: foot.x + near, z: foot.z + near)
        for row in first.row...last.row {
            for column in first.column...last.column {
                for number in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let track = trackCover.pieces[number]
                    guard track.isViaduct, max(track.a.y, track.b.y) > foot.y - Map3DElevatedLook.roadBridge.parapet, min(track.a.y, track.b.y) - Self.bedDrop - track.girderDepth < top else { continue }
                    let a = Map3DBaseMap.Point(x: Double(track.a.x), z: Double(track.a.z)), b = Map3DBaseMap.Point(x: Double(track.b.x), z: Double(track.b.z))
                    if Map3DRoadBridges.nearest(p, a, b).distance <= Double(near) { return false }
                }
            }
        }
        return true
    }
}
