import Foundation
import GameCore
import Map3DMeshData

/// Decision 1912: a railway level crossing's warning post, its boom and its
/// relay cabinet, each near and from afar, from the local studio's
/// `rail-crossing-signal-kit-2026-12` (revision 3, lessons in
/// `docs/studio/lessons/rail-crossing-signal-kit.md`), in place of decision
/// 929's post and boom: a concrete foot, a post in yellow and black with a
/// crossbuck and two horns on top, two red lamps side by side under hoods,
/// the boom's machine, a boom of eight yellow and black lengths with its
/// counterweight, and a grey cabinet on a plinth. Written in with
/// `tools/train-models/glb_to_swift.py --centimetres`
/// (``Map3DCrossingGateMesh``), so read at ``perMetre``.
///
/// The models' own space: metres, +x the way the lowered boom reaches
/// (across the street), +y towards the traffic coming (the lamps' faces),
/// +z up; the post's origin under the middle of its foot, the boom's at
/// its pivot, the boom along +x; the cabinet's under its middle, its door
/// to +y.
enum Map3DCrossingGate {
    /// The three models, by their names in ``Map3DModelPack``: the boom
    /// first, where decision 941 put it.
    enum Unit: String, CaseIterable, Sendable {
        case boom = "crossing-boom"
        case post = "crossing-post"
        case relayBox = "crossing-relay-box"

        /// Its version from afar's.
        var farName: String { rawValue + "-far" }
    }

    /// The mesh's coordinates are whole centimetres
    /// (`glb_to_swift.py --centimetres`), not the usual millimetres: read
    /// at the default they would be a tenth of their size.
    static let perMetre: Float = 100

    /// The colours of the mesh's palette indices, in the order given to
    /// `glb_to_swift.py`: barrierYellow, barrierBlack, barrierRed, steel,
    /// concrete, hallWalls0, tymetroRoof, slateRoofTile, rail. The black
    /// and the red are the crossings' own of decision 263 (a shade off the
    /// studio's `dark` and `lantern`): the look keeps those two as they are
    /// (``Map3DLook/functional``) and would pale the others.
    static let meshPalette: [UInt32] = [
        Map3DScene.Builder.barrierYellow, Map3DScene.Builder.barrierBlack, Map3DScene.Builder.barrierRed, Map3DPalette.steel,
        Map3DPalette.concrete, Map3DPalette.hallWalls[0], Map3DPalette.tymetroRoof, Map3DPalette.slateRoofTile, Map3DPalette.rail,
    ]

    /// How far off, metres, each model gives way to its version from afar:
    /// some 7 of the screen's pixels to a metre on a phone, where the two
    /// look the same. A post by its chunk's distance
    /// (``Map3DPropLOD/Table``), a boom by its crossing's; either post
    /// takes either boom.
    static let farDistance: Float = 200

    /// The boom's pivot on the post, in the post's space.
    static let pivot = Map3DPoint(0.14, -0.27, 1)
    /// Phase 4b: exact left and right red warning lamp lens centres on ``post``
    /// in post space (+x across street, +y facing traffic slightly proud of the
    /// lens at y = 0.21, +z up).
    static let leftLamp = Map3DPoint(-0.215, 0.27, 2.75)
    static let rightLamp = Map3DPoint(0.215, 0.27, 2.75)

    /// World position of the gate post's left or right warning lamp.
    static func lampPosition(at foot: Map3DPoint, reach: Map3DPoint, facing: Map3DPoint, left: Bool) -> Map3DPoint {
        let local = left ? leftLamp : rightLamp
        return foot + reach * local.x + facing * local.y + Map3DPoint(0, local.z, 0)
    }

    static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? unit.farName : unit.rawValue
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: perMetre)
    }

    /// Each unit's model and its version from afar, for ``Map3DModelPack``,
    /// in the look of the city round them (``Map3DLook/restyle(_:)``, which
    /// keeps their black and red).
    static var drawn: [Map3DModelPack.Model] {
        Unit.allCases.flatMap { [model($0), model($0, far: true)] }.compactMap { $0.map(Map3DLook.restyle) }
    }

    /// Decision 941: the boom's model in the pack.
    static let boomName = Unit.boom.rawValue

    /// The boom's model of `pack` for a crossing `distance` metres off, and
    /// its own length; `nil` if `pack` has none.
    static func boom(in pack: Map3DModelPack, distance: Float) -> (model: Int, length: Float)? {
        guard let near = pack.index(of: boomName) else { return nil }
        let model = distance > farDistance ? pack.index(of: Unit.boom.farName) ?? near : near
        let length = pack.models[model].maximum.x
        return length > 0 ? (model, length) : nil
    }

    /// The boom's transform, column by column (the shader's), at `foot`
    /// with the post's `reach` and `facing`, `closed` from 0 (raised,
    /// upright) to 1 (lowered, level across the street), drawn `stretch`
    /// times its own length.
    static func boomTransform(at foot: Map3DPoint, reach: Map3DPoint, facing: Map3DPoint, closed: Float, stretch: Float = 1) -> [Float] {
        let up = Map3DPoint(0, 1, 0), angle = (1 - min(max(closed, 0), 1)) * Float.pi / 2
        let x = (reach * cos(angle) + up * sin(angle)) * stretch, z = up * cos(angle) - reach * sin(angle)
        let origin = foot + reach * pivot.x + facing * pivot.y + up * pivot.z
        return [x.x, x.y, x.z, 0, facing.x, facing.y, facing.z, 0, z.x, z.y, z.z, 0, origin.x, origin.y, origin.z, 1]
    }
}

/// Decision 941: when a level crossing's booms come down and go up, from
/// the reference's `crossingState` (`a91453/railway-reference-private`
/// `Railway/rail-reference/regions/taiwan/source/rail-3d/garage-scenes/crossing-cycle.js`):
/// the bells start 6 s before the train's front is 3.5 m from the road,
/// the booms come down over the next 2 s from 4 s before, so they are
/// down 2 s before it arrives, and stay down until its last car is 3.5 m
/// past, then 0.8 s more, and rise over 2.2 s. Seconds as the map shows
/// the trains moving, metres in the scene.
enum Map3DCrossingCycle {
    static let margin: Float = 3.5
    static let bells: Float = 6
    static let lowers: Float = 4
    static let lowering: Float = 2
    static let holds: Float = 0.8
    static let raises: Float = 3
    /// The least speed a train is taken at, metres a second: one standing
    /// on the crossing holds the booms down, one standing off it does not
    /// (the reference's trains never stand).
    static let slowest: Float = 0.5

    struct State: Equatable, Sendable {
        /// Seconds since the front came within ``margin`` of the road
        /// (below 0: until it does), and since the last car got
        /// ``margin`` past it.
        let arrival: Float
        let clear: Float
        /// The booms, 0 up, 1 down.
        let closed: Float
        let bells: Bool
        let occupied: Bool
    }

    /// The reference's `smooth`: smoothstep on 0...1.
    static func smooth(_ x: Float) -> Float {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// A train whose middle is `centre` metres past the crossing (below 0:
    /// short of it), `length` metres long, at `speed` metres a second.
    static func state(centre: Float, length: Float, speed: Float) -> State {
        let speed = max(speed, slowest)
        let arrival = (centre + length / 2 + margin) / speed, clear = (centre - length / 2 - margin) / speed
        var closed: Float = 0
        if arrival >= -lowers, clear <= holds {
            closed = smooth((arrival + lowers) / lowering)
        } else if clear > holds, clear < raises {
            closed = 1 - smooth((clear - holds) / (raises - holds))
        }
        return State(arrival: arrival, clear: clear, closed: closed, bells: arrival >= -bells && clear < raises,
                     occupied: arrival >= 0 && clear <= 0)
    }
}

/// Decision 941: each level crossing's two booms near the camera, as the
/// trains near it put them (``Map3DCrossingCycle``), drawn with the
/// trains (``Map3DTrains/Frame/instances``).
enum Map3DCrossingBooms {
    /// How far from the eye booms are drawn, metres: as far as the
    /// crossing's barriers are (``Map3DScene/Builder/Target/near``).
    static let reach: Float = 700
    /// A train is on a crossing's track when its middle is within this of
    /// the track's line across it (past its outermost tracks), metres,
    /// level with it within ``height``, and running along it.
    static let beside: Float = 3
    static let height: Float = 3
    static let along: Float = 0.8

    /// The boom's length over `crossing`'s street, metres: the reference's
    /// `Math.max(3, 2 * hw)`, the carriageway's width, so lowered it
    /// closes the whole street, not one lane (the studio's boom is 4 m).
    static func boomLength(_ crossing: Map3DLevelCrossing) -> Float {
        max(3, crossing.kind.width(ramp: false))
    }

    /// How far down `crossing`'s booms are and whether its warning bells /
    /// alternating red lamps are active for `heads`: the most closed and OR of
    /// `bells` across every train on its track. Decision 1901: none of it
    /// over a light rail's track.
    static func crossingState(_ crossing: Map3DLevelCrossing, heads: [Map3DTrains.Head]) -> (closed: Float, bells: Bool) {
        guard !crossing.isLightRail else { return (0, false) }
        return heads.reduce((closed: Float(0), bells: false)) { acc, head in
            guard let middle = head.middle, abs(middle.y - crossing.point.y - Map3DScene.railLift) < height || abs(middle.y - crossing.point.y) < height,
                  let way = Map3DPoint(head.forward.x, 0, head.forward.z).normalized,
                  abs(way.dot(crossing.trackWay)) >= along else { return acc }
            let offset = Map3DPoint(middle.x - crossing.point.x, 0, middle.z - crossing.point.z)
            let side = abs(offset.x * way.z - offset.z * way.x)
            guard side <= crossing.spread / 2 + beside else { return acc }
            let s = Map3DCrossingCycle.state(centre: offset.dot(way), length: head.length, speed: head.speed)
            return (max(acc.closed, s.closed), acc.bells || s.bells)
        }
    }

    /// How far down `crossing`'s booms are for `heads`: the most any
    /// train on its track puts them.
    static func closed(_ crossing: Map3DLevelCrossing, heads: [Map3DTrains.Head]) -> Float {
        crossingState(crossing, heads: heads).closed
    }

    /// The booms of `crossings` within ``reach`` of `eye` as `heads` put
    /// them, as instances of `pack`'s boom.
    static func instances(_ crossings: [Map3DLevelCrossing], heads: [Map3DTrains.Head], pack: Map3DModelPack, eye: Map3DPoint) -> [Map3DInstance] {
        var placed: [Map3DInstance] = []
        for crossing in crossings {
            let distance = (crossing.point - eye).length
            guard distance < reach + crossing.rampEnd, let (model, own) = Map3DCrossingGate.boom(in: pack, distance: distance) else { continue }
            let closed = closed(crossing, heads: heads)
            for (end, foot) in crossing.gateFeet {
                let transform = Map3DCrossingGate.boomTransform(at: foot, reach: crossing.across * end, facing: crossing.along * end, closed: closed,
                                                                stretch: boomLength(crossing) / own)
                placed.append(Map3DInstance(model: model, transform: transform, stripe: (0, 0, 0)))
            }
        }
        return placed
    }

    /// Phase 4b: emits budget-governed level crossing booms and 1 Hz alternating
    /// red warning lamp glows (`frame.lamps`) when a train triggers `bells`.
    /// Under `.off` (Reduce Motion / critical heat) booms hold their raised rest
    /// pose and lamps do not flash; under `.railwayOnly` and higher they animate
    /// within the per-frame part and triangle budget (nearest crossings first).
    @discardableResult
    static func add(
        to frame: inout Map3DTrains.Frame,
        crossings: [Map3DLevelCrossing],
        pack: Map3DModelPack,
        eye: Map3DPoint,
        second: Double,
        lit: Bool,
        budget: Map3DMicroAnim.Budget
    ) -> Map3DMicroAnim.FrameUsage {
        var usage = Map3DMicroAnim.FrameUsage()
        guard !crossings.isEmpty, Map3DCrossingGate.boom(in: pack, distance: 0) != nil else { return usage }
        let allowsMotion = budget.allowsMotion(of: .railwayFunctional)
        let animReach = Map3DTurningPart.Category.railwayFunctional.animReach * max(budget.reachScale, 0)
        // 1 Hz full cycle (0.5 s left, 0.5 s right), authentic to TRA crossings.
        let leftOn = (Int(floor(second * 2)) & 1) == 0
        let nearby = crossings.enumerated().compactMap { index, crossing -> (index: Int, distance: Float, crossing: Map3DLevelCrossing)? in
            let distance = (crossing.point - eye).length
            guard distance < reach + crossing.rampEnd else {
                usage.culledParts += crossing.gateFeet.count
                return nil
            }
            return (index, distance, crossing)
        }.sorted { a, b in
            a.distance != b.distance ? a.distance < b.distance : a.index < b.index
        }
        for entry in nearby {
            let crossing = entry.crossing
            guard let (model, own) = Map3DCrossingGate.boom(in: pack, distance: entry.distance) else { continue }
            let parts = crossing.gateFeet.count
            let assemblyTris = parts * pack.models[model].triangleCount
            let inAnimRange = entry.distance < animReach + crossing.rampEnd
            let state = allowsMotion && inAnimRange ? crossingState(crossing, heads: frame.heads) : (closed: Float(0), bells: false)
            let isMoving = state.closed > 0 || state.bells
            let canAnimate = allowsMotion && inAnimRange && (!isMoving || (
                usage.activeParts + parts <= budget.maxActiveParts
                && usage.activeTriangles + assemblyTris <= budget.maxTriangles
            ))
            let closed: Float = canAnimate ? state.closed : 0
            let bells: Bool = canAnimate && state.bells
            if canAnimate && isMoving {
                usage.activeParts += parts
                usage.activeTriangles += assemblyTris
            } else {
                usage.staticParts += parts
            }
            let stretch = boomLength(crossing) / own
            for (end, foot) in crossing.gateFeet {
                let reachWay = crossing.across * end
                let facingWay = crossing.along * end
                let transform = Map3DCrossingGate.boomTransform(at: foot, reach: reachWay, facing: facingWay, closed: closed, stretch: stretch)
                frame.instances.append(Map3DInstance(model: model, transform: transform, stripe: (0, 0, 0)))
                usage.instancesAdded += 1
                if bells, lit, entry.distance < Map3DGlow.reach {
                    let centre = Map3DCrossingGate.lampPosition(at: foot, reach: reachWay, facing: facingWay, left: leftOn)
                    frame.lamps.append(Map3DGlow.Spot(centre: centre, radius: 0.85, red: 1.0, green: 0.16, blue: 0.12, strength: 1.0))
                }
            }
        }
        return usage
    }
}

extension Map3DScene.Builder {
    /// Decision 1912: the crossings' models in ``Map3DModelPack/standard``.
    /// Decision 820: from ``Map3DModelCatalog``, not waiting for the pack.
    static let crossingGateModels: [Map3DCrossingGate.Unit: Int] = Dictionary(uniqueKeysWithValues: Map3DCrossingGate.Unit.allCases.compactMap { unit in
        Map3DModelCatalog.standard.index(of: unit.rawValue).map { (unit, $0) }
    })

    /// The posts and the cabinets, which stand by the track:
    /// ``removeProps(on:)`` leaves them.
    static let standsByTheTrack = Set([Map3DCrossingGate.Unit.post, .relayBox].compactMap { crossingGateModels[$0] })

    /// Decision 929: a barrier's warning post at `foot`, its lamps `facing`
    /// the way in, its boom's `reach` over the street (both level). Decision
    /// 941: its boom is drawn each frame, where the trains put it
    /// (``Map3DCrossingBooms``). Decision 1912: an instance of the pack's
    /// model, not its triangles over again at every crossing. `false` where
    /// none is drawn: with no model, or in a coarse chunk.
    mutating func addCrossingPost(at foot: Map3DPoint, reach: Map3DPoint) -> Bool {
        let key = key(of: foot)
        guard let model = Self.crossingGateModels[.post], !isCoarse(key) else { return false }
        props[key, default: []].append(.prop(model, at: foot, forward: reach, scale: 1, tint: Map3DColor.rgb(0xFFFFFF)))
        return true
    }

    /// Decision 1912: the relay cabinet's middle from the street's edge
    /// (its pavement's outside), across the street, and from the nearest
    /// track's middle, metres: as far from the track as the barriers, on
    /// the railway's own strip, which no real building stands on
    /// (``trackClearance``).
    static let relayBoxAside: Float = 1.3
    static let relayBoxFromTrack: Float = Map3DLevelCrossing.barrier
    /// The least from any track's middle to the cabinet's, metres, and half
    /// its length along the track.
    static let relayBoxClearance: Float = 3
    static let relayBoxHalf: Float = 0.6

    /// Decision 1912: one relay cabinet beside each railway crossing of
    /// `crossings`, in one of the two corners with no barrier, its door
    /// away from the track; none over a light rail's track, and none where
    /// both corners are taken (another track, a platform, a road's lanes or
    /// another crossing's ramp, water). Beside the crossings' decks, so
    /// after them.
    mutating func addRelayBoxes(_ crossings: [Map3DLevelCrossing]) {
        guard let model = Self.crossingGateModels[.relayBox], crossings.contains(where: { !$0.gateFeet.isEmpty }) else { return }
        let tracks = trackClearanceGrid()
        for crossing in crossings where !crossing.gateFeet.isEmpty {
            for end: Float in [-1, 1] {
                guard let spot = relayBoxSpot(crossing, end: end, tracks: tracks) else { continue }
                let key = key(of: spot.foot)
                guard !isCoarse(key) else { break }
                props[key, default: []].append(.prop(model, at: spot.foot, forward: spot.along, scale: 1, tint: Map3DColor.rgb(0xFFFFFF)))
                break
            }
        }
    }

    /// Where the cabinet of `crossing` stands on the side `end`, and the way
    /// its long side runs (its door to the left of that, away from the
    /// track); `nil` where it has no room.
    private mutating func relayBoxSpot(_ crossing: Map3DLevelCrossing, end: Float,
                                       tracks: Map3DTrackClearance.Grid) -> (foot: Map3DPoint, along: Map3DPoint)? {
        // The barrier stands to the right of the way in; this is the left.
        let spot = crossing.spot(end: end, fromTrack: Self.relayBoxFromTrack, fromMiddle: end * (crossing.halfWidth + Self.relayBoxAside))
        // Along the track, its left (``Map3DInstance/prop``) away from it.
        var along = crossing.trackWay
        if Map3DPoint(along.z, 0, -along.x).dot(crossing.along) * end < 0 { along = -along }
        guard !isOverWater(spot), let ground = freeGround(at: spot) else { return nil }
        for side in [-1, 1] as [Float] where freeGround(at: spot + along * (side * Self.relayBoxHalf)) == nil { return nil }
        let height: Float = 1.65
        guard !tracks.intrudes(x: spot.x, z: spot.z, yMin: ground, yMax: ground + height, radius: Self.relayBoxClearance) else { return nil }
        for platform in state.platforms.laidPlatforms where platform.structure != .tunnel {
            let reach = abs(platform.offset) + platform.width / 2 + Self.relayBoxHalf + 0.1
            if zip(platform.line, platform.line.dropFirst()).contains(where: { Self.distance(spot, $0, $1) < reach }) { return nil }
        }
        for other in state.streets.crossings {
            let from = spot - other.point
            if abs(from.dot(other.along)) < other.rampEnd + Self.relayBoxHalf, abs(from.dot(other.across)) < other.halfWidth + Self.relayBoxHalf { return nil }
        }
        return (Map3DPoint(spot.x, ground, spot.z), along)
    }

    /// The ground's height at `p`, off every road; `nil` on one, or in a
    /// cutting.
    private mutating func freeGround(at p: Map3DPoint) -> Float? {
        guard !state.roadBed.isEmpty else {
            // The seeded streets, which have no beds.
            for (edge, kind) in state.streets.streetEdges {
                let (a, b) = edgeEnds(edge)
                if Self.distance(p, a, b) < Map3DSeededStreets.clearance(kind) { return nil }
            }
            return drawnGround(x: p.x, z: p.z)
        }
        guard let side = roadside(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)), onDeck: false), side.lane == nil, side.ground == nil else { return nil }
        return side.height
    }
}

extension Map3DCrossingGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DCrossingGateMesh.encoded }
}
