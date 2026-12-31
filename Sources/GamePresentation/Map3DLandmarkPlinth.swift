// LANDMARK-PLINTH: a registered landmark that stands on level ground where
// the map's ground slopes under it (``Map3DLandmarkRegistration/plinth``).
// The map's ground is laid on a 64 m grid, so a hall whose real precinct
// is level gets a slope under it (Dazaifu's hall 2.6 m, its gate 1.4 m);
// stood on the lowest ground, its uphill side was sunk, the hall's front
// porch and railing cut off by the ground (the owner's screenshot of
// build 153, 2026-11-27). Such a landmark stands on the highest ground
// under its foot instead, on a base down to the lowest.
//
// LANDMARK-PLINTH-DEFAULT (decision 1053): what five landmarks asked for by
// name every landmark now does of its own accord when the highest ground
// under its foot is ``LandmarkMesh/plinthLeast`` or more over the ground
// it would stand on (41 of the 60 registered landmarks the rule reaches
// were sunk that far, 2026-11-29), on a base of ``LandmarkMesh/plinthStone``
// that shows at most ``LandmarkMesh/plinthMost``; the kit's temples and
// Taipei's own stand the same way.

extension Map3DLandmarkRegistration {
    /// LANDMARK-PLINTH-DEFAULT: whether it takes a base of its own accord
    /// where the ground under it slopes (``plinth``'s `nil`).
    var takesDefaultPlinth: Bool {
        plinth == nil && sink == 0 && deck == nil && baseHeight == 0 && station == nil && !LandmarkMesh.standingLow.contains(id)
    }
}

extension LandmarkMesh {
    /// How far below the lowest ground under it the base reaches, so its
    /// foot is not seen where the ground between the samples dips.
    static let plinthTuck: Float = 0.3

    /// The outline round the model's foot (its vertices within half a
    /// metre of its lowest, model metres east and north), counter-clockwise
    /// seen from above, and that lowest height; `nil` when it has fewer
    /// than three corners.
    func footOutline() -> (ring: [P2], z: Float)? {
        guard let low = vertices.map(\.z).min() else { return nil }
        var foot: [P2] = []
        for vertex in vertices where vertex.z <= low + 0.5 { foot.append((x: vertex.x, y: vertex.y)) }
        let ring = Self.convexHull(foot)
        guard ring.count >= 3 else { return nil }
        return (ring: ring, z: low)
    }

    /// The foot (as ``footOutline()``) split by mesh triangle connectivity
    /// (vertices snapped to 1 cm) so separate buildings and platforms across
    /// track corridors each take their own base instead of one hull spanning
    /// open tracks between them. `nil` when no component has three corners.
    func footConnectedParts() -> (rings: [[P2]], z: Float)? {
        guard let low = vertices.map(\.z).min() else { return nil }
        var keyOfVertex = [Int](repeating: 0, count: vertices.count)
        var byCell: [SIMD3<Int32>: Int] = [:]
        var uniqueCount = 0
        for (i, v) in vertices.enumerated() {
            let cell = SIMD3<Int32>(Int32((v.x * 100).rounded()), Int32((v.y * 100).rounded()), Int32((v.z * 100).rounded()))
            if let existing = byCell[cell] {
                keyOfVertex[i] = existing
            } else {
                byCell[cell] = uniqueCount
                keyOfVertex[i] = uniqueCount
                uniqueCount += 1
            }
        }
        var parent = Array(0..<uniqueCount)
        func root(_ start: Int) -> Int {
            var k = start
            while parent[k] != k {
                parent[k] = parent[parent[k]]
                k = parent[k]
            }
            return k
        }
        func union(_ a: Int, _ b: Int) {
            let ra = root(a), rb = root(b)
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }
        for at in stride(from: 0, to: indices.count - 2, by: 3) {
            let a = keyOfVertex[Int(indices[at])]
            let b = keyOfVertex[Int(indices[at + 1])]
            let c = keyOfVertex[Int(indices[at + 2])]
            union(a, b)
            union(b, c)
        }
        var footByComponent: [Int: [P2]] = [:]
        for (i, v) in vertices.enumerated() where v.z <= low + 0.5 {
            footByComponent[root(keyOfVertex[i]), default: []].append((x: v.x, y: v.y))
        }
        var rings: [[P2]] = []
        for key in footByComponent.keys.sorted() {
            let ring = Self.convexHull(footByComponent[key] ?? [])
            if ring.count >= 3 { rings.append(ring) }
        }
        guard !rings.isEmpty else { return nil }
        return (rings: rings, z: low)
    }

    /// The foot (as ``footOutline()``) part by part: its points within
    /// `gap` metres of each other, through others, are one part, and each
    /// part of three corners or more has its own outline,
    /// counter-clockwise; and the foot's height. `nil` when no part has
    /// three corners.
    func footParts(gap: Float) -> (rings: [[P2]], z: Float)? {
        guard let low = vertices.map(\.z).min() else { return nil }
        // One point for each quarter metre.
        var seen = Set<SIMD2<Int32>>(), foot: [P2] = []
        for vertex in vertices where vertex.z <= low + 0.5 {
            let cell = SIMD2<Int32>(Int32((vertex.x * 4).rounded()), Int32((vertex.y * 4).rounded()))
            if seen.insert(cell).inserted { foot.append((x: vertex.x, y: vertex.y)) }
        }
        var parent: [Int] = Array(0..<foot.count)
        func root(_ start: Int) -> Int {
            var k = start
            while parent[k] != k { k = parent[k] }
            return k
        }
        for a in 0..<foot.count {
            for b in (a + 1)..<max(a + 1, foot.count) {
                let dx: Float = foot[a].x - foot[b].x, dy: Float = foot[a].y - foot[b].y
                guard dx * dx + dy * dy <= gap * gap else { continue }
                let ra = root(a), rb = root(b)
                if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
            }
        }
        var parts: [Int: [P2]] = [:]
        for k in 0..<foot.count { parts[root(k), default: []].append(foot[k]) }
        var rings: [[P2]] = []
        for key in parts.keys.sorted() {
            let ring = Self.convexHull(parts[key] ?? [])
            if ring.count >= 3 { rings.append(ring) }
        }
        guard !rings.isEmpty else { return nil }
        return (rings: rings, z: low)
    }

    /// The points the ground under `ring` is read at: its corners and a
    /// grid `step` metres apart inside it.
    static func plinthSamples(_ ring: [P2], step: Float = 4) -> [P2] {
        guard let x0 = ring.map(\.x).min(), let x1 = ring.map(\.x).max(),
              let y0 = ring.map(\.y).min(), let y1 = ring.map(\.y).max() else { return [] }
        var points = ring
        var x = x0
        while x <= x1 {
            var y = y0
            while y <= y1 {
                if contains(ring, (x: x, y: y)) { points.append((x: x, y: y)) }
                y += step
            }
            x += step
        }
        return points
    }

    /// LANDMARK-PLINTH-DEFAULT (decision 1053): how far the highest ground
    /// under a landmark's foot stands over the ground it would stand on
    /// when it takes a base of its own accord (the audit's half metre):
    /// under this it stands as it did, its mesh the same.
    static let plinthLeast: Float = 0.5
    /// And the most its base may show: its floor no higher over the lowest
    /// ground under its foot than this, so a hall on a mountainside (Chi
    /// Lin Nunnery, 19.5 m from one side to the other on the map's ground)
    /// does not stand on a tower; what is left of its uphill side stays
    /// in the ground.
    static let plinthMost: Float = 6
    /// The stone of a base no landmark chose the colour of.
    static let plinthStone = Map3DPalette.stone
    /// The registered landmarks that take no base of their own accord
    /// whatever the ground under them: a bridge, whose ends stand in the
    /// two banks and whose middle is over the valley or the pond (Tsūjun
    /// bridge, Dazaifu's Taiko bridge), and the Dragon and Tiger pagodas,
    /// which stand in their lake.
    static let standingLow: Set<String> = ["jp-bridges-tsujun", "jp-dazaifu-taiko-bridge", "tw-dragon-tiger-pagodas"]

    /// LANDMARK-PLINTH-DEFAULT: where a landmark with no base of its own
    /// stands when the drawn ground under its foot is `heights` and it
    /// would otherwise stand `standing` high: its floor's height (the
    /// highest ground under it, at most ``plinthMost`` over the lowest and
    /// never lower than `standing`) and how far under that floor its base
    /// reaches (to ``plinthTuck`` under the lowest ground); `nil` when it
    /// would be sunk less than ``plinthLeast`` and so stands as it did.
    static func defaultFooting(heights: [Float], standing: Float) -> (floor: Float, depth: Float)? {
        guard let high = heights.max(), let low = heights.min(), high - standing >= plinthLeast else { return nil }
        let floor = max(standing, min(high, low + plinthMost))
        return (floor, max(floor - low, 0) + plinthTuck)
    }

    /// A base of `colour` under the model: walls round `ring` from `top`
    /// down to `bottom`, capped at `top`.
    mutating func addPlinth(_ ring: [P2], top: Float, bottom: Float, colour: UInt32) {
        guard top > bottom else { return }
        wallBand(ring, bottom, ring, top, colour, Self.plain)
        cap(ring, top, colour)
    }

    /// Whether `point` is inside (or on) the counter-clockwise convex `ring`.
    static func contains(_ ring: [P2], _ point: P2) -> Bool {
        ring.indices.allSatisfy { k in
            let a = ring[k], b = ring[(k + 1) % ring.count]
            return (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) >= -1e-3
        }
    }

    /// The convex hull of `points`, counter-clockwise (Andrew's monotone
    /// chain), without points on its edges.
    static func convexHull(_ points: [P2]) -> [P2] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard sorted.count >= 3 else { return sorted }
        func turn(_ o: P2, _ a: P2, _ b: P2) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [P2] = [], upper: [P2] = []
        for p in sorted {
            while lower.count >= 2, turn(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2, turn(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}
