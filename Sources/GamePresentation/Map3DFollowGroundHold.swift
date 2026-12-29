import Foundation
import GameCore

// MARK: - Decision 2421: the following camera held over the ground

/// Decision 2421: the camera following a train, a bus, a boat, a cabin or an
/// aircraft from outside it, kept out of the hill or the water its eye would
/// stand in, and under the road of a double-deck bridge its train runs
/// through. ``Map3DLeanHold`` does it for the free camera; here only the
/// eye's height moves and the look goes on at the same place, so the vehicle
/// stays in the picture, and the heading, the lean to the side and the lens
/// stay as they were: the next frame reads them back (``Map3DFollow``).
///
/// 1. How high is ``Map3DCameraFollowClippingEngine/resolveGround(_:)``'s
///    answer (decision 1514): 3.3 m over the ground or the water under the
///    eye, 1.8 m under a deck over it.
/// 2. It does nothing in a tunnel: there the eye is in the bore
///    (``Map3DFollow/guarded(_:head:enclosure:)``, decision 1233), under the
///    ground on purpose. By a portal it comes in with the share of the bore's
///    guard, from exactly nothing at the whole of it (``openShare(enclosure:)``).
/// 3. The height is followed over a moment, never more than ``slack`` too
///    low, so a change of ground is a move and not a jump.
///
/// One frame at a time, after the frame's camera is worked out. Where there
/// is nothing to do the camera is given back as it came.
public struct Map3DFollowGroundHold: Equatable, Sendable {
    /// The ground under a place of the scene, metres: the land as it is
    /// drawn, and the water over it.
    public typealias Ground = (_ x: Float, _ z: Float) -> (land: Float, water: Float?)

    /// How long the eye takes most of the way up and down, seconds: up fast,
    /// out of a hill; down slowly, past it.
    static let riseSeconds: Float = 0.25, fallSeconds: Float = 0.6
    /// How far under the height it is on its way to the eye may be, and how
    /// far over it, metres.
    static let slack: Float = 0.6, spare: Float = 6
    /// The least time the whole way under a deck takes, seconds.
    static let deckSeconds: Float = 1.2
    /// The share of the bore's guard from which the hold lets go, and which
    /// it is wholly there under: past a portal the eye goes back over the
    /// hill as the guard's share falls from 1.
    static let guardedFrom: Float = 0.85

    /// What is followed and how: another starts afresh.
    private struct Key: Equatable {
        let subject: Map3DFollow.Subject
        let view: Map3DFollow.View
    }

    private var key: Key?
    /// The share of the bore's guard, kept as `Map3DMetalView` keeps its own.
    private var enclosure: Float?
    /// How far the eye is up, metres, and how much of the way under a deck.
    private var lift: Float = 0
    private var under: Float = 0
    private var underHeight: Float = 0
    private var last: Double?

    public init() {}

    /// Whether `follow` is seen from outside the vehicle by a camera that
    /// moves with it: not from the cab, a window or a platform.
    static func holds(_ follow: Map3DFollow) -> Bool {
        switch follow.view {
        case .back, .aboveBack, .side: true
        case .station: follow.lookout == nil
        case .cab, .window: false
        }
    }

    /// How much of the hold there is with the bore's guard at `enclosure`:
    /// none at 1, all of it from ``guardedFrom`` down.
    static func openShare(enclosure: Float) -> Float {
        1 - smooth(guardedFrom, 1, enclosure)
    }

    /// `camera`, this frame's at `time`, after `pose` in `follow`'s view.
    /// `openings` are the tunnels' (``Map3DTrackCover/openings``), `decks`
    /// the double-deck bridges near (``Map3DScene/upperDecks(in:)``). As it is
    /// with nothing followed (or not found) and before there is a ground.
    public mutating func held(_ camera: Map3DCamera, following follow: Map3DFollow?, pose: Map3DFollow.Pose?, at time: Double,
                              openings: [Map3DPoint], decks: [Map3DUpperDeck] = [], reduceMotion: Bool, over ground: Ground?) -> Map3DCamera {
        guard let follow, let pose, let ground, pose.rig == nil, Self.holds(follow) else {
            self = Self()
            return camera
        }
        let key = Key(subject: follow.subject, view: follow.view)
        if self.key != key {
            self = Self()
            self.key = key
        }
        let elapsed = last.map { Float(min(max(time - $0, 0), 0.25)) }
        last = time
        let wanted = follow.guardsTunnels ? Map3DFollow.enclosure(head: pose, openings: openings) : 0
        let share = Map3DFollow.enclosure(enclosure, toward: wanted, elapsed: Double(elapsed ?? 0))
        enclosure = share

        var held = camera
        let below = Self.wayUnder(decks, camera: camera, follow: follow, pose: pose)
        if let elapsed, !reduceMotion {
            let step = elapsed / Self.deckSeconds
            under += min(max((below?.share ?? 0) - under, -step), step)
        } else {
            under = below?.share ?? 0
        }
        if let below { underHeight = below.height }
        if under > 0 {
            let eye = camera.eye.y, aim = camera.target.y, body = pose.rail.y + pose.bodyHeight / 2
            held = Self.standing(camera, eye: eye + (underHeight - eye) * Self.smooth(0, 1, under), aim: aim + (body - aim) * Self.smooth(0, 1, under))
        }

        // Drawn far back over the map, the guard leaves the camera be, hill
        // or not: it is held over the ground there too.
        let eye = held.eye, cover = max(pose.rail.y, pose.ground ?? pose.rail.y)
        let overview = Self.smooth(Map3DFollow.overviewHeights.lowerBound, Map3DFollow.overviewHeights.upperBound, eye.y - cover)
        let open = Self.openShare(enclosure: share * (1 - overview))
        let height = ground(eye.x, eye.z)
        let up = open * Self.lift(of: eye.y, land: height.land, water: height.water)
        if reduceMotion {
            lift = up
        } else {
            if let elapsed { lift += (up - lift) * (1 - expf(-elapsed / (up > lift ? Self.riseSeconds : Self.fallSeconds))) }
            lift = min(max(lift, up - Self.slack * open), up + Self.spare * open)
        }
        if lift < 0.001 { lift = 0 }
        return lift > 0 ? Self.standing(held, eye: eye.y + lift, aim: held.target.y) : held
    }

    /// How far `eye` is under where ``Map3DCameraFollowClippingEngine/resolveGround(_:)``
    /// has it over the ground there, metres; 0 when it is clear.
    static func lift(of eye: Float, land: Float, water: Float?) -> Float {
        guard let desired = millimetres(eye), let land = millimetres(land) else { return 0 }
        let clear = Map3DCameraFollowClippingEngine.resolveGround(.init(
            mode: .trainFollow, desiredAltitudeMm: desired, terrainHeightMm: land, waterSurfaceMm: water.flatMap(millimetres),
            viaductDeckMm: nil, overheadDeckBottomMm: nil, overheadDeckTopMm: nil))
        return Float(max(clear.liftDeltaMm, 0)) / 1_000
    }

    /// How much of the way under the deck of one of `decks` the eye is to be
    /// where it stands, and how high it is there; `nil` by none.
    private static func wayUnder(_ decks: [Map3DUpperDeck], camera: Map3DCamera, follow: Map3DFollow, pose: Map3DFollow.Pose) -> (share: Float, height: Float)? {
        guard follow.isOnRails, !decks.isEmpty else { return nil }
        let eye = camera.eye
        let near = 1 - smooth(Map3DFollow.overviewHeights.lowerBound, Map3DFollow.overviewHeights.upperBound, eye.y - pose.rail.y)
        var best: (share: Float, height: Float)?
        for deck in decks {
            let share = near * deck.share(eye: eye, rail: pose.rail)
            guard share > best?.share ?? 0, let height = deck.eyeHeight(from: eye) else { continue }
            best = (share, height)
        }
        return best
    }

    /// `camera` with its eye at height `eye` over the same place, looking at
    /// the same place at height `aim`; its heading, lean and lens as they were.
    static func standing(_ camera: Map3DCamera, eye: Float, aim: Float) -> Map3DCamera {
        let from = camera.eye, level = camera.distance * sinf(camera.tilt), drop = eye - aim
        guard level > 0.001, eye.isFinite, aim.isFinite else { return camera }
        var next = camera
        let tilt = atan2f(level, drop)
        next.pitch = tilt
        next.distance = min(max(hypotf(level, drop), Map3DCamera.nearest), Map3DCamera.farthest)
        next.target = Map3DPoint(from.x, eye, from.z) + camera.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
        return next
    }

    static func millimetres(_ metres: Float) -> Int? {
        metres.isFinite && abs(metres) < 100_000 ? Int((Double(metres) * 1_000).rounded()) : nil
    }

    static func smooth(_ low: Float, _ high: Float, _ x: Float) -> Float {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

// MARK: - The road over the railway

/// Decision 2421: the upper deck of a double-deck bridge whose railway runs
/// under its road, as the following camera goes under it. The Tsing Ma Bridge
/// is not one yet: the game draws its road 20 m under its railway in the
/// middle of the main span (measured in decision 2421), so there is no lower
/// deck to go through and the camera stays over it.
public struct Map3DUpperDeck: Equatable, Sendable {
    /// Where along the bridge the eye is down: from `full` of the way to its
    /// ends outward, up again over `ramp`, metres.
    let full: ClosedRange<Float>
    let ramp: Float
    /// The rails' height, and the height the eye is kept 1.8 m under
    /// (``Map3DCameraFollowClippingEngine``'s clearance), metres.
    let rails: Float, soffit: Float
    /// How much higher the soffit is taken to be a metre before the bridge's
    /// beginning, as the railway climbs there.
    let climb: Float
    /// Half the road's width, metres.
    let half: Float
    let line: Map3DScene.Builder.PlacedRailDeck

    /// How far past the road's edge the eye is up again, and how far off the
    /// bridge's middle the train is no longer on its line, metres.
    static let edge: Float = 6, trainAcross: ClosedRange<Float> = 30...45

    /// How much of the way down an eye at `eye` is to be after a train whose
    /// front is at `rail`, 0 to 1: a matter of where they are, not of time.
    func share(eye: Map3DPoint, rail: Map3DPoint) -> Float {
        typealias Hold = Map3DFollowGroundHold
        // Not a train on the upper deck.
        guard rail.y < rails + 5 else { return 0 }
        let at = line.place(eye)
        guard at.along > full.lowerBound - ramp, at.along < full.upperBound + ramp, abs(at.across) < half + Self.edge else { return 0 }
        let along = Hold.smooth(full.lowerBound - ramp, full.lowerBound, at.along) * (1 - Hold.smooth(full.upperBound, full.upperBound + ramp, at.along))
        let across = 1 - Hold.smooth(half, half + Self.edge, abs(at.across))
        let train = 1 - Hold.smooth(Self.trainAcross.lowerBound, Self.trainAcross.upperBound, abs(line.place(rail).across))
        return along * across * train
    }

    /// How high the eye at `eye` stands under the deck: as it is when it is
    /// under it already, else ``Map3DCameraFollowClippingEngine``'s
    /// `clampedBelowDeck`. The engine sends an eye over the soffit up over
    /// the deck, so it is asked for one just under it.
    func eyeHeight(from eye: Map3DPoint) -> Float? {
        let along = line.place(eye).along
        let under = soffit + climb * min(max(-along, 0), -full.lowerBound)
        guard let bottom = Map3DFollowGroundHold.millimetres(under), let floor = Map3DFollowGroundHold.millimetres(rails),
              let wanted = Map3DFollowGroundHold.millimetres(eye.y) else { return nil }
        let clear = Map3DCameraFollowClippingEngine.resolveGround(.init(
            mode: .trainFollow, desiredAltitudeMm: min(wanted, bottom - 1), terrainHeightMm: floor, waterSurfaceMm: nil,
            viaductDeckMm: floor, overheadDeckBottomMm: bottom, overheadDeckTopMm: nil))
        return clear.outcome == .escapeAboveViaduct ? nil : Float(clear.altitudeMm) / 1_000
    }

    /// Sky Gate Bridge R along `line`. Its truss is clear up to 22.7 m within
    /// 9 m of its middle; its approach boxes' frames cross over the rails at
    /// 17.4 m. The eye stands 16.7 m up all the way, half way between those
    /// and the overhead line (15.9 m), so `soffit` is 1.8 m over that, not
    /// the frames' own height. At Rinku Town the railway comes
    /// down to it by 1.1 % between the road's carriageways, at the airport
    /// the road is out of the way 70 m on (``Map3DSkyGateBridge/swing``).
    static func skyGate(_ line: [Map3DPoint]) -> Map3DUpperDeck {
        typealias Bridge = Map3DSkyGateBridge
        let deck = Map3DScene.Builder.PlacedRailDeck(landmark: Bridge.id, line: line, rails: Bridge.rail, floor: Bridge.floor,
                                                     side: 5.2, clear: Bridge.half + 2, approach: Bridge.approach)
        return Map3DUpperDeck(full: -240...(deck.length + 75), ramp: 160, rails: Bridge.rail, soffit: 18.5, climb: 0.011, half: Bridge.half, line: deck)
    }
}

extension Map3DUpperDeck {
    /// Sky Gate Bridge R along `line`, when the track of `cover` runs on its
    /// lower deck; `nil` with none on it, or where one passes by at another
    /// height (a line bought before the bridge, decision 2162).
    static func skyGate(_ line: [Map3DPoint], under cover: Map3DTrackCover) -> Map3DUpperDeck? {
        let deck = skyGate(line), reach = deck.line.clear, xs = line.map(\.x), zs = line.map(\.z)
        let x = (xs.min()! - reach)...(xs.max()! + reach), z = (zs.min()! - reach)...(zs.max()! + reach)
        var runs = false
        for piece in cover.pieces where !piece.isTunnel {
            let middle = (piece.a + piece.b) * 0.5
            guard x.contains(middle.x), z.contains(middle.z) else { continue }
            let at = deck.line.place(middle)
            guard at.along > 0, at.along < deck.line.length, abs(at.across) < reach else { continue }
            guard abs(middle.y - deck.rails) < 0.5 else { return nil }
            runs = true
        }
        return runs ? deck : nil
    }
}

extension Map3DScene {
    /// Decision 2421: the double-deck bridges in this scene whose lower deck
    /// the player's track runs on, for ``Map3DFollowGroundHold``. Worked out
    /// once a scene.
    public func upperDecks(in world: GameWorld) -> [Map3DUpperDeck] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let line = Map3DSkyGateBridge.placed { latitude, longitude in
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            return point(worldX: at.x, worldY: at.y, height: 0)
        }.line
        return Map3DUpperDeck.skyGate(line, under: trackCover).map { [$0] } ?? []
    }
}

extension Map3DFollowGroundHold {
    /// The same over `scene` as it is drawn, its water where it lies.
    public mutating func held(_ camera: Map3DCamera, following follow: Map3DFollow?, pose: Map3DFollow.Pose?, at time: Double,
                              in scene: Map3DScene, of world: GameWorld, decks: [Map3DUpperDeck], reduceMotion: Bool) -> Map3DCamera {
        let grid = scene.drawnGround
        return held(camera, following: follow, pose: pose, at: time, openings: scene.trackCover.openings, decks: decks, reduceMotion: reduceMotion) { x, z in
            (grid.height(x: x, z: z, world: world), grid.fixedLevel(x: x, z: z)?.height)
        }
    }
}
