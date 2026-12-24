import GameCore

/// Decision 359 (續): the tunnel drawn, its bore along the track and its
/// portals, in the game's flat low-poly look rather than the reference's
/// round arch (`Railway/taiwan-rail-reference-clean/source/rail-3d/integration/tunnel-portals.js`,
/// `rail-structures.js`, whose sizes it keeps).
extension Map3DScene.Builder {
    // The bore, in metres from the rails' middle (rail-structures.js
    // `BORE_R`, `BORE_FLOOR`, its spring and its arch's rise): walls
    // 3.2 m either side up to 2.8 m over the rails, one slope in to a
    // flat roof 6 m over them, the floor 1.2 m under them.
    static let boreHalfWidth: Float = 3.2
    static let boreSpring: Float = 2.8
    static let boreCrown: Float = 6
    /// How far in from the walls the roof's flat reaches each way.
    static let boreSlope: Float = 1.4
    static let boreFloor: Float = 1.2
    /// Decision 1753: the bore where another tunnel or an underground
    /// station runs over or under it closer than ``closeStack``: the roof
    /// 5.1 m over the rails (over the 4.85 m of the tallest train with
    /// its pantograph up) where one is over it, the floor 0.8 m under them
    /// where one is under it, so two tracks 6 m apart (decision 1709) keep
    /// 0.1 m between the lower roof and the upper floor.
    static let stackedCrown: Float = 5.1
    static let stackedFloor: Float = 0.8
    /// Decision 1753: rails closer than this over or under another
    /// tunnel's or station's, metres, take the stacked profile; the
    /// standard one reaches 7.2 m (``boreFloor`` + ``boreCrown``).
    static let closeStack: Float = 7.5
    /// Decision 1753: whether rails `rise` metres over (negative: under)
    /// others are stacked with them: not at their level
    /// (``Map3DUndergroundStations/sameLevel``), closer than
    /// ``closeStack``.
    static func isStacked(rise: Float) -> Bool {
        abs(rise) > Map3DUndergroundStations.sameLevel && abs(rise) < closeStack
    }
    /// Decision 1753: whether another tunnel track or an underground
    /// station runs over (`above`) or under (`below`) the bore at `point`
    /// on its rails: a track whose bore would overlap this one seen from
    /// above, or a station box that reaches within a bore's half width.
    func boreStacking(at point: Map3DPoint) -> Map3DUndergroundStations.Stacking {
        let tracks = trackCover.tunnelsStacked(over: point, within: 2 * Self.boreHalfWidth)
        let stations = state.underground.undergroundStations.boxesStacked(over: point, margin: Self.boreHalfWidth)
        return Map3DUndergroundStations.Stacking(above: tracks.above || stations.above, below: tracks.below || stations.below)
    }
    /// The earth over a bore too shallow for the drawn ground to cover (a
    /// cut-and-cover tunnel's backfill), metres over its roof and past
    /// its walls; its sides fall 1 : 1 to the ground, as an embankment's.
    static let coverThickness: Float = 0.6
    /// How far apart two tunnel tracks may run and still share one bore,
    /// in metres: closer, their covers would cross.
    static let sharedBore: Float = 2 * (boreHalfWidth + coverThickness)
    /// Decision 672: whether the drawn ground is cut away along the piece
    /// of bore between two samples (the rails' heights, the drawn ground
    /// over them): where the bank of earth stands over it (the ground
    /// does not cover it) and the ground at both ends is over the bore's
    /// floor, so the ground lies in the bore, which from the cab or a
    /// portal showed as a plane run through the tunnel. Cut out as a
    /// trench is (decision 375), the bank's top and sides close it.
    static func boreCutsGround(rails: (Float, Float), grounds: (Float, Float)) -> Bool {
        let top = boreCrown + coverThickness
        let covered = rails.0 + top <= grounds.0 && rails.1 + top <= grounds.1
        return !covered && grounds.0 > rails.0 - boreFloor && grounds.1 > rails.1 - boreFloor
    }
    /// How far either side of the rails the ground is cut away there: the
    /// bank's top.
    static let boreCutReach: Float = boreHalfWidth + coverThickness
    /// A lamp on a wall every so many metres, on the two walls in turn.
    static let lampSpacing: Float = 24
    static let lampHeight: Float = 2.2
    // The portal (tunnel-portals.js `PORTAL_HALF_CLEAR`, `PORTAL_WING`;
    // rail-structures.js `PORTAL_T`, `PORTAL_EMBED`, `PORTAL_DROP_MAX`):
    // a head wall 1.2 m thick reaching 2 m past the opening and 1.3 m
    // over the roof, its foot 0.8 m in the ground, wings splaying 2 m out
    // over 8 m.
    static let portalThickness: Float = 1.2
    static let portalShoulder: Float = 2
    static let portalOverRoof: Float = 1.3
    static let portalEmbed: Float = 0.8
    static let portalDeepest: Float = 45
    static let portalWing: Float = 8
    static let portalSplay: Float = 2
    static let wingThickness: Float = 0.45
    /// The band round the opening, as wide and as far proud.
    static let portalRing: Float = 0.6
    static let portalRingProud: Float = 0.2
    /// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): clearance envelope around
    /// neighbouring or skewed tracks kept free of tunnel portal walls and
    /// wingwalls, in metres from the rails' centreline.
    static let portalTrackClearanceHalfWidth: Float = 2.05
    static let portalTrackClearanceBelow: Float = -0.2
    static let portalTrackClearanceAbove: Float = 4.8
    static let portalTrackClearanceEndPad: Float = 0.02
    /// Minimum clear length (metres) for a retracted wingwall before it is
    /// omitted on a tightly crowded side.
    static let minWingwallLength: Float = 0.75

    /// Decision 1096: a 3D convex track clearance prism (six half-spaces and
    /// an axis-aligned bounding box) used to clip portal walls and retract
    /// skewed wingwalls so they never protrude into neighbouring track
    /// envelopes.
    struct PortalClearanceVolume: Sendable {
        struct Plane: Sendable {
            let nx: Float
            let ny: Float
            let nz: Float
            let d: Float

            func distance(to p: Map3DPoint) -> Float {
                nx * p.x + ny * p.y + nz * p.z + d
            }
        }

        let min: Map3DPoint
        let max: Map3DPoint
        let planes: [Plane]

        init?(
            from a: Map3DPoint,
            to b: Map3DPoint,
            halfWidth: Float = Map3DScene.Builder.portalTrackClearanceHalfWidth,
            below: Float = Map3DScene.Builder.portalTrackClearanceBelow,
            above: Float = Map3DScene.Builder.portalTrackClearanceAbove,
            endPad: Float = Map3DScene.Builder.portalTrackClearanceEndPad
        ) {
            let dx = b.x - a.x, dz = b.z - a.z
            let length = (dx * dx + dz * dz).squareRoot()
            guard length >= 0.001 else { return nil }
            let tx = dx / length, tz = dz / length
            let ux = -tz, uz = tx
            let slope = (b.y - a.y) / length
            let reach = halfWidth + endPad
            min = Map3DPoint(Swift.min(a.x, b.x) - reach, Swift.min(a.y, b.y) + below, Swift.min(a.z, b.z) - reach)
            max = Map3DPoint(Swift.max(a.x, b.x) + reach, Swift.max(a.y, b.y) + above, Swift.max(a.z, b.z) + reach)

            func plane(_ nx: Float, _ ny: Float, _ nz: Float, offset: Float) -> Plane {
                Plane(nx: nx, ny: ny, nz: nz, d: offset - (nx * a.x + ny * a.y + nz * a.z))
            }

            planes = [
                plane(tx, 0, tz, offset: endPad),
                plane(-tx, 0, -tz, offset: length + endPad),
                plane(ux, 0, uz, offset: halfWidth),
                plane(-ux, 0, -uz, offset: halfWidth),
                plane(-slope * tx, 1, -slope * tz, offset: -below),
                plane(slope * tx, -1, slope * tz, offset: above),
            ]
        }

        /// Whether `point` lies inside this clearance prism (optionally
        /// inflated by `margin` metres).
        func contains(_ point: Map3DPoint, margin: Float = 0) -> Bool {
            guard point.x >= min.x - margin && point.x <= max.x + margin
                    && point.y >= min.y - margin && point.y <= max.y + margin
                    && point.z >= min.z - margin && point.z <= max.z + margin else { return false }
            return planes.allSatisfy { $0.distance(to: point) >= -margin }
        }
    }

    /// Decision 1096: wingwall horizontal splay and outward length (metres)
    /// selected to stay clear of neighbouring and skewed tracks.
    struct WingwallExtent: Equatable, Sendable {
        let splay: Float
        let length: Float
    }

    /// Decision 1096: subtracts every track clearance prism in `volumes` from
    /// convex 3D polygon `polygon`, returning only the convex pieces that lie
    /// outside all track clearance envelopes.
    static func outsideClearance(_ polygon: [Map3DPoint], volumes: [PortalClearanceVolume]) -> [[Map3DPoint]] {
        guard polygon.count >= 3 else { return [] }
        guard !volumes.isEmpty else { return [polygon] }
        var pieces = [polygon]
        for volume in volumes {
            var next: [[Map3DPoint]] = []
            for poly in pieces {
                if poly.allSatisfy({ $0.x < volume.min.x }) || poly.allSatisfy({ $0.x > volume.max.x })
                    || poly.allSatisfy({ $0.y < volume.min.y }) || poly.allSatisfy({ $0.y > volume.max.y })
                    || poly.allSatisfy({ $0.z < volume.min.z }) || poly.allSatisfy({ $0.z > volume.max.z }) {
                    next.append(poly)
                    continue
                }
                var inside = poly
                var carved: [[Map3DPoint]] = []
                for plane in volume.planes {
                    guard inside.count >= 3 else { break }
                    var kept: [Map3DPoint] = []
                    var outside: [Map3DPoint] = []
                    for index in inside.indices {
                        let a = inside[index]
                        let b = inside[(index + 1) % inside.count]
                        let da = plane.distance(to: a)
                        let db = plane.distance(to: b)
                        let aIn = da >= 0
                        let bIn = db >= 0
                        if aIn { kept.append(a) } else { outside.append(a) }
                        if aIn != bIn {
                            let t = da / (da - db)
                            let hit = a + (b - a) * t
                            kept.append(hit)
                            outside.append(hit)
                        }
                    }
                    let cleanedOutside = deduplicatedPolygon(outside)
                    if cleanedOutside.count >= 3 { carved.append(cleanedOutside) }
                    inside = deduplicatedPolygon(kept)
                }
                // Only replace `poly` with the carved pieces if it actually
                // penetrated the convex clearance prism; disjoint polygons
                // (even those straddling a prism corner) stay completely intact.
                if inside.count >= 3, polygonArea(inside) > 1e-4 {
                    next += carved
                } else {
                    next.append(poly)
                }
            }
            pieces = next
            if pieces.isEmpty { break }
        }
        return pieces
    }

    private static func deduplicatedPolygon(_ points: [Map3DPoint]) -> [Map3DPoint] {
        var result: [Map3DPoint] = []
        result.reserveCapacity(points.count)
        for point in points {
            if let last = result.last, (point - last).length <= 1e-4 { continue }
            result.append(point)
        }
        while result.count > 1, let first = result.first, let last = result.last, (first - last).length <= 1e-4 {
            result.removeLast()
        }
        return result
    }

    private static func polygonArea(_ points: [Map3DPoint]) -> Float {
        guard points.count >= 3 else { return 0 }
        var total: Float = 0
        let origin = points[0]
        for index in 1..<(points.count - 1) {
            total += (points[index] - origin).cross(points[index + 1] - origin).length * 0.5
        }
        return total
    }

    /// Decision 1096: computes a safe wingwall splay and length on `side`
    /// (`-1` or `+1`) of `portal` that avoids encroaching on any track
    /// clearance prism in `volumes`; returns `nil` when the side is too tight
    /// even for a minimal wingwall (headwall clipping still protects the
    /// shoulder).
    static func safeWingwallExtent(
        portal: Portal,
        side: Float,
        outer: Float,
        volumes: [PortalClearanceVolume]
    ) -> WingwallExtent? {
        let defaultExtent = WingwallExtent(splay: portalSplay, length: portalWing)
        guard !volumes.isEmpty else { return defaultExtent }
        let t = portal.into, u = Map3DPoint(-t.z, 0, t.x), origin = portal.point
        let wingTop = boreCrown + portalOverRoof - 0.22
        let tip: Float = 0.6
        let th = wingThickness * side

        func isClear(splay: Float, length: Float) -> Bool {
            let steps = 16
            for step in 0...steps {
                let f = Float(step) / Float(steps)
                let d = -length * f
                let acrossInner = side * (outer + splay * f)
                let acrossOuter = acrossInner + th
                let topHere = wingTop + (tip - wingTop) * f
                let heights: [Float] = [0.2, min(topHere, 1.8), min(topHere, 3.6)]
                for across in [acrossInner, acrossOuter] {
                    let base = origin + u * across + t * d
                    for y in heights where y <= topHere + 0.05 {
                        let p = base + Map3DPoint(0, y, 0)
                        if volumes.contains(where: { $0.contains(p) }) { return false }
                    }
                }
            }
            return true
        }

        if isClear(splay: portalSplay, length: portalWing) { return defaultExtent }
        for splay in [portalSplay * 0.5, Float(0)] {
            if isClear(splay: splay, length: portalWing) {
                return WingwallExtent(splay: splay, length: portalWing)
            }
        }
        // Even at zero splay, a skewed or curving track crosses the wingwall
        // path: binary-search the longest clear length from the headwall out.
        guard isClear(splay: 0, length: minWingwallLength) else { return nil }
        var lo = minWingwallLength, hi = portalWing
        for _ in 0..<8 {
            let mid = (lo + hi) * 0.5
            if isClear(splay: 0, length: mid) { lo = mid } else { hi = mid }
        }
        let safeLength = max(lo - 0.15, 0)
        guard safeLength >= minWingwallLength else { return nil }
        return WingwallExtent(splay: 0, length: safeLength)
    }

    /// The face through `corners`, turned to face `facing` (seen from that
    /// side its corners run counter-clockwise), optionally clipped outside
    /// neighbouring track clearance envelopes (`clearOf`).
    private static func face(
        _ mesh: inout Map3DMesh,
        _ corners: [Map3DPoint],
        facing: Map3DPoint,
        color: UInt32,
        paint: Map3DPaint? = nil,
        clearOf volumes: [PortalClearanceVolume] = []
    ) {
        for piece in outsideClearance(corners, volumes: volumes) {
            guard piece.count >= 3, let normal = (piece[1] - piece[0]).cross(piece[2] - piece[0]).normalized
                    ?? (piece.count > 3 ? (piece[2] - piece[0]).cross(piece[3] - piece[0]).normalized : nil) else { continue }
            let turned = normal.dot(facing) < 0 ? Array(piece.reversed()) : piece
            if turned.count == 4 {
                mesh.addQuad(turned[0], turned[1], turned[2], turned[3], color: color, paint: paint)
            } else {
                mesh.addFacet(turned, color: color, paint: paint)
            }
        }
    }

    // MARK: The bore

    /// The bore round `line` (a piece of a tunnel at the rails' height):
    /// its floor, walls, roof and lamps; where another tunnel track runs
    /// beside it, no wall between them but the roof to halfway; where the
    /// drawn ground does not cover it, a bank of earth over it.
    mutating func addBore(_ original: [Map3DPoint], into mesh: inout Map3DMesh) {
        // Decision 1753: where the bore passes into or out from under (or
        // over) a stacked track or station, a point on either side of
        // where it does, so its roof and floor step there rather than
        // slope over the whole piece. Elsewhere the line as it came.
        var line = original.isEmpty ? [] : [original[0]]
        var stackingBefore = original.first.map { boreStacking(at: $0) }
        for (a, b) in zip(original, original.dropFirst()) {
            let stackingAfter = boreStacking(at: b)
            if let before = stackingBefore, before != stackingAfter {
                var low: Float = 0, high: Float = 1
                for _ in 0..<12 {
                    let middle = (low + high) / 2
                    if boreStacking(at: a + (b - a) * middle) == before { low = middle } else { high = middle }
                }
                if low > 0 { line.append(a + (b - a) * low) }
                if high < 1 { line.append(a + (b - a) * high) }
            }
            line.append(b)
            stackingBefore = stackingAfter
        }
        let across = Map3DMesh.acrossDirections(line)
        // How far each side the bore reaches at each point: halfway to a
        // tunnel beside it, or `nil` for its own wall.
        let beside = line.indices.map { trackCover.tunnelsBeside(line[$0], across: across[$0], within: Self.sharedBore) }
        let grounds = line.map { drawnGround(x: $0.x, z: $0.z) }
        let hw = Self.boreHalfWidth, crown = Self.boreCrown, floor = -Self.boreFloor, roofEdge = hw - Self.boreSlope
        let top = crown + Self.coverThickness, outer = hw + Self.coverThickness
        // Decision 1753: the roof and floor at each point, lowered and
        // raised where another track or station is stacked over or under.
        let stacking = line.map { boreStacking(at: $0) }
        let crowns = stacking.map { $0.above ? Self.stackedCrown : crown }
        let floors = stacking.map { $0.below ? -Self.stackedFloor : floor }
        var travelled: Float = 0, nextLamp: Float = Self.lampSpacing / 2, lampSide: Float = -1
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index]
            let step = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
            guard step > 0 else { continue }
            func at(_ end: Int, _ u: Float, _ y: Float) -> Map3DPoint { line[end] + across[end] * u + Map3DPoint(0, y, 0) }
            let ends = [index - 1, index]
            // Decision 1753: under another bore or station, no bank of
            // its own: what is over it covers it.
            let covered = ends.allSatisfy { line[$0].y + top <= grounds[$0] } || ends.contains { stacking[$0].above }
            // Decision 672: where the ground is cut away round the bank
            // (``boreCutsGround``), the bank comes up to the ground at an
            // end it is under, so the cut leaves no step.
            let cut = Self.boreCutsGround(rails: (line[index - 1].y, line[index].y), grounds: (grounds[index - 1], grounds[index]))
            let tops = ends.map { cut ? max(top, grounds[$0] - line[$0].y) : top }
            func bank(_ p: Float, _ q: Float, facing: Map3DPoint, side: Float) {
                Self.face(&mesh, [at(ends[0], side * p, tops[0]), at(ends[0], side * q, tops[0]), at(ends[1], side * q, tops[1]),
                                  at(ends[1], side * p, tops[1])], facing: facing, color: Map3DPalette.embankment, paint: Self.bank)
            }
            for side: Float in [-1, 1] {
                // Shared on this side where either end has a tunnel beside.
                let shared = ends.map { side < 0 ? beside[$0].minus : beside[$0].plus }
                let reach = shared.compactMap { $0 }.map { $0 / 2 }
                let inward = across[index] * -side
                // Decision 1753: a height of `nil` is the roof or the floor
                // at each end (``crowns``, ``floors``).
                func strip(_ p: (Float, Float?), _ q: (Float, Float?), facing: Map3DPoint, color: UInt32, paint: Map3DPaint? = nil,
                           levels: [Float] = []) {
                    func y(_ height: Float?, _ end: Int) -> Float { height ?? levels[end] }
                    let first = mesh.vertices.count
                    Self.face(&mesh, [at(ends[0], side * p.0, y(p.1, 0)), at(ends[0], side * q.0, y(q.1, 0)), at(ends[1], side * q.0, y(q.1, 1)),
                                      at(ends[1], side * p.0, y(p.1, 1))],
                              facing: facing, color: color, paint: paint)
                    // Decision 1966: its rings, by the metres along the bore.
                    let along = Map3DPoint(b.x - a.x, 0, b.z - a.z)
                    mesh.markRings(from: first) { ($0 - a).dot(along) > step * step / 2 ? travelled + step : travelled }
                }
                let floorLevels = ends.map { floors[$0] }, crownLevels = ends.map { crowns[$0] }
                if let far = reach.max() {
                    strip((0, nil), (far, nil), facing: Map3DPoint.up, color: Map3DPalette.tunnelLining, levels: floorLevels)
                    strip((0, nil), (far, nil), facing: Map3DPoint.up * -1, color: Map3DPalette.tunnelLining, levels: crownLevels)
                    if !covered { bank(0, far, facing: Map3DPoint.up, side: side) }
                    continue
                }
                strip((0, nil), (hw, nil), facing: Map3DPoint.up, color: Map3DPalette.tunnelLining, levels: floorLevels)
                strip((hw, nil), (hw, Self.boreSpring), facing: inward, color: Map3DPalette.tunnelWall, paint: Self.concrete, levels: floorLevels)
                strip((hw, Self.boreSpring), (roofEdge, nil), facing: inward + Map3DPoint.up * -1, color: Map3DPalette.tunnelWall,
                      paint: Self.concrete, levels: crownLevels)
                strip((roofEdge, nil), (0, nil), facing: Map3DPoint.up * -1, color: Map3DPalette.tunnelLining, levels: crownLevels)
                if !covered {
                    bank(0, outer, facing: Map3DPoint.up, side: side)
                    // Its side down to a little under the ground.
                    let feet = ends.enumerated().map { number, end in
                        let foot = max(min(grounds[end] - line[end].y - 0.3, tops[number]), floors[end] - Self.coverThickness)
                        return at(end, side * (outer + tops[number] - foot), foot)
                    }
                    Self.face(&mesh, [at(ends[0], side * outer, tops[0]), feet[0], feet[1], at(ends[1], side * outer, tops[1])],
                              facing: inward * -1 + Map3DPoint.up, color: Map3DPalette.embankment, paint: Self.bank)
                }
            }
            // The lamps, on the walls in turn, where a wall stands.
            while nextLamp <= travelled + step {
                let share = (nextLamp - travelled) / step
                let along = Map3DPoint(b.x - a.x, 0, b.z - a.z) * (1 / step)
                let side = lampSide, sideways = across[index - 1] + (across[index] - across[index - 1]) * share
                let open = side < 0 ? beside[index - 1].minus == nil && beside[index].minus == nil
                    : beside[index - 1].plus == nil && beside[index].plus == nil
                if open {
                    let base = a + (b - a) * share + sideways * (side * (hw - 0.06)) + Map3DPoint(0, Self.lampHeight, 0)
                    let start = mesh.vertices.count
                    mesh.addBox(base: base, forward: along, length: 1.2, width: 0.16, height: 0.14, top: Map3DPalette.tunnelLamp,
                                side: Map3DPalette.tunnelLamp)
                    mesh.makeGlowing(from: start)
                }
                lampSide = -lampSide
                nextLamp += Self.lampSpacing / 2
            }
            travelled += step
        }
    }

    // MARK: Portals

    /// Where a tunnel opens: the rails' middle there and the level way
    /// into the tunnel.
    struct PortalEnd {
        let point: Map3DPoint
        let into: Map3DPoint
    }

    /// Every end of a tunnel where the track goes on in the open, in the
    /// whole network: where an edge's sections change, and at a node
    /// that is a tunnel portal (``RailwaySnapshot/Node/isTunnelPortal``).
    func portalEnds(_ snapshot: RailwaySnapshot) -> [PortalEnd] {
        // Decision 1100: the tunnels as drawn, a track's drawn out to the
        // portal of the track beside it.
        let samples = shared.samples(of: snapshot)
        let portals = samples.portals
        var ends: [PortalEnd] = []
        for (number, alignment) in snapshot.edges.enumerated() {
            let spans = samples.edges[number]
            for (index, span) in spans.enumerated() where span.kind == .tunnel && span.end > span.start {
                let opensAtStart = index == 0 ? portals.contains(alignment.edge.from) : spans[index - 1].kind != .tunnel
                let opensAtEnd = index == spans.count - 1 ? portals.contains(alignment.edge.to) : spans[index + 1].kind != .tunnel
                for (opens, distance, sign) in [(opensAtStart, span.start, Float(1)), (opensAtEnd, span.end, Float(-1))] where opens {
                    let location = alignment.geometry.location(at: distance)
                    guard let into = (Map3DPoint(Float(location.direction.dx), 0, Float(location.direction.dy)) * sign).normalized else { continue }
                    ends.append(PortalEnd(point: point(location.position) + Self.lifted, into: into))
                }
            }
        }
        return ends
    }

    /// A portal of tracks side by side: the middle of their opening on
    /// the rails, the way in, and the opening's half width.
    struct Portal {
        let point: Map3DPoint
        let into: Map3DPoint
        let halfWidth: Float
    }

    /// `ends` grouped as the reference's `groupTunnelPortals`: facing the
    /// same way (within 10°), less than 12 m apart along it, 11 m across
    /// it and 2 m in height, under one wider opening. The ends are taken
    /// in a fixed order of where they stand (decision 672, review L13-7),
    /// so the same ends make the same portals whatever order the snapshot
    /// lists its edges in.
    static func portals(_ ends: [PortalEnd]) -> [Portal] {
        let ordered = ends.sorted {
            ($0.point.x, $0.point.z, $0.into.x, $0.into.z) < ($1.point.x, $1.point.z, $1.into.x, $1.into.z)
        }
        var groups: [[PortalEnd]] = []
        for end in ordered {
            func fits(_ other: PortalEnd) -> Bool {
                let gap = other.point - end.point
                let sideways = Map3DPoint(-end.into.z, 0, end.into.x)
                return end.into.dot(other.into) >= 0.985 && abs(gap.dot(end.into)) < 12 && abs(gap.dot(sideways)) < 11 && abs(gap.y) < 2
            }
            if let index = groups.firstIndex(where: { $0.allSatisfy(fits) }) { groups[index].append(end) } else { groups.append([end]) }
        }
        return groups.compactMap { members in
            guard let first = members.first,
                  let into = members.reduce(Map3DPoint(0, 0, 0), { $0 + $1.into }).normalized else { return nil }
            let sideways = Map3DPoint(-into.z, 0, into.x)
            let offsets = members.map { ($0.point - first.point).dot(sideways) }
            let low = offsets.min() ?? 0, high = offsets.max() ?? 0
            let front = members.map { ($0.point - first.point).dot(into) }.min() ?? 0
            let base = members.map(\.point.y).min() ?? first.point.y
            let middle = first.point + sideways * ((low + high) / 2) + into * front
            return Portal(point: Map3DPoint(middle.x, base, middle.z), into: into, halfWidth: boreHalfWidth + (high - low) / 2)
        }
    }

    /// Each tunnel's portal in the region: a head wall with a band round
    /// the opening, and wing walls splaying out of it, all down into the
    /// drawn ground.
    mutating func addPortals(_ snapshot: RailwaySnapshot) {
        for portal in Self.portals(portalEnds(snapshot)) {
            let worldX = originX + Double(portal.point.x) * Self.metre, worldY = originY + Double(portal.point.z) * Self.metre
            guard contains(x: worldX, y: worldY) else { continue }
            var built = Map3DMesh()
            addPortal(portal, into: &built)
            mesh(at: portal.point) { $0.append(built) }
        }
    }

    private mutating func addPortal(_ portal: Portal, into mesh: inout Map3DMesh) {
        let t = portal.into, u = Map3DPoint(-t.z, 0, t.x), origin = portal.point
        func at(_ across: Float, _ y: Float, _ d: Float = 0) -> Map3DPoint { origin + u * across + t * d + Map3DPoint(0, y, 0) }
        func ground(_ across: Float, _ d: Float = 0) -> Float {
            let p = at(across, 0, d)
            return drawnGround(x: p.x, z: p.z) - origin.y
        }
        func foot(_ across: Float, _ d: Float = 0) -> Float {
            max(-Self.portalDeepest, min(-Self.boreFloor, ground(across, d) - Self.portalEmbed))
        }
        let hw = portal.halfWidth, outer = hw + Self.portalShoulder, spring = Self.boreSpring, crown = Self.boreCrown
        let roofEdge = hw - Self.boreSlope, floor = -Self.boreFloor, thick = Self.portalThickness
        // 1.3 m over the roof. Not up to the ground behind it: where that
        // is higher, the portal stands in a cutting the 64 m ground
        // squares still cover, and a wall raised to them showed as a bar
        // on the hillside.
        let top = crown + Self.portalOverRoof
        let wall = Map3DPalette.concrete, trim = Map3DPalette.portal
        let out = t * -1
        // Decision 1096: neighbouring and skewed track clearance prisms around
        // this portal so headwall shoulders and wingwalls never encroach into
        // adjacent track envelopes.
        let clearanceRadius = outer + Self.portalSplay + Self.portalWing + Self.portalTrackClearanceHalfWidth + 2
        let clearance = trackCover.portalClearanceVolumes(near: origin, radius: clearanceRadius)
        // The head wall's two faces: either side of the opening, and over it.
        for (d, facing) in [(Float(0), out), (thick, t)] {
            for side: Float in [-1, 1] {
                Self.face(&mesh, [at(side * outer, foot(side * outer), d), at(side * hw, foot(side * hw), d), at(side * hw, spring, d),
                                  at(side * outer, spring, d)], facing: facing, color: wall, paint: Self.concrete, clearOf: clearance)
                Self.face(&mesh, [at(side * outer, spring, d), at(side * hw, spring, d), at(side * roofEdge, crown, d), at(side * roofEdge, top, d),
                                  at(side * outer, top, d)], facing: facing, color: wall, paint: Self.concrete, clearOf: clearance)
            }
            Self.face(&mesh, [at(-roofEdge, crown, d), at(roofEdge, crown, d), at(roofEdge, top, d), at(-roofEdge, top, d)], facing: facing,
                      color: wall, paint: Self.concrete, clearOf: clearance)
        }
        // Its ends, and a coping along its top.
        for side: Float in [-1, 1] {
            Self.face(&mesh, [at(side * outer, foot(side * outer), 0), at(side * outer, foot(side * outer, thick), thick), at(side * outer, top, thick),
                              at(side * outer, top, 0)], facing: u * side, color: wall, paint: Self.concrete, clearOf: clearance)
        }
        mesh.addBox(base: at(0, top - 0.2, thick / 2), forward: t, length: thick + 0.36, width: 2 * outer + 0.36, height: 0.4, top: trim, side: trim)
        // The band round the opening, a little proud of the wall: the
        // opening's outline and the same moved out by the band's width.
        let outline: [(Float, Float)] = [(-hw, floor), (-hw, spring), (-roofEdge, crown), (roofEdge, crown), (hw, spring), (hw, floor)]
        let band = Self.offsetOutline(outline, by: Self.portalRing)
        let proud = -Self.portalRingProud
        for index in 1..<outline.count {
            let corners = [at(outline[index - 1].0, outline[index - 1].1, proud), at(outline[index].0, outline[index].1, proud),
                           at(band[index].0, band[index].1, proud), at(band[index - 1].0, band[index - 1].1, proud)]
            Self.face(&mesh, corners, facing: out, color: trim, clearOf: clearance)
            // Its outer edge, back to the wall.
            Self.face(&mesh, [at(band[index - 1].0, band[index - 1].1, proud), at(band[index].0, band[index].1, proud),
                              at(band[index].0, band[index].1, 0), at(band[index - 1].0, band[index - 1].1, 0)],
                      facing: at(band[index - 1].0 + band[index].0, band[index - 1].1 + band[index].1) - at(0, spring * 2), color: trim, clearOf: clearance)
        }
        // The wings: from the head wall's shoulders out and down, 2 m wider
        // over 8 m, to 0.6 m over the rails; retracted or clipped when a
        // skewed or neighbouring track approaches closely (decision 1096).
        let wingTop = top - 0.22, tip: Float = 0.6
        for side: Float in [-1, 1] {
            guard let extent = Self.safeWingwallExtent(portal: portal, side: side, outer: outer, volumes: clearance) else { continue }
            let reach = outer + extent.splay, length = -extent.length
            let tipHeight = wingTop + (tip - wingTop) * (extent.length / Self.portalWing)
            let th = Self.wingThickness * side
            let inner = [at(side * outer, foot(side * outer), 0), at(side * outer, wingTop, 0), at(side * reach, tipHeight, length),
                         at(side * reach, foot(side * reach, length), length)]
            let outerFace = [at(side * outer + th, foot(side * outer + th), 0), at(side * outer + th, wingTop, 0),
                             at(side * reach + th, tipHeight, length), at(side * reach + th, foot(side * reach + th, length), length)]
            let sideways = (inner[2] - inner[1]).cross(Map3DPoint(0, 1, 0)).normalized ?? u * side
            let toTrack = sideways.dot(u * side) > 0 ? sideways * -1 : sideways
            Self.face(&mesh, inner, facing: toTrack, color: wall, paint: Self.concrete, clearOf: clearance)
            Self.face(&mesh, outerFace, facing: toTrack * -1, color: wall, paint: Self.concrete, clearOf: clearance)
            Self.face(&mesh, [inner[1], outerFace[1], outerFace[2], inner[2]], facing: Map3DPoint.up, color: trim, clearOf: clearance)
            Self.face(&mesh, [inner[2], outerFace[2], outerFace[3], inner[3]], facing: out, color: wall, paint: Self.concrete, clearOf: clearance)
        }
        // Decision 672: where the bank of earth over a shallow bore
        // (``addBore(_:into:)``) comes out to the portal, its end past the
        // head wall's shoulders, so the bank does not stand open there.
        let bankTop = crown + Self.coverThickness, bankEdge = hw + Self.coverThickness
        let centreGround = ground(0)
        if centreGround < bankTop {
            let bankFoot = max(min(centreGround - 0.3, bankTop), floor - Self.coverThickness)
            let atShoulder = bankTop - (outer - bankEdge)
            if atShoulder > bankFoot + 0.01 {
                for side: Float in [-1, 1] {
                    Self.face(&mesh, [at(side * outer, bankFoot), at(side * outer, atShoulder), at(side * (bankEdge + bankTop - bankFoot), bankFoot)],
                              facing: out, color: Map3DPalette.embankment, paint: Self.bank, clearOf: clearance)
                }
            }
        }
    }

    /// `outline` (across, up; an open line round the opening's inside)
    /// moved out by `width`: each corner where its two sides, moved out,
    /// meet; the two ends straight out.
    static func offsetOutline(_ outline: [(Float, Float)], by width: Float) -> [(Float, Float)] {
        // Each side's outward normal: the opening is inside, to the left
        // of a side walked from the first point to the last.
        let normals: [(Float, Float)] = (1..<outline.count).map { index in
            let dx = outline[index].0 - outline[index - 1].0, dy = outline[index].1 - outline[index - 1].1
            let length = (dx * dx + dy * dy).squareRoot()
            return (-dy / length, dx / length)
        }
        return outline.indices.map { index in
            let before = normals[max(index - 1, 0)], after = normals[min(index, normals.count - 1)]
            let sum = (before.0 + after.0, before.1 + after.1)
            let along = sum.0 * after.0 + sum.1 * after.1
            let scale = along > 0.01 ? width / along : width
            return (outline[index].0 + sum.0 * scale, outline[index].1 + sum.1 * scale)
        }
    }
}

extension Map3DTrackCover {
    /// Decision 359 (續): how far across from `point` on the rails the
    /// nearest other tunnel track runs within `within` metres, along
    /// `across` (level, one metre long; `plus`) and against it (`minus`);
    /// `nil` on a side with none.
    func tunnelsBeside(_ point: Map3DPoint, across: Map3DPoint, within: Float) -> (minus: Float?, plus: Float?) {
        let low = Self.key(x: point.x - within, z: point.z - within), high = Self.key(x: point.x + within, z: point.z + within)
        var minus: Float?, plus: Float?
        var seen = Set<Int>()
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(index).inserted {
                    let piece = pieces[index]
                    guard piece.isTunnel else { continue }
                    let along = Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z)
                    let squared = along.dot(along)
                    guard squared > 0 else { continue }
                    let share = min(max(Map3DPoint(point.x - piece.a.x, 0, point.z - piece.a.z).dot(along) / squared, 0), 1)
                    let on = piece.a + (piece.b - piece.a) * share
                    guard abs(point.y - on.y) <= Self.rise else { continue }
                    let gap = Map3DPoint(on.x - point.x, 0, on.z - point.z)
                    let distance = gap.length, sideways = gap.dot(across)
                    // Beside it, not on it nor ahead of it.
                    guard distance > Self.reach, distance <= within, abs(sideways) >= distance * 0.9 else { continue }
                    if sideways > 0 { plus = min(plus ?? within, sideways) } else { minus = min(minus ?? within, -sideways) }
                }
            }
        }
        return (minus, plus)
    }

    /// Decision 1753: whether another tunnel track runs over (`above`) or
    /// under (`below`) `point` on the rails, within `within` metres of it
    /// seen from above, its rails stacked with these
    /// (``Map3DScene/Builder/isStacked(rise:)``).
    func tunnelsStacked(over point: Map3DPoint, within: Float) -> (above: Bool, below: Bool) {
        guard !pieces.isEmpty else { return (false, false) }
        let low = Self.key(x: point.x - within, z: point.z - within), high = Self.key(x: point.x + within, z: point.z + within)
        var above = false, below = false
        var seen = Set<Int>()
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(index).inserted {
                    let piece = pieces[index]
                    guard piece.isTunnel else { continue }
                    let along = Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z)
                    let squared = along.dot(along)
                    let share = squared > 0 ? min(max(Map3DPoint(point.x - piece.a.x, 0, point.z - piece.a.z).dot(along) / squared, 0), 1) : 0
                    let on = piece.a + (piece.b - piece.a) * share
                    guard Map3DPoint(on.x - point.x, 0, on.z - point.z).length <= within else { continue }
                    let rise = on.y - point.y
                    guard Map3DScene.Builder.isStacked(rise: rise) else { continue }
                    if rise > 0 { above = true } else { below = true }
                    if above && below { return (true, true) }
                }
            }
        }
        return (above, below)
    }

    /// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): clearance prisms of every
    /// track piece within `radius` metres horizontally of `point`, returned in
    /// deterministic piece-index order so chunked and whole-scene portal builds
    /// produce identical geometry.
    func portalClearanceVolumes(near point: Map3DPoint, radius: Float) -> [Map3DScene.Builder.PortalClearanceVolume] {
        guard !pieces.isEmpty, radius > 0 else { return [] }
        let low = Self.key(x: point.x - radius, z: point.z - radius)
        let high = Self.key(x: point.x + radius, z: point.z + radius)
        var seen = Set<Int>()
        var indices: [Int] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where seen.insert(index).inserted {
                    indices.append(index)
                }
            }
        }
        indices.sort()
        let verticalReach = Map3DScene.Builder.portalDeepest + Map3DScene.Builder.portalTrackClearanceAbove + 10
        var volumes: [Map3DScene.Builder.PortalClearanceVolume] = []
        for index in indices {
            let piece = pieces[index]
            let minX = min(piece.a.x, piece.b.x), maxX = max(piece.a.x, piece.b.x)
            let minZ = min(piece.a.z, piece.b.z), maxZ = max(piece.a.z, piece.b.z)
            guard maxX >= point.x - radius && minX <= point.x + radius
                    && maxZ >= point.z - radius && minZ <= point.z + radius else { continue }
            let minY = min(piece.a.y, piece.b.y), maxY = max(piece.a.y, piece.b.y)
            guard maxY >= point.y - verticalReach && minY <= point.y + verticalReach else { continue }
            if let volume = Map3DScene.Builder.PortalClearanceVolume(from: piece.a, to: piece.b) {
                volumes.append(volume)
            }
        }
        return volumes
    }
}
