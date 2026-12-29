import GameCore

// Decision 1937: the noise barriers along the viaducts, picked by decision
// 1530's rules (``VBCBarrierSelector``) for each side of each stretch: by the
// kind of railway and what stands beside it, from the world's land.
//
// The deck keeps the parapet's line and its 0.35 m: beside open country a
// parapet to 1.1 m over the rails, beside homes one with a panel on it to
// 2.4 m, posts every ten metres. So a barrier takes no more room than the
// parapet did, and a mast in the parapet's line rises through it.
//
// Decision 2283: a high-speed line's stands only beside dense homes, a
// school or a hospital, so its trains look out over the plains. Decision
// 2389: every line's, the railway's and the metro's too (a four-track
// stretch is laid as viaducts side by side, so the same rule), so a
// country town's viaduct is not walled in by a few scattered houses.
//
// The parapet is left as it was (0.9 m over the deck) where a taller one
// would stand in something: round a station's platforms, where another track
// passes or runs beyond that side (a throat's), and beside a branch still on
// the same rails. None between two tracks side by side, as before, and none
// on the railway's truss, whose sides stand there.

extension Map3DViaduct {
    /// Its class in decision 1530's tables.
    var lineClass: VBCLineClass {
        switch self {
        case .railway: .elevatedTrunk
        case .highSpeed: .highSpeed
        case .metro: .urbanConventional
        }
    }
}

extension VBCSensitivity {
    /// What a cell of land beside `viaduct` is to decision 1530's matrix.
    /// Homes (over shops and offices too) count only where
    /// ``Map3DViaductBarrier/denseResidents`` live in the cell (decision
    /// 2283, for every kind of line since decision 2389): a real map's
    /// cells are homes wherever anyone lives. A school or a hospital always
    /// counts. The line does not change the answer; its class picks the
    /// barrier from the matrix (``Map3DViaductBarrier/height(_:beside:)``).
    init(_ cell: LandCell?, beside viaduct: Map3DViaduct) {
        switch cell?.use {
        case .civic: self = .hospitalSchoolDense
        case .residential, .commercial, .office, .leisure:
            self = (cell?.residents ?? 0) >= Map3DViaductBarrier.denseResidents ? .generalResidential : .industrialOpen
        case .industrial, .agricultural, .park, nil: self = .industrialOpen
        }
    }

    var rank: Int {
        switch self {
        case .industrialOpen: 0
        case .generalResidential: 1
        case .hospitalSchoolDense: 2
        }
    }
}

/// Decision 1937: how the viaducts' noise barriers are drawn.
enum Map3DViaductBarrier {
    /// The highest barrier drawn, cm over the rails: the leaning hood
    /// (3.6 m) and the tube (8.2 m) would hide the train they are beside.
    static let highestDrawnCm = 240

    /// A panel's thickness, and how far it reaches into the parapet under
    /// it, metres.
    static let panelWidth: Float = 0.12
    static let panelSink: Float = 0.1
    /// A post at most about this far from the next, its size along and
    /// across, and how far it stands over the panel's top, metres.
    static let postSpacing: Float = 10
    static let postLength: Float = 0.16
    static let postWidth: Float = 0.2
    static let postCap: Float = 0.05

    /// Within this of a platform's track at its level, the parapet is as it
    /// was, metres.
    static let platformReach: Float = 30
    /// Nearer than this to another track's middle a barrier would stand in
    /// its trains: half the widest car's 3.4 m and a hand's breadth; on a
    /// narrow deck 0.3 m less than to its own track, which on a curve is a
    /// little nearer than it is across.
    static func trainReach(offset: Float) -> Float { min(1.9, abs(offset) - 0.3) }
    /// With another track at its level this near on that side, metres (a
    /// station's throat), a side is not the railway's outer one: the
    /// barrier stands beyond that track.
    static let innerReach: Float = 12
    /// Where the land beside a stretch is read: this far along either way
    /// and this far out from the track's middle, metres, so a barrier runs
    /// on past the last house instead of stopping at each gap. Decision
    /// 2283: a high-speed line's only by the row of cells along it, so a
    /// village standing back from the line does not wall it in; decision
    /// 2389: every line's.
    static let landAlong: [Float] = [-96, -48, 0, 48, 96]
    static func landOut(_ viaduct: Map3DViaduct) -> [Float] { [24] }
    /// Decision 2283: the people in a 64 m cell from which its homes are
    /// dense, some 7,300 a square kilometre. Along Taiwan's line the
    /// villages of the southern plains have up to 27 there, half of
    /// Banqiao's and Shulin's peopled cells 50 or more. Decision 2389:
    /// beside every kind of line.
    static let denseResidents: Int64 = 30

    static let panel = Map3DPalette.tymetroRoof
    static let post = Map3DPalette.steel

    /// The barrier on a side of `viaduct` beside `sensitivity`, metres over
    /// the rails.
    static func height(_ viaduct: Map3DViaduct, beside sensitivity: VBCSensitivity) -> Float {
        let input = VBCViaductInput(structure: .concreteViaduct, left: sensitivity, right: sensitivity, airportHeightCapCm: highestDrawnCm)
        // The speed only tells whether a tube stands, which is not drawn.
        guard case let .placed(side, _) = VBCBarrierSelector.select(lineClass: viaduct.lineClass, designSpeedKmh: 0, viaduct: input) else { return 0 }
        return Float(side.heightCm) / 100
    }

    /// The parapet under every barrier, metres over the rails: decision
    /// 1530's low one.
    static let parapetTop = Float(Map3DViaductBarrierCatenaryRegistry.barrierRule(.lowParapet110cm)?.heightCm ?? 110) / 100

    /// A barrier as it was laid.
    struct Run: Sendable {
        /// The rails' middle beside it, and how far across it stands.
        let line: [Map3DPoint]
        let offset: Float
        /// Its top over the rails, metres.
        let height: Float
        let viaduct: Map3DViaduct
        /// The triangles it adds to the parapet's.
        let triangles: Int
    }

    /// What the barriers keep clear of.
    struct Surroundings {
        let tracks: Map3DTrackClearance.Grid
        let platforms: [(path: Map3DStreetLife.Path, low: Float, high: Float)]

        /// Whether another track at the level of `p` runs on its `out`
        /// side, past the deck's edge `offset` from it.
        func hasTrackBeyond(_ p: Map3DPoint, out: Map3DPoint, offset: Float) -> Bool {
            let radius: Float = 2
            return stride(from: offset + radius + 0.5, to: Map3DViaductBarrier.innerReach, by: 2 * radius - 0.5).contains { away in
                let at = p + out * away
                return tracks.nearestTrackDistance(x: at.x, z: at.z, yMin: p.y, yMax: p.y, within: radius, belowRail: 2, aboveRail: 2) != nil
            }
        }

        /// Whether `p`, on a track, is by a station's platforms.
        func isByPlatform(_ p: Map3DPoint) -> Bool {
            let reach = Map3DViaductBarrier.platformReach
            return platforms.contains { platform in
                let path = platform.path
                guard p.x >= path.minimum.x - reach, p.x <= path.maximum.x + reach, p.z >= path.minimum.z - reach, p.z <= path.maximum.z + reach,
                      p.y > platform.low - 5, p.y < platform.high + 5 else { return false }
                return zip(path.points, path.points.dropFirst()).contains { a, b in
                    let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), to = Map3DPoint(p.x - a.x, 0, p.z - a.z)
                    let share = min(max(to.dot(ab) / max(ab.dot(ab), 1e-6), 0), 1)
                    return (to - ab * share).length < reach
                }
            }
        }
    }
}

extension Map3DViaducts {
    /// Decision 1937: whether segment `index` of piece `number` lies on an
    /// earlier piece's rails (a turnout's branch before it leaves them),
    /// whose barrier stands there already.
    func isLaidOver(_ number: Int, segment index: Int, cells: [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]]) -> Bool {
        let line = pieces[number].line
        let middle = (line[index - 1] + line[index]) * 0.5, home = Self.cell(middle)
        for column in -1...1 {
            for row in -1...1 {
                for (other, segment) in cells[Map3DScene.ChunkKey(column: home.column + column, row: home.row + row)] ?? [] where other < number {
                    let a = pieces[other].line[segment - 1], b = pieces[other].line[segment]
                    let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), to = Map3DPoint(middle.x - a.x, 0, middle.z - a.z)
                    let share = to.dot(ab) / max(ab.dot(ab), 1e-6)
                    if share > 0.01, share < 0.99, abs(middle.y - a.y) < 0.5, (to - ab * share).length < 0.25 { return true }
                }
            }
        }
        return false
    }
}

extension Map3DScene.Builder {
    /// Decision 1937: what the viaducts' barriers keep clear of.
    func barrierSurroundings() -> Map3DViaductBarrier.Surroundings {
        .init(tracks: trackClearanceGrid(), platforms: state.platforms.platformLines.compactMap { line in
            Map3DStreetLife.Path(line).map { ($0, line.map(\.y).min() ?? 0, line.map(\.y).max() ?? 0) }
        })
    }

    /// The most sensitive land beside `middle` of a stretch running
    /// `forward` on `viaduct`, `out` the way to that side.
    func landBeside(_ middle: Map3DPoint, forward: Map3DPoint, out: Map3DPoint, of viaduct: Map3DViaduct) -> VBCSensitivity {
        var most = VBCSensitivity.industrialOpen
        for along in Map3DViaductBarrier.landAlong {
            for away in Map3DViaductBarrier.landOut(viaduct) {
                let p = middle + forward * along + out * away
                let at = PlanPoint(x: Int64((originX + Double(p.x) * Self.metre).rounded()), y: Int64((originY + Double(p.z) * Self.metre).rounded()))
                let here = VBCSensitivity(world.land.cell(at: at), beside: viaduct)
                if here.rank > most.rank { most = here }
            }
        }
        return most
    }

    /// How high over the rails the barrier on `side` (1 right, -1 left) of
    /// each segment of piece `number` stands, metres; `nil` where the
    /// parapet is left as it was.
    func barrierHeights(_ number: Int, of laid: Map3DViaducts, side: Float, across: [Map3DPoint],
                        cells: [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]],
                        clearOf surroundings: Map3DViaductBarrier.Surroundings) -> [Float?] {
        let piece = laid.pieces[number], line = piece.line
        let offset = side * (piece.viaduct.look(over: piece.kind).deckWidth - Map3DViaduct.parapetWidth) / 2
        return (1..<line.count).map { index in
            let a = line[index - 1], b = line[index], middle = (a + b) * 0.5
            guard let forward = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized,
                  ![a, middle, b].contains(where: surroundings.isByPlatform), !laid.isLaidOver(number, segment: index, cells: cells) else { return nil }
            let out = Map3DPoint(-forward.z, 0, forward.x) * side
            if surroundings.hasTrackBeyond(middle, out: out, offset: abs(offset)) { return nil }
            let height = Map3DViaductBarrier.height(piece.viaduct, beside: landBeside(middle, forward: forward, out: out, of: piece.viaduct))
            let steps = max(1, Int(((b - a).length / 4).rounded(.up)))
            for step in 0...steps {
                let share = Float(step) / Float(steps)
                let p = a + (b - a) * share + (across[index - 1] * (1 - share) + across[index] * share) * offset
                if surroundings.tracks.intrudes(x: p.x, z: p.z, yMin: p.y - Self.bedDrop, yMax: p.y + height, radius: Map3DViaductBarrier.trainReach(offset: offset)) {
                    return nil
                }
            }
            return height
        }
    }
}

extension Map3DMesh {
    /// Decision 1937: a barrier `height` over the rails along `line` (the
    /// rails' middle), `offset` across, on a deck `deck` under the rails,
    /// lowered by `drop` (its deck's layer).
    mutating func addViaductBarrier(along line: [Map3DPoint], offset: Float, height: Float, deck: Float, drop: Float, concrete: UInt32) {
        typealias Barrier = Map3DViaductBarrier
        let base = -deck - drop, top = Barrier.parapetTop - drop
        addRibbon(along: line, width: Map3DViaduct.parapetWidth, offset: offset, lift: top, depth: top - base, top: concrete, side: concrete)
        addBarrierEnds(along: line, offset: offset, width: Map3DViaduct.parapetWidth, from: base, to: top, color: concrete)
        guard height > Barrier.parapetTop, let path = Map3DStreetLife.Path(line) else { return }
        let foot = top - Barrier.panelSink, head = height - drop
        addRibbon(along: line, width: Barrier.panelWidth, offset: offset, lift: head, depth: head - foot, top: Barrier.panel, side: Barrier.panel)
        addBarrierEnds(along: line, offset: offset, width: Barrier.panelWidth, from: foot, to: head, color: Barrier.panel)
        // Never at an end, where the next piece's barrier goes on.
        let posts = Int((path.length / Barrier.postSpacing).rounded())
        for post in 0..<posts {
            let at = path.at((Float(post) + 0.5) * path.length / Float(posts))
            addBox(base: at.point + at.right * offset + Map3DPoint(0, foot, 0), forward: at.along, length: Barrier.postLength, width: Barrier.postWidth,
                   height: head - foot + Barrier.postCap, top: Barrier.post, side: Barrier.post)
        }
    }

    /// The two ends of a strip `width` wide `offset` across from `line`,
    /// closed between `from` and `to` over it.
    private mutating func addBarrierEnds(along line: [Map3DPoint], offset: Float, width: Float, from: Float, to: Float, color: UInt32) {
        let across = Self.acrossDirections(line), low = Map3DPoint(0, from, 0), high = Map3DPoint(0, to, 0)
        let shade = Map3DColor.shaded(color, 0.86)
        for (index, turn) in [(0, Float(1)), (line.count - 1, -1)] {
            let near = line[index] + across[index] * (offset - turn * width / 2), far = line[index] + across[index] * (offset + turn * width / 2)
            addQuad(near + low, far + low, far + high, near + high, color: shade)
        }
    }
}
