import Foundation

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
    private var metres: Double = 0
    private var settledCurvature: Float?
    private var sinceKnock: Float = .infinity
    private var knockSide: Float = 0
    /// What this frame does to the cab's eye.
    public private(set) var motion = Map3DSpeedSense.Motion.still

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

        guard read > 0.1 else {
            motion = .still
            return motion
        }
        let push = Sense.push(acceleration: acceleration, speed: speed)
        let tremble = Sense.strength(speed: speed, maxSpeed: pose.maxSpeed, from: Sense.trembleStartSpeed)
            * (follow.standsLow ? Sense.lowCabTremble : 1)
        let knock = Sense.knock(age: sinceKnock)
        motion = Sense.Motion(forward: push.forward, lift: push.lift)
            + Sense.tremble(seconds: seconds, metres: metres, strength: tremble)
            + Sense.Motion(up: Sense.knockUp * knock, roll: Sense.knockLean * knock * knockSide)
        return motion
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
