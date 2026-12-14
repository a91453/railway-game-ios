import GameCore

// Decision 1051: where a road meets the track, registered and ruled in one
// place.
//
// Who gives way where a road meets the track was worked out in three
// files, each its own way: a road over a cutting or lifted over an
// embankment, under a viaduct or through an opened bank
// (``Map3DScene/Builder/addJoins(of:into:)``, decision 391); a road over a
// trench deep enough for a train (``Map3DScene/Builder/bridgesTrench(at:along:)``,
// decision 375); a road on the level, a level crossing
// (``Map3DScene/Builder/addRealLevelCrossings()``, decisions 263 and 941).
// The rulings are here now, each as it was
// (``Map3DCrossings/roadMeetsTrack(sine:viaduct:bed:ground:roadLift:inTrench:)``,
// ``Map3DScene/Builder/bridgesTrench(at:along:)``), and every crossing a
// scene lays is registered (``Map3DScene/Builder/LayerStates/crossings``):
// what meets what, where, at which heights, and which of the two gave way.
// Nothing reads the register to draw yet, so nothing drawn changed; the
// later phases of the height plan register and rule here the crossings
// still decided nowhere (a pier on a road, the clearance under the track,
// a road beside a platform, the tram in its street) and read them back.

/// Decision 1051: the crossings of roads and the track in a scene, by
/// where they are.
struct Map3DCrossings: Sendable {
    /// What meets what.
    enum Kind: Hashable, Sendable, CaseIterable {
        /// A road over the rails on the level.
        case levelCrossing
        /// A road under the track: under a viaduct or a bridge, or
        /// through an embankment opened over it.
        case roadUnderTrack
        /// A road over the track: over a cutting deep enough, or lifted
        /// over a shallower one or an embankment.
        case roadOverTrack
        /// A viaduct's pier standing on a road (registered from phase 2b
        /// of the height plan).
        case pierOnRoad
        /// A road beside a platform or a station building (phase 3);
        /// registered from decision 1434 beside the platforms laid on
        /// the ground (``Map3DScene/Builder/registerRoadsBesidePlatforms(_:)``).
        case roadBesidePlatform
        /// A tram's rails in a road's surface (phase 2b).
        case tramOnRoad
    }

    /// Which of the two was moved to make room for the other.
    enum Gives: Hashable, Sendable {
        /// The road: lifted onto the rails, onto a deck over the track.
        case road
        /// The track: its embankment opened over the road.
        case rail
        /// Neither: each at its own height already clears the other.
        case neither
    }

    /// One crossing.
    struct Crossing: Sendable {
        let kind: Kind
        /// Where, level, in scene metres.
        let point: Map3DBaseMap.Point
        /// The rails' height there, metres over the sea.
        let rail: Float
        /// The drawn ground's there.
        let ground: Float
        let gives: Gives
        /// How decision 391 took it, where it ruled it.
        let how: Map3DRoadBridges.Crossing?
    }

    private(set) var crossings: [Crossing] = []
    /// ``crossings`` by the ``Map3DRoadBridges/cell`` squares they are in.
    private(set) var cells: [Map3DScene.ChunkKey: [Int]] = [:]

    var isEmpty: Bool { crossings.isEmpty }

    /// Registers `crossing`.
    mutating func register(_ crossing: Crossing) {
        cells[Map3DRoadBridges.key(crossing.point.x, crossing.point.z), default: []].append(crossings.count)
        crossings.append(crossing)
    }

    /// Registers decision 391's rulings of where the roads on the ground
    /// meet the track (``Map3DRoadBridges/meetings``): all but those on
    /// the level (a level crossing is registered where it is laid,
    /// ``register(levelCrossing:ground:)``, and not every such meeting
    /// gets one) and those along it.
    mutating func register(meetings: [Map3DRoadBridges.Meeting]) {
        for meeting in meetings {
            let kind: Kind, gives: Gives
            switch meeting.crossing {
            case .level, .alongside: continue
            case .underViaduct: (kind, gives) = (.roadUnderTrack, .neither)
            case .underEmbankment: (kind, gives) = (.roadUnderTrack, .rail)
            case .overDeepCutting: (kind, gives) = (.roadOverTrack, .neither)
            case .overCutting, .overEmbankment: (kind, gives) = (.roadOverTrack, .road)
            }
            register(Crossing(kind: kind, point: meeting.point, rail: meeting.rail, ground: meeting.ground, gives: gives, how: meeting.crossing))
        }
    }

    /// Registers level crossing `crossing`, laid over `ground`.
    mutating func register(levelCrossing crossing: Map3DLevelCrossing, ground: Float) {
        register(Crossing(kind: .levelCrossing, point: Map3DBaseMap.Point(x: Double(crossing.point.x), z: Double(crossing.point.z)),
                          rail: crossing.point.y, ground: ground, gives: .road, how: nil))
    }

    /// The crossings within `within` metres of level point `p`, nearest
    /// first, of `kinds`.
    func near(_ p: Map3DBaseMap.Point, within: Double, kinds: Set<Kind> = Set(Kind.allCases)) -> [Crossing] {
        let low = Map3DRoadBridges.key(p.x - within, p.z - within), high = Map3DRoadBridges.key(p.x + within, p.z + within)
        var found: [(distance: Double, crossing: Crossing)] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                for index in cells[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let crossing = crossings[index]
                    guard kinds.contains(crossing.kind) else { continue }
                    let dx = crossing.point.x - p.x, dz = crossing.point.z - p.z, distance = (dx * dx + dz * dz).squareRoot()
                    if distance <= within { found.append((distance, crossing)) }
                }
            }
        }
        return found.sorted { $0.distance < $1.distance }.map(\.crossing)
    }

    /// How many of `kind` there are.
    func count(_ kind: Kind) -> Int { crossings.reduce(0) { $0 + ($1.kind == kind ? 1 : 0) } }

    /// Decision 1434: how far at most a road's bed stands off a
    /// platform's back edge for the road to be beside it, metres: a
    /// footway or a fence's room. No more than the 4 m
    /// ``Map3DRoadBed/cells`` reach past each bed, so the one square a
    /// point of the edge is in lists every road beside it.
    static let besidePlatform: Double = 3
    /// Decision 1434: how far apart a platform's back edge is looked at,
    /// metres, at most.
    static let besideStep: Double = 4
    /// Decision 1434: how far apart along a platform one road beside it
    /// is registered, metres, at least: once where it comes beside it
    /// and again at the first point looked at this far on (no more than
    /// ``besideStep`` further), so ``near(_:within:kinds:)`` finds it
    /// within this of any point along it.
    static let besideSpacing: Double = 20
    /// Decision 1434: the sine of the angle under which a road runs
    /// along a platform, as decision 391 takes a road along the track
    /// (``roadMeetsTrack(sine:viaduct:bed:ground:roadLift:inTrench:)``);
    /// one more across it meets the track, and is registered as that.
    static let besideSine: Double = 0.5

    /// Decision 391 (續篇二), moved here as it was from
    /// ``Map3DScene/Builder/addJoins(of:into:)``: how a road on the ground
    /// meets the track out of a tunnel, crossing it at `sine` of the
    /// angle between them, the track on a viaduct or not, its bed's top at
    /// `bed` over the sea and the drawn ground at `ground` there, the
    /// road's own lift `roadLift`; `inTrench` whether a trench holds the
    /// crossing (asked only when it counts).
    static func roadMeetsTrack(sine: Float, viaduct: Bool, bed: Float, ground: Float, roadLift: Float,
                               inTrench: () -> Bool) -> Map3DRoadBridges.Crossing {
        guard sine >= 0.5 else { return .alongside }
        if viaduct { return .underViaduct }
        // TestFlight 113.1's crash: a height that is no number crosses
        // nothing.
        guard bed.isFinite, ground.isFinite else { return .level }
        if bed <= ground - Map3DRoadBridges.overTrack { return .overDeepCutting }
        // A cutting's piece whose bed stands over the ground (no rim to
        // reach) is taken as on the ground below, as an embankment or on
        // the level (TestFlight 113.1's crash).
        if trenchRim(bed: bed, ground: ground) > 0, inTrench() { return .overCutting }
        guard bed - ground >= Map3DRoadBridges.embankment else { return .level }
        // Room under it: the bank opens over the road.
        return bed - ground >= Map3DRoadBridges.underViaduct + roadLift ? .underEmbankment : .overEmbankment
    }

    /// How far a trench's rim reaches from the rails' middle where the
    /// bed's top is `bed` over the sea and the drawn ground `ground`:
    /// its floor's reach, then 1 : 1 up.
    static func trenchRim(bed: Float, ground: Float) -> Float {
        Map3DTrenches.floorReach + ground - bed + Map3DTrenches.floorDrop
    }
}

extension Map3DRoadBridges {
    /// Decision 1051: where a road on the ground met the track out of a
    /// tunnel more than 30° off it, as decision 391 ruled it
    /// (``Map3DScene/Builder/addJoins(of:into:)``): the rails' height
    /// and the drawn ground's there.
    struct Meeting: Sendable {
        let crossing: Crossing
        let point: Map3DBaseMap.Point
        let rail: Float
        let ground: Float
    }
}

extension Map3DScene.Builder {
    /// Decision 375: whether a road running along `along` (level) at level
    /// point `p` bridges the trench there: across it (more than 30° off
    /// the track) and over a trench deep enough for a train.
    /// Decision 1051: moved here as it was from `Map3DTrench.swift`.
    mutating func bridgesTrench(at p: Map3DBaseMap.Point, along: (x: Double, z: Double)) -> Bool {
        let trenches = trackCover.trenches
        guard let index = trenches.piece(at: p) else { return false }
        let piece = trenches.pieces[index]
        let crossing = abs(Double(piece.along.x) * along.x + Double(piece.along.z) * along.z)
        return crossing < 0.86
            && drawnGround(x: Float(p.x), z: Float(p.z)) - piece.floor - Map3DTrenches.floorDrop >= Map3DTrenches.bridgeDepth
    }

    /// Decision 375: whether the road from `a` to `b` bridges a trench
    /// anywhere along it (looked at every 2 m).
    mutating func bridgesTrench(from a: Map3DBaseMap.Point, to b: Map3DBaseMap.Point) -> Bool {
        guard !trackCover.trenches.isEmpty else { return false }
        let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
        guard length > 0.01, !trackCover.trenches.pieces(minX: min(a.x, b.x), minZ: min(a.z, b.z), maxX: max(a.x, b.x), maxZ: max(a.z, b.z)).isEmpty
        else { return false }
        let along = (x: dx / length, z: dz / length), steps = max(1, Int((length / 2).rounded(.up)))
        return (0...steps).contains { step in
            let t = Double(step) / Double(steps)
            return bridgesTrench(at: Map3DBaseMap.Point(x: a.x + dx * t, z: a.z + dz * t), along: along)
        }
    }

    /// Decision 375: whether level point `p` is in a trench that a road
    /// running along `along` there gives way to (does not bridge).
    mutating func givesWay(at p: Map3DBaseMap.Point, along: (x: Double, z: Double)) -> Bool {
        trackCover.trenches.piece(at: p) != nil && !bridgesTrench(at: p, along: along)
    }

    /// Decision 1434 (height plan, phase B7): registers the roads on the
    /// ground beside `platforms` laid on the ground
    /// (``Map3DCrossings/Kind/roadBesidePlatform``): each road with a bed
    /// (``Map3DRoadBed``) running along a platform's back edge (the side
    /// away from its track) within ``Map3DCrossings/besidePlatform`` of
    /// it, where it comes beside it and every
    /// ``Map3DCrossings/besideSpacing`` along it, at the edge's point;
    /// `rail` the height of the platform's line there (the rails' beside
    /// ordinary track; a guideway's or a tram stop's line raised as it
    /// is laid), `ground` the road's bed (``roadGround(at:along:onDeck:beyond:)``),
    /// neither having given way. Not an island's half (its back edge is
    /// the other half's), not one on a viaduct or a bridge or in a
    /// tunnel, and not a road on a bridge. Only registered: nothing
    /// drawn changes.
    mutating func registerRoadsBesidePlatforms(_ platforms: ArraySlice<LaidPlatform>) {
        guard !state.roadBed.isEmpty else { return }
        for platform in platforms where platform.structure == .surface && !platform.island && !platform.onDeck && platform.line.count > 1 {
            let line = platform.line, across = Map3DMesh.acrossDirections(line)
            let side: Float = platform.offset >= 0 ? 1 : -1
            let back = platform.offset + side * platform.width / 2
            // Each road's last registration along the edge and where it
            // was last seen beside it, metres along.
            var runs: [Int: (registered: Double, seen: Double)] = [:]
            var travelled = 0.0, started = false
            for index in 1..<line.count {
                let a = line[index - 1] + across[index - 1] * back, b = line[index] + across[index] * back
                let dx = Double(b.x - a.x), dz = Double(b.z - a.z), length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                let way = (x: dx / length, z: dz / length)
                let steps = max(1, Int((length / Map3DCrossings.besideStep).rounded(.up)))
                for step in (started ? 1 : 0)...steps {
                    let t = Double(step) / Double(steps), at = travelled + length * t
                    let q = Map3DBaseMap.Point(x: Double(a.x) + dx * t, z: Double(a.z) + dz * t)
                    // The nearest piece of each road beside it here.
                    var beside: [Int: (on: Map3DBaseMap.Point, way: (x: Double, z: Double), gap: Double)] = [:]
                    for (number, segment) in state.roadBed.cells[Map3DRoadBed.key(q.x, q.z)] ?? [] {
                        let piece = state.roadBed.pieces[number]
                        guard !piece.onBridge else { continue }
                        let c = piece.points[segment - 1], d = piece.points[segment]
                        let rx = d.x - c.x, rz = d.z - c.z, run = (rx * rx + rz * rz).squareRoot()
                        guard run > 0.01, abs(rx * way.z - rz * way.x) / run < Map3DCrossings.besideSine else { continue }
                        let near = Map3DRoadBridges.nearest(q, c, d), gap = near.distance - piece.half
                        guard gap <= Map3DCrossings.besidePlatform, beside[number].map({ gap < $0.gap }) ?? true else { continue }
                        beside[number] = (on: near.point, way: (x: rx / run, z: rz / run), gap: gap)
                    }
                    for (number, found) in beside.sorted(by: { $0.key < $1.key }) {
                        if let last = runs[number], at - last.seen <= Map3DCrossings.besideStep + 0.01,
                           at - last.registered < Map3DCrossings.besideSpacing {
                            runs[number] = (registered: last.registered, seen: at)
                            continue
                        }
                        runs[number] = (registered: at, seen: at)
                        let ground = roadGround(at: found.on, along: found.way, onDeck: false)
                        state.crossings.register(Map3DCrossings.Crossing(kind: .roadBesidePlatform, point: q, rail: a.y + (b.y - a.y) * Float(t),
                                                                         ground: ground, gives: .neither, how: nil))
                    }
                }
                travelled += length
                started = true
            }
        }
    }

    /// Decision 1051: registers the level crossings of `crossings` laid
    /// (``Map3DStreets``, ``addRealLevelCrossings()``), each over the
    /// drawn ground there.
    mutating func registerLevelCrossings(_ crossings: ArraySlice<Map3DLevelCrossing>) {
        for crossing in crossings {
            let pt = Map3DBaseMap.Point(x: Double(crossing.point.x), z: Double(crossing.point.z))
            state.crossings.register(levelCrossing: crossing, ground: roadGround(at: pt, onDeck: false))
        }
    }
}
