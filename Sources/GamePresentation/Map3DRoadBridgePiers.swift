import GameCore

// MARK: - Piers and girders

/// Decision 391: how a raised deck's girder and piers are drawn. One look
/// now, the road bridge's; the track's viaducts (NEXT_PRIORITIES 10f) can
/// take another through the same calls.
struct Map3DElevatedLook: Sendable {
    /// The girder under the deck, metres, and the parapet over its edges.
    let girderDepth: Float
    let parapet: Float
    /// A pier every `pierSpacing` metres: a column `column` square, under a
    /// cap `capHeight` high, `capShare` of the deck's width across and
    /// `capAlong` along it.
    let pierSpacing: Float
    let column: Float
    let capHeight: Float
    let capShare: Float
    let capAlong: Float
    let colour: UInt32
    let paint: Map3DPaint

    /// The reference city's road viaduct (`regionTiles`: its deck 1.6 m
    /// deep, a pier every 38 m under a cap 1.1 m high and 0.85 of its
    /// width); the column 2 m square, the parapet 1 m.
    static let roadBridge = Map3DElevatedLook(girderDepth: 1.6, parapet: 1, pierSpacing: 38, column: 2, capHeight: 1.1, capShare: 0.85,
                                              capAlong: 1.6, colour: Map3DPalette.concrete, paint: Map3DScene.Builder.concrete)
}

extension Map3DMesh {
    /// Decision 391: a girder `look.girderDepth` deep under `deck` (the
    /// deck's top along its middle) and `width` wide, with its parapets:
    /// along the lines of `parapets` on each side (left, right of the
    /// way), or the whole deck's when `nil`.
    mutating func addGirder(along deck: [Map3DPoint], width: Float, look: Map3DElevatedLook, parapets: [[[Map3DPoint]]]? = nil) {
        guard deck.count > 1 else { return }
        addRibbon(along: deck, width: width, lift: -0.04, depth: look.girderDepth, top: look.colour, side: look.colour,
                  topPaint: look.paint, sidePaint: look.paint)
        // Its underside, which the camera sees from the street.
        let across = Self.acrossDirections(deck)
        for index in 1..<deck.count {
            let drop = Map3DPoint(0, -0.04 - look.girderDepth, 0), half = width / 2
            let a = deck[index - 1] + drop, b = deck[index] + drop
            addQuad(a - across[index - 1] * half, b - across[index] * half, b + across[index] * half, a + across[index - 1] * half,
                    color: look.colour, paint: look.paint)
        }
        for (number, side) in [Float(-1), 1].enumerated() {
            for run in parapets?[number] ?? [deck] {
                addRibbon(along: run, width: 0.3, offset: side * (width / 2 - 0.15), lift: look.parapet, depth: look.parapet + 0.04,
                          top: look.colour, side: look.colour, topPaint: look.paint, sidePaint: look.paint)
            }
        }
    }
}

/// Decision 1417: the piers of a scene's road bridges, asked for as each
/// deck is laid and stood together once all are, so two decks side by side
/// (a road's two carriageways, mapped apart) stand on one pier.
///
/// Decision 1790 (ROAD-BRIDGES-SLOP-SYNTHESIS): extends road bridge pier
/// placement with slop-taipei's `build-elevated.mjs` (MIT, Copyright (c) 2026
/// Mr.doob) twin-carriageway central pier merge (`twinMergeReach = 22 m`,
/// opposing decks within 25°, height difference `<= 2.0 m`, projection-based
/// with corridor deduplication) and junction / cross-street / track / cutting
/// slide avoidance (`+10, -10, +20, -20 m` along the bridge centreline, with
/// parallel surface-street median exemption and `minUnderside = 2.5 m`).
/// Decision 1417's close side-by-side wall piers (`1.5...7 m`, either
/// direction, `< look.parapet`) stay intact. A road's pier is never merged
/// with a railway viaduct's.
struct Map3DRoadBridgePiers: Sendable {
    /// Decision 1790: an alternate station along the same contiguous clear
    /// bridge deck at a signed offset (`slideOffsets`), tried when the nominal
    /// pier foot is blocked by a crossing ground road, railway track, or cut.
    struct Slide: Sendable {
        var offset: Float
        var position: Map3DPoint
        var deckTop: Float
        var forward: Map3DPoint
        var anchor: Map3DPoint
    }

    /// Decision 1790: a clear elevated bridge deck segment recorded during
    /// `addRoadBridges`, used for projection-based opposing twin-carriageway
    /// central pier merging so independent sampling phases or way splits
    /// between opposing carriageways do not defeat pairing.
    struct DeckSegment: Sendable {
        var a: Map3DPoint
        var b: Map3DPoint
        var width: Float
        var kind: Map3DBaseMap.RoadKind
        var isRamp: Bool
        var level: Int
        var deckID: Int
    }

    /// A pier asked for: its foot on the ground under the deck's middle,
    /// the deck's top there (the road's lift taken off), the way the deck
    /// runs, how wide the deck is, and the point whose chunk draws it (its
    /// stretch of the deck's).
    struct Request: Sendable {
        var foot: Map3DPoint
        var deckTop: Float
        var forward: Map3DPoint
        var width: Float
        var anchor: Map3DPoint
        /// Decision 1790: optional road classification, bridge level, source
        /// road index, nominal clearance flag, and ±10/±20 m slide alternates
        /// along the deck. Defaults keep Decision 1417 callers source-compatible.
        var kind: Map3DBaseMap.RoadKind? = nil
        var isRamp: Bool = false
        var level: Int = 1
        var deckID: Int = -1
        var nominalValid: Bool = true
        var slides: [Slide] = []
    }

    /// A pier as it stands: `column` across (a deck's own column, a Decision
    /// 1417 wall column under close side-by-side decks, or a Decision 1790
    /// central pier under opposing twin carriageways), under a cap `cap`
    /// across.
    struct Standing: Sendable {
        var foot: Map3DPoint
        var deckTop: Float
        /// The lower deck's top when it stands under two (the cap reaches
        /// from under the lower girder up to the higher), else `deckTop`.
        var lowTop: Float
        var forward: Map3DPoint
        var column: Float
        var cap: Float
        var anchor: Map3DPoint
        /// The requests it stands for: one, or the two it is shared by.
        var requests: [Int]
        /// Decision 1790: whether this pier merged opposing twin carriageways
        /// via the wide twin-pier synthesis (`<= twinMergeReach`).
        var isTwinMerged: Bool = false
        /// Decision 1790: signed slide offset along the bridge deck, metres
        /// (`0` when placed at the nominal station).
        var slideOffset: Float = 0
    }

    /// Decision 1417: how far apart across two close side-by-side decks' piers
    /// are one wall pier, metres: a railway's (``Map3DViaduct/neighbourReach``),
    /// and from 1.5 m as a railway's (nearer is one deck drawn twice, or a
    /// link leaving it).
    static let reach: Float = Map3DViaduct.neighbourReach
    static let nearest: Float = 1.5
    /// How far the decks run from the same way, as a cosine: a railway's.
    static let parallel: Float = 0.9
    /// Decision 1790 (slop-taipei `PIER_TWIN_MERGE_M`): maximum lateral spacing
    /// between opposing twin carriageways of the same road class that merge
    /// into a single central pier, metres.
    static let twinMergeReach: Float = 22
    /// Decision 1790: cosine threshold for opposing twin carriageways
    /// (`<= 25°` from anti-parallel, `cos(25°) ≈ 0.9063`).
    static let twinParallel: Float = 0.9063
    /// Decision 1790: maximum deck-top elevation difference between opposing
    /// twin carriageways sharing a central pier, metres.
    static let twinMaxHeightDiff: Float = 2.0
    /// Decision 1790 (slop-taipei `PIER_MIN_UNDERSIDE`): minimum clearance
    /// under the girder for a slid or twin-merged pier, metres.
    static let minUnderside: Float = 2.5
    /// Decision 1790: maximum central column width across the median for wide
    /// twin-merged piers so the column stays inside the median strip, metres.
    static let maxTwinColumn: Float = 3.6
    /// Decision 1790 (slop-taipei junction slide): signed offsets along the
    /// bridge centreline tried in order when a pier's nominal station is
    /// blocked, metres.
    static let slideOffsets: [Float] = [10, -10, 20, -20]
    /// Decision 1790: minimum spacing along the same carriageway between a
    /// slid or twin pier and an already-emitted pier in the same row, metres.
    static let minPierSpacing: Float = 12
    /// Decision 1790: corridor deduplication radius along a twin viaduct so
    /// opposing carriageway candidates with offset sampling phases do not
    /// emit a second central pier beside an already-placed one, metres
    /// (strictly greater than half of the 38 m nominal span).
    static let twinDedupeSpacing: Float = 21
    /// Decision 1790: clearance margin outside a crossing ground carriageway's
    /// edge, metres (matches ``Map3DPierRoads/clear``).
    static let roadClearance: Double = Map3DPierRoads.clear
    /// Spatial cell size, metres: a 3x3 neighbourhood covers `>= 32 m`,
    /// exceeding `hypot(pierSpacing / 2, twinMergeReach) ≈ 29.1 m`.
    static let cell: Float = 32

    private(set) var requests: [Request] = []
    private(set) var deckSegments: [DeckSegment] = []
    private var deckCells: [Map3DScene.ChunkKey: [Int]] = [:]

    var isEmpty: Bool { requests.isEmpty }

    mutating func ask(_ request: Request) { requests.append(request) }

    mutating func addDeckSegment(_ segment: DeckSegment) {
        let index = deckSegments.count
        deckSegments.append(segment)
        let low = Self.key(Map3DPoint(min(segment.a.x, segment.b.x), 0, min(segment.a.z, segment.b.z)))
        let high = Self.key(Map3DPoint(max(segment.a.x, segment.b.x), 0, max(segment.a.z, segment.b.z)))
        for row in low.row...high.row {
            for column in low.column...high.column {
                deckCells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index)
            }
        }
    }

    static func key(_ p: Map3DPoint) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((p.x / cell).rounded(.down)), row: Int((p.z / cell).rounded(.down)))
    }

    /// Decision 1790: projects `position` orthogonally onto the nearest
    /// opposing twin carriageway segment (`<= twinMergeReach`, opposing
    /// heading within 25°, same road class and ramp flag, deck-top difference
    /// `<= twinMaxHeightDiff`).
    private func projectTwin(from position: Map3DPoint, deckTop: Float, forward: Map3DPoint, across: Map3DPoint,
                             kind: Map3DBaseMap.RoadKind, isRamp: Bool, deckID: Int)
        -> (point: Map3DPoint, deckTop: Float, width: Float, lateral: Float, deckID: Int)? {
        let home = Self.key(position)
        var seen = Set<Int>()
        var best: (point: Map3DPoint, deckTop: Float, width: Float, lateral: Float, deckID: Int)?
        for dc in -1...1 {
            for dr in -1...1 {
                for segIndex in deckCells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where seen.insert(segIndex).inserted {
                    let seg = deckSegments[segIndex]
                    guard seg.deckID != deckID, seg.kind == kind, seg.isRamp == isRamp else { continue }
                    let sx = seg.b.x - seg.a.x, sz = seg.b.z - seg.a.z
                    let len2 = sx * sx + sz * sz
                    guard len2 > 1e-4 else { continue }
                    let len = len2.squareRoot()
                    let dot = (sx * forward.x + sz * forward.z) / len
                    guard dot <= -Self.twinParallel else { continue }
                    let rawT = ((position.x - seg.a.x) * sx + (position.z - seg.a.z) * sz) / len2
                    let t = min(max(rawT, 0), 1)
                    let q = seg.a + (seg.b - seg.a) * t
                    let ox = q.x - position.x, oz = q.z - position.z
                    let ahead = abs(ox * forward.x + oz * forward.z)
                    guard ahead <= 2.0 else { continue }
                    let lateral = ox * across.x + oz * across.z
                    guard abs(lateral) >= Self.nearest, abs(lateral) <= Self.twinMergeReach else { continue }
                    guard abs(q.y - deckTop) <= Self.twinMaxHeightDiff else { continue }
                    if best.map({ abs(lateral) < abs($0.lateral) }) ?? true {
                        best = (q, q.y, seg.width, lateral, seg.deckID)
                    }
                }
            }
        }
        return best
    }

    /// Decision 1790: central T-pier geometry spanning two opposing twin
    /// carriageways separated laterally by `lateral` metres.
    private static func twinGeometry(position: Map3DPoint, across: Map3DPoint, lateral: Float,
                                     widthA: Float, widthB: Float, look: Map3DElevatedLook)
        -> (middle: Map3DPoint, column: Float, cap: Float) {
        let low = min(-widthA * 0.35, lateral - widthB * 0.35)
        let high = max(widthA * 0.35, lateral + widthB * 0.35)
        let middle = Map3DPoint(position.x, 0, position.z) + across * ((low + high) / 2)
        let column = min(max(look.column, abs(lateral) * 0.2), Self.maxTwinColumn)
        return (middle, column, high - low)
    }

    /// The piers as they stand, in the order asked:
    /// 1. Decision 1417 close side-by-side wall piers (`1.5...7 m`, either
    ///    direction, `< look.parapet`, sliding together when blocked);
    /// 2. Decision 1790 opposing twin-carriageway central piers (`<= 22 m`,
    ///    opposing within 25°, height diff `<= 2.0 m`, projection-based with
    ///    corridor dedupe and `±10/±20 m` junction/obstacle slide);
    /// 3. Solo piers, sliding `±10/±20 m` along the deck when blocked by a
    ///    crossing ground road, railway track, or cutting.
    func standing(look: Map3DElevatedLook,
                  ground: (_ foot: Map3DPoint, _ column: Float) -> Float?,
                  roadClear: (_ foot: Map3DPoint, _ forward: Map3DPoint, _ halfAlong: Float, _ halfAcross: Float) -> Bool = { _, _, _, _ in true })
        -> [Standing] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, request) in requests.enumerated() { cells[Self.key(request.foot), default: []].append(index) }
        var used = [Bool](repeating: false, count: requests.count)
        var stood: [Standing] = []
        var emittedCells: [Map3DScene.ChunkKey: [Int]] = [:]

        func record(_ pier: Standing) {
            let idx = stood.count
            stood.append(pier)
            emittedCells[Self.key(pier.foot), default: []].append(idx)
        }

        func twinConsumed(at pos: Map3DPoint, forward: Map3DPoint) -> Bool {
            let home = Self.key(pos)
            for dc in -1...1 {
                for dr in -1...1 {
                    for idx in emittedCells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] {
                        let e = stood[idx]
                        guard e.isTwinMerged, let ef = Map3DPoint(e.forward.x, 0, e.forward.z).normalized else { continue }
                        guard ef.x * forward.x + ef.z * forward.z <= -Self.twinParallel else { continue }
                        let ox = pos.x - e.foot.x, oz = pos.z - e.foot.z
                        let alongDist = abs(ox * forward.x + oz * forward.z)
                        let acrossDist = abs(ox * (-forward.z) + oz * forward.x)
                        if alongDist < Self.twinDedupeSpacing, acrossDist < 4.5 { return true }
                    }
                }
            }
            return false
        }

        func tooCloseToEmitted(at pos: Map3DPoint, forward: Map3DPoint) -> Bool {
            let home = Self.key(pos)
            for dc in -1...1 {
                for dr in -1...1 {
                    for idx in emittedCells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] {
                        let e = stood[idx]
                        guard let ef = Map3DPoint(e.forward.x, 0, e.forward.z).normalized else { continue }
                        guard abs(ef.x * forward.x + ef.z * forward.z) >= Self.parallel else { continue }
                        let ox = pos.x - e.foot.x, oz = pos.z - e.foot.z
                        let alongDist = abs(ox * forward.x + oz * forward.z)
                        let acrossDist = abs(ox * (-forward.z) + oz * forward.x)
                        if alongDist < Self.minPierSpacing, acrossDist < 3.5 { return true }
                    }
                }
            }
            return false
        }

        for (index, request) in requests.enumerated() where !used[index] {
            used[index] = true
            let alone = Standing(foot: request.foot, deckTop: request.deckTop, lowTop: request.deckTop, forward: request.forward, column: look.column,
                                 cap: request.width * look.capShare, anchor: request.anchor, requests: [index])
            guard let forward = Map3DPoint(request.forward.x, 0, request.forward.z).normalized else {
                if request.nominalValid { record(alone) }
                continue
            }
            let across = Map3DPoint(-forward.z, 0, forward.x)

            // Step 1: Decision 1417 close side-by-side wall pier (1.5...7 m, either direction).
            var closePair: (index: Int, lateral: Float, ahead: Float, sameDir: Bool)?
            let home = Self.key(request.foot)
            for dc in -1...1 {
                for dr in -1...1 {
                    for other in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where !used[other] {
                        let candidate = requests[other]
                        guard abs(candidate.deckTop - request.deckTop) < look.parapet,
                              let way = Map3DPoint(candidate.forward.x, 0, candidate.forward.z).normalized else { continue }
                        let dot = way.x * forward.x + way.z * forward.z
                        guard abs(dot) >= Self.parallel else { continue }
                        let offset = candidate.foot - request.foot
                        let lateral = offset.x * across.x + offset.z * across.z, ahead = abs(offset.x * forward.x + offset.z * forward.z)
                        guard abs(lateral) >= Self.nearest, abs(lateral) <= Self.reach, ahead <= look.pierSpacing / 2,
                              ahead < (closePair?.ahead ?? .infinity) else { continue }
                        closePair = (other, lateral, ahead, dot >= 0)
                    }
                }
            }
            if let pair = closePair {
                let other = requests[pair.index]
                let low = min(-request.width * look.capShare / 2, pair.lateral - other.width * look.capShare / 2)
                let high = max(request.width * look.capShare / 2, pair.lateral + other.width * look.capShare / 2)
                let between = (request.foot + other.foot) * 0.5
                let middle = between + across * ((low + high) / 2 - pair.lateral / 2)
                let column = look.column + abs(pair.lateral)
                let lowTop = min(request.deckTop, other.deckTop)
                if request.nominalValid && other.nominalValid,
                   let level = ground(middle, column),
                   lowTop - 0.04 - look.girderDepth - look.capHeight - level > 0.3,
                   roadClear(middle, forward, look.column / 2, column / 2) {
                    used[pair.index] = true
                    record(Standing(foot: Map3DPoint(middle.x, level, middle.z), deckTop: max(request.deckTop, other.deckTop), lowTop: lowTop,
                                    forward: request.forward, column: column, cap: high - low, anchor: request.anchor,
                                    requests: [index, pair.index]))
                    continue
                }
                // Decision 1790: when a close pair is blocked at its nominal station
                // (cutting, track, or crossing road), try sliding both decks together.
                if !request.slides.isEmpty && !other.slides.isEmpty {
                    var slidClose: Standing?
                    for ds in Self.slideOffsets {
                        let otherDS = pair.sameDir ? ds : -ds
                        guard let sA = request.slides.first(where: { $0.offset == ds }),
                              let sB = other.slides.first(where: { $0.offset == otherDS }),
                              let sFwd = Map3DPoint(sA.forward.x, 0, sA.forward.z).normalized else { continue }
                        let sAcross = Map3DPoint(-sFwd.z, 0, sFwd.x)
                        let sOffset = sB.position - sA.position
                        let sLat = sOffset.x * sAcross.x + sOffset.z * sAcross.z
                        guard abs(sLat) >= Self.nearest, abs(sLat) <= Self.reach else { continue }
                        let sLow = min(-request.width * look.capShare / 2, sLat - other.width * look.capShare / 2)
                        let sHigh = max(request.width * look.capShare / 2, sLat + other.width * look.capShare / 2)
                        let sBetween = (sA.position + sB.position) * 0.5
                        let sMid = sBetween + sAcross * ((sLow + sHigh) / 2 - sLat / 2)
                        let sCol = look.column + abs(sLat)
                        let sLowTop = min(sA.deckTop, sB.deckTop)
                        guard !tooCloseToEmitted(at: sMid, forward: sFwd),
                              let level = ground(sMid, sCol),
                              sLowTop - 0.04 - look.girderDepth - level >= Self.minUnderside,
                              roadClear(sMid, sFwd, look.column / 2, sCol / 2) else { continue }
                        slidClose = Standing(foot: Map3DPoint(sMid.x, level, sMid.z), deckTop: max(sA.deckTop, sB.deckTop), lowTop: sLowTop,
                                             forward: sA.forward, column: sCol, cap: sHigh - sLow, anchor: sA.anchor,
                                             requests: [index, pair.index], isTwinMerged: false, slideOffset: ds)
                        break
                    }
                    if let slidClose {
                        used[pair.index] = true
                        record(slidClose)
                        continue
                    }
                }
                // Decision 1417 fallback when close-pair middle is unusable (e.g. unit test ground == nil):
                // emit alone if nominal is valid and clear, else fall through to solo slide.
                if request.nominalValid && roadClear(request.foot, forward, look.column / 2, look.column / 2) {
                    record(alone)
                    continue
                }
            }

            // Step 2a: Decision 1790 projection-based opposing twin-carriageway central pier merge.
            if !deckSegments.isEmpty, let kind = request.kind,
               let nominalTwin = projectTwin(from: request.foot, deckTop: request.deckTop, forward: forward, across: across,
                                             kind: kind, isRamp: request.isRamp, deckID: request.deckID) {
                let nominalProbe = Slide(offset: 0, position: Map3DPoint(request.foot.x, 0, request.foot.z),
                                         deckTop: request.deckTop, forward: request.forward, anchor: request.anchor)
                var placedTwin = false
                var consumedTwin = false
                for probe in [nominalProbe] + request.slides {
                    guard let pFwd = Map3DPoint(probe.forward.x, 0, probe.forward.z).normalized else { continue }
                    let pAcross = Map3DPoint(-pFwd.z, 0, pFwd.x)
                    let twin: (point: Map3DPoint, deckTop: Float, width: Float, lateral: Float, deckID: Int)?
                    if probe.offset == 0 {
                        twin = nominalTwin
                    } else {
                        twin = projectTwin(from: probe.position, deckTop: probe.deckTop, forward: pFwd, across: pAcross,
                                           kind: kind, isRamp: request.isRamp, deckID: request.deckID)
                    }
                    guard let twin else { continue }
                    let geom = Self.twinGeometry(position: probe.position, across: pAcross, lateral: twin.lateral,
                                                 widthA: request.width, widthB: twin.width, look: look)
                    if twinConsumed(at: geom.middle, forward: pFwd) {
                        consumedTwin = true
                        break
                    }
                    if tooCloseToEmitted(at: geom.middle, forward: pFwd) { continue }
                    let lowTop = min(probe.deckTop, twin.deckTop)
                    guard let level = ground(geom.middle, geom.column),
                          lowTop - 0.04 - look.girderDepth - level >= Self.minUnderside,
                          roadClear(geom.middle, pFwd, look.column / 2, geom.column / 2) else { continue }
                    record(Standing(foot: Map3DPoint(geom.middle.x, level, geom.middle.z), deckTop: max(probe.deckTop, twin.deckTop),
                                    lowTop: lowTop, forward: probe.forward, column: geom.column, cap: geom.cap, anchor: probe.anchor,
                                    requests: [index], isTwinMerged: true, slideOffset: probe.offset))
                    placedTwin = true
                    break
                }
                if placedTwin || consumedTwin { continue }
            }

            // Step 2b: Decision 1790 request-level opposing twin merge (used when deck polylines are absent, e.g. direct unit tests).
            if deckSegments.isEmpty {
                var twinPair: (index: Int, lateral: Float, ahead: Float)?
                for dc in -1...1 {
                    for dr in -1...1 {
                        for other in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where !used[other] {
                            let candidate = requests[other]
                            if let k1 = request.kind, let k2 = candidate.kind, k1 != k2 { continue }
                            guard candidate.isRamp == request.isRamp,
                                  abs(candidate.deckTop - request.deckTop) <= Self.twinMaxHeightDiff,
                                  let way = Map3DPoint(candidate.forward.x, 0, candidate.forward.z).normalized,
                                  way.x * forward.x + way.z * forward.z <= -Self.twinParallel else { continue }
                            let offset = candidate.foot - request.foot
                            let lateral = offset.x * across.x + offset.z * across.z, ahead = abs(offset.x * forward.x + offset.z * forward.z)
                            guard abs(lateral) >= Self.nearest, abs(lateral) <= Self.twinMergeReach, ahead <= look.pierSpacing / 2,
                                  ahead < (twinPair?.ahead ?? .infinity) else { continue }
                            twinPair = (other, lateral, ahead)
                        }
                    }
                }
                if let pair = twinPair {
                    let other = requests[pair.index]
                    let between = (request.foot + other.foot) * 0.5
                    let low = min(-request.width * 0.35, pair.lateral - other.width * 0.35)
                    let high = max(request.width * 0.35, pair.lateral + other.width * 0.35)
                    let middle = between + across * ((low + high) / 2 - pair.lateral / 2)
                    let column = min(max(look.column, abs(pair.lateral) * 0.2), Self.maxTwinColumn)
                    let lowTop = min(request.deckTop, other.deckTop)
                    if request.nominalValid && other.nominalValid,
                       let level = ground(middle, column),
                       lowTop - 0.04 - look.girderDepth - level >= Self.minUnderside,
                       roadClear(middle, forward, look.column / 2, column / 2) {
                        used[pair.index] = true
                        record(Standing(foot: Map3DPoint(middle.x, level, middle.z), deckTop: max(request.deckTop, other.deckTop),
                                        lowTop: lowTop, forward: request.forward, column: column, cap: high - low, anchor: request.anchor,
                                        requests: [index, pair.index], isTwinMerged: true, slideOffset: 0))
                        continue
                    }
                }
            }

            // Step 3: Solo pier at nominal station, or slid ±10 / ±20 m along the deck to clear junctions/obstacles.
            if request.nominalValid && roadClear(request.foot, forward, look.column / 2, look.column / 2) {
                record(alone)
                continue
            }
            for slide in request.slides {
                guard let sFwd = Map3DPoint(slide.forward.x, 0, slide.forward.z).normalized else { continue }
                guard !tooCloseToEmitted(at: slide.position, forward: sFwd),
                      let level = ground(slide.position, look.column),
                      slide.deckTop - 0.04 - look.girderDepth - level >= Self.minUnderside,
                      roadClear(slide.position, sFwd, look.column / 2, look.column / 2) else { continue }
                record(Standing(foot: Map3DPoint(slide.position.x, level, slide.position.z), deckTop: slide.deckTop, lowTop: slide.deckTop,
                                forward: slide.forward, column: look.column, cap: request.width * look.capShare, anchor: slide.anchor,
                                requests: [index], isTwinMerged: false, slideOffset: slide.offset))
                break
            }
        }
        return stood
    }
}

extension Map3DMesh {
    /// Decision 391: a pier from `pier.foot` (on the ground) up to the
    /// girder under a deck at `pier.deckTop`, facing `pier.forward` (along
    /// the deck): a column under a cap. Decision 1417: one under two decks
    /// a column `pier.column` across under one cap `pier.cap` across, from
    /// under the lower deck's girder up to the higher's; a deck's own the
    /// same boxes as before.
    @discardableResult
    mutating func addPier(_ pier: Map3DRoadBridgePiers.Standing, look: Map3DElevatedLook) -> Bool {
        let under = pier.lowTop - 0.04 - look.girderDepth
        let cap = under - look.capHeight
        guard cap - pier.foot.y > 0.3 else { return false }
        addBox(base: pier.foot, forward: pier.forward, length: look.column, width: pier.column, height: cap - pier.foot.y, top: look.colour,
               side: look.colour, frontPaint: look.paint, flankPaint: look.paint, capped: false)
        addBox(base: Map3DPoint(pier.foot.x, cap, pier.foot.z), forward: pier.forward, length: look.capAlong, width: pier.cap,
               height: look.capHeight + (pier.deckTop - pier.lowTop), top: look.colour, side: look.colour, frontPaint: look.paint,
               flankPaint: look.paint)
        return true
    }
}

extension Map3DScene.Builder {
    /// Decision 391: under each raised road of `roads` (a bridge's deck, or
    /// a ramp onto one), what holds it up: a girder and piers where it
    /// stands clear of the ground, walls down to the ground where it is
    /// lower. Each tile's share, laid every ``raisedStep`` metres from the
    /// road's first point and a pier every ``Map3DElevatedLook/pierSpacing``
    /// from it, so a chunk built apart draws what the whole scene does.
    ///
    /// Decision 1417: the piers are asked for as the decks are laid and
    /// stood once all are (``Map3DRoadBridgePiers``), two decks' side by
    /// side as one.
    /// Decision 1790: records clear deck polylines for opposing twin-pier
    /// projection merging and samples `±10 / ±20 m` slide alternates along
    /// each clear bridge stretch so piers avoid crossing ground roads,
    /// intersections, tracks, and cuttings.
    mutating func addRoadBridges(_ roads: [Map3DBaseMap.Road], look: Map3DElevatedLook = .roadBridge) {
        guard !state.roadBridges.isEmpty || !state.roadGrade.isEmpty else { return }
        typealias Point = Map3DBaseMap.Point
        var piers = Map3DRoadBridgePiers()
        for (roadIndex, road) in roads.enumerated() where road.points.count >= 2 {
            let xs = road.points.map(\.x), zs = road.points.map(\.z)
            guard nearRaisedRoad(from: Point(x: xs.min()!, z: zs.min()!), to: Point(x: xs.max()!, z: zs.max()!)) else { continue }
            let width = road.kind.width(ramp: road.isRamp) + (road.isRamp ? 0 : 2 * Self.sidewalk(of: road.kind))
            let lift = Self.lift(of: road.kind)
            let queriedLevel: Int? = road.bridgeLevel > 0 ? road.bridgeLevel : nil
            // The road's middle every step, at its height, and whether it
            // is a deck clear of the ground there.
            struct Sample { let at: Point; let top: Map3DPoint; let rise: Float; let clear: Bool; let travelled: Double; let corner: Bool }
            var samples: [Sample] = []
            var travelled = 0.0
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                defer { travelled += length }
                guard length > 0.01 else { continue }
                let along = (x: dx / length, z: dz / length)
                let steps = max(1, Int((length / Self.raisedStep).rounded(.up)))
                for step in (samples.isEmpty ? 0 : 1)...steps {
                    let t = Double(step) / Double(steps)
                    let p = Point(x: a.x + dx * t, z: a.z + dz * t)
                    let raised = roadRise(at: p, along: along, onDeck: road.bridgeLevel > 0, level: queriedLevel)
                    // Decision 865: on the road's bed.
                    let top = Map3DPoint(Float(p.x), roadGround(at: p, along: along, onDeck: road.bridgeLevel > 0) + lift + raised.rise, Float(p.z))
                    samples.append(Sample(at: p, top: top, rise: raised.rise, clear: raised.onBridge && raised.rise >= look.girderDepth + 0.5,
                                          travelled: travelled + length * t, corner: step == steps))
                }
            }
            // A parapet or wall on each side (left, right of the way) only
            // where no other road lies beside it at its height.
            let across = Map3DMesh.acrossDirections(samples.map(\.top))
            var open = [[Bool]](repeating: [true, true], count: samples.count)
            for (number, sample) in samples.enumerated() where sample.rise > 0.05 {
                for (index, side) in [Float(-1), 1].enumerated() {
                    let probe = sample.top + across[number] * (side * (width / 2 + Map3DRoadBridges.beside))
                    open[number][index] = !roadBeside(Point(x: Double(probe.x), z: Double(probe.z)), of: sample.at, at: sample.top.y, within: look.parapet)
                }
            }
            // Decision 1790: sample `±10 / ±20 m` slide positions along the
            // maximal contiguous clear deck stretch containing a pier station.
            func slideCandidates(around mark: Double, clearRange: ClosedRange<Int>) -> [Map3DRoadBridgePiers.Slide] {
                let minS = samples[clearRange.lowerBound].travelled + 2
                let maxS = samples[clearRange.upperBound].travelled - 2
                guard minS <= maxS else { return [] }
                var found: [Map3DRoadBridgePiers.Slide] = []
                for offset in Map3DRoadBridgePiers.slideOffsets {
                    let target = mark + Double(offset)
                    guard target >= minS, target <= maxS else { continue }
                    var lo = clearRange.lowerBound
                    var hi = clearRange.upperBound
                    while lo + 1 < hi {
                        let mid = (lo + hi) / 2
                        if samples[mid].travelled < target { lo = mid } else { hi = mid }
                    }
                    let sA = samples[lo], sB = samples[hi]
                    let span = max(sB.travelled - sA.travelled, 1e-9)
                    let share = Float(min(max((target - sA.travelled) / span, 0), 1))
                    let pos = sA.top + (sB.top - sA.top) * share
                    let at = Point(x: Double(pos.x), z: Double(pos.z))
                    guard Map3DRoadMarkings.inside(at, road.bounds) else { continue }
                    found.append(Map3DRoadBridgePiers.Slide(
                        offset: offset, position: Map3DPoint(pos.x, 0, pos.z),
                        deckTop: pos.y - lift, forward: sB.top - sA.top,
                        anchor: Map3DPoint(pos.x, 0, pos.z)
                    ))
                }
                return found
            }
            // Runs of the same kind in the same chunk, each step's middle
            // in the road's tile.
            var index = 1
            while index < samples.count {
                let a = samples[index - 1], b = samples[index]
                let middle = Point(x: (a.at.x + b.at.x) / 2, z: (a.at.z + b.at.z) / 2)
                guard a.rise > 0.05 || b.rise > 0.05, Map3DRoadMarkings.inside(middle, road.bounds) else {
                    index += 1
                    continue
                }
                let clear = a.clear && b.clear
                let chunk = key(of: Map3DPoint(Float(middle.x), 0, Float(middle.z)))
                var run = [a, b]
                index += 1
                while index < samples.count {
                    let c = samples[index - 1], d = samples[index]
                    let next = Point(x: (c.at.x + d.at.x) / 2, z: (c.at.z + d.at.z) / 2)
                    guard c.rise > 0.05 || d.rise > 0.05, (c.clear && d.clear) == clear, Map3DRoadMarkings.inside(next, road.bounds),
                          key(of: Map3DPoint(Float(next.x), 0, Float(next.z))) == chunk else { break }
                    run.append(d)
                    index += 1
                }
                // The girder and walls only where the deck or the ground
                // bends (``bends(_:)``), at the road's corners and the run's
                // ends: a straight stretch is one piece.
                let first = index - run.count
                func bent(_ number: Int) -> Bool {
                    let sample = samples[number]
                    let ground = sample.top.y - lift - sample.rise
                    return Self.bendScales.contains { scale in
                        guard number % scale == 0 else { return false }
                        guard number >= scale, number + scale < samples.count else { return true }
                        let before = samples[number - scale], after = samples[number + scale]
                        return Self.bends([before.top.y, sample.top.y, after.top.y])
                            || Self.bends([before.top.y - lift - before.rise, ground, after.top.y - lift - after.rise])
                    }
                }
                func laid(_ part: [Int]) -> [Map3DPoint] {
                    part.indices.filter { $0 == 0 || $0 == part.count - 1 || run[part[$0]].corner || bent(first + part[$0]) }.map { run[part[$0]].top }
                }
                let line = laid(Array(run.indices))
                // Each side's parapet or walls (left, right of the way) on
                // the stretches of the run where it stands, each laid as the
                // girder is; walls only a parapet's height or more over the
                // ground: lower, the road meets the ground it lies on.
                let barriers: [[[Map3DPoint]]] = (0..<2).map { side in
                    var stretches: [[Int]] = [], stretch: [Int] = []
                    for number in run.indices {
                        if open[first + number][side] && (clear || run[number].rise >= look.parapet) {
                            stretch.append(number)
                        } else {
                            if stretch.count > 1 { stretches.append(stretch) }
                            stretch = []
                        }
                    }
                    if stretch.count > 1 { stretches.append(stretch) }
                    return stretches.map(laid)
                }
                if clear {
                    var built = Map3DMesh()
                    built.addGirder(along: line, width: width, look: look, parapets: barriers)
                    // Decision 1790: record simplified deck segments for opposing twin-pier projection.
                    let deckLevel = min(max(road.bridgeLevel, 1), Map3DRoadBridges.maxLevel)
                    for (segA, segB) in zip(line, line.dropFirst()) {
                        piers.addDeckSegment(Map3DRoadBridgePiers.DeckSegment(
                            a: Map3DPoint(segA.x, segA.y - lift, segA.z),
                            b: Map3DPoint(segB.x, segB.y - lift, segB.z),
                            width: width, kind: road.kind, isRamp: road.isRamp,
                            level: deckLevel, deckID: roadIndex
                        ))
                    }
                    // Maximal contiguous clear range around this chunk run for ±10/±20 m sliding.
                    var clearStart = first
                    while clearStart > 0 && samples[clearStart - 1].clear { clearStart -= 1 }
                    var clearEnd = first + run.count - 1
                    while clearEnd + 1 < samples.count && samples[clearEnd + 1].clear { clearEnd += 1 }
                    // A pier wherever the road's way from its first point
                    // passes a spacing's middle, resolved with twin merge and
                    // junction/obstacle slide avoidance once every deck is laid.
                    let spacing = Double(look.pierSpacing)
                    for (c, d) in zip(run, run.dropFirst()) {
                        let mark = ((c.travelled / spacing - 0.5).rounded(.up) + 0.5) * spacing
                        guard mark < d.travelled || (mark == d.travelled && d.travelled == run.last!.travelled) else { continue }
                        let share = Float((mark - c.travelled) / max(d.travelled - c.travelled, 1e-9))
                        let top = c.top + (d.top - c.top) * share
                        // Decision 869: none under a deck its cables carry.
                        // Decision 944: nor under a landmark bridge's deck,
                        // which has its own.
                        let ground = roadPierGround(x: top.x, z: top.z, column: look.column)
                        let footY = ground ?? openGround(x: top.x, z: top.z)
                        let slides = slideCandidates(around: mark, clearRange: clearStart...clearEnd)
                        piers.ask(Map3DRoadBridgePiers.Request(
                            foot: Map3DPoint(top.x, footY, top.z), deckTop: top.y - lift, forward: d.top - c.top,
                            width: width, anchor: Map3DPoint(Float(middle.x), 0, Float(middle.z)),
                            kind: road.kind, isRamp: road.isRamp, level: deckLevel,
                            deckID: roadIndex, nominalValid: ground != nil, slides: slides
                        ))
                    }
                    mesh(at: Map3DPoint(Float(middle.x), 0, Float(middle.z))) { $0.append(built) }
                    // Decision 2336: the deck's expansion joints in this run.
                    if road.bridgeLevel > 0 {
                        let joints = Map3DRoadExpansionJoints.stations(
                            from: samples[clearStart].travelled, to: samples[clearEnd].travelled, spacing: spacing,
                            spans: Map3DRoadExpansionJoints.spans(of: road.kind, isRamp: road.isRamp))
                        for (c, d) in zip(run, run.dropFirst()) {
                            for joint in joints where joint >= c.travelled && joint < d.travelled {
                                let length = d.travelled - c.travelled, share = (joint - c.travelled) / length
                                let along = (x: (d.at.x - c.at.x) / length, z: (d.at.z - c.at.z) / length)
                                addExpansionJoint(at: Point(x: c.at.x + (d.at.x - c.at.x) * share, z: c.at.z + (d.at.z - c.at.z) * share),
                                                  along: along, rise: c.rise + (d.rise - c.rise) * Float(share), road: road)
                            }
                        }
                    }
                    // Decision 1400: a clear night lends the overhead map only near one.
                    markRaisedDeck(along: line)
                } else {
                    addRampWalls(barriers, at: line[line.count / 2], width: width, look: look)
                }
            }
        }
        addRoadBridgePiers(piers, look: look)
    }

    /// The open ground under a road bridge's column at (`x`, `z`).
    /// No column stands by the track, in a rail, motorway or surveyed
    /// roadbed cutting, or under a suspension or landmark bridge.
    mutating func roadPierGround(x: Float, z: Float, column: Float) -> Float? {
        guard !nearTrack(x: x, z: z, within: column / 2 + 3),
              cutting(at: Map3DBaseMap.Point(x: Double(x), z: Double(z))) == nil,
              !hangsFromCables(x: x, z: z),
              !standsOnArchBridge(x: x, z: z) else { return nil }
        return openGround(x: x, z: z)
    }

    /// Decision 1790 (slop-taipei `pierPasses` / `bedParallelNear`): whether a
    /// road bridge pier footprint (`halfAlong` along `forward`, `halfAcross`
    /// across it) at (`x`, `z`) is clear of all non-parallel crossing ground
    /// road carriageways. Ground streets running parallel beneath the viaduct
    /// (`|cos(angle)| >= parallel`) are exempt so piers keep standing in the
    /// shadowed street's median strip while crossing streets at intersections
    /// force the pier to slide clear.
    func roadPierClearOfCrossingRoads(x: Float, z: Float, forward: Map3DPoint, halfAlong: Float, halfAcross: Float) -> Bool {
        let bridges = state.roadBridges
        guard !bridges.groundCells.isEmpty else { return true }
        let at = Map3DBaseMap.Point(x: Double(x), z: Double(z))
        let pad = Double(max(halfAlong, halfAcross)) + Map3DRoadBridgePiers.roadClearance + 1.0
        let low = Map3DRoadBridges.key(at.x - pad, at.z - pad)
        let high = Map3DRoadBridges.key(at.x + pad, at.z + pad)
        let fx = Double(forward.x), fz = Double(forward.z)
        for row in low.row...high.row {
            for column in low.column...high.column {
                for (roadNumber, segIndex) in bridges.groundCells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let road = bridges.grounds[roadNumber]
                    let a = road.points[segIndex - 1], b = road.points[segIndex]
                    let dx = b.x - a.x, dz = b.z - a.z
                    let length = (dx * dx + dz * dz).squareRoot()
                    guard length > 1e-6 else { continue }
                    let laneHalf = Double(road.kind.width(ramp: road.isRamp)) / 2
                    let on = Map3DRoadBridges.nearest(at, a, b)
                    var reach = Double(max(halfAlong, halfAcross))
                    if on.distance > 1e-6 {
                        let nx = (at.x - on.point.x) / on.distance
                        let nz = (at.z - on.point.z) / on.distance
                        reach = abs(nx * fx + nz * fz) * Double(halfAlong)
                            + abs(-nx * fz + nz * fx) * Double(halfAcross)
                    }
                    guard on.distance < laneHalf + reach + Map3DRoadBridgePiers.roadClearance else { continue }
                    let cosAngle = abs((dx * fx + dz * fz) / length)
                    if cosAngle >= Double(Map3DRoadBridgePiers.parallel) { continue }
                    return false
                }
            }
        }
        return true
    }

    /// Decision 1417 & 1790: `piers` stood
    /// (``Map3DRoadBridgePiers/standing(look:ground:roadClear:)``), each in
    /// the chunk of its stretch of the deck.
    mutating func addRoadBridgePiers(_ piers: Map3DRoadBridgePiers, look: Map3DElevatedLook) {
        guard !piers.isEmpty else { return }
        let standing = piers.standing(look: look, ground: { foot, column in
            roadPierGround(x: foot.x, z: foot.z, column: column)
        }, roadClear: { foot, forward, halfAlong, halfAcross in
            roadPierClearOfCrossingRoads(x: foot.x, z: foot.z, forward: forward, halfAlong: halfAlong, halfAcross: halfAcross)
        })
        // By the chunk that draws each, in the order they first come.
        var order: [Map3DScene.ChunkKey] = []
        var built: [Map3DScene.ChunkKey: (at: Map3DPoint, mesh: Map3DMesh)] = [:]
        for pier in standing {
            let chunk = key(of: pier.anchor)
            if built[chunk] == nil {
                order.append(chunk)
                built[chunk] = (pier.anchor, Map3DMesh())
            }
            if built[chunk]?.mesh.addPier(pier, look: look) == true {
                state.elevated.roadBridgePiers.append(pier.foot)
            }
        }
        for chunk in order {
            guard let part = built[chunk], !part.mesh.vertices.isEmpty else { continue }
            mesh(at: part.at) { $0.append(part.mesh) }
        }
    }

    /// Decision 391: the walls of a ramp (or a low deck) along the lines
    /// of `sides` (left, right of the way), its top's middle, from its
    /// edges down into the open ground, in the chunk `at` is in.
    mutating func addRampWalls(_ sides: [[[Map3DPoint]]], at: Map3DPoint, width: Float, look: Map3DElevatedLook) {
        var built = Map3DMesh()
        for (lines, side) in zip(sides, [Float(-1), 1]) {
            for line in lines where line.count > 1 {
                let across = Map3DMesh.acrossDirections(line)
                let edges = line.indices.map { line[$0] + across[$0] * (side * width / 2) + Map3DPoint(0, -0.04, 0) }
                let feet = edges.map { Map3DPoint($0.x, openGround(x: $0.x, z: $0.z) - 0.3, $0.z) }
                state.elevated.rampWallFeet.append(contentsOf: feet)
                for index in 1..<line.count {
                    // Facing out from the road.
                    let (a, b) = side > 0 ? (index - 1, index) : (index, index - 1)
                    built.addQuad(feet[a], feet[b], edges[b], edges[a], color: look.colour, paint: look.paint)
                }
            }
        }
        guard !built.vertices.isEmpty else { return }
        mesh(at: at) { $0.append(built) }
    }

    /// Decision 391: whether scene point (`x`, `z`) lies within `within`
    /// metres of the track out of a tunnel, seen from above.
    func nearTrack(x: Float, z: Float, within: Float) -> Bool {
        let low = Map3DTrackCover.key(x: x - within, z: z - within), high = Map3DTrackCover.key(x: x + within, z: z + within)
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in trackCover.cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let piece = trackCover.pieces[index]
                    guard !piece.isTunnel else { continue }
                    let on = Map3DRoadBridges.nearest(Map3DBaseMap.Point(x: Double(x), z: Double(z)), Map3DBaseMap.Point(x: Double(piece.a.x), z: Double(piece.a.z)),
                                                      Map3DBaseMap.Point(x: Double(piece.b.x), z: Double(piece.b.z)))
                    if on.distance <= Double(within) { return true }
                }
            }
        }
        return false
    }
}
