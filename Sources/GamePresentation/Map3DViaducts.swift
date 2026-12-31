import Foundation
import GameCore

// Decision 407: the 3D map's viaducts as each kind of railway builds them.
// Before, every viaduct was the owner's site's one (rail-3d
// `rail-structures.js`: a 5 m deck on a 1.8 m girder, a 1.6 × 2.2 m pier
// every 32 m), each track on its own; the bridges only changed colour.
// Now:
//
// - the Taiwan Railway's (and the forest railway's) double-track girder on
//   one wall pier a span under a cap across both tracks, the site's sizes;
// - the High Speed Rail's 13 m box girder, 3.25 m deep, on one tall
//   column every 35 m;
// - a metro's (the Wenhu and Circular Lines', the other metros' and light
//   rails') twin girders on one round column under a T-shaped cap every
//   30 m;
// - a steel truss where the Taiwan Railway crosses a river.
//
// Decision 996: the spans checked against real ones and kept: the High
// Speed Rail's 35 m are its own (30 and 35 m), a metro's 30 m are wider
// than the Circular Line's 25 m, a Shinkansen's rigid frames stand closer
// still, and no real span of the Taiwan Railway's viaducts was found.
//
// The tracks of a pair are laid one by one, so the viaducts are drawn
// together once all are laid (``Map3DScene/Builder/addViaducts()``): a pier
// of one track with one of the track beside it (as the site's
// `rail-structures.js` finds a parallel track for its parapets: within
// 2–6.5 m across and 10 m along, the same way) stands once, under their
// middle, and a parapet or a truss's side stands only where no track runs
// beside it.
//
// Decision 1417: three or four tracks side by side that no four-track
// group names (``Map3DQuadTrackGroup``, decision 1346, which draws its
// own) stand on one pier too, under the middle of the outermost two, as
// wide as they lie apart (``Map3DViaducts/crossSection(of:in:cells:used:)``,
// ``Map3DViaducts/sharedPierGroups(_:)``). A pier paired with the nearest
// one only, so three tracks stood on a pair's pier and one more beside
// it, four on two.

/// Decision 407: the kinds of viaduct.
enum Map3DViaduct: Sendable, Hashable {
    /// The Taiwan Railway's double-track girder.
    case railway
    /// The High Speed Rail's box girder.
    case highSpeed
    /// A metro's or light rail's twin girders.
    case metro

    /// The kind the system with site id `system` (`rail_tracks.json`'s
    /// `systems`) builds. Decision 996: the Kyushu Shinkansen's the High
    /// Speed Rail's, as its line is once bought (``Map3DSceneTrack``'s
    /// `isHighSpeed`) and as ``DemoRealLines`` gives it high-speed cars.
    /// Decision 1028: JR Kyushu's conventional lines the TRA's. Decision
    /// 1029: the Sanyo Shinkansen the High Speed Rail's.
    init(system: String) {
        switch system {
        case "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen": self = .highSpeed
        case "tra_sched", "afr_sched", "jrkyushu", "jrwest", "jreast": self = .railway
        default: self = .metro
        }
    }

    /// How its pier stands.
    enum Pier: Sendable, Hashable {
        /// A wall `along` thick, `across` wide plus the tracks' spacing,
        /// under a cap `cap` wide plus the spacing (the Taiwan Railway).
        case wall(along: Float, across: Float, cap: Float)
        /// One column `along` by `across` under a head `head` wide (the
        /// High Speed Rail).
        case column(along: Float, across: Float, head: Float)
        /// One round column under a cap `cap` wide plus the spacing (a
        /// metro).
        case round(radius: Float, cap: Float)
    }

    struct Look: Sendable {
        /// The deck each track is laid on, metres across; a pair's
        /// together, apart by their spacing, are the real deck.
        let deckWidth: Float
        /// The slab on top, metres deep.
        let slabDepth: Float
        /// The girder under it, metres across at each track.
        let girderWidth: Float
        /// From the deck's top to the girder's bottom, metres.
        let girderDepth: Float
        /// A pier every `span` metres.
        let span: Float
        let pier: Pier
        /// The cap or head on the pier, metres deep, and along the line.
        let capDepth: Float
        let capAlong: Float
        /// Whether the deck is bare concrete (slab track) or ballasted.
        let ballasted: Bool
    }

    /// Its look; over the water (`kind` ``TrackSectionKind/bridge``) the
    /// railway's is a truss (``Map3DViaduct/truss``).
    func look(over kind: TrackSectionKind = .viaduct) -> Look {
        switch self {
        case .railway where kind == .bridge: Self.truss
        case .railway: Self.railwayLook
        case .highSpeed: Self.highSpeedLook
        case .metro: Self.metroLook
        }
    }

    /// The site's (rail-3d `rail-structures.js`): `DECK_W` 5,
    /// `GIRDER_BOTTOM_W` 2.8, `GIRDER_DEPTH` 1.8, `PIER_ALONG` 1.6,
    /// `PIER_ACROSS` 2.2, `CAP_ACROSS` 5, `CAP_ALONG` 1.6, `CAP_DEPTH` 1.2,
    /// `PIER_M` 32.
    static let railwayLook = Look(deckWidth: 5, slabDepth: 0.5, girderWidth: 2.8, girderDepth: 1.8, span: 32,
                                  pier: .wall(along: 1.6, across: 2.2, cap: 5), capDepth: 1.2, capAlong: 1.6, ballasted: true)
    /// The High Speed Rail's: simple spans of 35 m (and 30 m) of precast
    /// box girders (Fischer et al., "Design Concept for High Speed Railway
    /// Bridges in Regions with High Seismic Activity and Soft Soil", 2001),
    /// 3.25 m deep (contracts C260/C270, Railway Technology); 13 m across
    /// both tracks, 4.5 m apart (estimated: no source found), so 8.5 m at
    /// each; the column and its head estimated from photographs.
    static let highSpeedLook = Look(deckWidth: 8.5, slabDepth: 0.45, girderWidth: 2.6, girderDepth: 3.25, span: 35,
                                    pier: .column(along: 3, across: 4.4, head: 6.4), capDepth: 1.6, capAlong: 3, ballasted: false)
    /// A metro's: twin narrow girders on one column under a T cap, as the
    /// Wenhu and Circular Lines (sizes estimated from photographs: no
    /// source found).
    static let metroLook = Look(deckWidth: 4.4, slabDepth: 0.4, girderWidth: 2.2, girderDepth: 1.8, span: 30,
                                pier: .round(radius: 0.9, cap: 3.6), capDepth: 1.6, capAlong: 2, ballasted: false)
    /// The truss bridge's deck and piers: spans of about 63 m (the old
    /// Lower Tamsui River Bridge's 24 spans over 1,526 m), the deck on
    /// floor beams 1.2 m deep, a wall pier each span.
    static let truss = Look(deckWidth: 5, slabDepth: 0.4, girderWidth: 4.6, girderDepth: 1.2, span: 63,
                            pier: .wall(along: 2.4, across: 3.2, cap: 0), capDepth: 0, capAlong: 0, ballasted: true)
    /// The truss's sides: metres over the rails, out from the track's
    /// middle, between its panel points, and its members' thickness
    /// (estimated: a Warren truss of 8 panels a span).
    static let trussHeight: Float = 6.5
    static let trussOffset: Float = 2.55
    static let trussMember: Float = 0.45
    static let trussPanels = 8
    /// A parapet's height over the deck and its thickness (the site's
    /// `PARAPET_H`, `PARAPET_W`). Decision 1937: this high by a station
    /// and by other track, else a noise barrier in its place
    /// (``Map3DViaductBarrier``).
    static let parapetHeight: Float = 0.9
    static let parapetWidth: Float = 0.35
    /// The site's `NEIGHBOR_M`, widened for the High Speed Rail's 4.5 m:
    /// a track this far beside another is its pair.
    static let neighbourReach: Float = 7
    /// Decision 1052: how far to one side of the line's middle a pier may
    /// stand under a cap widened to reach the girders, metres: within the
    /// widest deck's half and a little (a hammerhead pier's arm).
    static let asideReach: Float = 3
    /// Decision 2392: urban low viaducts (rails at most 15 m over ground) keep
    /// their exact real base span (30 / 32 / 35 m); taller valley viaducts
    /// (such as Taoyuan Airport MRT crossing Luzhu / Linkou plateau slope or
    /// HSR valley bridges) smoothly transition to continuous long-span box
    /// girders up to 1.75× base span (capped at 60 m), matching real civil
    /// engineering proportions.
    static let tallSpanStartRailHeight: Float = 15
    static let tallSpanFullRailHeight: Float = 30
    static let tallSpanMaxMultiplier: Float = 1.75
    static let tallSpanCap: Float = 60

    static func effectiveSpan(base: Float, railHeight: Float, isTruss: Bool = false) -> Float {
        guard !isTruss, railHeight > tallSpanStartRailHeight else { return base }
        let t = min(max((railHeight - tallSpanStartRailHeight) / (tallSpanFullRailHeight - tallSpanStartRailHeight), 0), 1)
        return min(base * (1 + (tallSpanMaxMultiplier - 1) * t), tallSpanCap)
    }

    static func maximumSpan(for viaduct: Map3DViaduct, over kind: TrackSectionKind) -> Float {
        let look = viaduct.look(over: kind)
        let isTruss = kind == .bridge && viaduct == .railway
        return effectiveSpan(base: look.span, railHeight: tallSpanFullRailHeight, isTruss: isTruss)
    }

    /// Decision 2392: piers whose column stands taller than 12 m thicken
    /// gently to preserve seismic slenderness proportions instead of looking
    /// like thin stilts; standard urban piers (<= 12 m) stay 1.0×.
    static func tallPierScale(columnHeight: Float) -> Float {
        guard columnHeight > 12 else { return 1 }
        return 1 + min((columnHeight - 12) / 28, 0.55)
    }
}

/// Decision 2466: how many spans of its viaduct a whole track has had by each
/// place along it. A tall viaduct's spans widen with its height
/// (``Map3DViaduct/effectiveSpan(base:railHeight:isTruss:)``), so where its
/// piers stand is counted up from the track's own start, and a piece of it
/// takes its piers from that count: they stand on evenly over the cuts every
/// 256 m, and stay where they are when the track beside is hidden (review
/// L11-1).
enum Map3DPierCount {
    /// The spans before each of `along` (metres along the whole track), whose
    /// rails stand `railHeights` over the ground there; `nil` for a track that
    /// is nowhere tall, whose piers stand every `base` metres.
    static func spans(along: [Double], railHeights: [Float], base: Float) -> [Double]? {
        guard along.count == railHeights.count, railHeights.contains(where: { $0 > Map3DViaduct.tallSpanStartRailHeight }) else { return nil }
        var counted: [Double] = [], spans = 0.0
        counted.reserveCapacity(along.count)
        for index in along.indices {
            if index > 0 {
                let middle = (railHeights[index - 1] + railHeights[index]) * 0.5
                spans += (along[index] - along[index - 1]) / Double(Map3DViaduct.effectiveSpan(base: base, railHeight: middle))
            }
            counted.append(spans)
        }
        return counted
    }

    /// `spans` at the points of `part`, a part of `line` that starts `start`
    /// metres along it (a line cut at a landmark's deck).
    static func spans(_ spans: [Double], along line: [Map3DPoint], of part: [Map3DPoint], from start: Float) -> [Double] {
        var at = 1, before: Float = 0, travelled = start
        return part.indices.map { index in
            if index > 0 { travelled += (part[index] - part[index - 1]).length }
            while at < line.count - 1, before + (line[at] - line[at - 1]).length < travelled {
                before += (line[at] - line[at - 1]).length
                at += 1
            }
            let length = (line[at] - line[at - 1]).length
            let share = length > 0 ? min(max((travelled - before) / length, 0), 1) : 0
            return spans[at - 1] + (spans[at] - spans[at - 1]) * Double(share)
        }
    }
}

/// Decision 407: the viaducts laid, waiting to be drawn.
struct Map3DViaducts: Sendable {
    struct Piece: Sendable {
        let line: [Map3DPoint]
        let kind: TrackSectionKind
        let viaduct: Map3DViaduct
        /// Decision 1035: the player's own track (not a real line's
        /// scenery), whose viaducts may have shops under them.
        var owned = true
        /// Decision 2392: true when ``Map3DTrackKind/addDetails`` or
        /// ``Map3DTrackKind/addEmbeddedSurface`` already draws the track's own
        /// concrete slab or paving at `slabTop` (−0.20 m), so the legacy dark
        /// ballast strip in ``addStandardViaducts()`` must not be emitted
        /// coplanar with it.
        var hasTrackSlab = false
    }

    struct Pier: Sendable {
        /// On the track's middle, at the girder's bottom.
        let top: Map3DPoint
        let foot: Float
        let forward: Map3DPoint
        let kind: TrackSectionKind
        let viaduct: Map3DViaduct
        /// Decision 1035: the piece it stands under, and whether it is the
        /// player's own.
        var piece = 0
        var owned = true
        /// Decision 2392: the local height-adjusted span (metres) used when
        /// laying this pier, so cross-section merging and road-clearance
        /// sliding match the true spacing on tall valley viaducts.
        var span: Float

        init(top: Map3DPoint, foot: Float, forward: Map3DPoint, kind: TrackSectionKind, viaduct: Map3DViaduct,
             piece: Int = 0, owned: Bool = true, span: Float? = nil) {
            self.top = top
            self.foot = foot
            self.forward = forward
            self.kind = kind
            self.viaduct = viaduct
            self.piece = piece
            self.owned = owned
            self.span = span ?? viaduct.look(over: kind).span
        }
    }

    var pieces: [Piece] = []
    var piers: [Pier] = []
    /// Where the last piece ended and what share of a span remains until its
    /// next pier.
    var last: (end: Map3DPoint, phaseToNext: Float, kind: TrackSectionKind, viaduct: Map3DViaduct)?
    /// Decision 1035: whether the pieces laid now are the player's own
    /// track; false while the real lines' scenery is laid.
    var owned = true

    var isEmpty: Bool { pieces.isEmpty && piers.isEmpty }

    /// Lays `line` (its rails' middle) on its viaduct, and a pier every
    /// effective span along it where the girder stands over the ground
    /// (`grounds`) by half a metre; the first half a span on, or continuing
    /// seamlessly from the previous piece. Decision 2392: tall viaducts
    /// (> 15 m rails above ground) widen their span smoothly via
    /// ``Map3DViaduct/effectiveSpan(base:railHeight:isTruss:)`` while keeping
    /// standard urban viaducts bit-for-bit at `look.span`.
    ///
    /// `along`: how far along its whole track the line starts, metres.
    /// Decision 2466: `spans`, how many spans the whole track has had by each
    /// of its points, where the track is tall somewhere
    /// (``Map3DPierCount``); a line `along` a track that is nowhere tall
    /// has them `look.span` long all the way.
    mutating func add(_ line: [Map3DPoint], grounds: [Float], kind: TrackSectionKind, viaduct: Map3DViaduct,
                      from along: Float? = nil, spans: [Double]? = nil, hasTrackSlab: Bool = false, terrainGrounds: [Float]? = nil) {
        guard line.count > 1 else { return }
        let look = viaduct.look(over: kind)
        let isTruss = kind == .bridge && viaduct == .railway
        let terrain = (terrainGrounds?.count == line.count) ? terrainGrounds! : grounds
        pieces.append(Piece(line: line, kind: kind, viaduct: viaduct, owned: owned, hasTrackSlab: hasTrackSlab))
        if let spans, spans.count == line.count, !isTruss {
            addPiers(line, spans: spans, grounds: grounds, kind: kind, viaduct: viaduct)
            return
        }
        var phaseToNext: Float = 0.5
        if let along {
            let behind = (along - look.span / 2).truncatingRemainder(dividingBy: look.span)
            let firstMetres = behind >= 0 ? look.span - behind : -behind
            phaseToNext = firstMetres / look.span
        } else if let last, last.kind == kind, last.viaduct == viaduct, (last.end - line[0]).length < 0.01 {
            phaseToNext = last.phaseToNext
        }
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index], step = (b - a).length
            guard step > 0 else { continue }
            let midRailHeight = ((a.y - terrain[index - 1]) + (b.y - terrain[index])) * 0.5
            let span = along == nil ? Map3DViaduct.effectiveSpan(base: look.span, railHeight: midRailHeight, isTruss: isTruss) : look.span
            var remaining = step
            var startShare: Float = 0
            while phaseToNext * span <= remaining + 1e-4 {
                let advance = phaseToNext * span
                let share = min(max(startShare + advance / step, 0), 1)
                let top = a + (b - a) * share + Map3DPoint(0, -Map3DScene.Builder.bedDrop - look.girderDepth, 0)
                let foot = grounds[index - 1] + (grounds[index] - grounds[index - 1]) * share
                if top.y - foot > 0.5 {
                    piers.append(Pier(top: top, foot: foot, forward: b - a, kind: kind, viaduct: viaduct,
                                      piece: pieces.count - 1, owned: owned, span: span))
                }
                remaining = max(0, remaining - advance)
                startShare = share
                phaseToNext = 1
            }
            phaseToNext = max(0, phaseToNext - remaining / span)
        }
        last = (line[line.count - 1], phaseToNext, kind, viaduct)
    }

    /// Decision 2466: the last piece's piers, in the middle of each span the
    /// whole track counts (`spans`, at each of its points). One on the point
    /// two pieces share is the first's.
    private mutating func addPiers(_ line: [Map3DPoint], spans: [Double], grounds: [Float], kind: TrackSectionKind, viaduct: Map3DViaduct) {
        let drop = Map3DPoint(0, -Map3DScene.Builder.bedDrop - viaduct.look(over: kind).girderDepth, 0)
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index], from = spans[index - 1], counted = spans[index] - from
            guard counted > 0 else { continue }
            var next = (from + 0.5).rounded(.down) + 0.5
            while next <= spans[index] {
                let share = Float((next - from) / counted)
                let top = a + (b - a) * share + drop
                let foot = grounds[index - 1] + (grounds[index] - grounds[index - 1]) * share
                if top.y - foot > 0.5 {
                    piers.append(Pier(top: top, foot: foot, forward: b - a, kind: kind, viaduct: viaduct,
                                      piece: pieces.count - 1, owned: owned, span: (b - a).length / Float(counted)))
                }
                next += 1
            }
        }
        last = (line[line.count - 1], Float((spans[line.count - 1] + 0.5).rounded(.down) + 0.5 - spans[line.count - 1]), kind, viaduct)
    }

    /// The segments of every piece by the 12 m square of their middles
    /// (the site's `CELL`): the piece and the segment's index.
    func segmentCells() -> [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]] {
        var cells: [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]] = [:]
        for (number, piece) in pieces.enumerated() {
            for index in 1..<piece.line.count {
                let middle = (piece.line[index - 1] + piece.line[index]) * 0.5
                cells[Self.cell(middle), default: []].append((number, index))
            }
        }
        return cells
    }

    static func cell(_ p: Map3DPoint) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((p.x / 12).rounded(.down)), row: Int((p.z / 12).rounded(.down)))
    }

    /// Decision 1247: extends each piece's line past its endpoints into
    /// connecting continuous pieces of the same viaduct, section kind, and
    /// ownership so road-clearance sliding can cross render-batch chunk splits
    /// and smooth junctions up to a slide's reach.
    static func extendedLines(for pieces: [Piece]) -> [[Map3DPoint]] {
        guard !pieces.isEmpty else { return [] }
        struct End { let piece: Int; let atStart: Bool; let point: Map3DPoint; let into: Map3DPoint }
        func direction(from a: Map3DPoint, to b: Map3DPoint) -> Map3DPoint? {
            Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized
        }
        func endDirection(of line: [Map3DPoint], fromStart: Bool) -> Map3DPoint? {
            let indices = fromStart ? Array(line.indices.dropFirst()) : Array(line.indices.dropLast().reversed())
            let origin = fromStart ? line[0] : line[line.count - 1]
            for index in indices {
                if let dir = direction(from: origin, to: line[index]) { return dir }
            }
            return nil
        }
        var endpoints: [Map3DScene.ChunkKey: [End]] = [:]
        func bucket(_ p: Map3DPoint) -> Map3DScene.ChunkKey {
            Map3DScene.ChunkKey(column: Int((p.x * 2).rounded(.down)), row: Int((p.z * 2).rounded(.down)))
        }
        for (index, piece) in pieces.enumerated() where piece.line.count >= 2 {
            if let dir = endDirection(of: piece.line, fromStart: true) {
                let p = piece.line[0]
                endpoints[bucket(p), default: []].append(End(piece: index, atStart: true, point: p, into: dir))
            }
            if let dir = endDirection(of: piece.line, fromStart: false) {
                let p = piece.line[piece.line.count - 1]
                endpoints[bucket(p), default: []].append(End(piece: index, atStart: false, point: p, into: dir))
            }
        }
        func walk(from startPiece: Int, origin: Map3DPoint, outDir: Map3DPoint, reach: Float) -> [Map3DPoint] {
            let base = pieces[startPiece]
            var visited: Set<Int> = [startPiece]
            var cursor = origin, dir = outDir, added: Float = 0, extra: [Map3DPoint] = []
            while added < reach {
                let home = bucket(cursor)
                var best: (end: End, dot: Float)?
                for dc in -1...1 {
                    for dr in -1...1 {
                        for candidate in endpoints[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? []
                        where !visited.contains(candidate.piece) {
                            let other = pieces[candidate.piece]
                            guard other.viaduct == base.viaduct, other.kind == base.kind, other.owned == base.owned,
                                  (candidate.point - cursor).length < 0.1 else { continue }
                            let dot = dir.x * candidate.into.x + dir.z * candidate.into.z
                            guard dot >= 0.9, dot > (best?.dot ?? -1) else { continue }
                            best = (candidate, dot)
                        }
                    }
                }
                guard let chosen = best?.end else { break }
                visited.insert(chosen.piece)
                let nextLine = pieces[chosen.piece].line
                let seq = chosen.atStart ? Array(nextLine.dropFirst()) : Array(nextLine.dropLast().reversed())
                for pt in seq {
                    let step = direction(from: cursor, to: pt) != nil ? hypot(pt.x - cursor.x, pt.z - cursor.z) : 0
                    extra.append(pt)
                    added += step
                    if let nextDir = direction(from: cursor, to: pt) { dir = nextDir }
                    cursor = pt
                    if added >= reach { break }
                }
            }
            return extra
        }
        return pieces.enumerated().map { index, piece in
            guard piece.line.count >= 2 else { return piece.line }
            let reach = Map3DViaduct.maximumSpan(for: piece.viaduct, over: piece.kind) * Map3DPierRoads.slide + 4
            let prefix: [Map3DPoint] = if let startOut = endDirection(of: piece.line, fromStart: true) {
                walk(from: index, origin: piece.line[0], outDir: Map3DPoint(-startOut.x, 0, -startOut.z), reach: reach).reversed()
            } else { [] }
            let suffix: [Map3DPoint] = if let endOut = endDirection(of: piece.line, fromStart: false) {
                walk(from: index, origin: piece.line[piece.line.count - 1], outDir: Map3DPoint(-endOut.x, 0, -endOut.z), reach: reach)
            } else { [] }
            return prefix + piece.line + suffix
        }
    }

    /// How much lower each overlapping viaduct layer sits (metres) so two
    /// viaduct decks meeting at a turnout or running side by side do not
    /// share the exact same top plane and Z-fight. Kept under 0.05 m for up
    /// to three overlapping layers so deck-height checks still see one deck
    /// while GPU depth precision cleanly separates them.
    static let deckLayerStep: Float = 0.015
    /// Corresponding vertical step (metres) for the slab-track concrete bed
    /// where two tracks converge within the bed's 2.6 m width at a turnout.
    static let bedLayerStep: Float = 0.008

    /// Assigns each piece in ``pieces`` a non-negative layer index so any
    /// two pieces whose decks overlap horizontally at nearly the same
    /// elevation (turnout branches, parallel double tracks, level crossings)
    /// get distinct layers, while consecutive pieces of one continuous track
    /// inherit the same layer to avoid steps.
    func deckLayers(cells: [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]]) -> [Int] {
        guard pieces.count > 1 else { return Array(repeating: 0, count: pieces.count) }
        var conflicts: [Set<Int>] = Array(repeating: [], count: pieces.count)
        let widths = pieces.map { $0.viaduct.look(over: $0.kind).deckWidth }
        for (i, piece) in pieces.enumerated() {
            let line = piece.line
            guard line.count > 1 else { continue }
            for seg in 1..<line.count {
                let a = line[seg - 1], b = line[seg]
                let abx = b.x - a.x, abz = b.z - a.z
                let abLenSq = abx * abx + abz * abz
                guard abLenSq > 1e-4 else { continue }
                let mid = (a + b) * 0.5
                let home = Self.cell(mid)
                for dc in -1...1 {
                    for dr in -1...1 {
                        for (j, oSeg) in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? []
                        where j != i && !conflicts[i].contains(j) {
                            let oa = pieces[j].line[oSeg - 1], ob = pieces[j].line[oSeg]
                            let omid = (oa + ob) * 0.5
                            guard abs(omid.y - mid.y) < 0.5 else { continue }
                            let t = ((omid.x - a.x) * abx + (omid.z - a.z) * abz) / abLenSq
                            // Strictly inside (0, 1): excludes end-to-end continuations
                            // whose midpoint projects beyond the shared endpoint.
                            guard t > 0.01 && t < 0.99 else { continue }
                            let px = a.x + abx * t, pz = a.z + abz * t
                            let py = a.y + (b.y - a.y) * t
                            guard abs(omid.y - py) < 0.5 else { continue }
                            let dist = hypotf(omid.x - px, omid.z - pz)
                            if dist < (widths[i] + widths[j]) * 0.5 {
                                conflicts[i].insert(j)
                                conflicts[j].insert(i)
                            }
                        }
                    }
                }
            }
        }
        var layers = Array(repeating: -1, count: pieces.count)
        for i in pieces.indices {
            let forbidden = Set(conflicts[i].compactMap { layers[$0] >= 0 ? layers[$0] : nil })
            var preferred: Int?
            if let start = pieces[i].line.first {
                let home = Self.cell(start)
                findPredecessor: for dc in -1...1 {
                    for dr in -1...1 {
                        for (j, _) in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? []
                        where j < i && layers[j] >= 0 && !conflicts[i].contains(j)
                            && pieces[j].viaduct == pieces[i].viaduct && pieces[j].kind == pieces[i].kind {
                            if let end = pieces[j].line.last, (end - start).length < 0.05, !forbidden.contains(layers[j]) {
                                preferred = layers[j]
                                break findPredecessor
                            }
                        }
                    }
                }
            }
            if let preferred {
                layers[i] = preferred
            } else {
                var layer = 0
                while forbidden.contains(layer) { layer += 1 }
                layers[i] = layer
            }
        }
        return layers
    }

    /// How far across (along `across`) the nearest track running the same
    /// way within ``Map3DViaduct/neighbourReach`` lies of `middle` on the
    /// side `side` (+1 or −1): the site's `neighbor`. `nil` for none.
    static func neighbour(of middle: Map3DPoint, along forward: Map3DPoint, across: Map3DPoint, side: Float, skipping piece: Int,
                          in pieces: [Piece], cells: [Map3DScene.ChunkKey: [(piece: Int, segment: Int)]]) -> Float? {
        let home = cell(middle)
        var nearest: Float?
        for dc in -1...1 {
            for dr in -1...1 {
                for (other, segment) in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where other != piece {
                    let a = pieces[other].line[segment - 1], b = pieces[other].line[segment]
                    let offset = (a + b) * 0.5 - middle
                    let lateral = (offset.x * across.x + offset.z * across.z) * side
                    let ahead = offset.x * forward.x + offset.z * forward.z
                    guard lateral <= Map3DViaduct.neighbourReach, abs(ahead) <= 10,
                          let way = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized,
                          abs(way.x * forward.x + way.z * forward.z) >= 0.9 else { continue }
                    if lateral < 2 {
                        // Diverging/converging turnout branch: match down to
                        // 0.25 m laterally when longitudinally alongside at
                        // the same level (excludes end-to-end continuations).
                        guard lateral >= 0.25, abs(offset.y) < 0.5 else { continue }
                        let abx = b.x - a.x, abz = b.z - a.z, abLenSq = abx * abx + abz * abz
                        guard abLenSq > 1e-4 else { continue }
                        let t = ((middle.x - a.x) * abx + (middle.z - a.z) * abz) / abLenSq
                        guard t > 0.01 && t < 0.99 else { continue }
                    }
                    nearest = min(nearest ?? lateral, lateral)
                }
            }
        }
        return nearest
    }

    /// Decision 1417: the most tracks one pier stands under: as many as a
    /// four-track group has (decision 1346).
    static let sharedPierTracks = 4
    /// Decision 1417: the furthest apart the outermost two tracks over
    /// one pier lie, metres: four tracks 5 m apart (decision 1334's
    /// through section), which takes the High Speed Rail's four at 4.5 m
    /// too. Wider, the tracks stand on more piers, as evenly as may be.
    static let sharedPierSpread: Float = 15
    /// Decision 1417: the most tracks looked for across one cross-section
    /// (a station's throat): the rest are looked for from the next pier.
    static let sharedPierChain = 8
    /// Decision 1447: the most a track's girders may lie above or below
    /// the first track's, metres, where its grade carries that one along
    /// to it, to stand on one pier: a pier's cap is at the lowest girder
    /// (``place(under:across:)``), so two levels apart (a flyover's ramp
    /// beside the line it climbs over) stand on piers of their own.
    static let sharedPierRise: Float = 0.5

    /// Decision 1417: `requests`' pier `seed` and those not yet stood
    /// (`used`) of the tracks beside it, one a track, across the line
    /// from one side to the other: each of the same kind of viaduct over
    /// the same kind of ground, running the same way (either direction),
    /// within half a span along of every other, 1.5 m to
    /// ``Map3DViaduct/neighbourReach`` across from another of them and
    /// 1.5 m or more from them all (nearer is the same track, or a
    /// turnout's branch leaving it), its girders level with `seed`'s
    /// (``sharedPierRise``, decision 1447). `lateral` is how far across from
    /// `seed`, metres, to its right. `cells` are the requests by
    /// ``cell(_:)``.
    ///
    /// The nearest along joins first, as a pier found its pair (decision
    /// 407), so beside one track only the answer is that pair.
    static func crossSection(of seed: Int, in requests: [Pier], cells: [Map3DScene.ChunkKey: [Int]],
                             used: [Bool]) -> [(index: Int, lateral: Float)] {
        typealias Member = (index: Int, lateral: Float, ahead: Float)
        let request = requests[seed]
        guard let forward = Map3DPoint(request.forward.x, 0, request.forward.z).normalized else { return [(seed, 0)] }
        let across = Map3DPoint(-forward.z, 0, forward.x)
        // Decision 2392: cell(_:) uses 12 m buckets, so searching only -1...1
        // guaranteed only 12 m and missed curved double-track pairs staggered
        // by 12–17.5 m (creating 2× dense alternating piers). Expand the cell
        // search radius to always cover full half-span + neighbourReach.
        let maxReach = max(request.span, Map3DViaduct.maximumSpan(for: request.viaduct, over: request.kind)) / 2
        let cellRadius = max(2, Int((hypot(maxReach, Map3DViaduct.neighbourReach) / 12).rounded(.up)))
        // Decision 1447: the first track's grade, metres up a metre along.
        let grade = request.forward.y / Map3DPoint(request.forward.x, 0, request.forward.z).length
        var members: [Member] = [(seed, 0, 0)]
        // Those that may join, in the order found, and whether each has.
        var pool: [Member] = []
        var joined: [Bool] = []
        var seen: Set<Int> = [seed]
        func look(round index: Int) {
            let home = cell(requests[index].top)
            for dc in -cellRadius...cellRadius {
                for dr in -cellRadius...cellRadius {
                    for other in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? []
                    where !used[other] && !seen.contains(other) {
                        let candidate = requests[other]
                        guard candidate.viaduct == request.viaduct, candidate.kind == request.kind,
                              let way = Map3DPoint(candidate.forward.x, 0, candidate.forward.z).normalized,
                              abs(way.x * forward.x + way.z * forward.z) >= 0.9 else { continue }
                        let offset = candidate.top - request.top
                        let ahead = offset.x * forward.x + offset.z * forward.z
                        let reach = max(request.span, candidate.span) / 2
                        guard abs(ahead) <= reach,
                              abs(offset.y - ahead * grade) < sharedPierRise else { continue }
                        seen.insert(other)
                        pool.append((other, offset.x * across.x + offset.z * across.z, ahead))
                        joined.append(false)
                    }
                }
            }
        }
        look(round: seed)
        while members.count < sharedPierChain {
            var best: Int?
            for (number, candidate) in pool.enumerated() where !joined[number] {
                var beside = false, fits = true
                for member in members {
                    let gap = abs(candidate.lateral - member.lateral)
                    let memberReach = max(requests[member.index].span, requests[candidate.index].span) / 2
                    guard gap >= 1.5, abs(candidate.ahead - member.ahead) <= memberReach else {
                        fits = false
                        break
                    }
                    if gap <= Map3DViaduct.neighbourReach { beside = true }
                }
                guard fits, beside else { continue }
                if let current = best {
                    let candidateAhead = abs(candidate.ahead), bestAhead = abs(pool[current].ahead)
                    guard candidateAhead < bestAhead || (candidateAhead == bestAhead && candidate.index < pool[current].index) else { continue }
                }
                best = number
            }
            guard let best else { break }
            joined[best] = true
            members.append(pool[best])
            look(round: pool[best].index)
        }
        return members.sorted { $0.lateral < $1.lateral }.map { ($0.index, $0.lateral) }
    }

    /// Decision 1417: the tracks of one cross-section, `laterals` across
    /// the line in order (metres), as the piers they stand on: runs of
    /// tracks next to each other, each of at most ``sharedPierTracks``
    /// whose outermost two lie at most ``sharedPierSpread`` apart; as few
    /// piers as will do, their tracks shared out as evenly as may be (four
    /// too far apart are two pairs, five a three and a pair).
    static func sharedPierGroups(_ laterals: [Float]) -> [Range<Int>] {
        let count = laterals.count
        guard count > 0 else { return [] }
        var groups = (count + sharedPierTracks - 1) / sharedPierTracks
        while groups < count {
            var ranges: [Range<Int>] = []
            var start = 0
            for group in 0..<groups {
                let size = count / groups + (group < count % groups ? 1 : 0)
                ranges.append(start..<start + size)
                start += size
            }
            if ranges.allSatisfy({ laterals[$0.upperBound - 1] - laterals[$0.lowerBound] <= sharedPierSpread }) { return ranges }
            groups += 1
        }
        return (0..<count).map { $0..<$0 + 1 }
    }

    /// Decision 1417: `requests` as the piers they stand on, each the
    /// requests it stands for (the first the one it is asked of), in the
    /// order their first comes: every cross-section
    /// (``crossSection(of:in:cells:used:)``) as one pier, or shared out
    /// (``sharedPierGroups(_:)``). A track alone and a pair as decision
    /// 407 found them.
    static func sharedPiers(of requests: [Pier]) -> [[Int]] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, request) in requests.enumerated() { cells[cell(request.top), default: []].append(index) }
        var used = [Bool](repeating: false, count: requests.count)
        var standing: [[Int]] = []
        for index in requests.indices where !used[index] {
            let section = crossSection(of: index, in: requests, cells: cells, used: used)
            for member in section { used[member.index] = true }
            for tracks in sharedPierGroups(section.map(\.lateral)) { standing.append(section[tracks].map(\.index).sorted()) }
        }
        return standing
    }

    /// Where one pier stands under `members` (decision 407: one, or a
    /// pair; decision 1417: three or four): under the middle of the two
    /// furthest apart across the line (level unit `across`), at the
    /// lowest girder's bottom, `spread` those two apart.
    static func place(under members: [Pier], across: Map3DPoint) -> (top: Map3DPoint, foot: Float, spread: Float) {
        var low = 0, high = 0
        var laterals: [Float] = []
        for (number, member) in members.enumerated() {
            let offset = member.top - members[0].top
            laterals.append(offset.x * across.x + offset.z * across.z)
            if laterals[number] < laterals[low] { low = number }
            if laterals[number] > laterals[high] { high = number }
        }
        let a = members[low], b = members[high]
        return (Map3DPoint((a.top.x + b.top.x) / 2, members.map(\.top.y).min() ?? a.top.y, (a.top.z + b.top.z) / 2), (a.foot + b.foot) / 2,
                laterals[high] - laterals[low])
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the viaducts, kept while the scene is built
    /// (``LayerStates/elevated``).
    struct ElevatedState {
        /// The feet of the viaducts' piers stood: a street passes under a
        /// viaduct only where no pier stands in it.
        var piers: [Map3DPoint] = []
        /// Decision 2407: the top of each of `piers` (its deck's
        /// underside), in the same order, recorded for the tests: a pier
        /// between two lines' tracks belongs to one of them.
        var pierTops: [Float] = []
        /// Decision 1439: road supports recorded for D13 only. Streets
        /// and D3 use the railway piers above.
        var roadBridgePiers: [Map3DPoint] = []
        /// Decision 2336: the four corners of each expansion joint laid on
        /// a raised road, recorded for the tests.
        var roadJoints: [[Map3DPoint]] = []
        var rampWallFeet: [Map3DPoint] = []
        /// Decision 407: the viaducts laid and their piers, drawn together
        /// (``addViaducts()``) so the tracks of a pair share a pier and a
        /// truss; where the last viaduct laid ended, so the next piece of
        /// it keeps its piers' spacing.
        var viaducts = Map3DViaducts()
        /// Decision 407: the player's track a high-speed line runs on.
        var highSpeedEdges: Set<TrackEdgeID>?
        /// Decision 1035: the spans between two piers of the player's own
        /// viaducts, waiting for shops (``addViaductShops()``).
        var shopSpans: [ViaductSpan] = []
        /// Decision 1052: the feet of the two legs of each portal stood
        /// over a road (they are among ``piers`` too).
        var portals: [(left: Map3DPoint, right: Map3DPoint)] = []
        /// Decision 1400: the chunks a raised deck crosses (a viaduct, a
        /// track's bridge, a quad-track deck, a road bridge clear of the
        /// ground), ``Map3DScene/Chunk/raisedDeck``.
        var deckChunks: Set<ChunkKey> = []
        /// Decision 1937: the noise barriers laid along the viaducts.
        var barriers: [Map3DViaductBarrier.Run] = []
    }

    /// Decision 1400: marks every chunk `line` (a raised deck's middle)
    /// passes over, stepping a quarter of a chunk at a time so a long
    /// straight piece with two points marks the chunks between its ends.
    mutating func markRaisedDeck(along line: [Map3DPoint]) {
        guard let first = line.first else { return }
        state.elevated.deckChunks.insert(key(of: first))
        let step = Map3DScene.chunkSize / 4
        for (a, b) in zip(line, line.dropFirst()) {
            let steps = max(1, Int(((b - a).length / step).rounded(.up)))
            for index in 1...steps {
                state.elevated.deckChunks.insert(key(of: a + (b - a) * (Float(index) / Float(steps))))
            }
        }
    }

    /// Decision 407: the player's track high-speed lines run on.
    ///
    /// HSR-TURNOUT-ZFIGHT (0.6.0 build 151): every stopping pattern's
    /// way, not the line's first alone; a track no line runs on whose two
    /// ends are on it (a crossover); and from it the track no line runs
    /// on (a loop, a station's end, a depot's sidings) up to where another
    /// line's track begins. Left out, such a track was laid on a
    /// railway's ballasted deck level with the high-speed deck beside it,
    /// and the two fought on the iPhone.
    mutating func highSpeedTrack() -> Set<TrackEdgeID> {
        if let highSpeedEdges = state.elevated.highSpeedEdges { return highSpeedEdges }
        let edges = shared.highSpeedTrack(in: world)
        state.elevated.highSpeedEdges = edges
        return edges
    }

    static func highSpeedTrack(in world: GameWorld) -> Set<TrackEdgeID> {
        func runs(_ line: ServiceLine) -> Set<TrackEdgeID> {
            var edges = Set<TrackEdgeID>()
            for pattern in [nil] + line.patterns.indices.map(Optional.some) {
                guard let journey = world.lineJourney(line.id, pattern: pattern) else { continue }
                for (traversal, _, _) in LineMap.pieces(of: journey, in: world.network) { edges.insert(traversal.edge) }
            }
            return edges
        }
        var edges = Set<TrackEdgeID>()
        for line in world.lines where line.isHighSpeed { edges.formUnion(runs(line)) }
        guard !edges.isEmpty else { return edges }
        // The other lines' track, and the nodes on it, which the high-speed
        // track's spreads no further than.
        var others = Set<TrackEdgeID>()
        for line in world.lines where !line.isHighSpeed { others.formUnion(runs(line)) }
        others.subtract(edges)
        var at: [TrackNodeID: [TrackEdge]] = [:]
        var held = Set<TrackNodeID>(), reached = Set<TrackNodeID>()
        for edge in world.network.edges {
            at[edge.from, default: []].append(edge)
            at[edge.to, default: []].append(edge)
            if others.contains(edge.id) { held.formUnion([edge.from, edge.to]) }
            if edges.contains(edge.id) { reached.formUnion([edge.from, edge.to]) }
        }
        // A track no line runs on whose two ends are on it (a crossover).
        for edge in world.network.edges where !others.contains(edge.id) && reached.contains(edge.from) && reached.contains(edge.to) {
            edges.insert(edge.id)
        }
        // And from it along the track no line runs on (a loop, a station's
        // end, a siding), up to where another line's track begins.
        var open = Array(reached.subtracting(held))
        while let node = open.popLast() {
            for edge in at[node] ?? [] where !others.contains(edge.id) {
                edges.insert(edge.id)
                let next = edge.from == node ? edge.to : edge.from
                guard !held.contains(next), reached.insert(next).inserted else { continue }
                open.append(next)
            }
        }
        return edges
    }

    /// Decision 407: the viaducts laid since the last call, each on its
    /// girder; their piers, one under each pair; their parapets and a
    /// truss's sides where no track runs beside them.
    mutating func addViaducts() {
        if !state.elevated.viaducts.isEmpty { addStandardViaducts() }
        if !state.quadTrack.pending.isEmpty { addQuadViaducts() }
    }

    private mutating func addStandardViaducts() {
        let laid = state.elevated.viaducts
        state.elevated.viaducts = Map3DViaducts()
        state.elevated.viaducts.owned = laid.owned
        let cells = laid.segmentCells()
        let deckLayers = laid.deckLayers(cells: cells)
        let openings = state.platforms.openings
        let surroundings = barrierSurroundings()
        for (number, piece) in laid.pieces.enumerated() {
            let line = piece.line, look = piece.viaduct.look(over: piece.kind)
            let across = Map3DMesh.acrossDirections(line)
            let layer = deckLayers[number]
            let deckDrop = Float(layer) * Map3DViaducts.deckLayerStep
            let bedDrop = Float(layer) * Map3DViaducts.bedLayerStep
            // Which side of each segment has a track beside it, and how far.
            var beside: [[Float?]] = [[], []]
            for index in 1..<line.count {
                let middle = (line[index - 1] + line[index]) * 0.5
                let forward = Map3DPoint(line[index].x - line[index - 1].x, 0, line[index].z - line[index - 1].z).normalized ?? Map3DPoint(1, 0, 0)
                let side = (across[index - 1] + across[index]).normalized ?? across[index]
                for (slot, sign) in [Float(-1), 1].enumerated() {
                    beside[slot].append(Map3DViaducts.neighbour(of: middle, along: forward, across: side, side: sign, skipping: number,
                                                                in: laid.pieces, cells: cells))
                }
            }
            let truss = piece.kind == .bridge && piece.viaduct == .railway
            let concrete = piece.kind == .bridge && !truss ? Map3DPalette.bridge : Map3DPalette.concrete
            mesh(at: line[line.count / 2]) { mesh in
                // The slab (ballasted or bare) and the girder.
                mesh.addRibbon(along: line, width: look.deckWidth, lift: -Self.bedDrop - deckDrop, depth: look.slabDepth,
                               top: look.ballasted ? Map3DPalette.ballast : concrete, side: concrete,
                               topPaint: look.ballasted ? Self.ballast : Self.concrete, sidePaint: Self.concrete)
                mesh.addRibbon(along: line, width: look.girderWidth, lift: -Self.bedDrop - deckDrop - look.slabDepth, depth: look.girderDepth - look.slabDepth,
                               top: concrete, side: concrete, sidePaint: Self.concrete)
                if truss { Self.addTrussChords(&mesh, line: line, across: across, beside: beside) }
                // Decision 600: a railway's or the High Speed Rail's pair one
                // deck (a metro's twin girders stay apart): where the track
                // beside lies farther than the deck is wide, each fills its
                // half of the slot between.
                if !truss, piece.viaduct != .metro {
                    for (slot, sign) in [Float(-1), 1].enumerated() {
                        // Each segment's half of the slot.
                        let gaps = beside[slot].map { $0.map { ($0 - look.deckWidth) / 2 } ?? 0 }
                        var start = 0
                        while start < gaps.count {
                            guard gaps[start] > 0.05 else { start += 1; continue }
                            var end = start
                            while end + 1 < gaps.count, gaps[end + 1] > 0.05 { end += 1 }
                            defer { start = end + 1 }
                            let width = gaps[start...end].reduce(0, +) / Float(end - start + 1) + 0.1
                            mesh.addRibbon(along: Array(line[start...end + 1]), width: width,
                                           offset: sign * (look.deckWidth + width) / 2 - sign * 0.05, lift: -Self.bedDrop - deckDrop, depth: look.slabDepth,
                                           top: look.ballasted ? Map3DPalette.ballast : concrete, side: concrete,
                                           topPaint: look.ballasted ? Self.ballast : Self.concrete, sidePaint: Self.concrete)
                        }
                    }
                }
            }
            let saved = target
            // The slab track's concrete bed on the deck, near (decision 238).
            // Decision 2392: skip when Map3DTrackKind already draws the track's
            // own concrete slab / paving at slabTop (−0.20 m), eliminating
            // coplanar Z-fighting on Wenhu Line (.rubber) and MRT/HSR viaducts.
            if !look.ballasted, !piece.hasTrackSlab {
                target = .near
                // Decision 2349: as its rails lean; the real lines' are level.
                let leaning = piece.owned ? trackCover.cant.leaning(line, tolerance: Map3DTrackCantField.bedToleranceMm) : nil
                mesh(at: line[line.count / 2]) { mesh in
                    let start = mesh.vertices.count
                    mesh.addRibbon(along: leaning?.points ?? line, width: 2.6, lift: -0.2 - bedDrop, depth: 0.15 + deckDrop, top: Map3DPalette.ballast,
                                   side: Map3DPalette.ballast, beat: .slabs, lean: leaning?.lean.standing(.standing))
                    mesh.makeNightLit(from: start) // Decision 721: as the ballast is.
                }
            }
            // Decision 1937: each side's barriers, by their height; the
            // parapet as it was where that is `nil`.
            var sides: [[(line: [Map3DPoint], height: Float?)]] = [[], []]
            if !truss {
                for (slot, sign) in [Float(-1), 1].enumerated() {
                    let heights = barrierHeights(number, of: laid, side: sign, across: across, cells: cells, clearOf: surroundings)
                    for height in [nil] + Set(heights.compactMap { $0 }).sorted().map(Optional.some) {
                        // Decision 1905: none through a low platform.
                        sides[slot] += Self.runs(of: line, where: zip(beside[slot], heights).map { $0 == nil && $1 == height })
                            .flatMap { Map3DLightRailStation.cut($0, side: sign, at: openings) }.map { ($0, height) }
                    }
                }
            }
            var barriers: [Map3DViaductBarrier.Run] = []
            // The parapets, or a truss's members, close up.
            target = .wires
            mesh(at: line[line.count / 2]) { mesh in
                if truss {
                    Self.addTrussMembers(&mesh, line: line, across: across, beside: beside, span: look.span)
                } else {
                    for (slot, sign) in [Float(-1), 1].enumerated() {
                        let offset = sign * (look.deckWidth - Map3DViaduct.parapetWidth) / 2
                        for (run, height) in sides[slot] {
                            guard let height else {
                                mesh.addRibbon(along: run, width: Map3DViaduct.parapetWidth, offset: offset,
                                               lift: -Self.bedDrop - deckDrop + Map3DViaduct.parapetHeight, depth: Map3DViaduct.parapetHeight,
                                               top: concrete, side: concrete)
                                continue
                            }
                            let before = mesh.triangleCount
                            mesh.addViaductBarrier(along: run, offset: offset, height: height, deck: Self.bedDrop, drop: deckDrop, concrete: concrete)
                            barriers.append(.init(line: run, offset: offset, height: height, viaduct: piece.viaduct,
                                                  triangles: mesh.triangleCount - before - 6 * (run.count - 1)))
                        }
                    }
                }
            }
            target = saved
            state.elevated.barriers += barriers
        }
        addPiers(laid.piers, of: laid.pieces)
        addHighSpeedPlatformBarriers(along: laid) // Decision 2444.
    }

    /// `line`'s stretches whose segments `keep` (one for each), each of
    /// at least one segment.
    static func runs(of line: [Map3DPoint], where keep: [Bool]) -> [[Map3DPoint]] {
        var runs: [[Map3DPoint]] = []
        var current: [Map3DPoint] = []
        for index in 1..<line.count {
            if keep[index - 1] {
                if current.isEmpty { current.append(line[index - 1]) }
                current.append(line[index])
            } else if !current.isEmpty {
                runs.append(current)
                current = []
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    /// The truss's top chords, seen from afar: one each side with no
    /// track beside it, ``Map3DViaduct/trussHeight`` over the rails.
    static func addTrussChords(_ mesh: inout Map3DMesh, line: [Map3DPoint], across: [Map3DPoint], beside: [[Float?]]) {
        let member = Map3DViaduct.trussMember
        for (slot, sign) in [Float(-1), 1].enumerated() {
            for run in runs(of: line, where: beside[slot].map { $0 == nil }) {
                mesh.addRibbon(along: run, width: member, offset: sign * Map3DViaduct.trussOffset, lift: Map3DViaduct.trussHeight, depth: member,
                               top: Map3DPalette.bridge, side: Map3DPalette.bridge)
                mesh.addRibbon(along: run, width: member, offset: sign * Map3DViaduct.trussOffset, lift: -Self.bedDrop + member, depth: member,
                               top: Map3DPalette.bridge, side: Map3DPalette.bridge)
            }
        }
    }

    /// The truss's diagonals (a Warren truss, ``Map3DViaduct/trussPanels``
    /// panels a span) on each side with no track beside it, and the
    /// beams across its top at each panel point, out to the middle
    /// between the tracks where one runs beside it.
    static func addTrussMembers(_ mesh: inout Map3DMesh, line: [Map3DPoint], across: [Map3DPoint], beside: [[Float?]], span: Float) {
        // Each point along the line every half a panel: where, and on
        // which segment.
        var travelled: [Float] = [0]
        for index in 1..<line.count { travelled.append(travelled[index - 1] + Map3DPoint(line[index].x - line[index - 1].x, 0, line[index].z - line[index - 1].z).length) }
        let total = travelled[travelled.count - 1], half = span / Float(Map3DViaduct.trussPanels) / 2
        guard total > half else { return }
        func at(_ distance: Float) -> (point: Map3DPoint, across: Map3DPoint, segment: Int) {
            var index = 1
            while index < line.count - 1, travelled[index] < distance { index += 1 }
            let share = travelled[index] > travelled[index - 1] ? (distance - travelled[index - 1]) / (travelled[index] - travelled[index - 1]) : 0
            let side = (across[index - 1] * (1 - share) + across[index] * share).normalized ?? across[index]
            return (line[index - 1] + (line[index] - line[index - 1]) * share, side, index - 1)
        }
        let low = -Self.bedDrop + Map3DViaduct.trussMember / 2, high = Map3DViaduct.trussHeight - Map3DViaduct.trussMember / 2
        let steps = Int((total / half).rounded(.down))
        for step in 0..<steps {
            let a = at(Float(step) * half), b = at(Float(step + 1) * half)
            // Bottom at the even points, top at the odd: up then down.
            let (fromLift, toLift) = step % 2 == 0 ? (low, high) : (high, low)
            for (slot, sign) in [Float(-1), 1].enumerated() where beside[slot][a.segment] == nil {
                let offset = sign * Map3DViaduct.trussOffset
                mesh.addBeam(from: a.point + a.across * offset + Map3DPoint(0, fromLift, 0), to: b.point + b.across * offset + Map3DPoint(0, toLift, 0),
                             width: Map3DViaduct.trussMember, color: Map3DPalette.bridge)
            }
            // A beam across the top at each top panel point.
            if step % 2 == 0 {
                let reach = [Float(-1), 1].enumerated().map { slot, sign in
                    sign * (beside[slot][b.segment].map { $0 / 2 } ?? Map3DViaduct.trussOffset)
                }
                mesh.addBeam(from: b.point + b.across * reach[0] + Map3DPoint(0, high, 0), to: b.point + b.across * reach[1] + Map3DPoint(0, high, 0),
                             width: Map3DViaduct.trussMember * 0.8, color: Map3DPalette.bridge)
            }
        }
    }

    /// Decision 1068: removes viaduct piers inside any elevated station's
    /// exclusion zone and adds one boundary pier just outside each end on
    /// every passing viaduct piece (precedents: decisions 869, 1035).
    private mutating func adjustedForElevatedStations(_ requests: [Map3DViaducts.Pier],
                                                      of pieces: [Map3DViaducts.Piece]) -> [Map3DViaducts.Pier] {
        let exclusions = state.stations.elevatedPierExclusions
        guard !exclusions.isEmpty else { return requests }
        var kept = requests.filter { req in !exclusions.contains { $0.contains(req.top) } }
        for ex in exclusions {
            for (pieceIndex, piece) in pieces.enumerated() where piece.line.count > 1 {
                let passes = piece.line.contains { ex.contains($0) }
                    || zip(piece.line, piece.line.dropFirst()).contains { ex.contains(($0 + $1) * 0.5) }
                guard passes else { continue }
                let look = piece.viaduct.look(over: piece.kind)
                for sign: Float in [-1, 1] {
                    let target = sign * ex.endPierAlong
                    for i in 1..<piece.line.count {
                        let a = piece.line[i - 1], b = piece.line[i]
                        let da = (a.x - ex.origin.x) * ex.forward.x + (a.z - ex.origin.z) * ex.forward.z
                        let db = (b.x - ex.origin.x) * ex.forward.x + (b.z - ex.origin.z) * ex.forward.z
                        guard (da - target) * (db - target) <= 0, abs(db - da) > 1e-4 else { continue }
                        let t = (target - da) / (db - da)
                        let p = a + (b - a) * t
                        let across = abs((p.x - ex.origin.x) * ex.left.x + (p.z - ex.origin.z) * ex.left.z)
                        guard across <= ex.halfWidth + 2 else { continue }
                        let top = p + Map3DPoint(0, -Self.bedDrop - look.girderDepth, 0)
                        let foot = openGround(x: p.x, z: p.z)
                        guard top.y - foot > 0.5 else { break }
                        let nearExisting = kept.contains {
                            $0.piece == pieceIndex && hypot($0.top.x - top.x, $0.top.z - top.z) < 8
                        }
                        if !nearExisting {
                            let isTruss = piece.kind == .bridge && piece.viaduct == .railway
                            let terrainGround = drawnGround(x: p.x, z: p.z)
                            let span = Map3DViaduct.effectiveSpan(base: look.span, railHeight: p.y - terrainGround, isTruss: isTruss)
                            kept.append(Map3DViaducts.Pier(top: top, foot: foot, forward: b - a, kind: piece.kind,
                                                           viaduct: piece.viaduct, piece: pieceIndex, owned: piece.owned, span: span))
                        }
                        break
                    }
                }
            }
        }
        return kept
    }

    /// Decision 407: `requests`' piers, each with the one of the track
    /// beside it (the same kind, running the same way, within
    /// ``Map3DViaduct/neighbourReach`` across and half a span along) as
    /// one pier under their middle; each as its kind of viaduct stands.
    ///
    /// Decision 1052: none in a road's carriageway. A pier that would
    /// stand in one is moved along its line (`pieces`, the viaducts the
    /// requests stand under), else stood beside the road under a wider
    /// cap, else made a portal over the road (`Map3DPierRoads.swift`).
    ///
    /// Decision 1417: three or four tracks side by side one pier too
    /// (``Map3DViaducts/crossSection(of:in:cells:used:)``), under the
    /// middle of the outermost two and as wide as they lie apart: a
    /// railway's wall as it widens under a pair, the High Speed Rail's
    /// column and a metro's round one wider by what the tracks lie apart
    /// past a pair's furthest (``Map3DViaduct/Pier/widening(spread:tracks:)``).
    /// It keeps off the roads as one pier, by its wider foot, and the
    /// shops' spans (decision 1035) are those between such piers.
    mutating func addPiers(_ requests: [Map3DViaducts.Pier], of pieces: [Map3DViaducts.Piece] = []) {
        let requests = adjustedForElevatedStations(requests, of: pieces)
        // Decision 709: under their decks seen from above, so left out
        // from afar (the decks and the track on them never are).
        let outer = sizing
        if target == .base { sizing = Map3DFarDetail.bridgeStructure }
        defer { sizing = outer }
        // Decision 1035: each piece's piers as they stand, for the spans
        // between them.
        var stood: [Int: [Map3DViaducts.StoodPier]] = [:]
        defer { addShopSpans(stood) }
        let roads = pierRoads(near: requests)
        let lines = Map3DViaducts.extendedLines(for: pieces)
        // Decision 1417: each cross-section's piers together: a track
        // alone, a pair, or three or four side by side on one pier.
        for group in Map3DViaducts.sharedPiers(of: requests) {
            let request = requests[group[0]]
            let others = group.dropFirst().map { requests[$0] }
            let look = request.viaduct.look(over: request.kind)
            guard var forward = Map3DPoint(request.forward.x, 0, request.forward.z).normalized else { continue }
            var across = Map3DPoint(-forward.z, 0, forward.x)
            var (top, foot, spread) = Map3DViaducts.place(under: [request] + others, across: across)
            // Decision 1439: resolve cut floors at each pier's own coordinates
            // rather than keeping endpoint-interpolated openGround across chunks.
            let trackFoot = ([request] + others).map { openGround(x: $0.top.x, z: $0.top.z) }.min() ?? foot
            foot = min(openGround(x: top.x, z: top.z), trackFoot)
            // Decision 869: none under a deck a suspension bridge's cables carry.
            guard top.y - foot > 0.5, !hangsFromCables(x: top.x, z: top.z) else { continue }
            // Decision 1052: off the roads. Decision 2407: and off the track
            // under it.
            let initialColumnHeight = max(top.y - look.capDepth - drawnGround(x: top.x, z: top.z), 0.1)
            let size = look.pier.foot(spread: spread, tracks: group.count, columnHeight: initialColumnHeight)
            let localSpan = max(request.span, others.map(\.span).max() ?? request.span)
            var aside: Float = 0
            var portal: (left: Float, right: Float)?
            let onRoad = !roads.isEmpty && roads.depth(of: top, forward: forward, halfAlong: size.along, halfAcross: size.across) != nil
            // Decision 2407: whether a pier may stand there: off the roads
            // and, `offTrack`, off the track under its deck.
            func isClear(_ top: Map3DPoint, forward: Map3DPoint, across: Map3DPoint, aside: Float = 0, spread: Float,
                         size: (along: Float, across: Float), offTrack: Bool) -> Bool {
                guard roads.depth(of: top + across * aside, forward: forward, halfAlong: size.along, halfAcross: size.across) == nil else { return false }
                return !offTrack || !pierStandsOnTrack(top, forward: forward, across: across, aside: aside, foot: size,
                                                       cap: look.pier.cap(along: look.capAlong, spread: spread, tracks: group.count, foot: size),
                                                       capDepth: look.capDepth)
            }
            if onRoad || !isClear(top, forward: forward, across: across, spread: spread, size: size, offTrack: true) {
                let asked = top
                var gives = Map3DCrossings.Gives.neither
                // The request `distance` further along its own continuous line, on
                // the ground there.
                func moved(_ pier: Map3DViaducts.Pier, by distance: Float) -> Map3DViaducts.Pier? {
                    guard pier.piece < lines.count,
                          let found = Map3DViaducts.point(along: lines[pier.piece], from: pier.top, by: distance) else { return nil }
                    return Map3DViaducts.Pier(top: found.point + Map3DPoint(0, -Self.bedDrop - look.girderDepth, 0),
                                              foot: openGround(x: found.point.x, z: found.point.z),
                                              forward: found.forward, kind: pier.kind, viaduct: pier.viaduct, piece: pier.piece, owned: pier.owned,
                                              span: pier.span)
                }
                func slid(_ distance: Float, way: Float) -> (top: Map3DPoint, foot: Float, spread: Float, forward: Map3DPoint,
                                                             across: Map3DPoint, size: (along: Float, across: Float))? {
                    guard let first = moved(request, by: way * distance),
                          let along = Map3DPoint(first.forward.x, 0, first.forward.z).normalized else { return nil }
                    var all = [first]
                    for other in others {
                        // The others the same way along the first.
                        let same: Float = other.forward.x * request.forward.x + other.forward.z * request.forward.z >= 0 ? 1 : -1
                        guard let found = moved(other, by: way * distance * same) else { return nil }
                        all.append(found)
                    }
                    let side = Map3DPoint(-along.z, 0, along.x)
                    let place = Map3DViaducts.place(under: all, across: side)
                    // Decision 1447: down to the lowest ground under it, a
                    // cutting's floor under any of its tracks, as unmoved (1439).
                    let low = min(openGround(x: place.top.x, z: place.top.z), all.map(\.foot).min() ?? place.foot)
                    guard place.top.y - low > 0.5 else { return nil }
                    let slidColumnHeight = max(place.top.y - look.capDepth - drawnGround(x: place.top.x, z: place.top.z), 0.1)
                    return (place.top, low, place.spread, along, side, look.pier.foot(spread: place.spread, tracks: group.count, columnHeight: slidColumnHeight))
                }
                func clearAside(at center: Map3DPoint, forward: Map3DPoint, across: Map3DPoint, spread: Float,
                                size: (along: Float, across: Float), offTrack: Bool) -> Float? {
                    var out: Float = 0.5
                    while out <= Map3DViaduct.asideReach {
                        defer { out += 0.5 }
                        for sign in [Float(1), -1]
                            where isClear(center, forward: forward, across: across, aside: sign * out, spread: spread, size: size, offTrack: offTrack) {
                            return sign * out
                        }
                    }
                    return nil
                }
                // Decision 2407: off the roads and the track under it; where
                // no place is, off the roads alone, as before.
                for offTrack in onRoad ? [true, false] : [true] where gives == .neither {
                    var distance = Map3DPierRoads.slideStep
                    search: while distance <= localSpan * Map3DPierRoads.slide {
                        defer { distance += Map3DPierRoads.slideStep }
                        for way in [Float(1), -1] {
                            guard let candidate = slid(distance, way: way),
                                  isClear(candidate.top, forward: candidate.forward, across: candidate.across, spread: candidate.spread,
                                          size: candidate.size, offTrack: offTrack) else { continue }
                            (top, foot, spread) = (candidate.top, candidate.foot, candidate.spread)
                            (forward, across) = (candidate.forward, candidate.across)
                            gives = .rail
                            break search
                        }
                    }
                    if gives == .neither, let shift = clearAside(at: top, forward: forward, across: across, spread: spread, size: size, offTrack: offTrack) {
                        // Beside the road, under a cap that still reaches the girders.
                        aside = shift
                        gives = .rail
                    }
                    if gives == .neither, top.y - foot >= Map3DPierRoads.shortestLeg,
                       let legs = portalLegs(under: top, forward: forward, across: across, roads: roads, offTrack: offTrack) {
                        portal = legs
                        gives = .rail
                    }
                    if gives == .neither {
                        // Decision 1247: where a road intersection pins both slide
                        // and aside/portal at the requested station (for instance
                        // an E-W crossing road paired with a parallel N-S lane),
                        // slide clear of the crossing road and take aside/portal.
                        var d = Map3DPierRoads.slideStep
                        slidAside: while d <= localSpan * Map3DPierRoads.slide {
                            defer { d += Map3DPierRoads.slideStep }
                            for way in [Float(1), -1] {
                                guard let candidate = slid(d, way: way),
                                      let shift = clearAside(at: candidate.top, forward: candidate.forward, across: candidate.across, spread: candidate.spread,
                                                                   size: candidate.size, offTrack: offTrack) else { continue }
                                (top, foot, spread) = (candidate.top, candidate.foot, candidate.spread)
                                (forward, across) = (candidate.forward, candidate.across)
                                aside = shift
                                gives = .rail
                                break slidAside
                            }
                        }
                    }
                    if gives == .neither {
                        var d = Map3DPierRoads.slideStep
                        slidPortal: while d <= localSpan * Map3DPierRoads.slide {
                            defer { d += Map3DPierRoads.slideStep }
                            for way in [Float(1), -1] {
                                guard let candidate = slid(d, way: way),
                                      candidate.top.y - candidate.foot >= Map3DPierRoads.shortestLeg,
                                      let legs = portalLegs(under: candidate.top, forward: candidate.forward, across: candidate.across, roads: roads,
                                                            offTrack: offTrack) else { continue }
                                (top, foot, spread) = (candidate.top, candidate.foot, candidate.spread)
                                (forward, across) = (candidate.forward, candidate.across)
                                portal = legs
                                gives = .rail
                                break slidPortal
                            }
                        }
                    }
                }
                if onRoad {
                    state.crossings.register(Map3DCrossings.Crossing(kind: .pierOnRoad, point: Map3DBaseMap.Point(x: Double(asked.x), z: Double(asked.z)),
                                                                     rail: asked.y + look.girderDepth + Self.bedDrop, ground: foot, gives: gives, how: nil))
                }
            }
            let capFoot = top.y - look.capDepth
            if request.owned {
                stood[request.piece, default: []].append(Map3DViaducts.StoodPier(top: top, foot: foot, forward: forward, spread: spread,
                                                                                  kind: request.kind, viaduct: request.viaduct))
            }
            if let portal {
                // A leg each side of the road, and a beam across between
                // them at the girders' own height (the girders frame into
                // it), so the road under it keeps the girders' clearance.
                let leg = Map3DPierRoads.leg, beam = look.girderDepth - look.slabDepth + Map3DPierRoads.beamDrop
                let feet = [top + across * -portal.left, top + across * portal.right].map {
                    Map3DPoint($0.x, min(foot, openGround(x: $0.x, z: $0.z)), $0.z)
                }
                state.elevated.piers += feet
                state.elevated.pierTops += [top.y, top.y]
                state.elevated.portals.append((feet[0], feet[1]))
                var middle = (feet[0] + feet[1]) * 0.5
                var wide = portal.left + portal.right + leg * 2
                if Map3DViaduct.Pier.widening(spread: spread, tracks: group.count) > 0 {
                    // Decision 1417: under three or four tracks the beam
                    // reaches out past its legs to the outermost girders.
                    let reach = (spread + look.girderWidth) / 2
                    let low = min(-portal.left - leg, -reach), high = max(portal.right + leg, reach)
                    middle = top + across * ((low + high) / 2)
                    wide = high - low
                }
                mesh(at: Map3DPoint(top.x, foot, top.z)) { mesh in
                    for base in feet {
                        mesh.addBox(base: base, forward: forward, length: leg * 2, width: leg * 2, height: max(top.y - Map3DPierRoads.beamDrop - base.y, 0.1),
                                    top: Map3DPalette.concrete, side: Map3DPalette.concrete, frontPaint: Self.concrete, flankPaint: Self.concrete)
                    }
                    mesh.addBox(base: Map3DPoint(middle.x, top.y - Map3DPierRoads.beamDrop, middle.z), forward: forward, length: max(look.capAlong, leg * 2),
                                width: wide, height: beam, top: Map3DPalette.concrete, side: Map3DPalette.concrete,
                                frontPaint: Self.concrete, flankPaint: Self.concrete)
                }
                continue
            }
            // A shared midpoint or a sideways shift can put the column
            // in a cutting missed by both tracks' samples.
            let basePos = top + across * aside
            let baseFoot = min(foot, openGround(x: basePos.x, z: basePos.z))
            let base = Map3DPoint(basePos.x, baseFoot, basePos.z)
            let height = max(capFoot - baseFoot, 0.1)
            // The cap reaches from the pier to the girders it carries.
            let reach = abs(aside) * 2
            // Decision 1417: wider under three or four tracks (nothing
            // under a pair). Decision 2392: tall piers (> 12 m over natural
            // terrain, ignoring local road/rail cuttings) gently thicken to
            // preserve realistic seismic slenderness proportions.
            let wider = Map3DViaduct.Pier.widening(spread: spread, tracks: group.count)
            let terrainColumnHeight = max(capFoot - drawnGround(x: basePos.x, z: basePos.z), 0.1)
            let tallScale = Map3DViaduct.tallPierScale(columnHeight: terrainColumnHeight)
            state.elevated.piers.append(base)
            state.elevated.pierTops.append(top.y)
            mesh(at: base) { mesh in
                switch look.pier {
                case let .wall(along, wide, cap):
                    let scaledAlong = along * tallScale
                    mesh.addBox(base: base, forward: forward, length: scaledAlong, width: wide + spread, height: height,
                                top: Map3DPalette.concrete, side: Map3DPalette.concrete, frontPaint: Self.concrete, flankPaint: Self.concrete)
                    if cap > 0 || reach > 0 {
                        let depth = look.capDepth > 0 ? look.capDepth : Map3DPierRoads.beam
                        mesh.addBox(base: Map3DPoint(top.x, top.y - depth, top.z), forward: forward, length: max(look.capAlong, scaledAlong),
                                    width: max(cap, wide) + spread + reach, height: depth, top: Map3DPalette.concrete, side: Map3DPalette.concrete,
                                    frontPaint: Self.concrete, flankPaint: Self.concrete)
                    }
                case let .column(along, wide, head):
                    let colScale = 1 + (tallScale - 1) * 0.7
                    let scaledAlong = along * colScale
                    let scaledWide = wide * colScale
                    mesh.addBox(base: base, forward: forward, length: scaledAlong, width: scaledWide + wider, height: height,
                                top: Map3DPalette.concrete, side: Map3DPalette.concrete, frontPaint: Self.concrete, flankPaint: Self.concrete)
                    mesh.addBox(base: Map3DPoint(top.x, capFoot, top.z), forward: forward, length: max(look.capAlong, scaledAlong),
                                width: max(head, scaledWide) + wider + reach,
                                height: look.capDepth, top: Map3DPalette.concrete, side: Map3DPalette.concrete,
                                frontPaint: Self.concrete, flankPaint: Self.concrete)
                case let .round(radius, cap):
                    let scaledRadius = radius * tallScale
                    if wider > 0 {
                        // Decision 1417: a round-ended pier: a column
                        // towards each side and a wall between them, a
                        // little thinner so no two faces lie in one plane.
                        for sign in [Float(-1), 1] {
                            mesh.addCylinder(base: base + across * (sign * wider / 2), radius: scaledRadius, height: height, sides: 8,
                                             top: Map3DPalette.concrete, side: Map3DPalette.concrete, paint: Self.concrete, capped: false)
                        }
                        mesh.addBox(base: base, forward: forward, length: scaledRadius * 1.8, width: wider, height: height,
                                    top: Map3DPalette.concrete, side: Map3DPalette.concrete, frontPaint: Self.concrete, flankPaint: Self.concrete,
                                    capped: false)
                    } else {
                        mesh.addCylinder(base: base, radius: scaledRadius, height: height, sides: 8,
                                         top: Map3DPalette.concrete, side: Map3DPalette.concrete, paint: Self.concrete, capped: false)
                    }
                    mesh.addBox(base: Map3DPoint(top.x, capFoot, top.z), forward: forward, length: max(look.capAlong, scaledRadius * 2.15),
                                width: cap + spread + reach,
                                height: look.capDepth, top: Map3DPalette.concrete, side: Map3DPalette.concrete,
                                frontPaint: Self.concrete, flankPaint: Self.concrete)
                }
            }
        }
    }
}

extension Map3DMesh {
    /// Decision 407: a square beam `width` thick from `a` to `b`, its
    /// four sides (a truss's member).
    mutating func addBeam(from a: Map3DPoint, to b: Map3DPoint, width: Float, color: UInt32) {
        guard let along = (b - a).normalized else { return }
        let up = abs(along.y) > 0.95 ? Map3DPoint(1, 0, 0) : Map3DPoint(0, 1, 0)
        guard let side = along.cross(up).normalized, let over = side.cross(along).normalized else { return }
        let s = side * (width / 2), o = over * (width / 2)
        let ring = [s + o, o - s, Map3DPoint(0, 0, 0) - s - o, s - o]
        for index in 0..<4 {
            let p = ring[index], q = ring[(index + 1) % 4]
            addQuad(a + p, b + p, b + q, a + q, color: color)
        }
    }
}
