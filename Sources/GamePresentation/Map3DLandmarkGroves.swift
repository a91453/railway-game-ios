import GameCore
import Map3DMeshData

// Decision 1165: the woods round eight landmarks that stand in forest
// (LANDMARK-GROVES, all three batches): Yūtoku Inari, Usa Jingū's upper
// shrine and Ci'en Pagoda (batch 1); Zhinan Temple, Sun Moon Lake's
// Wenwu Temple and Rurikō-ji's pagoda (batch 2); Karatsu Castle and
// Munakata Taisha's Hetsu-gū (batch 3). The game clears the map's trees
// under a landmark, so each stood on a bald patch in the woods; each now
// has a model of its own of the trees round it, as Aoshima Shrine's
// forest is part of its own (decision 1141). Modelled by the local studio
// from OSM, GSI and Terrarium elevation and photographs
// (the private assets repository's
// `game-art-previews/docs/art/landmark-groves-2026-12/batch1/revision-1`,
// #1068, `batch2/revision-1`, #1076, and `batch3/revision-1`, #1079; lessons in `docs/studio/lessons/landmark-groves.md`): rounded
// crowns in three tiers on low banks of forest floor, none in the
// building's outline, its approach or its forecourt, none on a road,
// path, building or water OpenStreetMap has, at most 30 m out from the
// building. Each is written by `tools/landmarks/glb_to_swift.py --turn 0
// --centre --raise <its depth>` (``encoded``) and registered on its own
// middle, beside its building's registration; it lies on the map's ground
// tree by tree (``Map3DLandmarkRegistration/drapes``).

/// The palette every grove takes: the shaded, middle, sunlit and topmost
/// greens of the crowns (cityRoofs[3], containers[2], trackLawn,
/// embankment), the trunks (trunk), the banks' earth (timberSiding): all
/// existing ``Map3DPalette`` slots, as Aoshima Shrine's forest.
enum Map3DLandmarkGroves {
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.containers[2],
        Map3DPalette.trackLawn,
        Map3DPalette.embankment,
        Map3DPalette.trunk,
        Map3DPalette.timberSiding,
    ]
    /// The colours a bank is all of: the forest floor's top and its
    /// earth. Every tree has a green or a trunk besides.
    static let bank: Set<UInt32> = [top, earth]
    static let top = Map3DPalette.cityRoofs[3].color, earth = Map3DPalette.timberSiding
}

/// Yūtoku Inari's grove: on the hill to its north, west and south; none on
/// its east, the town's side, nor on the steps up to it.
enum Map3DYutokuInariGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-shrines-yutoku-inari-grove", map: "fukuoka",
        // The shrine's middle (``Map3DYutokuInari``), moved 18.95 m west
        // and 0.40 m south: `--centre`'s shift of the grove, which has no
        // trees on the east.
        latitude: 33.0738510, longitude: 130.1075471,
        // Its banks 1.42 m under the ground at the shrine's posts.
        sink: 1.42,
        palette: Map3DLandmarkGroves.palette,
        encoded: encoded,
        // 46.7 m by 87.2 m; 44.95 m to the tallest crown over the 1.42 m
        // below.
        size: (46.70, 87.19, 46.37),
        drapes: true)
}

/// Usa Jingū's grove: behind the cloister on the north and east, and two
/// camphor trees either side of the approach to the south; none on the
/// west, where the approach and the paved square are.
enum Map3DOitaUsaJinguGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "oita-usa-jingu-grove", map: "fukuoka",
        // The shrine's middle (``Map3DOitaUsaJingu``), moved 1.30 m east
        // and 3.95 m north: `--centre`'s shift of the grove.
        latitude: 33.5234703, longitude: 131.3771941,
        // Its banks down to 1 m under the lowest ground under it, 17.04 m
        // below the ground at the shrine's middle.
        sink: 17.04,
        palette: Map3DLandmarkGroves.palette,
        encoded: encoded,
        // 85.0 m by 77.7 m; 10.1 m to the tallest crown over the 17.04 m
        // below.
        size: (85.01, 77.70, 27.13),
        drapes: true)
}

/// Ci'en Pagoda's grove: all round the hilltop but the footpath up from
/// the south and west. Decision 2294: without the trees where the pagoda's
/// three terraces and its steps now stand (nine near, six far), its forest
/// floor drawn back from them; the rest where it was, the woods on the lake's
/// side with it, before the terraces' foundations.
enum Map3DCienPagodaGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-cien-pagoda-grove", map: "taiwan",
        // The first pagoda's middle (decision 928), moved 0.15 m west and
        // 0.85 m south, `--centre`'s shift of the grove: 2.77 m south of
        // the pagoda's now (``Map3DCienPagoda``).
        latitude: 23.8419448, longitude: 120.9207995,
        // Its banks down to 1 m under the lowest ground under it, 19.18 m
        // below the hilltop at the pagoda's middle.
        sink: 19.18,
        palette: Map3DLandmarkGroves.palette,
        source: .packed(Map3DCienPagodaGroveMesh.self),
        // 87.5 m by 85.7 m; 15.1 m to the tallest crown over the 19.18 m
        // below.
        size: (87.50, 85.70, 34.27),
        drapes: true)
}

/// Zhinan Temple's grove: the wooded hill round it on the north-west,
/// north, north-east, east and south-east; none on the steps and
/// forecourt to the south, nor on the stone steps to the south-west.
enum Map3DZhinanTempleGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "tpe-temple-zhinan-grove", map: "taiwan",
        // The temple's middle (``Map3DZhinanTemple``), moved 1.29 m east
        // and 2.50 m north: `--centre`'s shift of the grove.
        latitude: 24.9804247, longitude: 121.5887551,
        // Its banks down to 1 m under the lowest ground under it, 15.78 m
        // below the ground at the temple's middle.
        sink: 15.78,
        palette: Map3DLandmarkGroves.palette,
        source: .packed(Map3DZhinanTempleGroveMesh.self),
        // 112.6 m by 112.0 m; 39.9 m to the tallest crown over the 15.78 m
        // below.
        size: (112.59, 112.00, 55.66),
        drapes: true)
}

/// Sun Moon Lake's Wenwu Temple's grove, round its precinct
/// (``Map3DWenwuTemple``): on the west, the hill behind to the north and the
/// east; none on the south, toward the lake, the archway and the forecourt.
/// Decision 2282: without the trees and banks that stood where the whole
/// precinct now does (five near, four far); the rest where they were.
enum Map3DWenwuMainHallGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-wenwu-main-hall-grove", map: "taiwan",
        // The middle hall's middle, moved 2.53 m east and 22.81 m north:
        // `--centre`'s shift of the grove, which has none on the lake's side.
        latitude: 23.8701449, longitude: 120.9277058,
        // Its banks down to 1 m under the lowest ground under it, 15.88 m
        // below the ground at the middle hall.
        sink: 15.88,
        palette: Map3DLandmarkGroves.palette,
        source: .packed(Map3DWenwuMainHallGroveMesh.self),
        // 136.5 m by 92.5 m; 31.0 m to the tallest crown over the 15.88 m
        // below.
        size: (136.54, 92.48, 46.85),
        drapes: true)
}

/// Rurikō-ji's pagoda's grove: a horseshoe on the hill behind it, west,
/// north-west, north and north-east; none on the pond to its south nor
/// the garden and paths before it.
enum Map3DYamaguchiRurikojiPagodaGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "yamaguchi-rurikoji-pagoda-grove", map: "fukuoka",
        // The pagoda's middle (``Map3DYamaguchiRurikojiPagoda``), moved
        // 0.24 m west and 15.14 m north: `--centre`'s shift of the grove.
        latitude: 34.1903138, longitude: 131.4729117,
        // Its banks down to 1 m under the lowest ground under it, 1.45 m
        // below the ground at the pagoda.
        sink: 1.45,
        palette: Map3DLandmarkGroves.palette,
        encoded: encoded,
        // 73.8 m by 43.9 m; 31.4 m to the tallest crown over the 1.45 m
        // below.
        size: (73.84, 43.92, 32.84),
        drapes: true)
}

/// Karatsu Castle's grove: the wooded castle hill on its west, north-west,
/// north and south slopes; none on the keep, the stone-walled main bailey
/// to the east, its buildings, its stone walls, the paths and steps, nor
/// the stream on the south-west slope.
enum Map3DKaratsuCastleGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-castles-karatsu-grove", map: "fukuoka",
        // The keep's middle (``Map3DKaratsuCastle``), moved 9.53 m west
        // and 1.16 m north: `--centre`'s shift of the grove.
        latitude: 33.4535237, longitude: 129.9780909,
        // Its banks down to 1 m under the lowest ground under it, 15.50 m
        // below the ground at the keep.
        sink: 15.50,
        palette: Map3DLandmarkGroves.palette,
        encoded: encoded,
        // 69.1 m by 87.0 m; 11.8 m to the tallest crown over the 15.50 m
        // below.
        size: (69.05, 87.03, 27.26),
        drapes: true)
}

/// Munakata Taisha Hetsu-gū's grove: the shrine's forest (鎮守の森) in a
/// crescent round the main hall's back, south, south-east and east; none
/// on the approach and forecourt to the north-west, the halls and offices
/// round them, nor the paths.
enum Map3DMunakataTaishaGrove {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-shrines-munakata-grove", map: "fukuoka",
        // The two halls' middle (``Map3DMunakataTaisha``), moved 4.25 m
        // east and 11.30 m south: `--centre`'s shift of the grove. Moved
        // with the halls (decision 1411), so its trees stay 3.25 m clear
        // of them.
        latitude: 33.8310232, longitude: 130.5143472,
        // Its banks down to 1 m under the lowest ground under it, 2.25 m
        // below the ground at the halls.
        sink: 2.25,
        palette: Map3DLandmarkGroves.palette,
        encoded: encoded,
        // 78.5 m by 66.1 m; 17.9 m to the tallest crown over the 2.25 m
        // below.
        size: (78.49, 66.08, 20.13),
        drapes: true)
}

extension LandmarkMesh {
    /// Decision 1165: how high a grove's banks stand over the map's ground,
    /// in turn (the studio's 0.30 m and 0.40 m, so two banks that overlap
    /// are never in one plane), and how much deeper each bank's bottom is
    /// than the one before it.
    static let bankLifts: [Float] = [0.30, 0.40]
    static let bankStagger: Float = 0.07
    /// How high over the surveyed ground a tree's part still bends with
    /// the ground under it (its crown's lower ring, laid by the studio on
    /// the slope; none of its crown over that).
    static let drapeReach: Float = 3
    /// Its parts: the vertices of the triangles joined through corners at
    /// one place (within a centimetre), each part in the order of its
    /// first vertex.
    func parts() -> [[Int]] {
        var parent = Array(vertices.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        func join(_ a: Int, _ b: Int) {
            let (ra, rb) = (find(a), find(b))
            if ra != rb { parent[max(ra, rb)] = min(ra, rb) }
        }
        var first: [SIMD3<Int32>: Int] = [:]
        for (i, v) in vertices.enumerated() {
            let key = SIMD3<Int32>(Int32((v.x * 100).rounded()), Int32((v.y * 100).rounded()), Int32((v.z * 100).rounded()))
            if let j = first[key] { join(i, j) } else { first[key] = i }
        }
        for at in stride(from: 0, to: indices.count - 2, by: 3) {
            join(Int(indices[at]), Int(indices[at + 1]))
            join(Int(indices[at]), Int(indices[at + 2]))
        }
        var groups: [Int: [Int]] = [:]
        for i in vertices.indices { groups[find(i), default: []].append(i) }
        return groups.keys.sorted().map { groups[$0]! }
    }

    /// Decision 1165: a grove as the studio laid it on the ground it
    /// surveyed: its banks (the parts all of ``Map3DLandmarkGroves/bank``
    /// colours), each with its lift, its other parts (each tree, or a
    /// palm's crown over its trunk), and the ground it surveyed under a
    /// point, which is the highest bank top over it less that bank's lift.
    struct GroveSurvey {
        let banks: [(part: [Int], lift: Float, low: Float)]
        let others: [[Int]]
        let tops: [(a: P3, b: P3, c: P3, lift: Float)]

        init(_ mesh: LandmarkMesh, bank: Set<UInt32>) {
            var triangles: [Int: [Int]] = [:]
            for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                for k in 0..<3 { triangles[Int(mesh.indices[at + k]), default: []].append(at) }
            }
            var banks: [(part: [Int], lift: Float, low: Float)] = [], others: [[Int]] = []
            var tops: [(a: P3, b: P3, c: P3, lift: Float)] = []
            for part in mesh.parts() {
                guard part.allSatisfy({ bank.contains(mesh.vertices[$0].color) }) else {
                    others.append(part)
                    continue
                }
                let low = part.map { mesh.vertices[$0].z }.min()!
                let lift = LandmarkMesh.bankLifts[banks.count % LandmarkMesh.bankLifts.count]
                banks.append((part, lift, low))
                for at in Set(part.flatMap { triangles[$0] ?? [] }).sorted() {
                    let c = (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])] }
                    guard c.allSatisfy({ $0.z > low + 0.05 }) else { continue }
                    tops.append(((c[0].x, c[0].y, c[0].z), (c[1].x, c[1].y, c[1].z), (c[2].x, c[2].y, c[2].z), lift))
                }
            }
            (self.banks, self.others, self.tops) = (banks, others, tops)
        }

        /// The surveyed ground at (`x`, `y`), model metres east and north,
        /// or `nil` off every bank.
        func ground(_ x: Float, _ y: Float) -> Float? {
            var best: (top: Float, lift: Float)?
            for t in tops {
                let d = (t.b.y - t.c.y) * (t.a.x - t.c.x) + (t.c.x - t.b.x) * (t.a.y - t.c.y)
                guard abs(d) > 1e-6 else { continue }
                let u = ((t.b.y - t.c.y) * (x - t.c.x) + (t.c.x - t.b.x) * (y - t.c.y)) / d
                let w = ((t.c.y - t.a.y) * (x - t.c.x) + (t.a.x - t.c.x) * (y - t.c.y)) / d
                guard u >= -1e-4, w >= -1e-4, u + w <= 1 + 1e-4 else { continue }
                let top = u * t.a.z + w * t.b.z + (1 - u - w) * t.c.z
                if best.map({ top > $0.top }) ?? true { best = (top, t.lift) }
            }
            return best.map { $0.top - $0.lift }
        }
    }

    /// Decision 1165: where the map's drawn ground folds, in a model's
    /// metres east (x) and north (y) of its middle: the edges of its
    /// 64 m cells (`x` and `y` every `side`) and the diagonal each is
    /// split along (`x + y` every `side`). Between them the ground is
    /// flat (``Map3DScene/Builder/drawnGround(x:z:)``).
    struct GroundFolds {
        let side: Float
        let x: Float, y: Float, diagonal: Float

        /// The three families of folds: what each measures and where one is.
        var families: [(along: (P2) -> Float, offset: Float)] {
            [({ $0.x }, x), ({ $0.y }, y), ({ $0.x + $0.y }, diagonal)]
        }

        /// The convex `polygon` cut along every fold that crosses it.
        func pieces(_ polygon: [P2]) -> [[P2]] {
            var pieces = [polygon]
            for (along, offset) in families {
                pieces = pieces.flatMap { piece -> [[P2]] in
                    let values = piece.map(along)
                    var lines: [Float] = []
                    var line = offset + ((values.min()! - offset) / side).rounded(.down) * side
                    while line < values.max()! {
                        if line > values.min()! { lines.append(line) }
                        line += side
                    }
                    var rest = piece, cut: [[P2]] = []
                    for line in lines {
                        cut.append(Self.clip(rest, along, below: line))
                        rest = Self.clip(rest, along, above: line)
                    }
                    return (cut + [rest]).filter { $0.count >= 3 }
                }
            }
            return pieces
        }

        /// The `polygon` with every edge cut where a fold crosses it.
        func crossed(_ polygon: [P2]) -> [P2] {
            var out: [P2] = []
            for (i, a) in polygon.enumerated() {
                let b = polygon[(i + 1) % polygon.count]
                out.append(a)
                var cuts: [Float] = []
                for (along, offset) in families {
                    let (va, vb) = (along(a), along(b))
                    guard abs(vb - va) > 1e-5 else { continue }
                    var line = offset + ((min(va, vb) - offset) / side).rounded(.down) * side
                    while line < max(va, vb) {
                        if line > min(va, vb) { cuts.append((line - va) / (vb - va)) }
                        line += side
                    }
                }
                for t in cuts.sorted() where t > 1e-4 && t < 1 - 1e-4 { out.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)) }
            }
            return out
        }

        /// The part of the convex `polygon` on one side of `along` = `line`.
        static func clip(_ polygon: [P2], _ along: (P2) -> Float, below line: Float) -> [P2] { clip(polygon) { line - along($0) } }
        static func clip(_ polygon: [P2], _ along: (P2) -> Float, above line: Float) -> [P2] { clip(polygon) { along($0) - line } }
        private static func clip(_ polygon: [P2], inside: (P2) -> Float) -> [P2] {
            var out: [P2] = []
            for (i, a) in polygon.enumerated() {
                let b = polygon[(i + 1) % polygon.count]
                let (da, db) = (inside(a), inside(b))
                if da >= 0 { out.append(a) }
                if (da >= 0) != (db >= 0) {
                    let t = da / (da - db)
                    out.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
                }
            }
            return out
        }
    }

    /// The convex hull of `points`, anticlockwise seen from above.
    static func hull(_ points: [P2]) -> [P2] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func cross(_ o: P2, _ a: P2, _ b: P2) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [P2] = [], upper: [P2] = []
        for p in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 1e-6 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 1e-6 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// Decision 1165: a grove laid on the map's drawn ground (`ground`,
    /// scene x and z to height, which folds at `folds`) with its middle on
    /// `origin`, rather than stood on it whole. Each bank (a part all of
    /// `top` and `earth`; each a convex mound) is laid again on its
    /// outline: its top in `top`, ``bankLifts`` over the ground at every
    /// point, cut along the ground's folds so no fold rises through it;
    /// its sides and bottom in `earth`, the bottom under the lowest ground
    /// under it. Every other part (a tree, or a palm's crown over its
    /// trunk) is moved up or down by as much as the ground under its
    /// middle is over the ground the studio surveyed there
    /// (``GroveSurvey``), and its root and the skirt of its crown, which
    /// the studio laid down the slope, as much as the ground under each
    /// is, so they stay as deep in the ground; its crown keeps its shape.
    /// The map's ground is 64 m cells of slope where the studio laid the
    /// grove on ground surveyed every 4 m: on a hill (Ci'en Pagoda's falls
    /// 19 m within its grove) it would else be buried on one side and
    /// stand on a bank of bare earth on the other.
    func draped(origin: Map3DPoint, top: UInt32, earth: UInt32, folds: GroundFolds, ground: (Float, Float) -> Float) -> Map3DMesh {
        func floor(_ p: P2) -> Float { ground(p.x + origin.x, -p.y + origin.z) }
        let survey = GroveSurvey(self, bank: [top, earth])
        var laid = LandmarkMesh(full: full)
        for (index, bank) in survey.banks.enumerated() {
            let outline = Self.hull(bank.part.map { (vertices[$0].x, vertices[$0].y) })
            guard outline.count >= 3 else { continue }
            let pieces = folds.pieces(outline), rim = folds.crossed(outline)
            let bottom = (pieces.flatMap { $0 } + rim).map(floor).min()! - 1 - Self.bankStagger * Float(index)
            for piece in pieces {
                let corners = piece.map { (x: $0.x, y: $0.y, z: floor($0) + bank.lift) }
                for k in 1..<(corners.count - 1) { laid.tri(corners[0], corners[k], corners[k + 1], top, Self.plain) }
            }
            for (i, a) in rim.enumerated() {
                let b = rim[(i + 1) % rim.count]
                laid.quad((a.x, a.y, bottom), (b.x, b.y, bottom), (b.x, b.y, floor(b) + bank.lift), (a.x, a.y, floor(a) + bank.lift),
                          earth, Self.plain)
            }
            for k in 1..<(outline.count - 1) {
                laid.tri((outline[0].x, outline[0].y, bottom), (outline[k + 1].x, outline[k + 1].y, bottom),
                         (outline[k].x, outline[k].y, bottom), earth, Self.plain)
            }
        }
        var height = vertices.map(\.z)
        for part in survey.others {
            let xs = part.map { vertices[$0].x }, ys = part.map { vertices[$0].y }
            let x = (xs.min()! + xs.max()!) / 2, y = (ys.min()! + ys.max()!) / 2
            // Off every bank (none is): its root a metre into ground of its own.
            let under = survey.ground(x, y) ?? (part.map { vertices[$0].z }.min()! + 1 - Self.bankLifts[0])
            let shift = floor((x, y)) - under
            for i in part {
                let v = vertices[i]
                height[i] = v.z + shift
                // Its root, and the skirt of a crown that reaches into the
                // ground, as deep under the map's ground as under the
                // surveyed one; bending less up to ``drapeReach`` over it.
                guard let here = survey.ground(v.x, v.y) else { continue }
                let bend = min(max(1 - (v.z - here) / Self.drapeReach, 0), 1)
                height[i] += bend * (floor((v.x, v.y)) - here - shift)
            }
        }
        let trees = Set(survey.others.joined())
        for at in stride(from: 0, to: indices.count - 2, by: 3) {
            let corners = (0..<3).map { Int(indices[at + $0]) }
            guard trees.contains(corners[0]) else { continue }
            let p = corners.map { (x: vertices[$0].x, y: vertices[$0].y, z: height[$0]) }
            laid.tri(p[0], p[1], p[2], vertices[corners[0]].color, vertices[corners[0]].layer)
        }
        return laid.placed(origin: origin, ground: 0, rotation: 0)
    }
}

extension Map3DScene.Builder {
    /// Decision 1165: the folds of the drawn ground in the metres of a
    /// model whose middle is on `centre`.
    func groundFolds(centre: Map3DPoint) -> LandmarkMesh.GroundFolds {
        let side = Double(Land.cellLength) / Self.metre
        func wrapped(_ value: Double) -> Float { Float(value - (value / side).rounded(.down) * side) }
        // Scene x = model x + centre.x, scene z = centre.z - model y; the
        // world's x and y are its origin's plus the scene's x and z.
        let worldX = originX / Self.metre + Double(centre.x), worldY = originY / Self.metre + Double(centre.z)
        return LandmarkMesh.GroundFolds(side: Float(side), x: wrapped(-worldX), y: wrapped(worldY),
                                        diagonal: wrapped(worldY - worldX))
    }

    /// Decision 1165: a grove's `model` laid on the drawn ground with its
    /// middle on `centre` (``LandmarkMesh/draped(origin:top:earth:folds:ground:)``).
    mutating func laidGrove(_ model: LandmarkMesh, centre: Map3DPoint) -> Map3DMesh {
        let folds = groundFolds(centre: centre)
        return model.draped(origin: centre, top: Map3DLandmarkGroves.top, earth: Map3DLandmarkGroves.earth, folds: folds) {
            drawnGround(x: $0, z: $1)
        }
    }
}

extension Map3DCienPagodaGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DCienPagodaGroveMesh.encoded }
}

extension Map3DKaratsuCastleGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaratsuCastleGroveMesh.encoded }
}

extension Map3DMunakataTaishaGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DMunakataTaishaGroveMesh.encoded }
}

extension Map3DOitaUsaJinguGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DOitaUsaJinguGroveMesh.encoded }
}

extension Map3DWenwuMainHallGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenwuMainHallGroveMesh.encoded }
}

extension Map3DYamaguchiRurikojiPagodaGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiRurikojiPagodaGroveMesh.encoded }
}

extension Map3DYutokuInariGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DYutokuInariGroveMesh.encoded }
}

extension Map3DZhinanTempleGrove {
    static var encoded: [String: String] { Map3DMeshData.Map3DZhinanTempleGroveMesh.encoded }
}
