import GameCore

// Decision 941 (later, LEVEL-CROSSING-REAL-MAP; the owner's IMG_5594 of
// 2026-11-25, 146: 「已經是最新版 但遊戲還是沒有鋪平交道」): decisions 263
// and 941 laid a level crossing only where a seeded street of a map with
// no base map crosses the track. On a real-world map the base map's roads
// (and the player's own, decision 438) ran on under the track's bed where
// they crossed it on the level (decision 391's `.level`, "平交道照舊",
// which drew nothing), the player's track and the real lines' alike. They
// get the seeded streets' crossing now: its deck, ramps, hatching, stop
// lines, barriers and booms, and the traffic over it.

extension Map3DScene.Builder {
    /// The most a level crossing's deck may stand over its road, metres:
    /// the track's bed on the ground (``Map3DScene/railLift`` and the
    /// deck's own ``Map3DLevelCrossing/deckRise``) with a little to
    /// spare. Higher, the track is on a bank the road goes over or under
    /// (decision 391), not a level crossing.
    static let levelCrossingMostRise: Float = 1.6

    /// The most apart, metres along a road, the tracks one level crossing
    /// covers on a real map: a double track's two and a siding or two, as
    /// a crossing at a station's end has. Further apart, the road is taken
    /// as crossing each on a deck of its own.
    static let realCrossingMostSpread: Float = 16

    /// Decision 1092 (`REF-TRA-OFFICIAL-CROSSINGS`): calibration constants for
    /// matching, deduplicating and snapping Taiwan Railway's 384 official
    /// level crossings (``TraOfficialCrossings``) onto surface track.
    static let officialDedupeRadius: Float = 28
    static let officialMergeRadius: Float = 16
    static let officialTrackSnapRadius: Float = 25
    static let officialRoadSearchRadius: Float = 25
    static let officialTrackSpacing: Float = 4

    /// Decision 1092: expected crossing spread along the street for an
    /// official TRA crossing with `tracks` tracks crossed at `crossingSine`.
    static func officialSpread(tracks: UInt8, crossingSine: Float) -> Float {
        guard tracks >= 2 else { return 0 }
        return min(Float(tracks - 1) * Self.officialTrackSpacing / max(crossingSine, 0.5), Self.realCrossingMostSpread)
    }

    /// Decision 941 (later): a level crossing wherever a road on the ground
    /// (``groundRoadLines``) crosses track laid on the ground: the player's
    /// (``trackLines`` on the surface, not a guideway's) or a real line's
    /// (``realSurfaceLines``), more than 30° off it, the track's bed no
    /// higher over the road than ``levelCrossingMostRise``, not where the
    /// road ends at the track or is lifted over it (decision 391). Each in
    /// the region once; laid as a seeded street's is, its traffic and
    /// walkers lifted over its deck.
    ///
    /// Decision 1901: over a light rail's or a street tram's track alone
    /// (``TrackState/lightRailTrackLines``, ``RealTrainState/realLightRailLines``)
    /// an open one: the paint, no barriers, no warning post, no bells
    /// (``Map3DLevelCrossing/isLightRail``). Where a railway's track runs
    /// beside it on the same deck, the railway's.
    ///
    /// Decision 1960: none over a real railway's track in Hong Kong, whose
    /// heavy railways have no public level crossing
    /// (``Map3DStreetRegion/hasRailwayCrossings``): a road and a real line
    /// meeting on the level there is the map's data, not a crossing. A
    /// light rail's are laid as anywhere, and over the player's own track
    /// the deck alone (decision 1936), or the road would run through it.
    ///
    /// Decision 1092: on Taiwan real-world maps, calibrates procedural hits
    /// against ``TraOfficialCrossings`` (384 official TRA crossings) to
    /// eliminate nearby duplicate hits, calibrate multi-track spread, and fill
    /// blind spots where OSM roads miss an official crossing.
    mutating func addRealLevelCrossings() {
        // The railways' first, then (decision 1901) the light rails'.
        let own = state.track.trackLines.enumerated().filter { $0.element.kind == .surface && !state.track.guidedTrackLines.contains($0.offset) }
        let lightRail = state.track.lightRailTrackLines
        var segments: [(p: Map3DPoint, q: Map3DPoint)] = []
        func add(_ line: [Map3DPoint]) {
            for (p, q) in zip(line, line.dropFirst()) { segments.append((p, q)) }
        }
        for line in own where !lightRail.contains(line.offset) { add(line.element.points) }
        if look.streets.hasRailwayCrossings { state.realTrains.realSurfaceLines.forEach(add) }
        let railways = segments.count
        for line in own where lightRail.contains(line.offset) { add(line.element.points) }
        state.realTrains.realLightRailLines.forEach(add)
        guard !segments.isEmpty else { return }
        var index: [Int64: [Int]] = [:]
        for (number, segment) in segments.enumerated() {
            let (p, q) = segment
            for key in Self.trackCells(low: (min(p.x, q.x), min(p.z, q.z)), high: (max(p.x, q.x), max(p.z, q.z))) {
                index[key, default: []].append(number)
            }
        }
        var found: [Map3DLevelCrossing] = []
        var open: [Map3DLevelCrossing] = []
        if !state.baseMap.groundRoadLines.isEmpty {
            for road in state.baseMap.groundRoadLines where road.points.count >= 2 {
                let line = road.points
                // Each track crossed: how far along the road, where (at the
                // rails' height), the track's way and the road's.
                var hits: [(d: Float, point: Map3DPoint, way: Map3DPoint, along: Map3DPoint, isLightRail: Bool)] = []
                var travelled: Float = 0
                for (a, b) in zip(line, line.dropFirst()) {
                    let length = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
                    defer { travelled += length }
                    guard length > 0.01, let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
                    var seen = Set<Int>()
                    for key in Self.trackCells(low: (min(a.x, b.x), min(a.z, b.z)), high: (max(a.x, b.x), max(a.z, b.z))) {
                        for number in index[key] ?? [] where seen.insert(number).inserted {
                            let (p, q) = segments[number]
                            guard let hit = Self.intersection(a, b, p, q),
                                  let way = Map3DPoint(q.x - p.x, 0, q.z - p.z).normalized,
                                  abs(way.x * along.z - way.z * along.x) >= 0.5 else { continue }
                            let d = travelled + Map3DPoint(hit.x - a.x, 0, hit.z - a.z).length
                            // A piece's end shared with the next: one place.
                            if hits.contains(where: { abs($0.d - d) < 1 }) { continue }
                            let span = Map3DPoint(q.x - p.x, 0, q.z - p.z).length
                            let t = span > 0 ? min(max(Map3DPoint(hit.x - p.x, 0, hit.z - p.z).length / span, 0), 1) : 0
                            hits.append((d, Map3DPoint(hit.x, p.y + (q.y - p.y) * t, hit.z), way, along, number >= railways))
                        }
                    }
                }
                hits.sort { $0.d < $1.d }
                var first = 0
                while first < hits.count {
                    // The tracks crossed one after another, each within
                    // ``Map3DLevelCrossing/mostSpread`` of the last.
                    var last = first
                    while last + 1 < hits.count, hits[last + 1].d - hits[last].d <= Map3DLevelCrossing.mostSpread { last += 1 }
                    defer { first = last + 1 }
                    let group = hits[first...last]
                    guard let low = group.first, let high = group.last,
                          high.d - low.d <= Self.realCrossingMostSpread,
                          // Not where the road ends: it meets the track there.
                          low.d > 2, high.d < travelled - 2 else { continue }
                    let middle = (low.d + high.d) / 2
                    let at = Map3DPoint(low.point.x, 0, low.point.z) + low.along * (middle - low.d)
                    let height = group.map(\.point.y).reduce(0, +) / Float(group.count)
                    var crossing = Map3DLevelCrossing(point: Map3DPoint(at.x, height, at.z), along: low.along, kind: road.kind,
                                                      trackWay: low.way, spread: high.d - low.d)
                    crossing.isLightRail = group.allSatisfy(\.isLightRail)
                    guard contains(x: originX + Double(at.x) * Self.metre, y: originY + Double(at.z) * Self.metre),
                          !(crossing.isLightRail ? open : found).contains(where: { abs($0.point.x - at.x) < 2 && abs($0.point.z - at.z) < 2 }),
                          !state.streets.crossings.contains(where: { abs($0.point.x - at.x) < 2 && abs($0.point.z - at.z) < 2 }) else { continue }
                    // On the level: the deck just over the road, which is not
                    // lifted over the track there.
                    let surface = roadGround(at: Map3DBaseMap.Point(x: Double(at.x), z: Double(at.z)), onDeck: false) + Self.lift(of: road.kind)
                    let rise = crossing.deckTop - surface
                    guard rise >= 0, rise <= Self.levelCrossingMostRise,
                          !roadRise(at: Map3DBaseMap.Point(x: Double(at.x), z: Double(at.z)), along: (Double(low.along.x), Double(low.along.z)),
                                    onDeck: false).onBridge else { continue }
                    if crossing.isLightRail {
                        // Rails lying in the street (decision 1196) have
                        // nothing to climb over.
                        crossing.isFlush = crossing.point.y - surface < Map3DLevelCrossing.deckRise
                        open.append(crossing)
                    } else {
                        found.append(crossing)
                    }
                }
            }
        }
        // The official crossings are Taiwan Railway's: off its track only.
        calibrateOfficialTaiwanCrossings(&found, segments: Array(segments[..<railways]), index: index.mapValues { $0.filter { $0 < railways } })
        found += open.filter { crossing in
            !found.contains { abs($0.point.x - crossing.point.x) < 2 && abs($0.point.z - crossing.point.z) < 2 }
        }
        guard !found.isEmpty else { return }
        let start = state.streets.crossings.count
        state.streets.crossings += found
        registerLevelCrossings(state.streets.crossings[start...])
        for number in start..<state.streets.crossings.count {
            state.streets.crossings[number].region = look.streets
            state.streets.crossings[number].gateFeet = addLevelCrossing(state.streets.crossings[number])
        }
        addRelayBoxes(Array(state.streets.crossings[start...]))
        addCrossingSigns(Array(state.streets.crossings[start...]))
        streetLife.lift(over: found)
    }

    /// Decision 1092 (`REF-TRA-OFFICIAL-CROSSINGS`): calibrates procedural
    /// level crossings on Taiwan real-world maps using ``TraOfficialCrossings``.
    private mutating func calibrateOfficialTaiwanCrossings(
        _ found: inout [Map3DLevelCrossing],
        segments: [(p: Map3DPoint, q: Map3DPoint)],
        index: [Int64: [Int]]
    ) {
        guard look.streets == .taiwan, let frame = RealWorldFrame(world: world) else { return }
        let margin = Double(Self.officialDedupeRadius + Self.officialTrackSnapRadius) * Self.metre
        let minX = region.minX - margin, maxX = region.maxX + margin
        let minY = region.minY - margin, maxY = region.maxY + margin
        var removed = Set<Int>()
        var additions: [Map3DLevelCrossing] = []

        for entry in TraOfficialCrossings.all {
            let worldPos = frame.worldPosition(latitude: entry.latitude, longitude: entry.longitude)
            guard worldPos.x >= minX, worldPos.x <= maxX, worldPos.y >= minY, worldPos.y <= maxY else { continue }
            let target = Map3DPoint(Float((worldPos.x - originX) / Self.metre), 0, Float((worldPos.y - originY) / Self.metre))

            var bestIdx: Int?
            var bestDist = Self.officialDedupeRadius + 1
            var nearbyIndices: [Int] = []
            for idx in found.indices where !removed.contains(idx) {
                let dx = found[idx].point.x - target.x
                let dz = found[idx].point.z - target.z
                let dist = (dx * dx + dz * dz).squareRoot()
                if dist <= Self.officialDedupeRadius {
                    nearbyIndices.append(idx)
                    if dist < bestDist {
                        bestDist = dist
                        bestIdx = idx
                    }
                }
            }

            if let best = bestIdx {
                // Calibrate matched procedural crossing's spread and metadata.
                let calibrated = Self.officialSpread(tracks: entry.tracks, crossingSine: found[best].crossingSine)
                if calibrated > found[best].spread {
                    found[best].spread = calibrated
                }
                found[best].officialName = entry.name
                if entry.tracks > 0 { found[best].officialTracks = Int(entry.tracks) }
                found[best].electrified = entry.electrified

                // Deduplicate closely-spaced uncalibrated procedural hits around
                // the same official crossing.
                let anchor = found[best].point
                for idx in nearbyIndices where idx != best && found[idx].officialName == nil {
                    let dx = found[idx].point.x - anchor.x
                    let dz = found[idx].point.z - anchor.z
                    if (dx * dx + dz * dz).squareRoot() <= Self.officialMergeRadius {
                        removed.insert(idx)
                    }
                }
                continue
            }

            // Skip if an existing crossing in `state.streets.crossings` or a
            // previously added official crossing already covers this spot.
            let alreadyCovered = state.streets.crossings.contains {
                let dx = $0.point.x - target.x, dz = $0.point.z - target.z
                return (dx * dx + dz * dz).squareRoot() <= Self.officialDedupeRadius
            } || additions.contains {
                let dx = $0.point.x - target.x, dz = $0.point.z - target.z
                return (dx * dx + dz * dz).squareRoot() <= Self.officialMergeRadius
            }
            guard !alreadyCovered else { continue }

            // Blind-spot fill-in: snap official coordinate to the nearest
            // surface track segment so the deck sits squarely on the rails.
            guard let snap = Self.nearestTrackPoint(to: target, segments: segments, index: index,
                                                    maxDistance: Self.officialTrackSnapRadius) else { continue }
            guard contains(x: originX + Double(snap.point.x) * Self.metre,
                           y: originY + Double(snap.point.z) * Self.metre) else { continue }
            let nearExisting = found.indices.contains { idx in
                guard !removed.contains(idx) else { return false }
                let dx = found[idx].point.x - snap.point.x, dz = found[idx].point.z - snap.point.z
                return (dx * dx + dz * dz).squareRoot() <= Self.officialMergeRadius
            } || state.streets.crossings.contains {
                let dx = $0.point.x - snap.point.x, dz = $0.point.z - snap.point.z
                return (dx * dx + dz * dz).squareRoot() <= Self.officialMergeRadius
            }
            guard !nearExisting else { continue }

            let roadInfo = nearestCrossingRoad(to: snap.point, trackWay: snap.way, maxDistance: Self.officialRoadSearchRadius)
            let along = roadInfo?.along ?? Map3DPoint(-snap.way.z, 0, snap.way.x)
            let kind = roadInfo?.kind ?? .minor
            let crossingSine = max(abs(along.x * snap.way.z - along.z * snap.way.x), 0.5)
            let spread = Self.officialSpread(tracks: entry.tracks, crossingSine: crossingSine)
            let crossing = Map3DLevelCrossing(
                point: snap.point, along: along, kind: kind,
                trackWay: snap.way, spread: spread,
                officialName: entry.name,
                officialTracks: entry.tracks > 0 ? Int(entry.tracks) : nil,
                electrified: entry.electrified
            )
            let surface = roadGround(at: Map3DBaseMap.Point(x: Double(snap.point.x), z: Double(snap.point.z)), onDeck: false) + Self.lift(of: kind)
            let rise = crossing.deckTop - surface
            guard rise >= 0, rise <= Self.levelCrossingMostRise,
                  !roadRise(at: Map3DBaseMap.Point(x: Double(snap.point.x), z: Double(snap.point.z)),
                            along: (Double(along.x), Double(along.z)), onDeck: false).onBridge else { continue }
            additions.append(crossing)
        }

        if !removed.isEmpty {
            found = found.enumerated().compactMap { removed.contains($0.offset) ? nil : $0.element }
        }
        if !additions.isEmpty {
            found += additions
        }
    }

    /// Nearest point on any surface track segment in `index` within
    /// `maxDistance` metres (horizontal) of `target`.
    static func nearestTrackPoint(
        to target: Map3DPoint,
        segments: [(p: Map3DPoint, q: Map3DPoint)],
        index: [Int64: [Int]],
        maxDistance: Float
    ) -> (point: Map3DPoint, way: Map3DPoint, distance: Float)? {
        var seen = Set<Int>()
        var best: (point: Map3DPoint, way: Map3DPoint, distance: Float)?
        for key in Self.trackCells(low: (target.x - maxDistance, target.z - maxDistance),
                                   high: (target.x + maxDistance, target.z + maxDistance)) {
            for number in index[key] ?? [] where seen.insert(number).inserted {
                let (p, q) = segments[number]
                let dx = q.x - p.x, dz = q.z - p.z
                let lenSq = dx * dx + dz * dz
                guard lenSq > 0.0001 else { continue }
                let t = min(max(((target.x - p.x) * dx + (target.z - p.z) * dz) / lenSq, 0), 1)
                let projX = p.x + dx * t
                let projZ = p.z + dz * t
                let dist = ((target.x - projX) * (target.x - projX) + (target.z - projZ) * (target.z - projZ)).squareRoot()
                guard dist <= maxDistance else { continue }
                if let current = best, dist >= current.distance { continue }
                let invLen = 1 / lenSq.squareRoot()
                let way = Map3DPoint(dx * invLen, 0, dz * invLen)
                best = (Map3DPoint(projX, p.y + (q.y - p.y) * t, projZ), way, dist)
            }
        }
        return best
    }

    /// Nearest ground road segment within `maxDistance` metres of `point`
    /// crossing `trackWay` at ≥ 30°, returning its unit direction and kind.
    private func nearestCrossingRoad(
        to point: Map3DPoint,
        trackWay: Map3DPoint,
        maxDistance: Float
    ) -> (along: Map3DPoint, kind: Map3DBaseMap.RoadKind)? {
        var best: (along: Map3DPoint, kind: Map3DBaseMap.RoadKind, distance: Float)?
        for road in state.baseMap.groundRoadLines where road.points.count >= 2 {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                if max(a.x, b.x) < point.x - maxDistance || min(a.x, b.x) > point.x + maxDistance
                    || max(a.z, b.z) < point.z - maxDistance || min(a.z, b.z) > point.z + maxDistance {
                    continue
                }
                let dx = b.x - a.x, dz = b.z - a.z
                let lenSq = dx * dx + dz * dz
                guard lenSq > 0.0001 else { continue }
                let invLen = 1 / lenSq.squareRoot()
                let along = Map3DPoint(dx * invLen, 0, dz * invLen)
                guard abs(trackWay.x * along.z - trackWay.z * along.x) >= 0.5 else { continue }
                let t = min(max(((point.x - a.x) * dx + (point.z - a.z) * dz) / lenSq, 0), 1)
                let projX = a.x + dx * t, projZ = a.z + dz * t
                let dist = ((point.x - projX) * (point.x - projX) + (point.z - projZ) * (point.z - projZ)).squareRoot()
                guard dist <= maxDistance else { continue }
                if let current = best, dist >= current.distance { continue }
                best = (along, road.kind, dist)
            }
        }
        return best.map { ($0.along, $0.kind) }
    }
}

extension Map3DStreetLife {
    /// Decision 941 (later): the traffic's lanes and the pavements'
    /// walkers, laid before level crossings `found`, lifted over their
    /// decks and ramps: looked at every 2 m near one (each level distance
    /// along them as it was, so their stops and crossings keep their
    /// places). Each from its path on the road as laid (``Lane/ground``),
    /// so a scene built again in part, lifting the lanes it keeps over
    /// all its crossings, has them as the scene built whole: over the
    /// crossings there now, not those the track taken up left.
    mutating func lift(over found: [Map3DLevelCrossing]) {
        func lifted(_ path: Map3DStreetLife.Path) -> Map3DStreetLife.Path? {
            let near = found.filter { crossing in
                // Decision 1901: nothing to climb.
                guard !crossing.isFlush else { return false }
                let reach = crossing.rampEnd + crossing.halfWidth + 1
                return crossing.point.x + reach >= path.minimum.x && crossing.point.x - reach <= path.maximum.x
                    && crossing.point.z + reach >= path.minimum.z && crossing.point.z - reach <= path.maximum.z
            }
            guard !near.isEmpty else { return nil }
            func over(_ p: Map3DPoint) -> Map3DPoint {
                let rise = near.map { $0.rise(x: p.x, z: p.z, road: p.y - 0.02) }.max() ?? 0
                return Map3DPoint(p.x, p.y + rise, p.z)
            }
            func touches(_ a: Map3DPoint, _ b: Map3DPoint) -> Bool {
                near.contains { crossing in
                    Map3DScene.Builder.distance(crossing.point, crossing.point, a, b) <= crossing.rampEnd + crossing.halfWidth + 1
                }
            }
            var points = [over(path.points[0])]
            var changed = points[0].y != path.points[0].y
            for (a, b) in zip(path.points, path.points.dropFirst()) {
                let steps = touches(a, b) ? max(1, Int((Map3DPoint(b.x - a.x, 0, b.z - a.z).length / 2).rounded(.up))) : 1
                for step in 1...steps {
                    let point = over(a + (b - a) * (Float(step) / Float(steps)))
                    changed = changed || steps > 1 || point.y != b.y
                    points.append(point)
                }
            }
            return changed ? Map3DStreetLife.Path(points) : nil
        }
        for number in lanes.indices {
            let ground = lanes[number].ground ?? lanes[number].path
            let path = lifted(ground)
            lanes[number].path = path ?? ground
            lanes[number].ground = path == nil ? nil : ground
        }
        for number in spots.indices where spots[number].kind == .sidewalk {
            let ground = spots[number].ground ?? spots[number].path
            let path = lifted(ground)
            spots[number].path = path ?? ground
            spots[number].ground = path == nil ? nil : ground
        }
    }
}
