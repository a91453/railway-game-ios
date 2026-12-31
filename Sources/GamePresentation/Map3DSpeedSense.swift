import Foundation
import GameCore

/// Decision 1966: what makes a train followed at 1× feel as fast as it
/// runs, in numbers and formulas alone (no state, no Metal): the cab's lens
/// opening with speed, the push and the dip of drawing away and braking,
/// the car's fine tremble, the knock over a set of points, and the rhythm
/// of the track under a camera's shutter. ``Map3DSpeedSenseState`` keeps
/// what lasts from frame to frame. With Reduce Motion none of it moves.
public enum Map3DSpeedSense {
    // MARK: How fast it feels

    /// The speed that feels fastest of all, whatever the train: 300 km/h.
    public static let referenceTopSpeed: Float = 300 / 3.6
    /// The top speed taken for a train whose own is not known: 130 km/h.
    public static let defaultTopSpeed: Float = 130 / 3.6
    /// The share of the feel that is the speed itself, and the share that
    /// is how near its own top speed the train runs.
    public static let absoluteShare: Float = 0.6
    public static let relativeShare: Float = 0.4

    /// How fast `speed` (m/s) feels on a train that runs at most
    /// `maxSpeed`, 0 at `start` and below to 1: 60 % how fast it is of
    /// 300 km/h and 40 % how fast it is for this train, so a local at its
    /// 90 km/h is brisk while a high-speed train at 90 has hardly begun.
    public static func blended(speed: Float, maxSpeed: Float?, from start: Float) -> Float {
        guard speed.isFinite, speed > start else { return 0 }
        let own = maxSpeed.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? defaultTopSpeed
        let cap = max(own, start + 5)
        let absolute = min((speed - start) / (referenceTopSpeed - start), 1)
        let relative = min((speed - start) / (cap - start), 1)
        return absoluteShare * absolute + relativeShare * relative
    }

    /// ``blended(speed:maxSpeed:from:)`` eased at both its ends.
    public static func strength(speed: Float, maxSpeed: Float?, from start: Float) -> Float {
        smoothstep(0, 1, blended(speed: speed, maxSpeed: maxSpeed, from: start))
    }

    // MARK: The cab's lens

    /// Up to this speed (50 km/h) the cab's lens never moves, so a stopping
    /// mark is judged through the same lens all the way in.
    public static let lensStartSpeed: Float = 50 / 3.6
    /// The widest the cab's lens opens, on a screen held on its side and
    /// upright.
    public static let widestLensLandscape: Float = 84 * .pi / 180
    public static let widestLensPortrait: Float = 90 * .pi / 180

    /// The cab's lens (radians, top to bottom) at `speed`.
    public static func cabLens(speed: Float, maxSpeed: Float?, viewport: (width: Float, height: Float), reduceMotion: Bool) -> Float {
        let still = Map3DFollow.cabLens
        guard !reduceMotion, speed > lensStartSpeed else { return still }
        let widest = viewport.height > viewport.width ? widestLensPortrait : widestLensLandscape
        return still + (widest - still) * strength(speed: speed, maxSpeed: maxSpeed, from: lensStartSpeed)
    }

    // MARK: Drawing away and braking

    /// The accelerations counted, in m/s²: past them it is a jump (another
    /// game speed), not a train.
    public static let accelerations: ClosedRange<Float> = -2...1.5
    /// How long the push takes to come and go, in seconds.
    public static let accelerationTimeConstant: Float = 0.25
    /// Metres back a m/s² of drawing away, and the most.
    public static let backPerAcceleration: Float = 0.1 / 1.2
    public static let mostBack: Float = 0.12
    /// Metres forward a m/s² of braking, and the most.
    public static let forwardPerBraking: Float = 0.04
    public static let mostForward: Float = 0.08
    /// The most the look lifts or dips.
    public static let mostNod: Float = 0.4 * .pi / 180
    /// The speeds between which the push comes in: none at a stand, so the
    /// eye is where it belongs at a stopping mark.
    static let pushSpeeds: ClosedRange<Float> = 0.1...1.5

    /// How far forward the eye is pushed (metres, back when negative) and
    /// how far the look lifts (radians) at `acceleration` and `speed`.
    public static func push(acceleration: Float, speed: Float) -> (forward: Float, lift: Float) {
        guard acceleration.isFinite, speed.isFinite else { return (0, 0) }
        let a = min(max(acceleration, accelerations.lowerBound), accelerations.upperBound)
        let moving = smoothstep(pushSpeeds.lowerBound, pushSpeeds.upperBound, speed)
        if a >= 0 {
            return (-min(a * backPerAcceleration, mostBack) * moving, a / accelerations.upperBound * mostNod * moving)
        }
        return (min(-a * forwardPerBraking, mostForward) * moving, -(a / accelerations.lowerBound) * mostNod * moving)
    }

    // MARK: The car's tremble

    /// The speed it starts from.
    public static let trembleStartSpeed: Float = 3
    /// The most up and down and side to side, in metres, and the most the
    /// look nods and leans, before ``lowCabTremble``.
    static let trembleUp: Float = 0.0068
    static let trembleAcross: Float = 0.0042
    static let trembleNod: Float = 0.08 * .pi / 180
    static let trembleLean: Float = 0.1 * .pi / 180
    /// How much more is felt with the eye low over the rails.
    public static let lowCabTremble: Float = 1.15

    /// The tremble `seconds` into the ride and `metres` along it: the body
    /// on its springs (1.7 times a second), the wheels on the rails (4.3),
    /// the bogies' slow sway (1.2), and the track's own waves, which come
    /// by how far it has run. `strength` from 0 to 1.
    public static func tremble(seconds: Double, metres: Double, strength: Float) -> Motion {
        guard strength > 0, seconds.isFinite, metres.isFinite else { return .still }
        func wave(_ turns: Double, _ phase: Double) -> Float {
            Float(sin(2 * .pi * (turns - turns.rounded(.down)) + phase))
        }
        let spring = wave(seconds * 1.7, 0), wheels = wave(seconds * 4.3, 1.1), sway = wave(seconds * 1.2, 0.7)
        return Motion(
            forward: 0,
            right: trembleAcross * strength * (0.7 * sway + 0.3 * wave(metres / 41, 0)),
            up: trembleUp * strength * (0.52 * spring + 0.3 * wheels + 0.18 * wave(metres / 25, 0.4)),
            lift: trembleNod * strength * wave(seconds * 1.7, .pi / 2),
            roll: trembleLean * strength * wave(seconds * 1.2, 1.3)
        )
    }

    // MARK: Over the points

    /// How slow a train passes a set of points with no knock, and past what
    /// speed it is the game's clock running fast, in m/s.
    public static let knockSpeeds: ClosedRange<Float> = 4...120
    /// How far the track's curvature (1/m) must have turned from what it
    /// was over the last ``knockMetres``: a set of points sets a car's
    /// length on some 300 m of radius at once, a line's own curves ease in.
    public static let knockCurvature: Float = 0.001
    static let knockMetres: Float = 12
    /// No two knocks nearer than this, in seconds, and how long one lasts.
    public static let knockRest: Float = 1.2
    public static let knockSeconds: Float = 0.2
    /// Its height in metres and its lean, at the most it reaches.
    public static let knockUp: Float = 0.01
    public static let knockLean: Float = 0.18 * .pi / 180

    /// The knock `age` seconds after it began: a wave of 8 a second dying
    /// away, gone at ``knockSeconds``; 1 at its highest.
    static func knock(age: Float) -> Float {
        guard age >= 0, age < knockSeconds else { return 0 }
        return sinf(2 * .pi * 8 * age) * expf(-age / 0.055) * (1 - age / knockSeconds) / 0.53342
    }

    // MARK: What the eye does

    /// How far a frame moves the cab's eye off its place, in metres along
    /// the way it looks, to its right and up, and how far it turns the
    /// look up and round, in radians.
    public struct Motion: Equatable, Sendable {
        public var forward: Float
        public var right: Float
        public var up: Float
        public var lift: Float
        public var roll: Float

        public init(forward: Float = 0, right: Float = 0, up: Float = 0, lift: Float = 0, roll: Float = 0) {
            self.forward = forward
            self.right = right
            self.up = up
            self.lift = lift
            self.roll = roll
        }

        public static let still = Motion()

        static func + (a: Motion, b: Motion) -> Motion {
            Motion(forward: a.forward + b.forward, right: a.right + b.right, up: a.up + b.up, lift: a.lift + b.lift, roll: a.roll + b.roll)
        }
    }

    // MARK: The track's rhythm

    /// What repeats along a track, and every how many metres: the shader's
    /// `trackBeatPeriods`.
    public enum TrackBeat: Float, CaseIterable, Sendable {
        /// Sleepers in ballast.
        case sleepers = 0.6
        /// The joints of a slab track's slabs.
        case slabs = 5
        /// The rings of a tunnel's lining.
        case rings = 6

        /// What a face with no texture carries as its `u` to say that this
        /// repeats along it, its `v` then the metres along the track. No
        /// texture is read there, so nothing else looks at either.
        public var mark: Float { 1_024 + rawValue }
        /// Whole repeats added to a tunnel wall's own `u`, which is its
        /// metres along the track over ``rings``: the texture is the same.
        public static let wallMark: Float = 1_024
    }

    /// How long the shutter stands open, in seconds.
    public static let shutter: Float = 1 / 45
    /// How much lighter and darker the rhythm makes the track, and how
    /// much more with the eye low over the rails.
    public static let beatStrength: Float = 0.08
    public static let lowCabBeat: Float = 0.25
    /// The share of it from a view that stands off the track.
    public static let farBeat: Float = 0.6
    /// Where the shutter's smear reaches the half repeat a frame of a 60 Hz
    /// screen from which a wheel seems to turn backwards, in repeats, and
    /// from where it eases out before that.
    static let shutterHolds: ClosedRange<Float> = 0.45...0.667

    /// How much of something repeating every `period` metres is left when
    /// it runs past at `speed` under the shutter: what a box as long as
    /// the way run leaves of a wave (`sinc`), and nothing from where the
    /// screen's own frames would show it running backwards. The shader's
    /// `map3dShutter`.
    public static func shutterShare(speed: Float, period: Float) -> Float {
        guard speed.isFinite, period > 0 else { return 0 }
        let u = abs(speed) * shutter / period
        let sinc = u < 1e-4 ? 1 : sinf(.pi * u) / (.pi * u)
        return sinc * (1 - smoothstep(shutterHolds.lowerBound, shutterHolds.upperBound, u))
    }

    /// `Map3DUniforms.trackSpeed`: the train's speed, the shutter, how
    /// strong the rhythm is and how much stronger low over the rails. All
    /// 0 (no rhythm, the track as it was) with no train followed, with
    /// Reduce Motion, and in the clay overview.
    public static func trackRow(follow: Map3DFollow?, speed: Float, clayOverview: Bool, reduceMotion: Bool) -> [Float] {
        guard let follow, follow.isOnRails, !clayOverview, !reduceMotion, speed.isFinite else { return [0, 0, 0, 0] }
        let near = follow.view == .cab || follow.view == .back
        return [max(speed, 0), shutter, near ? 1 : farBeat, follow.standsLow ? lowCabBeat : 0]
    }

    /// The float of `Map3DUniforms` the row starts at: after the clay
    /// overview's, before the near trees', which stays the last.
    public static let uniformOffset = 180

    // MARK: Marker posts beside the track

    /// Decision 1971: a marker post every this many metres on both sides of
    /// the track, so that something near and upright comes past at an even
    /// pace where nothing else stands: a viaduct, an embankment, a snowfield,
    /// a long tunnel.
    public static let flowSpacing: Float = 45
    /// How far ahead of the nose they stand, and from where on they are
    /// lower and lower until there they are nothing, in metres.
    public static let flowReach: Float = 300
    static let flowFadeStart: Float = 210
    /// The most posts at once, both sides counted.
    public static let mostFlowPosts = 16

    /// A place on the rails a pair of posts stands beside: on the ground for
    /// good, whatever the train does.
    public struct FlowAnchor: Equatable, Sendable {
        /// The rails' middle, and the level way the train goes there.
        public var point: Map3DPoint
        public var way: Map3DPoint
        /// How far ahead of the nose it is now, along the rails.
        public var metres: Float
        /// How much of its posts shows, 0 to 1.
        public var strength: Float
    }

    /// How much of a post `metres` ahead shows at `speed`: all of it to
    /// ``flowFadeStart``, none from ``flowReach``; and none when the game's
    /// clock runs so fast that they would only flicker.
    public static func flowStrength(metres: Float, speed: Float) -> Float {
        guard metres.isFinite, metres >= 0, speed.isFinite else { return 0 }
        return (1 - smoothstep(flowFadeStart, flowReach, metres)) * shutterShare(speed: speed, period: flowSpacing)
    }

    /// The places ahead of a train with its `nose` there facing `heading`
    /// (radians clockwise from north), the nearest first. Those in
    /// `standing` still ahead stay exactly where they are; new ones go on
    /// from the last, `spacing` on along the track. With none standing the
    /// first is where the line ahead next crosses a whole `spacing` of the
    /// map's own metres, so it does not depend on where the train is. `along`
    /// goes some metres along the track from a place (`nil` where it ends);
    /// straight on when not given.
    public static func opticalFlowAnchors(
        aheadOf nose: Map3DPoint, heading: Float, speed: Float, maxDistance: Float = flowReach, spacing: Float = flowSpacing,
        standing: [FlowAnchor] = [],
        along: (_ point: Map3DPoint, _ way: Map3DPoint, _ metres: Float) -> (point: Map3DPoint, way: Map3DPoint)? = { ($0 + $1 * $2, $1) }
    ) -> [FlowAnchor] {
        guard heading.isFinite, speed.isFinite, nose.x.isFinite, nose.y.isFinite, nose.z.isFinite, spacing > 1, maxDistance > 0 else { return [] }
        let forward = Map3DPoint(sinf(heading), 0, -cosf(heading))
        var anchors = Array(standing.drop { ($0.point - nose).dot(forward) <= 0 })
        if let first = anchors.first {
            let gap = Map3DPoint(first.point.x - nose.x, 0, first.point.z - nose.z).length
            for index in anchors.indices { anchors[index].metres = gap + Float(index) * spacing }
        } else {
            // In 64 bits: 300 km from the map's origin a float holds 3 cm.
            let at = Double(nose.x) * Double(forward.x) + Double(nose.z) * Double(forward.z), step = Double(spacing)
            let gap = Float(step - (at - (at / step).rounded(.down) * step))
            guard gap <= maxDistance, let start = along(nose, forward, gap) else { return [] }
            anchors = [FlowAnchor(point: start.point, way: start.way, metres: gap, strength: 0)]
        }
        while anchors.count < mostFlowPosts / 2, let last = anchors.last, last.metres + spacing <= maxDistance,
              let next = along(last.point, last.way, spacing) {
            anchors.append(FlowAnchor(point: next.point, way: next.way, metres: last.metres + spacing, strength: 0))
        }
        for index in anchors.indices { anchors[index].strength = flowStrength(metres: anchors[index].metres, speed: speed) }
        return anchors
    }

    /// A post as the shader's `Map3DFlowPost` takes it, 32 bytes.
    public struct FlowPost: Equatable, Sendable {
        /// The middle of its foot, and how tall it stands from there.
        public var foot: Map3DPoint
        public var height: Float
        /// The level way the train passes it.
        public var way: Map3DPoint
        /// How much of its height shows.
        public var strength: Float

        var floats: [Float] { [foot.x, foot.y, foot.z, height, way.x, way.z, strength, 0] }
    }

    /// `posts`, at most ``mostFlowPosts``, as the shader reads them.
    public static func flowPostFloats(_ posts: [FlowPost]) -> [Float] { posts.prefix(mostFlowPosts).flatMap(\.floats) }

    /// Across and along the track, in metres (the shader's `flowPostHalf`);
    /// the plate that shines back is on the side the train comes from, under
    /// its top.
    static let postAcross: Float = 0.24
    static let postAlong: Float = 0.12
    /// Its corners: a box with no underside, and the plate; 12 triangles.
    public static let flowPostVertices = 36

    // MARK: Air past the edges of the picture

    /// Decision 1971: up to this speed (120 km/h) there is none.
    public static let airStartSpeed: Float = 120 / 3.6
    /// The most any of it covers, from 300 km/h on.
    public static let mostAir: Float = 0.14
    /// Nearer the picture's middle than this (1 is its edge) there is none:
    /// the signals, the boards and the stopping mark are seen as they are.
    public static let airClearRadius: Float = 0.72
    static let airFullRadius: Float = 1.15
    /// Every how many metres run the lines come again; whole numbers of them
    /// to where the count starts over (the shader's `airCells`).
    static let airPeriod: Float = 25
    static let airCells: Float = 64

    /// How strong the lines of air are at `speed` for `follow`'s view.
    public static func airStrength(speed: Float, follow: Map3DFollow?, reduceMotion: Bool) -> Float {
        guard let follow, follow.view == .cab, follow.isOnRails, !reduceMotion, speed.isFinite, speed > airStartSpeed else { return 0 }
        return mostAir * smoothstep(airStartSpeed, referenceTopSpeed, speed) * shutterShare(speed: speed, period: airPeriod)
    }

    /// How much of it shows `radius` from the picture's middle: the shader's
    /// mask.
    public static func airShare(radius: Float) -> Float { smoothstep(airClearRadius, airFullRadius, radius) }

    /// `Map3DAirUniforms`, 12 floats: the strength, the lines run past, the
    /// picture's shape and a pixel's height; where the track ahead vanishes
    /// (moved aside with the picture) and the two radii; the colour, a cold
    /// white with a little of the sky, dim at night. `nil` with none to draw.
    public static func airRows(strength: Float, metres: Double, camera: Map3DCamera, pixelsTall: Float, sky: SIMD3<Float>, night: Float) -> [Float]? {
        guard strength > 0, metres.isFinite, pixelsTall > 0 else { return nil }
        let cells = Double(airCells), run = max(metres, 0) / Double(airPeriod)
        let level = tanf(.pi / 2 - camera.tilt) / tanf(camera.fieldOfViewTall / 2)
        let light = (SIMD3<Float>(0.86, 0.93, 1) * 0.75 + sky * 0.25) * (1 - 0.55 * min(max(night, 0), 1))
        return [min(strength, mostAir), Float(run - (run / cells).rounded(.down) * cells),
                max(camera.viewport.width, 1) / max(camera.viewport.height, 1), 2 / pixelsTall,
                Float(camera.framingShift.x), Float(camera.framingShift.y) + level, airClearRadius, airFullRadius,
                min(light.x, 1), min(light.y, 1), min(light.z, 1), 0]
    }

    // MARK: The cab round the driver

    /// Decision 1971: how far the cab's window frame, posts and desk stand
    /// off their place round the eye, in metres along the look, to the right
    /// and up, and how far they are turned to the right, in radians.
    public struct CabShift: Equatable, Sendable {
        public var forward: Float
        public var right: Float
        public var up: Float
        public var turn: Float

        public static let none = CabShift(forward: 0, right: 0, up: 0, turn: 0)

        /// `eye`, the driver's in the cab's own space (ahead, left, up), with
        /// the cab moved round it.
        public func eye(_ eye: Map3DPoint) -> Map3DPoint { Map3DPoint(eye.x - forward, eye.y + right, eye.z - up) }
    }

    /// The most the cab moves and turns: both together, on a window post
    /// 0.8 m off, are under 3 points of a phone's screen.
    public static let mostCabShift: Float = 0.0052
    public static let mostCabTurn: Float = 0.1 * .pi / 180
    /// How long the cab takes to swing out on a curve, in seconds: behind
    /// the camera's own lean (``Map3DFollow/curveLeanTimeConstant``).
    static let cabSwingSeconds: Float = 0.55

    /// The cab's place at `acceleration` (as felt), `swing` (-1 to 1, right
    /// curves above 0), `tremble` (0 to 1) `seconds` into the ride. It has a
    /// weight of its own: drawing away it is ahead of the driver thrown back
    /// and sits down on its springs, braking the other way, and on a curve
    /// it swings out and turns in late.
    public static func cabShift(acceleration: Float, swing: Float, tremble: Float, seconds: Double, speed: Float) -> CabShift {
        guard acceleration.isFinite, swing.isFinite, tremble.isFinite, seconds.isFinite, speed.isFinite else { return .none }
        let moving = smoothstep(pushSpeeds.lowerBound, pushSpeeds.upperBound, speed)
        guard moving > 0 else { return .none }
        let a = min(max(acceleration, accelerations.lowerBound), accelerations.upperBound)
        let pull = a >= 0 ? a / accelerations.upperBound : -a / accelerations.lowerBound
        let out = min(max(swing, -1), 1), shake = min(max(tremble, 0), 1)
        func wave(_ turns: Double, _ phase: Double) -> Float { Float(sin(2 * .pi * (turns - turns.rounded(.down)) + phase)) }
        var forward = 0.0045 * pull
        var right = -0.0048 * out + 0.0008 * shake * wave(seconds * 2.6, 0.4)
        var up = -0.003 * pull + 0.0012 * shake * wave(seconds * 3.7, 2.1)
        let far = (forward * forward + right * right + up * up).squareRoot()
        let held = moving * (far > mostCabShift ? mostCabShift / far : 1)
        forward *= held
        right *= held
        up *= held
        return CabShift(forward: forward, right: right, up: up, turn: -mostCabTurn * out * moving)
    }

    static func smoothstep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        guard high > low else { return x < low ? 0 : 1 }
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Decision 1966: what of ``Map3DSpeedSense`` lasts from frame to frame,
/// one for the 3D map, stepped once a frame for the vehicle followed.
public struct Map3DSpeedSenseState: Equatable, Sendable {
    private var subject: Map3DFollow.Subject?
    private var nose: Map3DPoint?
    /// The speed last read, and how long ago it changed.
    private var lastSpeed: Float = 0
    private var sinceChange: Float = 0
    private var changeLasted: Float = 0
    private var heldAcceleration: Float = 0
    /// The acceleration as felt, eased.
    public private(set) var acceleration: Float = 0
    /// The followed train's speed, m/s, eased between the seconds it is
    /// read at; 0 for any other vehicle.
    public private(set) var speed: Float = 0
    private var seconds: Double = 0
    /// How far it has run since it was followed, in metres.
    public private(set) var metres: Double = 0
    private var settledCurvature: Float?
    private var sinceKnock: Float = .infinity
    private var knockSide: Float = 0
    /// What this frame does to the cab's eye.
    public private(set) var motion = Map3DSpeedSense.Motion.still
    /// Decision 1971: how far the cab has swung out on the curve, and where
    /// it stands round the eye this frame.
    private var swing: Float = 0
    public private(set) var cabShift = Map3DSpeedSense.CabShift.none

    public init() {}

    /// A step of `elapsed` seconds for `follow`'s vehicle at `pose`. A
    /// picture that stands still though the train has a speed (the game is
    /// paused) holds everything where it is. A vehicle that is not a train,
    /// or Reduce Motion, is still.
    @discardableResult
    public mutating func advance(_ pose: Map3DFollow.Pose, follow: Map3DFollow, elapsed: Double, reduceMotion: Bool) -> Map3DSpeedSense.Motion {
        typealias Sense = Map3DSpeedSense
        guard follow.isOnRails, !reduceMotion else {
            self = Map3DSpeedSenseState()
            return motion
        }
        let read = pose.speed.isFinite ? max(pose.speed, 0) : 0
        guard subject == follow.subject, elapsed.isFinite, elapsed >= 0, elapsed < 0.5 else {
            // Another train, or a break in the frames: from its speed now,
            // with no push.
            self = Map3DSpeedSenseState()
            subject = follow.subject
            nose = pose.nose
            lastSpeed = read
            speed = read
            settledCurvature = pose.curvature
            return motion
        }
        let isHeld = nose == pose.nose && read > 0.1
        nose = pose.nose
        guard elapsed > 0, !isHeld else { return motion }
        let dt = Float(elapsed)
        let ease = 1 - expf(-dt / Sense.accelerationTimeConstant)

        // A timetabled train's speed is read once a second, one driven by
        // hand at every frame: the change over the time it took, held until
        // the next is due.
        sinceChange += dt
        if abs(read - lastSpeed) > 0.001 {
            let took = min(sinceChange, 2)
            heldAcceleration = min(max((read - lastSpeed) / took, Sense.accelerations.lowerBound), Sense.accelerations.upperBound)
            lastSpeed = read
            changeLasted = took
            sinceChange = 0
        } else if sinceChange > changeLasted * 1.5 {
            heldAcceleration = 0
        }
        acceleration += (heldAcceleration - acceleration) * ease
        speed = read <= 0.1 ? read : speed + (read - speed) * ease

        seconds += elapsed
        // The clock running fast must not make noise of the track's waves.
        metres += Double(min(read, Sense.knockSpeeds.upperBound)) * elapsed

        // Over the points.
        sinceKnock += dt
        if let curvature = pose.curvature, curvature.isFinite {
            let settled = settledCurvature ?? curvature
            let turned = curvature - settled
            if abs(turned) > Sense.knockCurvature, sinceKnock >= Sense.knockRest, Sense.knockSpeeds.contains(read) {
                sinceKnock = 0
                knockSide = turned > 0 ? -1 : 1
                settledCurvature = curvature
            } else {
                settledCurvature = settled + turned * (1 - expf(-read * dt / Sense.knockMetres))
            }
        } else {
            settledCurvature = nil
        }

        let leant = Map3DFollow.targetCurveLean(curvature: pose.curvature ?? 0, speed: read) / Map3DFollow.maxCurveLean
        swing += (leant - swing) * (1 - expf(-dt / Sense.cabSwingSeconds))

        guard read > 0.1 else {
            motion = .still
            cabShift = .none
            return motion
        }
        let push = Sense.push(acceleration: acceleration, speed: speed)
        let tremble = Sense.strength(speed: speed, maxSpeed: pose.maxSpeed, from: Sense.trembleStartSpeed)
            * (follow.standsLow ? Sense.lowCabTremble : 1)
        let knock = Sense.knock(age: sinceKnock)
        motion = Sense.Motion(forward: push.forward, lift: push.lift)
            + Sense.tremble(seconds: seconds, metres: metres, strength: tremble)
            + Sense.Motion(up: Sense.knockUp * knock, roll: Sense.knockLean * knock * knockSide)
        cabShift = Sense.cabShift(acceleration: acceleration, swing: swing, tremble: tremble, seconds: seconds, speed: speed)
        return motion
    }
}

/// Decision 1971: the marker posts beside the track of the train followed,
/// each put up once, as it comes within ``Map3DSpeedSense/flowReach``, and
/// left where it stands until the nose has passed it.
public struct Map3DOpticalFlow: Sendable {
    private typealias Sense = Map3DSpeedSense
    private var train: TrainID?
    private var track = 0
    private var anchors: [Map3DSpeedSense.FlowAnchor] = []
    /// The posts of each of ``anchors``.
    private var posts: [[Map3DSpeedSense.FlowPost]] = []

    public init() {}

    /// The posts ahead of `head`'s train in `scene`, whose chunks streamed in
    /// beyond it laid `streamed`'s platforms; none for no train.
    public mutating func posts(ahead head: Map3DTrains.Head?, in scene: Map3DScene, streamed: Map3DTrainDoors.StreamedPlatforms = .init()) -> [Map3DSpeedSense.FlowPost] {
        posts(ahead: head, cover: scene.trackCover, crossings: { scene.levelCrossings.map { ($0.point, $0.spread) } }) {
            scene.platformGuides.values.flatMap(\.self) + streamed.byStation.values.flatMap(\.self)
        }
    }

    mutating func posts(
        ahead head: Map3DTrains.Head?, cover: Map3DTrackCover, crossings: () -> [(point: Map3DPoint, spread: Float)] = { [] },
        platforms: () -> [Map3DScene.PlatformGuide] = { [] }
    ) -> [Map3DSpeedSense.FlowPost] {
        guard let head else {
            self = Map3DOpticalFlow()
            return []
        }
        // Another train, the track laid anew, or a train no longer near the
        // posts put up for it (it took the other branch, turned round, or
        // the clock jumped): put up afresh.
        let lost = anchors.first.map { first in
            let to = Map3DPoint(first.point.x - head.nose.x, 0, first.point.z - head.nose.z)
            return to.length > 2 * Sense.flowSpacing || abs(to.dot(Map3DPoint(-head.forward.z, 0, head.forward.x))) > Sense.flowSpacing / 2
        } ?? false
        if train != head.train || track != cover.pieces.count || lost {
            self = Map3DOpticalFlow()
            train = head.train
            track = cover.pieces.count
        }
        let before = anchors
        anchors = Sense.opticalFlowAnchors(aheadOf: head.nose, heading: Map3DFollow.heading(of: head.forward), speed: head.speed, standing: before) {
            cover.along(from: $0, way: $1, metres: $2)
        }
        let passed = anchors.first.flatMap { first in before.firstIndex { $0.point == first.point } } ?? before.count
        posts.removeFirst(min(passed, posts.count))
        if posts.count < anchors.count {
            let crossings = crossings(), platforms = platforms()
            for anchor in anchors[posts.count...] {
                posts.append(cover.flowPosts(beside: anchor, crossings: crossings, platforms: platforms))
            }
        }
        return zip(anchors, posts).flatMap { anchor, pair in
            pair.map { post in
                var post = post
                post.strength = anchor.strength
                return post
            }
        }.filter { $0.strength > 0.001 }
    }
}

/// Decision 1971: the drawn rails as the marker posts read them.
extension Map3DTrackCover {
    /// How far apart two pieces' ends are at most where one goes on into the
    /// other, in metres.
    private static let joint: Float = 0.3

    /// The place `metres` along the rails from `point` on them, going `way`:
    /// on from piece to piece by the straightest way where the track parts.
    /// `nil` off the rails, or where they end before that.
    func along(from point: Map3DPoint, way: Map3DPoint, metres: Float) -> (point: Map3DPoint, way: Map3DPoint)? {
        guard var (index, at) = piece(under: point, way: way) else { return nil }
        var left = metres, way = way
        // Never round and round a loop of pieces too short to count.
        for _ in 0..<512 {
            let piece = pieces[index], line = piece.b - piece.a
            guard let ahead = Map3DPoint(line.x, 0, line.z).normalized else { return nil }
            let forwards = ahead.dot(way) >= 0, end = forwards ? piece.b : piece.a
            way = forwards ? ahead : -ahead
            let room = Map3DPoint(end.x - at.x, 0, end.z - at.z).length
            if room >= left {
                return (room > 0 ? at + (end - at) * (left / room) : at, way)
            }
            left -= room
            var next: (index: Int, dot: Float)?
            for other in cells[Self.key(x: end.x, z: end.z)] ?? [] where other != index {
                for (near, far) in [(pieces[other].a, pieces[other].b), (pieces[other].b, pieces[other].a)] where (near - end).length < Self.joint {
                    guard let on = Map3DPoint(far.x - near.x, 0, far.z - near.z).normalized else { continue }
                    let dot = on.dot(way)
                    if dot > max(next?.dot ?? 0.9, 0.9) { next = (other, dot) }
                }
            }
            guard let next else { return nil }
            index = next.index
            // At the joint, facing on, so the next turn of the loop reads
            // which way along the piece that is.
            at = end
            way = Map3DPoint(pieces[index].b.x - pieces[index].a.x, 0, pieces[index].b.z - pieces[index].a.z).normalized.map { $0.dot(way) >= 0 ? $0 : -$0 } ?? way
        }
        return nil
    }

    /// The piece `point` lies on, running `way` (either end first), and the
    /// place on it.
    private func piece(under point: Map3DPoint, way: Map3DPoint) -> (index: Int, at: Map3DPoint)? {
        var best: (index: Int, at: Map3DPoint, off: Float)?
        for index in cells[Self.key(x: point.x, z: point.z)] ?? [] {
            guard let (at, off, dot) = Self.beside(pieces[index], point), off <= Self.reach, abs(at.y - point.y) <= Self.rise,
                  abs(dot.dot(way)) > 0.9, off < best?.off ?? .infinity else { continue }
            best = (index, at, off)
        }
        return best.map { ($0.index, $0.at) }
    }

    /// The place on `piece` nearest `point` seen from above, how far off it
    /// is, and the piece's way.
    private static func beside(_ piece: Piece, _ point: Map3DPoint) -> (at: Map3DPoint, off: Float, way: Map3DPoint)? {
        let line = Map3DPoint(piece.b.x - piece.a.x, 0, piece.b.z - piece.a.z)
        guard let way = line.normalized else { return nil }
        let share = min(max(Map3DPoint(point.x - piece.a.x, 0, point.z - piece.a.z).dot(line) / line.dot(line), 0), 1)
        let at = piece.a + (piece.b - piece.a) * share
        return (at, Map3DPoint(point.x - at.x, 0, point.z - at.z).length, way)
    }

    /// The posts beside `anchor`, one on each side past the outermost of the
    /// tracks side by side there: in the ground, on a viaduct's parapet, on
    /// a tunnel's wall. None beside a guideway or in a street, at a level
    /// crossing, by a platform, or in another track's way.
    func flowPosts(beside anchor: Map3DSpeedSense.FlowAnchor, crossings: [(point: Map3DPoint, spread: Float)],
                   platforms: [Map3DScene.PlatformGuide]) -> [Map3DSpeedSense.FlowPost] {
        guard let (index, _) = piece(under: anchor.point, way: anchor.way) else { return [] }
        let piece = pieces[index]
        guard let deck = piece.markerDeck,
              !crossings.contains(where: { abs($0.point.y - anchor.point.y) < 3 && ($0.point - anchor.point).length < 8 + $0.spread }) else { return [] }
        let out: Float, foot: Float, top: Float
        if piece.isTunnel {
            (out, foot, top) = (Map3DScene.Builder.boreHalfWidth - 0.03, 0.7, 1.6)
        } else if piece.isViaduct {
            (out, foot, top) = ((deck - Map3DViaduct.parapetWidth) / 2, -Map3DScene.Builder.bedDrop, Map3DViaductBarrier.parapetTop + 0.45)
        } else {
            // Its foot well into the bed's shoulder, its top under a
            // platform's and the low cab's eye.
            (out, foot, top) = (2.7, -1.5, 0.95)
        }
        let right = Map3DPoint(-anchor.way.z, 0, anchor.way.x)
        return [Float(-1), 1].compactMap { side in
            guard let edge = outermostTrack(from: anchor.point, out: right * side) else { return nil }
            let at = anchor.point + right * (side * (edge + out))
            guard !isTrack(near: at, within: 1.9),
                  !platforms.contains(where: { guide in
                      zip(guide.line, guide.line.dropFirst()).contains { a, b in
                          let line = Map3DPoint(b.x - a.x, 0, b.z - a.z)
                          let share = min(max(Map3DPoint(at.x - a.x, 0, at.z - a.z).dot(line) / max(line.dot(line), 1e-6), 0), 1)
                          let near = a + (b - a) * share
                          return abs(near.y - at.y) < 3 && Map3DPoint(at.x - near.x, 0, at.z - near.z).length < abs(guide.offset) + 5
                      }
                  }) else { return nil }
            return Map3DSpeedSense.FlowPost(foot: at + Map3DPoint(0, foot, 0), height: top - foot, way: anchor.way, strength: 0)
        }
    }

    /// How far to the `out` side of `point` the last of the tracks side by
    /// side lies, 0 with none there; `nil` for more than a wide yard's.
    private func outermostTrack(from point: Map3DPoint, out: Map3DPoint) -> Float? {
        var edge: Float = 0
        for _ in 0..<6 {
            var next: Float?
            let looked = point + out * (edge + 4)
            for index in nearby(looked) {
                guard let (at, off, way) = Self.beside(pieces[index], looked), off < 2.8, abs(at.y - point.y) < Self.rise,
                      abs(way.dot(out)) < 0.35 else { continue }
                let lateral = (at - point).dot(out)
                if lateral > edge + 1.5, lateral < next ?? .infinity { next = lateral }
            }
            guard let next else { return edge }
            edge = next
        }
        return nil
    }

    private func isTrack(near point: Map3DPoint, within reach: Float) -> Bool {
        nearby(point).contains { index in
            Self.beside(pieces[index], point).map { $0.off < reach && abs($0.at.y - point.y) < Self.rise } ?? false
        }
    }

    /// The pieces in the squares within 4 m of `point`.
    private func nearby(_ point: Map3DPoint) -> Set<Int> {
        let low = Self.key(x: point.x - 4, z: point.z - 4), high = Self.key(x: point.x + 4, z: point.z + 4)
        var found = Set<Int>()
        for row in low.row...high.row {
            for column in low.column...high.column { found.formUnion(cells[Map3DScene.ChunkKey(column: column, row: row)] ?? []) }
        }
        return found
    }
}

extension Map3DVertex {
    /// Decision 1966: marks a corner of a tunnel's lining as `metres` along
    /// it, for its rings. A painted wall keeps its texture's height and
    /// takes the metres in place of where its own piece began.
    mutating func markRing(at metres: Float) {
        typealias Beat = Map3DSpeedSense.TrackBeat
        if layer < 0 {
            u = Beat.rings.mark
            v = metres
        } else {
            u = Beat.wallMark + metres / Beat.rings.rawValue
        }
    }
}

extension Map3DMesh {
    /// Decision 1966: marks the corners from `start` on with the metres
    /// along their tunnel, as `metres` gives them by where each stands.
    mutating func markRings(from start: Int, metres: (Map3DPoint) -> Float) {
        restyleVertices(from: start) { $0.markRing(at: metres($0.position)) }
    }
}

extension Map3DFollow {
    /// Whether a train is followed, the player's or a real timetable's.
    public var isOnRails: Bool {
        switch subject {
        case .train, .realTrain: true
        case .bus, .cabin, .ferry, .aircraft: false
        }
    }

    /// How high the eye stands over the rails in the low view, in metres:
    /// half the driver's, so the sleepers stream by twice as fast.
    public static let lowCabEyeHeight: Float = 1.04

    /// Whether the cab's eye is the low one now: a train's cab view with
    /// ``lowCab`` on.
    public var standsLow: Bool { lowCab && view == .cab && isOnRails }

    /// Where the app keeps whether the cab view is the low one.
    public static let lowCabKey = "map3DFollowLowCab"

    /// The button's name.
    public static func lowCabText(in language: DisplayLanguage) -> String {
        language.text("Rail-Level", "貼軌")
    }

    /// What the button is, for VoiceOver.
    public static func lowCabLabel(in language: DisplayLanguage) -> String {
        language.text("Low rail-level view", "低位貼軌視角")
    }

    /// What it does, for VoiceOver.
    public static func lowCabHint(in language: DisplayLanguage) -> String {
        language.text("Looks ahead from 1 m above the rails, for a stronger sense of speed.", "貼近軌道看前方，放大速度感。")
    }

    /// `camera`, the cab's, with `motion` in it: the eye moved and the look
    /// turned about it. Any other view as it is. The next frame's camera is
    /// worked out from `camera`, not from this one, so nothing adds up.
    public func sensed(_ camera: Map3DCamera, motion: Map3DSpeedSense.Motion) -> Map3DCamera {
        guard view == .cab, isOnRails, motion != .still else { return camera }
        var next = camera
        let eye = camera.eye + camera.forward * motion.forward + camera.right * motion.right + Map3DPoint(0, motion.up, 0)
        let tilt = camera.tilt + motion.lift
        next.pitch = tilt
        next.roll = camera.roll + motion.roll
        next.target = eye + next.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
        return next
    }
}
