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
        /// A road beside a platform or a station building (phase 3).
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
