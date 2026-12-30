import GameCore

extension TrackSectionKind {
    /// Decision 1196: whether this section lies on ground terrain (surface,
    /// embankment, or cutting) rather than on a viaduct/bridge or in a tunnel.
    var isGroundLevel: Bool {
        self == .surface || self == .embankment || self == .cutting
    }
}

// Decision 1055 (RAIL-ROAD-CROSSINGS-2) & Decision 1196 (TRAM-EMBEDDED-FLUSH):
// an embedded streetcar / light-rail track sharing a street lies flush in the
// unified roadbed's surface (``Map3DRoadBed``, decision 1182).
//
// Previously (decision 1055), bought track stayed at ``Map3DScene/railLift``
// (0.85 m) over coarse `TrackRise` heights while roads were lifted up to meet
// it, creating road humps, D11 side-street ramps, and 16 m chords that floated
// over sags or cut into crests wherever the track strayed from the roadbed.
//
// Now that every ground road carries a unified smooth longitudinal profile
// (``Map3DRoadBed``), both bought and unbought ground-level embedded tracks
// subdivide along their path at ``embeddedFlushStep`` (2 m) and snap directly
// to the road surface (plus ``embeddedFlushLift``, 0.015 m to prevent
// z-fighting), transitioning smoothly onto dedicated off-road corridors over
// ``embeddedFlushRamp`` (14 m). Non-embedded railways, viaducts, bridges, and
// tunnels are untouched. Presentation only: nothing of it is in GameCore or saves.

extension Map3DScene.Builder {
    /// How far off the road's own way embedded track may run and still be
    /// considered parallel along it: 30 degrees, as a crossing is told from
    /// running alongside
    /// (``Map3DCrossings/roadMeetsTrack(sine:viaduct:bed:ground:roadLift:inTrench:)``).
    static let streetRailCosine: Double = 0.86

    /// Decision 1196: anti-z-fighting lift of street-flushed embedded rail tops
    /// above the road's asphalt surface, metres (well within D5's 0.05 m band).
    static let embeddedFlushLift: Float = 0.015

    /// Decision 1196: maximum horizontal sampling interval along a ground
    /// embedded track when querying ``Map3DRoadBed``, matching ``Map3DRoadBed/step``.
    static let embeddedFlushStep: Float = Float(Map3DRoadBed.step)

    /// Decision 1196: maximum vertical difference between raw track rail height
    /// and a ground road's surface for at-grade street flushing, metres. Keeps
    /// elevated viaducts and tall grade-separated embankments from snapping to
    /// roads beneath them.
    static let embeddedFlushReach: Float = 3.0

    /// Decision 1196: off-road smooth Hermite transition length where a flushed
    /// street tram enters or leaves a dedicated off-road corridor, metres.
    static let embeddedFlushRamp: Float = 14.0

    /// Decision 1196: 3D collinear thinning tolerance for subdivided street-flushed
    /// embedded track vertices, metres (keeps flat stretches lean while tracking
    /// every crest, sag, and slope transition to 5 mm).
    static let embeddedFlushSimplify: Float = 0.005

    /// Decision 1196: real-world unbought railway systems whose ground surface
    /// sections are embedded street trams or shared-road light rails.
    static let embeddedRealSystems: Set<String> = RealBranchLine.streetTramSystems.union(["ntdlrt", "ntalrt", "krtc"])

    /// Decision 1055: the top of the rails of the embedded track on the
    /// ground (not in a tunnel, not on a viaduct) running along `way`
    /// within `reach` metres of level point `p`: the nearest such
    /// track's; `nil` where there is none.
    func streetRail(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double), within reach: Double) -> Float? {
        guard !trackCover.isEmpty else { return nil }
        let cell = Double(Map3DTrackCover.cell)
        let lowColumn = Int(((p.x - reach) / cell).rounded(.down)), highColumn = Int(((p.x + reach) / cell).rounded(.down))
        let lowRow = Int(((p.z - reach) / cell).rounded(.down)), highRow = Int(((p.z + reach) / cell).rounded(.down))
        var best: (distance: Double, rail: Float)?
        for row in lowRow...highRow {
            for column in lowColumn...highColumn {
                for index in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = trackCover.pieces[index]
                    guard piece.isEmbedded, !piece.isTunnel, !piece.isViaduct else { continue }
                    let ax = Double(piece.a.x), az = Double(piece.a.z)
                    let dx = Double(piece.b.x) - ax, dz = Double(piece.b.z) - az
                    let squared = dx * dx + dz * dz
                    guard squared > 1e-6 else { continue }
                    let length = squared.squareRoot()
                    guard abs(dx * way.x + dz * way.z) / length >= Self.streetRailCosine else { continue }
                    let share = ((p.x - ax) * dx + (p.z - az) * dz) / squared
                    guard share >= -0.02, share <= 1.02 else { continue }
                    let t = min(max(share, 0), 1)
                    let ex = p.x - (ax + dx * t), ez = p.z - (az + dz * t)
                    let distance = (ex * ex + ez * ez).squareRoot()
                    guard distance <= reach, distance < (best?.distance ?? .infinity) else { continue }
                    best = (distance, piece.a.y + (piece.b.y - piece.a.y) * Float(t))
                }
            }
        }
        return best?.rail
    }

    /// Decision 1055 (retained for compatibility): the bed height that lifts a
    /// road up to `streetRail`; no longer applied in `roadBed(of:)` since
    /// decision 1196 flushes embedded rails onto the unified roadbed instead.
    func streetRailBed(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double), within reach: Double, lift: Float, own: Float) -> Float? {
        guard let rail = streetRail(at: p, along: way, within: reach) else { return nil }
        let wanted = rail - lift
        guard wanted > own + 0.005, rail - Self.bedDrop - own < Map3DRoadBridges.embankment else { return nil }
        return wanted
    }

    /// Decision 1055: the surface of the road on the ground whose lanes
    /// level point `p` is in, running along `way`: its bed, raised or
    /// lowered as the road is there, and its own lift; `nil` off every
    /// road's lanes, on a bridge's ramp and in a cutting.
    mutating func streetTop(at p: Map3DBaseMap.Point, along way: (x: Double, z: Double)) -> Float? {
        guard let found = state.roadBed.found(at: p, along: way, onDeck: false, beyond: 0) else { return nil }
        let piece = state.roadBed.pieces[found.piece]
        guard Map3DRoadBridges.nearest(p, piece.points[found.index - 1], piece.points[found.index]).distance <= piece.lanes else { return nil }
        let surface = roadSurface(at: p, along: way, onDeck: false)
        guard surface.kind == .roadbed || surface.kind == .terrain else { return nil }
        return surface.height + piece.lift
    }

    /// Decision 1196: the top asphalt height of the highest ground road
    /// carriageway containing `p` whose surface lies within
    /// ``embeddedFlushReach`` of `railY`, excluding raised road bridges;
    /// `nil` off every ground carriageway or outside vertical range.
    mutating func streetFlushTop(at p: Map3DBaseMap.Point, near railY: Float) -> Float? {
        guard !state.roadBed.isEmpty else { return nil }
        let entries = state.roadBed.cells[Map3DRoadBed.key(p.x, p.z)]
        guard let entries, !entries.isEmpty else { return nil }
        var bestTop: Float?
        for (pieceIndex, segIndex) in entries {
            let piece = state.roadBed.pieces[pieceIndex]
            guard !piece.onBridge else { continue }
            let a = piece.points[segIndex - 1], b = piece.points[segIndex]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let near = Map3DRoadBridges.nearest(p, a, b)
            guard near.distance <= piece.lanes else { continue }
            let roadDir = (x: dx / length, z: dz / length)
            let travelled = piece.distances[segIndex - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
            let bed = Map3DRoadBed.level(along: piece.along, levels: piece.levels, at: travelled)
            let raised = roadRise(at: near.point, along: roadDir, onDeck: false)
            guard !raised.onBridge else { continue }
            let top = bed + raised.rise + piece.lift
            guard abs(top - railY) < Self.embeddedFlushReach else { continue }
            if bestTop.map({ top > $0 }) ?? true { bestTop = top }
        }
        return bestTop
    }

    /// Decision 1196: pure roadbed carriageway check (before `roadBridges` exist)
    /// used to suppress phantom track trenches under street-flushed embedded
    /// trams in `addGround()` and `addTrenches()`.
    private static func hasGroundRoadCarriageway(in roadBed: Map3DRoadBed, at rail: Map3DPoint) -> Bool {
        guard !roadBed.isEmpty else { return false }
        let p = Map3DBaseMap.Point(x: Double(rail.x), z: Double(rail.z))
        guard let entries = roadBed.cells[Map3DRoadBed.key(p.x, p.z)], !entries.isEmpty else { return false }
        for (pieceIndex, segIndex) in entries {
            let piece = roadBed.pieces[pieceIndex]
            guard !piece.onBridge else { continue }
            let a = piece.points[segIndex - 1], b = piece.points[segIndex]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let near = Map3DRoadBridges.nearest(p, a, b)
            guard near.distance <= piece.lanes else { continue }
            let travelled = piece.distances[segIndex - 1] + ((near.point.x - a.x) * dx + (near.point.z - a.z) * dz) / length
            let top = Map3DRoadBed.level(along: piece.along, levels: piece.levels, at: travelled) + piece.lift
            if abs(top - rail.y) < Self.embeddedFlushReach { return true }
        }
        return false
    }

    /// Decision 1196: suppresses track trenches belonging to embedded surface
    /// tracks wherever those sections sit inside a ground road carriageway
    /// within ``embeddedFlushReach``, preventing phantom street holes and
    /// cutting bridges over street trams while preserving off-road cuttings.
    mutating func suppressEmbeddedTrenchesOnRoads() {
        let roadBed = state.roadBed
        guard !roadBed.isEmpty else { return }
        trackCover.trenches = trackCover.trenches.withoutEmbedded { rail in
            Self.hasGroundRoadCarriageway(in: roadBed, at: rail)
        }
    }

    /// Decision 1196: subdivides a ground-level embedded track polyline at
    /// ``embeddedFlushStep`` (2 m) and flushes every vertex inside a ground
    /// road carriageway to ``Map3DRoadBed`` top + ``embeddedFlushLift``,
    /// smoothly ramping off-road transitions over ``embeddedFlushRamp`` and
    /// collinearly thinning flat stretches within ``embeddedFlushSimplify``.
    mutating func flushEmbeddedLine(_ points: [Map3DPoint], isOnGround: Bool, registerCrossings: Bool = false)
        -> (points: [Map3DPoint], inStreet: [Bool]) {
        guard isOnGround, !state.roadBed.isEmpty, points.count >= 2 else {
            return (points, Array(repeating: false, count: points.count))
        }
        // Step 1: dense subdivision matching Map3DRoadBed.step (2 m).
        var dense: [Map3DPoint] = [points[0]]
        var along: [Float] = [0]
        var total: Float = 0
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let dx = b.x - a.x, dz = b.z - a.z
            let length = (dx * dx + dz * dz).squareRoot()
            let steps = max(1, Int((length / Self.embeddedFlushStep).rounded(.up)))
            for step in 1...steps {
                let t = Float(step) / Float(steps)
                dense.append(a + (b - a) * t)
                along.append(total + length * t)
            }
            total += length
        }

        // Step 2: query unified Map3DRoadBed surface at every dense sample.
        var onRoad = Array(repeating: false, count: dense.count)
        var targetDelta = Array(repeating: Float(0), count: dense.count)
        var anyOnRoad = false
        for i in dense.indices {
            let pt = dense[i]
            let p = Map3DBaseMap.Point(x: Double(pt.x), z: Double(pt.z))
            if let top = streetFlushTop(at: p, near: pt.y) {
                let flushedY = top + Self.embeddedFlushLift
                targetDelta[i] = flushedY - pt.y
                onRoad[i] = true
                anyOnRoad = true
                if registerCrossings, i == 0 || !onRoad[i - 1] {
                    state.crossings.register(Map3DCrossings.Crossing(kind: .tramOnRoad, point: p, rail: flushedY,
                                                                     ground: top, gives: .rail, how: nil))
                }
            }
        }
        guard anyOnRoad else {
            return (points, Array(repeating: false, count: points.count))
        }

        // Step 3: apply smooth C1 Hermite ramps outside carriageways and across short gaps.
        var prevRoad = Array(repeating: -1, count: dense.count)
        var last = -1
        for i in dense.indices {
            if onRoad[i] { last = i }
            prevRoad[i] = last
        }
        var nextRoad = Array(repeating: -1, count: dense.count)
        last = -1
        for i in dense.indices.reversed() {
            if onRoad[i] { last = i }
            nextRoad[i] = last
        }
        let ramp = Self.embeddedFlushRamp
        func smoothstep(_ u: Float) -> Float {
            let t = min(max(u, 0), 1)
            return t * t * (3 - 2 * t)
        }
        for i in dense.indices {
            let delta: Float
            if onRoad[i] {
                delta = targetDelta[i]
            } else {
                let pIdx = prevRoad[i], nIdx = nextRoad[i]
                let dL = pIdx >= 0 ? along[i] - along[pIdx] : Float.infinity
                let dR = nIdx >= 0 ? along[nIdx] - along[i] : Float.infinity
                if pIdx >= 0, nIdx >= 0, dL + dR <= 2 * ramp {
                    let w = smoothstep(dL / max(dL + dR, 1e-4))
                    delta = targetDelta[pIdx] * (1 - w) + targetDelta[nIdx] * w
                } else if pIdx >= 0, dL < ramp {
                    delta = targetDelta[pIdx] * (1 - smoothstep(dL / ramp))
                } else if nIdx >= 0, dR < ramp {
                    delta = targetDelta[nIdx] * (1 - smoothstep(dR / ramp))
                } else {
                    delta = 0
                }
            }
            dense[i].y += delta
        }

        // Step 4: collinear 3D thinning within 5 mm while preserving all road-boundary vertices.
        var kept: [Map3DPoint] = [dense[0]]
        var keptInStreet: [Bool] = [onRoad[0]]
        var anchor = 0
        let tolSq = Self.embeddedFlushSimplify * Self.embeddedFlushSimplify
        for index in 1..<(dense.count - 1) {
            if onRoad[index] != onRoad[anchor] || onRoad[index] != onRoad[index + 1] {
                kept.append(dense[index])
                keptInStreet.append(onRoad[index])
                anchor = index
                continue
            }
            let chord = dense[index + 1] - dense[anchor]
            let lenSq = chord.dot(chord)
            var passes = lenSq > 1e-8 && (along[index + 1] - along[anchor]) <= Float(Self.trackStep)
            var mid = anchor + 1
            while passes, mid <= index {
                let to = dense[mid] - dense[anchor]
                let share = to.dot(chord) / lenSq
                let off = to - chord * share
                if share < 0 || share > 1 || off.dot(off) > tolSq { passes = false }
                mid += 1
            }
            if !passes {
                kept.append(dense[index])
                keptInStreet.append(onRoad[index])
                anchor = index
            }
        }
        kept.append(dense[dense.count - 1])
        keptInStreet.append(onRoad[dense.count - 1])
        return (kept, keptInStreet)
    }

    /// Decision 2468: the shortest a street tram's platform is cut to at a
    /// street, metres: two doors of a car.
    static let shortestStreetPlatform: Float = 10

    /// Decision 2468: the stretch of a street tram's platform (`width`
    /// across, its middle `offset` from its rails' `line`) to draw where a
    /// street runs across it: its longest clear of the street's lanes, as
    /// a stop stands short of the junction (長崎站前's islands lay over
    /// the side street into the avenue, cars and all). Whole where no
    /// street is, and where what is left would be under half of it or
    /// ``shortestStreetPlatform``: a stop in the middle of its own avenue.
    mutating func clearOfStreets(_ line: [Map3DPoint], offset: Float, width: Float) -> [Map3DPoint] {
        guard !state.roadBed.isEmpty, let path = Map3DStreetLife.Path(line), path.length > Self.shortestStreetPlatform else { return line }
        let steps = Int((path.length / 0.5).rounded(.up))
        let distances = (0...steps).map { path.length * Float($0) / Float(steps) }
        var best = 0..<0, start = 0
        for index in distances.indices {
            let at = path.at(distances[index])
            let blocked = [-width / 2, 0, width / 2].contains { across in
                let p = at.point + at.right * (offset + across)
                return streetFlushTop(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)), near: at.point.y) != nil
            }
            if blocked { start = index + 1 } else if index + 1 - start > best.count { best = start..<(index + 1) }
        }
        guard best.count > 1, best.count < distances.count else { return line }
        let from = distances[best.lowerBound], to = distances[best.upperBound - 1]
        guard to - from >= max(Self.shortestStreetPlatform, path.length / 2) else { return line }
        let between = zip(path.points, path.distances).filter { $0.1 > from + 0.05 && $0.1 < to - 0.05 }.map(\.0)
        return [path.at(from).point] + between + [path.at(to).point]
    }

    /// Decision 1196: splits a flushed embedded polyline into contiguous
    /// in-street vs off-road runs sharing boundary vertices so rails join
    /// seamlessly while street runs omit bed, kerbs, and lawn.
    static func splitEmbeddedStreetRuns(points: [Map3DPoint], inStreet: [Bool]) -> [(points: [Map3DPoint], inStreet: Bool)] {
        guard points.count >= 2, points.count == inStreet.count else { return [] }
        var runs: [(points: [Map3DPoint], inStreet: Bool)] = []
        var current: [Map3DPoint] = [points[0]]
        var currentStreet = inStreet[0] && inStreet[1]
        for index in 1..<points.count {
            let segStreet = inStreet[index - 1] && inStreet[index]
            if segStreet != currentStreet, current.count >= 2 {
                runs.append((current, currentStreet))
                current = [points[index - 1]]
                currentStreet = segStreet
            }
            current.append(points[index])
        }
        if current.count >= 2 { runs.append((current, currentStreet)) }
        return runs
    }
}
