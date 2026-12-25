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
    ///
    /// Decision 1936: and Taiwan's and Finland's own posts and booms, in
    /// place of ``post`` and ``boom``, which are Japan's, and the sign that
    /// stands beside a Taiwan post.
    enum Unit: String, CaseIterable, Sendable {
        case boom = "crossing-boom"
        case post = "crossing-post"
        case relayBox = "crossing-relay-box"
        case taiwanPost = "crossing-post-taiwan"
        case finlandPost = "crossing-post-finland"
        case taiwanBoom = "crossing-boom-taiwan"
        case finlandBoom = "crossing-boom-finland"
        case taiwanSign = "crossing-sign-taiwan"

        /// Its version from afar's.
        var farName: String { rawValue + "-far" }

        /// Decision 1936: the warning post of `region`'s crossings.
        static func post(in region: Map3DStreetRegion) -> Unit {
            switch region {
            case .taiwan: .taiwanPost
            case .finland: .finlandPost
            case .japan, .hongKong: .post
            }
        }

        /// Decision 1936: the boom of `region`'s crossings.
        static func boom(in region: Map3DStreetRegion) -> Unit {
            switch region {
            case .taiwan: .taiwanBoom
            case .finland: .finlandBoom
            case .japan, .hongKong: .boom
            }
        }
    }

    /// What stands by the track, whichever region's: the posts, the sign
    /// and the cabinet; not the booms, drawn with the trains.
    static let standing: [Unit] = [.post, .relayBox, .taiwanPost, .finlandPost, .taiwanSign]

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

    /// Decision 1936: a Finnish post's lamps, in ``finlandPost(far:)``'s
    /// space: its two red ones side by side and, under them, the white one
    /// that flashes while the way is clear.
    static let finlandLeftLamp = Map3DPoint(-0.2, 0.2, 2.5)
    static let finlandRightLamp = Map3DPoint(0.2, 0.2, 2.5)
    static let finlandWhiteLamp = Map3DPoint(0, 0.2, 2.16)

    /// World position of the gate post's left or right warning lamp.
    static func lampPosition(at foot: Map3DPoint, reach: Map3DPoint, facing: Map3DPoint, left: Bool,
                             region: Map3DStreetRegion = .japan) -> Map3DPoint {
        let finland = region == .finland
        return lampPosition(at: foot, reach: reach, facing: facing,
                            local: left ? (finland ? finlandLeftLamp : leftLamp) : (finland ? finlandRightLamp : rightLamp))
    }

    /// World position of a lamp at `local` in the post's space.
    static func lampPosition(at foot: Map3DPoint, reach: Map3DPoint, facing: Map3DPoint, local: Map3DPoint) -> Map3DPoint {
        return foot + reach * local.x + facing * local.y + Map3DPoint(0, local.z, 0)
    }

    static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        switch unit {
        case .taiwanPost: taiwanPost(far: far)
        case .finlandPost: finlandPost(far: far)
        case .taiwanBoom: boom(.taiwanBoom, bands: (signWhite, Map3DScene.Builder.barrierRed), far: far)
        case .finlandBoom: boom(.finlandBoom, bands: (Map3DScene.Builder.barrierYellow, Map3DScene.Builder.barrierRed), far: far)
        case .taiwanSign: taiwanSign(far: far)
        case .boom, .post, .relayBox: studioModel(unit, far: far)
        }
    }

    /// `unit` from the studio's mesh.
    private static func studioModel(_ unit: Unit, far: Bool) -> Map3DModelPack.Model? {
        let name = far ? unit.farName : unit.rawValue
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: perMetre)
    }

    /// Each unit's model and its version from afar, for ``Map3DModelPack``,
    /// in the look of the city round them (``Map3DLook/restyle(_:)``, which
    /// keeps their black and red).
    static var drawn: [Map3DModelPack.Model] {
        Unit.allCases.flatMap { [model($0), model($0, far: true)] }.compactMap { $0.map(restyled) }
    }

    /// Decision 1936: `model` in the city's look, but for the orange of a
    /// Taiwan post's bands, a warning the look would pale to cream.
    private static func restyled(_ model: Map3DModelPack.Model) -> Map3DModelPack.Model {
        Map3DModelPack.Model(name: model.name, vertices: model.vertices.map { vertex in
            var vertex = vertex
            if vertex.color != postOrange { vertex.color = Map3DLook.colour(vertex.color) }
            return vertex
        }, minimum: model.minimum, maximum: model.maximum)
    }

    /// Decision 941: the boom's model in the pack.
    static let boomName = Unit.boom.rawValue

    /// The boom's model of `pack` for a crossing `distance` metres off, and
    /// its own length; `nil` if `pack` has none. Decision 1936: `region`'s
    /// own, Japan's where `pack` has not got it.
    static func boom(in pack: Map3DModelPack, distance: Float, region: Map3DStreetRegion = .japan) -> (model: Int, length: Float)? {
        let own = Unit.boom(in: region), unit = pack.index(of: own.rawValue) == nil ? .boom : own
        guard let near = pack.index(of: unit.rawValue) else { return nil }
        let model = distance > farDistance ? pack.index(of: unit.farName) ?? near : near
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
/// the reference's `crossingState` (the private reference repository's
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
    /// over a light rail's track, nor (decision 1936) in Hong Kong.
    static func crossingState(_ crossing: Map3DLevelCrossing, heads: [Map3DTrains.Head]) -> (closed: Float, bells: Bool) {
        guard crossing.isGated else { return (0, false) }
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
            guard distance < reach + crossing.rampEnd, let (model, own) = Map3DCrossingGate.boom(in: pack, distance: distance, region: crossing.region) else { continue }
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
            guard let (model, own) = Map3DCrossingGate.boom(in: pack, distance: entry.distance, region: crossing.region) else { continue }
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
                guard canAnimate, lit, entry.distance < Map3DGlow.reach else { continue }
                if bells {
                    let centre = Map3DCrossingGate.lampPosition(at: foot, reach: reachWay, facing: facingWay, left: leftOn, region: crossing.region)
                    frame.lamps.append(Map3DGlow.Spot(centre: centre, radius: 0.85, red: 1.0, green: 0.16, blue: 0.12, strength: 1.0))
                } else if crossing.region == .finland, leftOn {
                    // Decision 1936: a Finnish crossing's white light
                    // flashes while no train is coming.
                    let centre = Map3DCrossingGate.lampPosition(at: foot, reach: reachWay, facing: facingWay, local: Map3DCrossingGate.finlandWhiteLamp)
                    frame.lamps.append(Map3DGlow.Spot(centre: centre, radius: 0.6, red: 1.0, green: 0.97, blue: 0.9, strength: 0.8))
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

    /// The posts, the signs and the cabinets, which stand by the track:
    /// ``removeProps(on:)`` leaves them.
    static let standsByTheTrack = Set(Map3DCrossingGate.standing.compactMap { crossingGateModels[$0] })

    /// Decision 929: a barrier's warning post at `foot`, its lamps `facing`
    /// the way in, its boom's `reach` over the street (both level). Decision
    /// 941: its boom is drawn each frame, where the trains put it
    /// (``Map3DCrossingBooms``). Decision 1912: an instance of the pack's
    /// model, not its triangles over again at every crossing. `false` where
    /// none is drawn: with no model, or in a coarse chunk. Decision 1936:
    /// the post of the map's own region.
    mutating func addCrossingPost(at foot: Map3DPoint, reach: Map3DPoint) -> Bool {
        let key = key(of: foot)
        guard let model = Self.crossingGateModels[.post(in: look.streets)], !isCoarse(key) else { return false }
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

    /// Decision 1936: where Taiwan's sign stands, metres: from the nearest
    /// track's middle, a little before the post on the traffic's side and
    /// still on the railway's own strip; its middle outside the pavement's
    /// edge; and at least so far outside the post, whose lamps it would
    /// hide on a road with no pavement.
    static let crossingSignFromTrack: Float = 4.4
    static let crossingSignAside: Float = 0.6
    static let crossingSignFromPost: Float = 1

    /// Decision 1936: beside each post of Taiwan's railway crossings of
    /// `crossings`, on the side away from the street, the sign (遵 31);
    /// none where it has no room, as for the cabinet. After the decks.
    mutating func addCrossingSigns(_ crossings: [Map3DLevelCrossing]) {
        guard look.streets == .taiwan, let model = Self.crossingGateModels[.taiwanSign],
              crossings.contains(where: { !$0.gateFeet.isEmpty }) else { return }
        let tracks = trackClearanceGrid()
        for crossing in crossings {
            let post = crossing.kind.width(ramp: false) / 2 + 0.6
            let aside = max(crossing.halfWidth + Self.crossingSignAside, post + Self.crossingSignFromPost)
            for (end, _) in crossing.gateFeet {
                let spot = crossing.spot(end: end, fromTrack: Self.crossingSignFromTrack, fromMiddle: -end * aside)
                guard let ground = roomBesideTrack(at: spot, along: crossing.across, half: 0.5, height: 3.1, tracks: tracks) else { continue }
                let foot = Map3DPoint(spot.x, ground, spot.z), key = key(of: foot)
                guard !isCoarse(key) else { continue }
                props[key, default: []].append(.prop(model, at: foot, forward: crossing.across * end, scale: 1, tint: Map3DColor.rgb(0xFFFFFF)))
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
        guard let ground = roomBesideTrack(at: spot, along: along, half: Self.relayBoxHalf, height: 1.65, tracks: tracks) else { return nil }
        return (Map3DPoint(spot.x, ground, spot.z), along)
    }

    /// The ground's height at `spot` when a thing `half` a length either
    /// way `along` and `height` tall has room there beside a crossing: off
    /// the water, every road, track and platform, and every crossing's
    /// deck and ramps; `nil` when it has none.
    private mutating func roomBesideTrack(at spot: Map3DPoint, along: Map3DPoint, half: Float, height: Float,
                                          tracks: Map3DTrackClearance.Grid) -> Float? {
        guard !isOverWater(spot), let ground = freeGround(at: spot) else { return nil }
        for side in [-1, 1] as [Float] where freeGround(at: spot + along * (side * half)) == nil { return nil }
        guard !tracks.intrudes(x: spot.x, z: spot.z, yMin: ground, yMax: ground + height, radius: Self.relayBoxClearance) else { return nil }
        for platform in state.platforms.laidPlatforms where platform.structure != .tunnel {
            let reach = abs(platform.offset) + platform.width / 2 + half + 0.1
            if zip(platform.line, platform.line.dropFirst()).contains(where: { Self.distance(spot, $0, $1) < reach }) { return nil }
        }
        for other in state.streets.crossings {
            let from = spot - other.point
            if abs(from.dot(other.along)) < other.rampEnd + half, abs(from.dot(other.across)) < other.halfWidth + half { return nil }
        }
        return ground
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

// MARK: - Decision 1936: Taiwan's and Finland's own

extension Map3DCrossingGate {
    /// The orange of a Taiwan post's bands (the sign rules' orange and
    /// black, 40 cm each).
    static let postOrange = Map3DPalette.temu1000Orange
    /// A crossbuck's white, and a clear lamp's.
    static let signWhite = Map3DPalette.tileWhite

    /// Taiwan's post: ``Unit/post``'s mesh with its yellow bands orange;
    /// its crossbuck stays yellow and black, as the photographs show it.
    static func taiwanPost(far: Bool) -> Map3DModelPack.Model? {
        recoloured(.post, as: .taiwanPost, far: far) { triangle, color in
            color == Map3DScene.Builder.barrierYellow && !triangle.allSatisfy(isCrossbuck) ? postOrange : color
        }
    }

    /// Whether `vertex` of the studio's post is its crossbuck's: a plate
    /// between y 6 and 9 cm, where the pole's own faces have no corner.
    static func isCrossbuck(_ vertex: Map3DVertex) -> Bool {
        vertex.z > 3.1 && vertex.z < 3.8 && (abs(vertex.y - 0.06) < 0.001 || abs(vertex.y - 0.09) < 0.001)
    }

    /// The studio's boom in another region's `bands`, in place of its
    /// yellow and its black: red and white in Taiwan, red and yellow in
    /// Finland (photographs). Its hub and counterweight keep their own.
    private static func boom(_ unit: Unit, bands: (UInt32, UInt32), far: Bool) -> Map3DModelPack.Model? {
        recoloured(.boom, as: unit, far: far) { triangle, color in
            guard triangle.allSatisfy(isBoomPole) else { return color }
            return color == Map3DScene.Builder.barrierYellow ? bands.0 : bands.1
        }
    }

    /// Whether `vertex` of the studio's boom is its striped pole's.
    static func isBoomPole(_ vertex: Map3DVertex) -> Bool {
        vertex.x > 0.159 && abs(vertex.y) < 0.061 && abs(vertex.z) < 0.061
    }

    /// The studio's `unit` as `own`, each triangle in the colour `paint`
    /// gives it.
    private static func recoloured(_ unit: Unit, as own: Unit, far: Bool,
                                   paint: (ArraySlice<Map3DVertex>, UInt32) -> UInt32) -> Map3DModelPack.Model? {
        guard let model = studioModel(unit, far: far) else { return nil }
        var vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let color = paint(model.vertices[start..<start + 3], vertices[start].color)
            for index in start..<start + 3 { vertices[index].color = color }
        }
        return Map3DModelPack.Model(name: far ? own.farName : own.rawValue, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }

    /// Taiwan's sign beside the post (遵 31, for electrified track): a white
    /// crossbuck edged red over a chevron the same and a blank white plate,
    /// on a pole galvanised above and in orange and black below. No word is
    /// drawn.
    static func taiwanSign(far: Bool) -> Map3DModelPack.Model {
        var plates = Plates()
        let bands: [(z: ClosedRange<Float>, color: UInt32)] = [(-0.15...0.4, Map3DScene.Builder.barrierBlack), (0.4...0.8, postOrange),
                                                              (0.8...1.2, Map3DScene.Builder.barrierBlack)]
        if !far { for band in bands { plates.pole(radius: 0.055, z: band.z, sides: 4, color: band.color) } }
        plates.pole(radius: 0.055, z: (far ? -0.15 : 1.2)...3, sides: 4, color: Map3DPalette.tankSteel)
        plates.plate([(-0.38, 1.8), (0.38, 1.8), (0.38, 2.08), (-0.38, 2.08)], y: 0.06...0.08, front: signWhite, back: Map3DPalette.steel, edge: nil)
        let rise: Float = 0.52
        plates.crossbuck(middle: Map3DPoint(0, 0.06, 2.82), length: 1, width: 0.19, rise: rise, face: signWhite, far: far)
        // The chevron: two boards leaning on one another under the cross.
        for side: Float in [-1, 1] {
            plates.board(middle: Map3DPoint(side * 0.2, 0.06, 2.33), length: 0.52, width: 0.17, along: (side * (1 - rise * rise).squareRoot(), -rise),
                         face: signWhite, far: far)
        }
        return plates.model(named: far ? Unit.taiwanSign.farName : Unit.taiwanSign.rawValue)
    }

    /// Finland's post, after photographs of crossings at Tornio and Loimaa:
    /// a galvanised pole on a concrete foot, a yellow crossbuck edged red
    /// (A29) over a black three-cornered board with two red lamps above and
    /// a white one below, a bell on top, and the boom's grey machine at
    /// ``pivot``.
    static func finlandPost(far: Bool) -> Map3DModelPack.Model {
        var plates = Plates()
        let grey = Map3DPalette.tankSteel, black = Map3DScene.Builder.barrierBlack, red = Map3DScene.Builder.barrierRed
        plates.box(x: -0.25...0.25, y: -0.25...0.25, z: -0.15...0.28, color: Map3DPalette.concrete)
        plates.pole(radius: 0.06, z: 0.28...3.72, sides: far ? 4 : 8, color: grey)
        plates.box(x: -0.09...0.09, y: -0.09...0.09, z: 3.72...3.9, color: Map3DPalette.steel)
        plates.box(x: 0.02...0.26, y: -0.37 ... -0.08, z: 0.28...1.16, color: Map3DPalette.steel)
        // The board, its corners cut.
        let board: [(x: Float, z: Float)] = [(-0.3, 2.72), (0.3, 2.72), (0.4, 2.6), (0.1, 1.98), (-0.1, 1.98), (-0.4, 2.6)]
        plates.plate(far ? [board[0], board[1], (0, 1.92)] : board, y: 0.06...0.12, front: black, back: black, edge: far ? nil : black)
        for (lamp, color) in [(finlandLeftLamp, red), (finlandRightLamp, red), (finlandWhiteLamp, signWhite)] {
            plates.disc(at: Map3DPoint(lamp.x, 0.14, lamp.z), radius: 0.12, sides: far ? 4 : 8, color: color)
            if !far { plates.hood(over: Map3DPoint(lamp.x, 0.12, lamp.z), radius: 0.14, reach: 0.15, color: black) }
        }
        plates.crossbuck(middle: Map3DPoint(0, 0.06, 3.2), length: 1.3, width: 0.2, rise: 0.6, face: Map3DScene.Builder.barrierYellow, far: far)
        return plates.model(named: far ? Unit.finlandPost.farName : Unit.finlandPost.rawValue)
    }

    /// Flat faces put together into a model, in the post's space.
    struct Plates {
        var vertices: [Map3DVertex] = []

        /// A flat face through `corners`, looking towards `way`.
        mutating func face(_ corners: [Map3DPoint], towards way: Map3DPoint, color: UInt32) {
            guard corners.count >= 3, let normal = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized else { return }
            let turned = normal.dot(way) < 0, ring = turned ? Array(corners.reversed()) : corners
            for index in 1..<ring.count - 1 {
                for corner in [ring[0], ring[index], ring[index + 1]] {
                    vertices.append(Map3DVertex(corner, normal: turned ? -normal : normal, color: color))
                }
            }
        }

        /// A box with no floor.
        mutating func box(x: ClosedRange<Float>, y: ClosedRange<Float>, z: ClosedRange<Float>, color: UInt32) {
            let ring = [(x.lowerBound, y.lowerBound), (x.upperBound, y.lowerBound), (x.upperBound, y.upperBound), (x.lowerBound, y.upperBound)]
            let middle = Map3DPoint((x.lowerBound + x.upperBound) / 2, (y.lowerBound + y.upperBound) / 2, 0)
            wall(ring, about: middle, z: z, color: color)
            face(ring.map { Map3DPoint($0.0, $0.1, z.upperBound) }, towards: Map3DPoint(0, 0, 1), color: color)
        }

        /// An upright pole, its ends open: they stand in what is over and
        /// under it.
        mutating func pole(radius: Float, z: ClosedRange<Float>, sides: Int, color: UInt32) {
            let ring = (0..<sides).map { side -> (Float, Float) in
                let angle = (Float(side) + 0.5) * 2 * Float.pi / Float(sides)
                return (radius * cos(angle), radius * sin(angle))
            }
            wall(ring, about: .zero, z: z, color: color)
        }

        private mutating func wall(_ ring: [(Float, Float)], about middle: Map3DPoint, z: ClosedRange<Float>, color: UInt32) {
            for (a, b) in zip(ring, ring[1...] + ring[..<1]) {
                let out = Map3DPoint((a.0 + b.0) / 2, (a.1 + b.1) / 2, 0) - middle
                face([Map3DPoint(a.0, a.1, z.lowerBound), Map3DPoint(b.0, b.1, z.lowerBound), Map3DPoint(b.0, b.1, z.upperBound),
                      Map3DPoint(a.0, a.1, z.upperBound)], towards: out, color: color)
            }
        }

        /// An upright plate `outline` round, facing the traffic; its edge
        /// left out when `nil`.
        mutating func plate(_ outline: [(x: Float, z: Float)], y: ClosedRange<Float>, front: UInt32, back: UInt32, edge: UInt32?) {
            let ahead = Map3DPoint(0, 1, 0)
            face(outline.map { Map3DPoint($0.x, y.upperBound, $0.z) }, towards: ahead, color: front)
            face(outline.map { Map3DPoint($0.x, y.lowerBound, $0.z) }, towards: -ahead, color: back)
            guard let edge else { return }
            let count = Float(outline.count)
            let middle = Map3DPoint(outline.map(\.x).reduce(0, +) / count, 0, outline.map(\.z).reduce(0, +) / count)
            for (a, b) in zip(outline, outline[1...] + outline[..<1]) {
                let out = Map3DPoint((a.x + b.x) / 2, 0, (a.z + b.z) / 2) - middle
                face([Map3DPoint(a.x, y.lowerBound, a.z), Map3DPoint(b.x, y.lowerBound, b.z), Map3DPoint(b.x, y.upperBound, b.z),
                      Map3DPoint(a.x, y.upperBound, a.z)], towards: out, color: edge)
            }
        }

        /// A lamp's lens, facing the traffic.
        mutating func disc(at middle: Map3DPoint, radius: Float, sides: Int, color: UInt32) {
            face((0..<sides).map { side in
                let angle = (Float(side) + 0.5) * 2 * Float.pi / Float(sides)
                return middle + Map3DPoint(cos(angle), 0, sin(angle)) * radius
            }, towards: Map3DPoint(0, 1, 0), color: color)
        }

        /// A lamp's hood: a half ring over it, standing `reach` out towards
        /// the traffic, seen from inside and out.
        mutating func hood(over middle: Map3DPoint, radius: Float, reach: Float, color: UInt32) {
            let rim = (0...3).map { step -> Map3DPoint in
                let angle = Float(step) * Float.pi / 3
                return Map3DPoint(cos(angle), 0, sin(angle))
            }
            let out = Map3DPoint(0, reach, 0)
            for (a, b) in zip(rim, rim.dropFirst()) {
                let corners = [middle + a * radius, middle + b * radius, middle + b * radius + out, middle + a * radius + out]
                for way in [a + b, -(a + b)] { face(corners, towards: way, color: color) }
            }
        }

        /// A crossbuck: two boards crossing at `middle`, each climbing
        /// `rise` of its length.
        mutating func crossbuck(middle: Map3DPoint, length: Float, width: Float, rise: Float, face color: UInt32, far: Bool) {
            for side: Float in [-1, 1] {
                board(middle: middle, length: length, width: width, along: ((1 - rise * rise).squareRoot() * side, rise), face: color, far: far)
            }
        }

        /// A sign's board, `length` along `along` (x and z, a unit's length)
        /// by `width`, `face` within a red edge, grey behind. Its face
        /// stands 1.5 cm proud, so where two meet the edge runs round both
        /// and not over them.
        mutating func board(middle: Map3DPoint, length: Float, width: Float, along: (x: Float, z: Float), face color: UInt32, far: Bool) {
            let edge: Float = 0.035, thick: Float = 0.02, proud: Float = 0.015, red = Map3DScene.Builder.barrierRed
            func outline(_ inset: Float) -> [(x: Float, z: Float)] {
                let half = length / 2 - inset, across = width / 2 - inset
                return [(-half, -across), (half, -across), (half, across), (-half, across)].map { (u: Float, v: Float) in
                    (x: middle.x + along.x * u - along.z * v, z: middle.z + along.z * u + along.x * v)
                }
            }
            plate(outline(0), y: middle.y...middle.y + thick, front: red, back: Map3DPalette.steel, edge: far ? nil : red)
            face(outline(edge).map { Map3DPoint($0.x, middle.y + thick + proud, $0.z) }, towards: Map3DPoint(0, 1, 0), color: color)
        }

        func model(named name: String) -> Map3DModelPack.Model {
            var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
            for v in vertices {
                low = Map3DPoint(min(low.x, v.x), min(low.y, v.y), min(low.z, v.z))
                high = Map3DPoint(max(high.x, v.x), max(high.y, v.y), max(high.z, v.z))
            }
            return Map3DModelPack.Model(name: name, vertices: vertices, minimum: low, maximum: high)
        }
    }
}

extension Map3DCrossingGate {
    static var encoded: [String: String] { Map3DMeshData.Map3DCrossingGateMesh.encoded }
}
