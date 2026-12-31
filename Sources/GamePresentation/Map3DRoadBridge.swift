import GameCore

// Decision 391: the base map's road bridges raised over the ground.
//
// Every road lay on the drawn ground (decisions 234, 241), its bridges too,
// so a road bridge over the track ran through the embankment and the bed,
// and the owner asked (2026-10-22) for the roads at their real height. The
// tiles say which roads are bridges (`brunnel`) and, when they keep it,
// their `layer`; no source gives a road's height (TDX has none), so a
// bridge over a road or the track stands a level over the ground (an
// OpenStreetMap layer is a storey of a crossing: 9 m on the first and 6 m
// more a level, ``Map3DRoadBridges/rise(ofLevel:)``; 6 m a level before
// ELEVATED-ROAD-HEIGHT), and higher where it must
// clear the track; one over water 6 m up over the water only
// (RIVER-BRIDGE-CLEARANCE), one over a ditch or a stream only, at the
// ground; the
// tallest motorway viaducts at their real decks (the freeway bureau's
// tallest bridges, data.gov.tw 30616). Roads running on from a bridge's
// ends ramp down to the ground at the reference city's grades
// (`Railway/city_world_reference`'s `roadClearance`, `A`: 5 % on an
// expressway, 6 % on a main road, 8 % on a street). Under a raised deck a
// girder and a pier every 38 m (its `regionTiles`, `W`), drawn through
// ``Map3DElevatedLook`` so the track's viaducts may draw theirs the same
// way later (NEXT_PRIORITIES 10f).

/// Decision 391: the base map's road bridges round a scene, joined across
/// the tiles' edges, each with the height of its deck.
struct Map3DRoadBridges: Sendable {
    /// One bridge of the base map, kept to its tile.
    struct Piece: Sendable {
        let kind: Map3DBaseMap.RoadKind
        let points: [Map3DBaseMap.Point]
        /// Its ``Deck`` in ``decks``.
        let deck: Int
        /// Whether its first and last points are a deck's ends: nothing of
        /// it lies past them.
        var opens = (first: false, last: false)
        /// ROAD-RAMP-HEIGHT: a link road's bridge (the tiles' `ramp`).
        var isRamp = false
        /// ROAD-RAMP-HEIGHT: on a link road's bridge joined to a deck's
        /// main road, how far along the link roads it is from where they
        /// come down to the ground and from where they leave the main road;
        /// `nil` when it has no way to either.
        var ramp: Ramp?
        /// ROAD-LAYER-HEIGHT: the tiles' `layer` (at least 1).
        var level = 1
        /// ROAD-LAYER-HEIGHT: on a bridge of a lower level than its deck's
        /// highest, the most it stands over the ground by its own level
        /// (``levelRise`` a level), metres; `nil` on one of the highest.
        var ceiling: Float?
        /// ROAD-LAYER-HEIGHT: on such a bridge, every ``rampSample``
        /// metres along it, how high over the ground it must stand there
        /// to meet a higher bridge of its deck it joins or lies on, coming
        /// down from it at twice its grade at most; empty when nothing
        /// lifts it over ``ceiling``.
        var lifted: [(along: Double, rise: Float)] = []
        /// ELEVATED-ROAD-HEIGHT: where it comes down towards a deck's end
        /// with no bridge going on (``Map3DScene/Builder/endDips(into:ends:others:)``):
        /// `drop` metres lower within `flat` metres of `from` metres along
        /// it from its first point, a deck's grade less each metre past
        /// that.
        /// RAMP-GRADE: and the grade it comes down at, past `flat`.
        var dips: [(from: Double, drop: Float, flat: Double, grade: Float)] = []

        /// Decision 2342 (LINK-ON-LINK): on a link road's bridge lying on
        /// another road of its deck, every ``rampSample`` metres along it,
        /// how high over the ground it stands to stay on that one's surface
        /// (``Map3DScene/Builder/levelLinks(into:others:)``); empty when
        /// nothing holds it.
        var held: [(along: Double, rise: Float)] = []

        /// Decision 2342: ``held`` at `along` metres from its first point.
        func hold(at along: Double) -> Float {
            guard held.count >= 2 else { return 0 }
            var index = 1
            while index < held.count - 1, held[index].along < along { index += 1 }
            let before = held[index - 1], after = held[index]
            let t = after.along > before.along ? Float(min(max((along - before.along) / (after.along - before.along), 0), 1)) : 0
            return before.rise + (after.rise - before.rise) * t
        }

        /// ROAD-LAYER-HEIGHT: ``lifted`` at `along` metres from its first
        /// point, at least ``ceiling``.
        func levelCap(at along: Double) -> Float {
            let ceiling = ceiling ?? .infinity
            guard let first = lifted.first else { return ceiling }
            var index = 1
            while index < lifted.count - 1, lifted[index].along < along { index += 1 }
            guard lifted.count >= 2 else { return max(ceiling, first.rise) }
            let before = lifted[index - 1], after = lifted[index]
            let t = after.along > before.along ? Float(min(max((along - before.along) / (after.along - before.along), 0), 1)) : 0
            return max(ceiling, before.rise + (after.rise - before.rise) * t)
        }

        /// ELEVATED-ROAD-HEIGHT: how much lower ``dips`` stand it `along`
        /// metres from its first point.
        func dip(at along: Double) -> Float {
            var dip: Float = 0
            for mark in dips { dip = max(dip, min(mark.drop, mark.drop - mark.grade * Float(abs(along - mark.from) - mark.flat))) }
            return dip
        }

        /// ROAD-RAMP-HEIGHT: every ``Map3DRoadBridges/rampSample`` metres
        /// along a piece from its first point, and at its last: how far
        /// along it (`along`), and how far along the link roads from an
        /// open end (`down`) and from the main road (`up`), metres.
        /// Decision 2384: and how much higher than its deck there it is
        /// taken to come down from (`slack`,
        /// ``Map3DRoadBridges/slackMost``), metres.
        struct Ramp: Sendable {
            let samples: [(along: Double, down: Double, up: Double, slack: Float)]
        }

        /// How far along it from its first point level point `p` lies
        /// (at its nearest point), metres.
        func travelled(to p: Map3DBaseMap.Point) -> Double {
            var best = (distance: Double.infinity, along: 0.0)
            var travelled = 0.0
            for (a, b) in zip(points, points.dropFirst()) {
                let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                let on = Map3DRoadBridges.nearest(p, a, b)
                if on.distance < best.distance {
                    best = (on.distance, travelled + ((on.point.x - a.x) * (on.point.x - a.x) + (on.point.z - a.z) * (on.point.z - a.z)).squareRoot())
                }
                travelled += length
            }
            return best.along
        }

        /// The level point `along` metres from its first point, its last
        /// past its end.
        func point(along: Double) -> Map3DBaseMap.Point {
            var travelled = 0.0
            for (a, b) in zip(points, points.dropFirst()) {
                let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                if travelled + length >= along, length > 1e-9 {
                    let t = max(along - travelled, 0) / length
                    return Map3DBaseMap.Point(x: a.x + (b.x - a.x) * t, z: a.z + (b.z - a.z) * t)
                }
                travelled += length
            }
            return points[points.count - 1]
        }
    }

    /// A height a deck must reach (`isFloor`) or keep under at a point,
    /// metres over the sea, giving way at the deck's grade from it.
    struct Bound: Sendable {
        let point: Map3DBaseMap.Point
        let height: Float
        let isFloor: Bool
        /// Decision 873: how far round its point it holds its height
        /// before giving way.
        var flat: Float = 0
        /// Decision 2256: the levels it holds, `nil` for all: a floor, the
        /// bridges of this level and higher (a lower one of the deck
        /// passes under the viaduct the higher rides over); a ceiling,
        /// those lower than this one (which rides over a viaduct itself).
        var level: Int?
    }

    /// Bridges joined end to end, or end to side: one deck.
    struct Deck: Sendable {
        /// Where it crosses over a lower road or the track, and how far
        /// over the ground it stands there, metres: within ``plateau`` of
        /// one, so high, then giving way at its grade. None on a culvert,
        /// over a cutting, or over nothing but water or a ditch: over
        /// water a ``Bound`` holds it up instead (RIVER-BRIDGE-CLEARANCE).
        /// Decision 2384: `base` is the drawn ground at the point itself,
        /// metres over the sea, which `rise` stands on, so the deck runs
        /// level across a hillside.
        let lifts: [(point: Map3DBaseMap.Point, rise: Float, base: Float)]
        let grade: Float
        let bounds: [Bound]
        /// Decision 2256: where a reference says the road stands up on a
        /// viaduct, and how far over the ground it is held there, metres:
        /// within ``controlFlat`` of it, then giving way at its grade, so
        /// it does not come down between two crossings. Never what lifts
        /// it over its own level, nor over what it passes under.
        /// Decision 2384: `base` as on ``lifts``.
        var controls: [(point: Map3DBaseMap.Point, rise: Float, base: Float)] = []
        /// Decision 2384: where it may stand no higher than `height`, metres
        /// over the sea, going up from there at its grade, unless its height
        /// over its own ground is more: where its bridges come down to the
        /// ground, so an end does not stand out over a falling slope, and
        /// where it would stand ``absoluteCap`` up, so it does not climb a
        /// hillside with the ground at that height.
        var limits: [(point: Map3DBaseMap.Point, height: Float)] = []
    }

    /// Where a deck ends with no bridge going on: a road running on from it
    /// ramps down to the ground.
    struct End: Sendable {
        let point: Map3DBaseMap.Point
        /// Level, a metre long, out of the bridge.
        let outward: Map3DBaseMap.Point
        /// Half its road's width with its pavements, metres.
        let half: Float
        /// How far it stands over the ground there, and the grade it falls at.
        let rise: Float
        let grade: Float
        /// Decision 607: how far out it keeps `rise` before it falls,
        /// metres: a road leaving another raised one at a junction stays at
        /// its height while it lies on the other's surface.
        var plateau: Float = 0
        /// Review H4: the segments (road, first point) of the roads on the
        /// ground running on from it (``runOn(from:axis:reach:first:)``):
        /// only they ramp down, not a road beside them.
        var roads: [(road: Int, index: Int)] = []
        /// ROAD-STACK-RAMP: for each of ``roads``, how far along the roads
        /// from the end its first and last points are, metres
        /// (``rampWays(from:axis:reach:first:)``): the ramp comes down by
        /// the way along them, round their bends. Empty: by the way out
        /// along ``outward``, as before.
        var ways: [(from: Double, to: Double)] = []
    }

    var pieces: [Piece] = []
    var decks: [Deck] = []
    var ends: [End] = []
    /// The pieces' segments (piece, first point) and the ends, by the
    /// ``cell`` squares they reach.
    var segments: [Map3DScene.ChunkKey: [(piece: Int, index: Int)]] = [:]
    var endCells: [Map3DScene.ChunkKey: [Int]] = [:]
    /// The roads on the ground, and their segments (road, first point) by
    /// the ``cell`` squares their surfaces reach: what may lie beside a
    /// raised road at its height.
    var grounds: [(kind: Map3DBaseMap.RoadKind, points: [Map3DBaseMap.Point], isRamp: Bool)] = []
    var groundCells: [Map3DScene.ChunkKey: [(road: Int, index: Int)]] = [:]

    /// Decision 391 (續篇二): where a road on the ground crosses the track
    /// on an embankment or in a cutting, the road over it, and the
    /// ``cell`` squares each one's ramps reach.
    var joins: [Join] = []
    var joinCells: [Map3DScene.ChunkKey: [Int]] = [:]
    /// Where a road on the ground passes under an embankment high enough
    /// for it: the bank open over the road for `half` metres along the
    /// track each side of `point` (on the track's middle), a girder over it.
    var openings: [(point: Map3DBaseMap.Point, half: Float)] = []
    /// What each crossing of a road on the ground and the track out of a
    /// tunnel was taken as (``Crossing``), for the tests.
    var crossings: [Crossing: Int] = [:]
    /// Decision 1051: each of them but those along the track, where, for
    /// ``Map3DCrossings``.
    var meetings: [Meeting] = []

    /// Decision 2384: the narrow water under the bridges
    /// (``narrowWater(_:)``), by the ``cell`` squares each stretch reaches:
    /// where no pier stands (``isOverNarrowWater(x:z:within:)``).
    var channels: [Map3DScene.ChunkKey: [Channel]] = [:]

    var isEmpty: Bool { pieces.isEmpty && joins.isEmpty }

    /// Decision 2384: narrow water along a bridge's line from `a` to `b`,
    /// as far as ``channelSide`` each side of it.
    struct Channel: Sendable {
        let a: Map3DBaseMap.Point
        let b: Map3DBaseMap.Point
    }

    /// Decision 391 (續篇二): a road on the ground lifted over the track
    /// where it crosses: at `point`, running along `along` (level, a metre
    /// long), `half` wide each side, its way `height` (metres over the sea,
    /// under its own lift) for `plateau` metres each side of the point
    /// along it, then down at `grade`; `reach` metres along it each way
    /// its ramps end.
    struct Join: Sendable {
        let point: Map3DBaseMap.Point
        let along: Map3DBaseMap.Point
        let half: Float
        let height: Float
        let plateau: Float
        let grade: Float
        let reach: Float
        /// Review H4: the segments of its road and those running on from
        /// it, which alone it lifts.
        var roads: [(road: Int, index: Int)] = []
        /// Decision 1065: for a side street meeting a ramp, signed arc-length
        /// from `point` along each segment of ``roads`` (metres, so it follows
        /// bends smoothly and reaches 0 at ``reach`` even on sloped ground);
        /// `height` is then its rise over the ground at `point`. Empty: a
        /// track-crossing join (deck over its plateau, `height` over the sea).
        var ways: [(from: Double, to: Double)] = []
        /// Decision 1065: whether its plateau is a bridge deck (over the
        /// track, with a girder and piers) or a side street meeting a ramp
        /// on an embankment (retaining walls only).
        var isBridge = true
    }

    /// How a road on the ground meets the track out of a tunnel.
    enum Crossing: Hashable, Sendable {
        /// On the level: a level crossing.
        case level
        /// Under a viaduct or a bridge.
        case underViaduct
        /// Over a cutting deep enough for a train (decision 375's bridge).
        case overDeepCutting
        /// Lifted over a shallower cutting, or over an embankment.
        case overCutting, overEmbankment
        /// Under an embankment high enough for it, the bank open over it.
        case underEmbankment
        /// Along the track (under 30° off it): no join.
        case alongside
    }

    /// The least height of the track's bed over the drawn ground that is an
    /// embankment a road goes over, metres.
    static let embankment: Float = 1

    static let cell: Double = 32
    /// How far apart two bridges' lines may be and be one, metres: the
    /// tiles' 4,096 units to a 2.2 km side, twice.
    static let join: Double = 1.5
    /// Decision 822: how far apart two bridges' edges may run side by side
    /// and be one deck, metres: 華江橋's scooter lanes run 4.6 m off
    /// their carriageways' edges as the map draws them.
    static let alongside: Double = 6
    /// Decision 822: how near a deck's height a road running on from a
    /// deck's end must be to stay on it (``Map3DScene/Builder/levelRun(from:outward:rise:reach:in:)``), metres.
    static let levelGap: Float = 0.5
    /// Decision 822: the longest a road running on from a deck's end stays
    /// on a deck at its height, metres: a run longer is a street under the
    /// viaduct, which stays on the ground (at 300 m, streets under 三重's
    /// viaduct rose to it).
    static let longestLevel: Double = 150
    /// ROAD-RAMP-HEIGHT: how far apart a link road's bridge is looked at
    /// along it, metres.
    static let rampSample: Double = 5
    /// RAMP-GRADE (2026-11-27): the steepest a link road's bridge comes
    /// down at between where it leaves its main road and its open end
    /// (it leaves it where it still lies on the main road's surface only
    /// with room to come down at this; a link drawn beside its main
    /// road, within their widths, comes down only past it; and a lower
    /// level's bridge lifted to a higher one comes down from it at this;
    /// both were twice the road's own grade, ROAD-RAMP-HEIGHT's
    /// `steepestRamp`)
    /// (Japan's 道路構造令 §20: 7 % on a road for 40 km/h, an
    /// interchange ramp's), or its own grade where that is steeper (a
    /// street's). One too short to come down at it from there stands that
    /// much higher at its open end, and the road on from it on the ground
    /// comes down the rest (``Map3DRoadBridges/End``): the map tags only
    /// the viaduct part of a ramp as a bridge, the rest an embankment.
    static func rampGrade(_ kind: Map3DBaseMap.RoadKind) -> Float {
        max(grade(kind), 0.07)
    }
    /// Decision 822 (後來三): the least sine of the angle at which a lower
    /// bridge crosses under a higher one of its deck (20°); less is two
    /// running side by side whose lines the map draws across each other
    /// (ROAD-LAYER-HEIGHT: the lower one lifted to the higher one there).
    static let crossingSine: Double = 0.34
    /// A level of the tiles' `layer` over the one under it, metres: a
    /// storey of a crossing, the rail-3d viaduct's 6 m clear under a 1.8 m
    /// girder less the road's own 1.6 m (`regionTiles`' `B`).
    static let levelRise: Float = 6
    /// Decision 391 (後來, ELEVATED-ROAD-HEIGHT): the first level over the
    /// ground, metres. At a storey (6 m) a road viaduct stood half as high
    /// as the railway's (12 m, ``DemoRealLines/levelStep``) and its link
    /// roads read as slabs on the ground (the owner, 2026-11-18); at 9 m
    /// its piers show and a road under it has 7.4 m clear of the girder.
    /// The slop-taipei elevated decks' `deckTopForLayer` (`build-elevated.mjs`,
    /// MIT, Copyright (c) 2026 Mr.doob): 9 m, then 6 m a level up to L5.
    static let firstLevel: Float = 9
    /// Decision 1790 (ROAD-BRIDGES-SLOP-SYNTHESIS): highest OSM `layer`
    /// stepped up by ``rise(ofLevel:)`` (L4 = 27 m, L5 = 33 m), matching
    /// ``Map3DBaseMap/bridgeLevel(_:)`` and slop-taipei's `deckTopForLayer`.
    static let maxLevel = 5
    /// How far a bridge of the tiles' `layer` `level` (clamped to
    /// `1...maxLevel`) stands over the ground, metres: 9, 15, 21, 27, 33.
    static func rise(ofLevel level: Int) -> Float {
        firstLevel + levelRise * Float(min(max(level, 1), maxLevel) - 1)
    }
    /// A bridge this short is a culvert over a ditch, flat in the road.
    static let culvert: Double = 20
    /// How far from where it crosses a deck keeps its full height,
    /// metres, before it gives way at its grade: so a viaduct over a
    /// street every few hundred metres stays up between them, and what
    /// lifts a point lies within ``Map3DBaseMap/bridgeReach`` of it
    /// (150 m and a first level's 9 m at 5 %, 330 m), so a chunk built
    /// apart raises it as the whole scene does.
    static let plateau: Float = 150
    /// Decision 2384: how far over the ground a deck held level from a
    /// crossing or a reference point uphill may stand, metres, unless it
    /// stood higher by its height over its own ground; and the height over
    /// the ground a deck that stood on its own ground keeps where it is
    /// held level from downhill, metres (the least a parapet's street light
    /// stands at, ``Map3DRoadParapetLamps/lowest``).
    static let absoluteCap: Float = 40
    static let absoluteKeep: Float = 5
    /// Decision 2384: where a deck held level comes back to its height over
    /// the ground, a link road leaving it there would come down by that and
    /// by its own ramp at once (天神's, 10 %): of what it is held higher by,
    /// as much as `slackMost` metres goes on along the link roads, giving
    /// way by `slackGrade`.
    static let slackMost: Float = 1.5
    static let slackGrade: Double = 0.01
    /// The squares a deck's lifts are kept one to, metres.
    static let liftSpacing: Double = 50
    /// RIVER-BRIDGE-CLEARANCE: the squares a deck's holds over water are
    /// kept one to, metres, and how far round each it stays level: so
    /// the deck stays level over the water and gives way from its banks.
    static let wetSquare: Double = 20
    static let wetFlat: Float = 15
    /// RIVER-BRIDGE-CLEARANCE: how far a bridge over water stands over
    /// the drawn ground there (the 64 m grid's, the banks' height),
    /// metres: a river's bridges stand on its levees, some 6 m over the
    /// streets round it, not a storey of a crossing (9 m), whose ramps
    /// ran 50 m further into the riverside streets. A deck crossing a
    /// road or the track too stands as high as that asks.
    static let overWater: Float = 6
    /// RIVER-BRIDGE-CLEARANCE: the least run of water along a bridge,
    /// metres, it is held up over: a street's bridge over a city's
    /// drainage channel (mapped as a river or a canal, 10–40 m across)
    /// crosses it at the street's height, as a real one does; lifted a
    /// level, its ramps ran 150 m into the streets each side.
    static let wideWater: Double = 50

    /// RIVER-BRIDGE-CLEARANCE: of `wet` (``Map3DBaseMap/Bridge/wet``),
    /// the points in runs of ``wideWater`` or more, each point a
    /// ``Map3DBaseMap/wetSpacing`` metres of it.
    static func wideWater(_ wet: [Map3DBaseMap.Point]) -> [Map3DBaseMap.Point] {
        waterRuns(wet).filter { Double($0.count) * Map3DBaseMap.wetSpacing >= wideWater }.flatMap { $0 }
    }

    /// Decision 2384: the longest run of water along a bridge, metres, its
    /// piers stand clear of: a creek or a canal a span or two crosses. Over
    /// a wider one (a river, a strait) they stand in the water, as real
    /// ones do.
    static let narrowWater: Double = 80
    /// Decision 2384: how far each side of a bridge's line its narrow water
    /// is taken to reach, metres: as far as the middle between two
    /// carriageways that share their piers
    /// (``Map3DRoadBridgePiers/twinMergeReach``).
    static let channelSide = Double(Map3DRoadBridgePiers.twinMergeReach) / 2

    /// Decision 2384: of `wet`, the points in runs of ``narrowWater`` or
    /// less, as ``wideWater(_:)`` counts them.
    static func narrowWater(_ wet: [Map3DBaseMap.Point]) -> [Map3DBaseMap.Point] {
        waterRuns(wet).filter { Double($0.count) * Map3DBaseMap.wetSpacing <= narrowWater }.flatMap { $0 }
    }

    /// `wet` cut where two points lie more than a spacing and a half apart.
    static func waterRuns(_ wet: [Map3DBaseMap.Point]) -> [[Map3DBaseMap.Point]] {
        let step = Map3DBaseMap.wetSpacing
        var runs: [[Map3DBaseMap.Point]] = []
        for p in wet {
            if let last = runs.last?.last, ((p.x - last.x) * (p.x - last.x) + (p.z - last.z) * (p.z - last.z)).squareRoot() <= step * 1.5 {
                runs[runs.count - 1].append(p)
            } else {
                runs.append([p])
            }
        }
        return runs
    }

    /// Decision 2384: whether level point (`x`, `z`) lies in narrow water
    /// under a bridge, or within `within` metres of it.
    func isOverNarrowWater(x: Float, z: Float, within: Float) -> Bool {
        guard !channels.isEmpty else { return false }
        let p = Map3DBaseMap.Point(x: Double(x), z: Double(z)), within = Double(within)
        return (channels[Self.key(p.x, p.z)] ?? []).contains { channel in
            let dx = channel.b.x - channel.a.x, dz = channel.b.z - channel.a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 1e-6 else { return false }
            let along = ((p.x - channel.a.x) * dx + (p.z - channel.a.z) * dz) / length
            let across = abs((p.x - channel.a.x) * dz - (p.z - channel.a.z) * dx) / length
            return along >= -within && along <= length + within && across <= Self.channelSide + within
        }
    }
    /// ELEVATED-ROAD-HEIGHT: how near what its deck crosses an end's way
    /// down stops (``Map3DScene/Builder/endDips(into:ends:others:)``),
    /// metres: the road crossed has a width, and the deck stands at its
    /// full height over all of it.
    static let dipClear: Double = 10
    /// Decision 2256 (LINK-DECK-DIP): how much lower than its main road a
    /// link road's bridge may stand while it lies on that road's surface,
    /// metres: a road's crossfall, not a step.
    static let linkStep: Float = 0.1
    /// Decision 2256: how far past its open end a link road's bridge is
    /// looked at for whether its road goes on beside the main road, and how
    /// near the main road's own end it comes down with it, metres.
    static let linkLands: Double = 20
    /// Decision 2342 (LINK-ON-LINK): how far under another road a link
    /// road's bridge lying on its lanes is lifted to it, metres: further is
    /// a storey under it (its girder and what drives there), its own road.
    static let linkStorey: Float = 4.8
    /// Decision 2256: how near a bridge's line a reference point of
    /// ``Map3DRoadOverpassControlPoints`` lies to be on it, and how far
    /// round it the deck stays level, metres (they are some 45 m apart).
    static let controlReach: Double = 8
    static let controlFlat: Float = 35
    /// How far over the rails' bed a road's surface crosses the track
    /// (decision 375's bridge over a cutting: a train and its wires,
    /// ``Map3DTrenches/bridgeDepth``, under the bridge's own girder), and
    /// what a road must leave under a viaduct (the girder, then Taiwan's
    /// 4.6 m clearance for a road).
    /// Decision 375 (後來, ROAD-OVER-TRACK-CLEARANCE): the girder's depth
    /// is the bridge's own and is added. At 6.5 m from the bed to the
    /// road's surface the girder's underside (``Map3DElevatedLook/roadBridge``,
    /// 1.6 m, drawn 0.04 m under the surface) stood 4.5 m over the rails,
    /// under the contact wire (5.2 m).
    static let overTrack: Float = Map3DTrenches.bridgeDepth + Map3DElevatedLook.roadBridge.girderDepth + 0.04
    /// (Decision 407: each viaduct's own girder, ``Map3DTrackCover/Piece/underViaduct``.)
    static let underViaduct: Float = Map3DScene.Builder.girderDepth + 4.6
    /// The longest ramp down from a bridge's end, metres: within
    /// ``Map3DBaseMap/bridgeReach``, so a chunk built apart ramps as the
    /// whole scene. A third level's 21 m at 5 % (360 m while it stood
    /// 18 m, before ELEVATED-ROAD-HEIGHT).
    static let longestRamp: Float = 420
    /// How far past a raised road's edge another road's surface makes the
    /// two one to look at, metres: no parapet or wall between them (the
    /// owner, 2026-10-24: a road's carriageways and link roads, each its
    /// own line on the map, drew a parapet each side).
    static let beside: Float = 1.5
    /// Decision 391 (later, BRIDGE-MIDDLE-PARAPET): how near the middle of
    /// a road another road's line may pass and still be that road itself
    /// (its own deck, drawn along the same points), metres. Each road
    /// apart was any line nearer than its half width and 0.5 m, so two
    /// carriageways drawn overlapping (福岡's city expressway, 6 m apart
    /// at 13 m wide) were each other's own and each kept a parapet in
    /// the middle of the deck (the owner's screenshot, 2026-11-27).
    static let sameLine: Double = 0.3

    /// Decision 391 (後來, HK-ROADS): the most a road bridge's line may turn
    /// from a viaduct's track it meets and be running along it, as a
    /// cosine (30°, as a road on the ground along the track,
    /// ``Crossing/alongside``).
    static let alongTrack: Double = 0.866

    /// Decision 391 (後來, HK-ROADS): whether a road bridge of `level`
    /// from `a` to `b`, meeting the viaduct's `track` where it has `room`
    /// metres under the girder, rides over the track rather than passes
    /// under it: it runs along the track (within ``alongTrack``) and its
    /// own level stands higher than the room under (``levelRise`` a
    /// level). A bridge the railway shares (青馬大橋: the road on the
    /// upper deck, the track under it) meets the track again and again
    /// along it; each was taken as a crossing under the viaduct, and the
    /// road was held down onto the sea for the whole strait.
    static func ridesOver(from a: Map3DBaseMap.Point, to b: Map3DBaseMap.Point, level: Int, track: Map3DTrackCover.Piece, room: Float) -> Bool {
        let dx = b.x - a.x, dz = b.z - a.z
        let tx = Double(track.b.x - track.a.x), tz = Double(track.b.z - track.a.z)
        let lengths = (dx * dx + dz * dz).squareRoot() * (tx * tx + tz * tz).squareRoot()
        guard lengths > 1e-9 else { return false }
        // Decision 375 (後來, ROAD-OVER-TRACK-CLEARANCE): a first-level
        // bridge with room under the girder passes under, kept under it
        // (nothing lies between the ground and the first level, and the
        // viaduct is the level over it). At the first level's 9 m
        // (ELEVATED-ROAD-HEIGHT; 6 m when this was written) the roads
        // under the Danhai light rail's viaduct, 8–9 m of room over them,
        // rode over it, 22 m up and through its trains.
        if level <= 1, room >= 0 { return false }
        // Decision 2256 (ROAD-OVER-LOW-VIADUCT): one crossing the track
        // goes the way nearer its own level: up over the trains or down
        // under the girder. Every one crossing passed under, so 市民大道's
        // viaduct, `layer` 2 and 3, came down from 23 m to 3.6 m under
        // the Wenhu line's low viaduct, hundreds of metres each side.
        guard abs(dx * tx + dz * tz) / lengths >= alongTrack else {
            let over = room + track.underViaduct + overTrack
            return level > 1 && rise(ofLevel: level) - room > over - rise(ofLevel: level)
        }
        return rise(ofLevel: level) > room
    }

    /// The grade a road climbs at onto a bridge (the reference city's
    /// `A`: 5 % on an expressway, 6 % on a main road, 8 % on a street).
    static func grade(_ kind: Map3DBaseMap.RoadKind) -> Float {
        switch kind {
        case .motorway, .trunk: 0.05
        case .primary, .secondary, .tertiary: 0.06
        case .minor, .service: 0.08
        }
    }

    /// Half a road's width with its pavements, metres.
    static func half(_ kind: Map3DBaseMap.RoadKind) -> Float {
        kind.width(ramp: false) / 2 + Map3DScene.Builder.sidewalk(of: kind)
    }

    /// Decision 822: half a road's drawn width, metres: a ramp's own
    /// (``Map3DBaseMap/RoadKind/width(ramp:)``, no pavements), else
    /// ``half(_:)``. A street 7.5 m off a trunk's ramp is not on it
    /// (三重, beside 台北橋's ramp: it rose with the ramp to 2 m under
    /// the deck).
    static func half(_ kind: Map3DBaseMap.RoadKind, ramp: Bool) -> Float {
        ramp ? kind.width(ramp: true) / 2 : half(kind)
    }

    /// The freeway bureau's tallest bridges (data.gov.tw 30616, 國道最高橋梁
    /// 資訊): the deck at its tallest pier, metres over the sea (TWVD2001),
    /// at the motorway bridge OpenStreetMap draws over it (the
    /// bureau gives no position: the point on the bridge whose ground is
    /// the pier's foundation's top, or where it crosses the named river).
    static let tallestFreewayBridges: [(name: String, latitude: Double, longitude: Double, deck: Float)] = [
        ("國六 國姓高架橋 P11", 23.987_28, 120.794_28, 265.55),
        ("國五 烏塗溪橋 P3", 24.988_46, 121.658_69, 165.53),
        ("國五 潭邊高架橋 P3", 25.012_25, 121.644_06, 143.66),
        ("國三 西湖溪橋 PN2", 24.558_42, 120.754_99, 63.72),
        ("國一 泰山林口雙層橋 P328", 25.062_71, 121.394_31, 169.19),
    ]

    /// Review H4: every point of ``grounds`` (road, index), by the ``cell``
    /// squares within ``join`` of it.
    var groundPoints: [Map3DScene.ChunkKey: [(road: Int, index: Int)]] = [:]

    /// Review H4: the segments (road, first point) of the roads on the
    /// ground running on from `start` along level unit `axis`, either way,
    /// that come within `reach` metres of it: the roads `first`, or else
    /// each with a point within ``join`` of `start`, and those met at one
    /// of their ends inside `reach`, each leaving the point it is met at
    /// within 25° of `axis`. A road alongside them that meets them nowhere
    /// is not one, however near (a bridge's ramp and its frontage road).
    func runOn(from start: Map3DBaseMap.Point, axis: Map3DBaseMap.Point, reach: Double, first: [Int] = []) -> [(road: Int, index: Int)] {
        typealias Point = Map3DBaseMap.Point
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        var met = Set(first)
        var frontier = first.isEmpty ? [start] : first.flatMap { road in
            [grounds[road].points[0], grounds[road].points[grounds[road].points.count - 1]].filter { distance($0, start) <= reach }
        }
        var next = 0
        while next < frontier.count {
            let q = frontier[next]
            next += 1
            for (road, index) in groundPoints[Self.key(q.x, q.z)] ?? [] where !met.contains(road) {
                let line = grounds[road].points
                guard distance(line[index], q) <= Self.join else { continue }
                // Each way from it, toward its first point 5 m off (a
                // tile's quantising can leave a stub of a first segment).
                let leaves = [-1, 1].contains { step in
                    var other = index + step
                    while line.indices.contains(other + step), distance(line[other], line[index]) < 5 { other += step }
                    guard line.indices.contains(other) else { return false }
                    let length = distance(line[other], line[index])
                    return length > 0.01 && abs((line[other].x - line[index].x) * axis.x + (line[other].z - line[index].z) * axis.z) / length >= 0.9
                }
                guard leaves else { continue }
                met.insert(road)
                frontier += [line[0], line[line.count - 1]].filter { distance($0, start) <= reach }
            }
        }
        return met.sorted().flatMap { road in
            let line = grounds[road].points, pad = Double(Self.half(grounds[road].kind))
            return (1..<line.count).filter { Self.nearest(start, line[$0 - 1], line[$0]).distance <= reach + pad }.map { (road, $0) }
        }
    }

    /// ROAD-STACK-RAMP (the road audit of 2026-11-29, P0-1): the roads on
    /// the ground running on from `start` along level unit `axis` (as
    /// ``runOn(from:axis:reach:first:)``), each segment with how far along
    /// the roads from `start` its first and last points are, metres:
    /// within `reach` along them, not of `start` in a straight line. A
    /// road met at one of its points goes on from there only the ways it
    /// leaves within 25° of the way the road before it arrived (the first,
    /// of `axis`), so a road curving off the bridge's line keeps its ramp
    /// round the bend; a link road (the tiles' `ramp`) met at any point of
    /// them goes on both ways, so a link leaving a ramp, or meeting a
    /// bridge's end from the side, comes down from the height it meets it
    /// at. Every road had to leave within 25° of `axis` itself, and one
    /// turning more than that lost its ramp at the turn, 7–15 m down at
    /// once (台中's 站區一路, Hong Kong's Cotton Tree Drive, 熊本's
    /// 新代継橋, Rovaniemi's Poromiehentie). The roads `first`, when
    /// given, are met where `start` lies on them. A road ending on a
    /// street between the street's ends, the street running back beside
    /// it (a link merging into it), is not gone on from: the street there
    /// lies on the ground behind it, so the ramp comes down by then
    /// (`merge`, the least way at one; ``merged(_:rise:plateau:merge:)``),
    /// not lifting the street ahead of the merge 4 m over its part behind
    /// (Hong Kong's Garden Road under Cotton Tree Drive).
    func rampWays(from start: Map3DBaseMap.Point, axis: Map3DBaseMap.Point, reach: Double, first: [Int] = [])
        -> (ways: [(road: Int, index: Int, from: Double, to: Double)], merge: Double?) {
        typealias Point = Map3DBaseMap.Point
        func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }
        // Each segment's way at its two points, the least found.
        var found: [Int: [Int: (from: Double, to: Double)]] = [:]
        // The points a walk passed: the way there, the way the road went
        // through it (level, a metre long), the road (none at `start`),
        // and whether it is the road's end.
        var frontier: [(point: Point, way: Double, heading: Point, road: Int?, end: Bool)] = []
        var merge: Double?
        // The way a road leaves its point `index` going `step` (its point
        // 5 m off: a tile's quantising can leave a stub of a segment).
        func heading(_ line: [Point], from index: Int, step: Int) -> Point? {
            var other = index + step
            while line.indices.contains(other + step), distance(line[other], line[index]) < 5 { other += step }
            guard line.indices.contains(other) else { return nil }
            let length = distance(line[other], line[index])
            guard length > 0.01 else { return nil }
            return Point(x: (line[other].x - line[index].x) / length, z: (line[other].z - line[index].z) / length)
        }
        func keep(_ road: Int, _ segment: Int, _ pair: (from: Double, to: Double)) -> Bool {
            if let kept = found[road]?[segment], min(kept.from, kept.to) <= min(pair.from, pair.to) + 1e-6 { return false }
            found[road, default: [:]][segment] = pair
            return true
        }
        // Along `road` from its point `index` (at `way` there) going
        // `step`; `back` metres of the segment behind the point first (a
        // start between its points).
        func walk(_ road: Int, from index: Int, step: Int, way: Double, back: Double = 0) {
            let line = grounds[road].points
            var travelled = way
            var at = index
            if back > 0, line.indices.contains(at - step) {
                let length = distance(line[at - step], line[at])
                _ = keep(road, step > 0 ? at : at - step, step > 0 ? (travelled - length, travelled) : (travelled, travelled - length))
                // Its point there is met as any other (a link it ends at).
                if travelled <= reach, let behind = heading(line, from: at, step: -step) {
                    frontier.append((line[at], travelled, Point(x: -behind.x, z: -behind.z), road, !line.indices.contains(at + step)))
                }
            }
            while line.indices.contains(at + step), travelled <= reach {
                let next = at + step
                let length = distance(line[at], line[next])
                let improved = keep(road, step > 0 ? next : at, step > 0 ? (travelled, travelled + length) : (travelled + length, travelled))
                travelled += length
                at = next
                guard improved else { return }
                if travelled <= reach, let back = heading(line, from: at, step: -step) {
                    frontier.append((line[at], travelled, Point(x: -back.x, z: -back.z), road, !line.indices.contains(at + step)))
                }
            }
        }
        if first.isEmpty {
            frontier = [(start, 0, axis, nil, true)]
        } else {
            for road in first {
                let line = grounds[road].points
                guard line.count >= 2 else { continue }
                var best = (distance: Double.infinity, index: 1, point: line[0])
                for index in 1..<line.count {
                    let on = Self.nearest(start, line[index - 1], line[index])
                    if on.distance < best.distance { best = (on.distance, index, on.point) }
                }
                for (index, step) in [(best.index, 1), (best.index - 1, -1)] {
                    let length = distance(best.point, line[index])
                    guard let out = length > 0.01 ? Point(x: (line[index].x - best.point.x) / length, z: (line[index].z - best.point.z) / length)
                        : heading(line, from: index, step: step), out.x * axis.x + out.z * axis.z >= 0.9 else { continue }
                    walk(road, from: index, step: step, way: best.distance + length, back: length)
                }
            }
        }
        var next = 0
        while next < frontier.count {
            let q = frontier[next]
            next += 1
            for (road, index) in groundPoints[Self.key(q.point.x, q.point.z)] ?? [] where road != q.road {
                let line = grounds[road].points
                let gap = distance(line[index], q.point)
                guard gap <= Self.join else { continue }
                // Between the road's ends, only a link or a road starting
                // there: one crossing it there is a street meeting it.
                let link = grounds[road].isRamp
                let inside = index != 0 && index != line.count - 1
                guard link || q.end || !inside else { continue }
                for step in [-1, 1] {
                    guard let leaves = heading(line, from: index, step: step),
                          link || leaves.x * q.heading.x + leaves.z * q.heading.z >= 0.9 else { continue }
                    if q.road != nil, q.end, !link, inside, let back = heading(line, from: index, step: -step),
                       back.x * q.heading.x + back.z * q.heading.z <= -0.9 {
                        merge = min(merge ?? q.way + gap, q.way + gap)
                        continue
                    }
                    walk(road, from: index, step: step, way: q.way + gap)
                }
            }
        }
        let ways = found.keys.sorted().flatMap { road in
            found[road]!.keys.sorted().compactMap { index -> (road: Int, index: Int, from: Double, to: Double)? in
                let pair = found[road]![index]!
                return min(pair.from, pair.to) <= reach ? (road, index, pair.from, pair.to) : nil
            }
        }
        return (ways, merge)
    }

    /// ROAD-STACK-RAMP: the grade a ramp `rise` metres high falls at from
    /// `plateau` metres out, `grade` or steeper, so it is down where a
    /// road it runs along merges into a street on the ground, `merge`
    /// metres along (``rampWays(from:axis:reach:first:)``); `grade` when
    /// none does within its fall, or one does within 10 m of its plateau
    /// (a merge at the bridge's foot, too steep to come down by).
    static func merged(_ grade: Float, rise: Float, plateau: Float, merge: Double?) -> Float {
        guard let merge, grade > 0 else { return grade }
        let fall = Float(merge) - plateau
        guard fall >= 10, rise / grade > fall else { return grade }
        return rise / fall
    }

    /// ROAD-STACK-RAMP: how far along the roads from `end` level point
    /// `p` lies, metres: on one of its ``End/roads`` (within half its
    /// drawn width and half a metre, and running within 25° of `along`
    /// when given), the least; `nil` on none. Only on the road on the
    /// ground nearest `p`: a street drawn beside a ramp (a frontage road
    /// meeting it at its foot), its surface overlapping the ramp's, stays
    /// on the ground, as review H4 has it, not lifted where the two
    /// overlap and dropped where they part (台中's 站區一路, 3–8 m).
    func rampWay(_ end: End, at p: Map3DBaseMap.Point, along: (x: Double, z: Double)?) -> Double? {
        wayAlong(end.roads, ways: end.ways, at: p, along: along)
    }

    /// ROAD-STACK-RAMP & decision 1065: how far along `roads` (whose segments
    /// carry signed distances `ways` from the ramp's or side-street join's
    /// origin) `p` lies, metres, if `p` is on one of them and it is the
    /// nearest road running along `along` there.
    func wayAlong(_ roads: [(road: Int, index: Int)], ways: [(from: Double, to: Double)],
                  at p: Map3DBaseMap.Point, along: (x: Double, z: Double)?) -> Double? {
        // The nearest road on the ground running along `along` there, and the
        // closest alignment within 0.25 m of it so a road crossing at 10°–25°
        // does not pick up the other road's height at the crossing point.
        let cell = groundCells[Self.key(p.x, p.z)] ?? []
        var nearest = Double.infinity
        for (number, index) in cell {
            let line = grounds[number].points
            let a = line[index - 1], b = line[index]
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 1e-6 else { continue }
            if let along, abs(dx * along.x + dz * along.z) / length < 0.9 { continue }
            nearest = min(nearest, Self.nearest(p, a, b).distance)
        }
        var bestDot = 0.0
        if let along {
            for (number, index) in cell {
                let line = grounds[number].points
                let a = line[index - 1], b = line[index]
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 1e-6 else { continue }
                let dot = abs(dx * along.x + dz * along.z) / length
                guard dot >= 0.9, Self.nearest(p, a, b).distance <= nearest + 0.25 else { continue }
                bestDot = max(bestDot, dot)
            }
        }
        var best: Double?
        for (segment, way) in zip(roads, ways) {
            let road = grounds[segment.road], a = road.points[segment.index - 1], b = road.points[segment.index]
            let dx = b.x - a.x, dz = b.z - a.z, squared = dx * dx + dz * dz
            guard squared > 1e-9 else { continue }
            let off = Self.nearest(p, a, b).distance
            guard off <= Double(Self.half(road.kind, ramp: road.isRamp)) + 0.5, off <= nearest + 0.25 else { continue }
            if let along {
                let dot = abs(dx * along.x + dz * along.z) / squared.squareRoot()
                guard dot >= 0.9, dot >= bestDot - 0.005 else { continue }
            }
            let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / squared, 0), 1)
            let here = abs(way.from + (way.to - way.from) * t)
            best = min(best ?? here, here)
        }
        return best
    }

    /// Review H4: whether level point `p` is on one of `roads`' segments
    /// (within half its drawn width, ``half(_:ramp:)``, and half a metre).
    func isOn(_ p: Map3DBaseMap.Point, _ roads: [(road: Int, index: Int)]) -> Bool {
        roads.contains { segment in
            let line = grounds[segment.road].points
            let road = grounds[segment.road]
            return Self.nearest(p, line[segment.index - 1], line[segment.index]).distance <= Double(Self.half(road.kind, ramp: road.isRamp)) + 0.5
        }
    }

    static func key(_ x: Double, _ z: Double) -> Map3DScene.ChunkKey {
        Map3DScene.ChunkKey(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
    }

    /// The nearest point to `p` of the segment from `a` to `b`, and how
    /// far it is.
    static func nearest(_ p: Map3DBaseMap.Point, _ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> (point: Map3DBaseMap.Point, distance: Double) {
        let dx = b.x - a.x, dz = b.z - a.z, squared = dx * dx + dz * dz
        let t = squared > 0 ? min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / squared, 0), 1) : 0
        let on = Map3DBaseMap.Point(x: a.x + dx * t, z: a.z + dz * t)
        return (on, ((p.x - on.x) * (p.x - on.x) + (p.z - on.z) * (p.z - on.z)).squareRoot())
    }

    /// Where the segments from `a` to `b` and `c` to `d` cross, as a share
    /// of the first, if they do.
    static func crossing(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point, _ c: Map3DBaseMap.Point, _ d: Map3DBaseMap.Point) -> Double? {
        let r = (x: b.x - a.x, z: b.z - a.z), s = (x: d.x - c.x, z: d.z - c.z)
        let denominator = r.x * s.z - r.z * s.x
        guard abs(denominator) > 1e-9 else { return nil }
        let t = ((c.x - a.x) * s.z - (c.z - a.z) * s.x) / denominator
        let u = ((c.x - a.x) * r.z - (c.z - a.z) * r.x) / denominator
        return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? t : nil
    }
}
