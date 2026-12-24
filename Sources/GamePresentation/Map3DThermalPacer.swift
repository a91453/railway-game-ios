// Decision 1893: how hard the iPhone's 3D map works while nobody touches it,
// so the phone stays cooler: how many frames a second, whether any at all,
// how many pixels a point, and when the sun's shadow map is drawn again.
// After Android's `Map3DFramePacer` (decision 1883), on top of
// ``Map3DFramePacing`` (a sheet over the map, the game paused).

/// Paces the 3D map by what the player does, what covers the map, the
/// phone's heat and how long the frames take. All of it is told by the
/// caller, times too, so the same calls always give the same answers.
public struct Map3DThermalPacer: Equatable, Sendable {
    /// The device's setting that saves power on the 3D map (off unless set).
    public static let powerSaverKey = "alongtheline.powerSaver3D"

    /// Under a finger, following a vehicle, driving or flying.
    public static let fullRate = 60
    /// The camera at rest, or saving power with no finger on the map.
    public static let restRate = 30
    /// The phone critically hot, with no finger on the map.
    public static let criticalRate = 20
    /// The rates stepped down through while the frames take too long.
    public static let lagRates = [30, 20, 15]
    /// How long the camera and the fingers rest before the map slows down.
    public static let restSeconds = 1.5

    /// What the map is asked to show, and how the phone is.
    public struct Conditions: Equatable, Sendable {
        /// The 3D look's own rate (``Map3DQuality/Plan/framesPerSecond``),
        /// never exceeded.
        public var base: Int
        /// The camera has not moved for ``Map3DThermalPacer/restSeconds``.
        public var isCameraStill: Bool
        public var isFollowing: Bool
        /// The player drives a train by hand.
        public var isDriving: Bool
        /// The camera is on its way to another view.
        public var isFlying: Bool
        /// A sheet lies over the map, part of which may still show.
        public var isCovered: Bool
        /// Nothing of the map can be seen (the app in the background, a
        /// full screen over it).
        public var isHidden: Bool
        public var isGamePaused: Bool
        public var heat: Map3DQuality.Heat
        public var powerSaver: Bool

        public init(base: Int = Map3DThermalPacer.fullRate, isCameraStill: Bool = false, isFollowing: Bool = false, isDriving: Bool = false,
                    isFlying: Bool = false, isCovered: Bool = false, isHidden: Bool = false, isGamePaused: Bool = false,
                    heat: Map3DQuality.Heat = .nominal, powerSaver: Bool = false) {
            self.base = base
            self.isCameraStill = isCameraStill
            self.isFollowing = isFollowing
            self.isDriving = isDriving
            self.isFlying = isFlying
            self.isCovered = isCovered
            self.isHidden = isHidden
            self.isGamePaused = isGamePaused
            self.heat = heat
            self.powerSaver = powerSaver
        }

        var savesPower: Bool { powerSaver || heat >= .serious }
    }

    /// What the view does now.
    public struct Pace: Equatable, Sendable {
        /// The frames a second to draw; 0 while hidden.
        public var framesPerSecond: Int
        public var isPaused: Bool { framesPerSecond == 0 }
        /// The rate ``Map3DLoadGovernor`` judges the frames against, or
        /// `nil` while they are held back on purpose and say nothing of
        /// what the device can draw. While they lag it is the rate they
        /// lag behind, so the look still steps down.
        public var governorAim: Int?
    }

    private var lastTouch: Double?
    /// The rate the lagging frames are held to, if any.
    public private(set) var lagRate: Int?
    private var lateFrames = 0
    private var steadyFrames = 0
    /// How many steady frames the next step up takes: more after one that
    /// did not last, so the rate does not swing up and down.
    private var steadyNeeded = Self.steadyFramesNeeded
    /// The frames since the last step up, while it may still prove wrong.
    private var sinceStepUp: Int?

    public init() {}

    // MARK: - The rate

    /// A finger touched or moved the map.
    public mutating func noteTouch(at time: Double) { lastTouch = time }

    private func isTouched(at time: Double) -> Bool {
        lastTouch.map { time - $0 < Self.restSeconds } ?? false
    }

    /// The rate before the frames' own times are looked at.
    static func rate(_ now: Conditions, touched: Bool) -> Int {
        let base = max(1, now.base)
        // A finger can only be on a covered map where it shows.
        if touched { return min(base, now.heat >= .critical ? restRate : fullRate) }
        let paced = Map3DFramePacing.targetFramesPerSecond(base: base, coveredBySheet: now.isCovered, isPaused: now.isGamePaused,
                                                           isCameraStill: now.isCameraStill, isFollowing: now.isFollowing)
        if now.isDriving || now.isFlying { return min(paced, now.heat >= .critical ? restRate : fullRate) }
        if now.savesPower { return min(paced, now.heat >= .critical ? criticalRate : restRate) }
        return min(paced, now.isCameraStill && !now.isFollowing ? restRate : fullRate)
    }

    public func pace(_ now: Conditions, at time: Double) -> Pace {
        guard !now.isHidden else { return Pace(framesPerSecond: 0, governorAim: nil) }
        let touched = isTouched(at: time), wanted = Self.rate(now, touched: touched)
        if let lagRate, lagRate < wanted, !touched, !now.isDriving, !now.isFlying {
            return Pace(framesPerSecond: lagRate, governorAim: steadyFrames == 0 ? wanted : nil)
        }
        return Pace(framesPerSecond: wanted, governorAim: wanted < max(1, now.base) ? nil : wanted)
    }

    // MARK: - Frames that take too long

    /// More late frames in a row than this step the rate down.
    public static let lateFramesAllowed = 3
    /// The steady frames in a row that step it up again, and the most it
    /// takes after steps up that did not last.
    public static let steadyFramesNeeded = 15
    public static let mostSteadyFramesNeeded = 240
    /// A step down within this many frames of a step up undoes it.
    static let relapseFrames = 120
    /// The least time, in milliseconds, that makes a frame late: a 30 a
    /// second frame's.
    public static let lateMilliseconds = 1_000.0 / 30

    /// Takes one drawn frame's times: `work`, the longer of its CPU and GPU
    /// time, and `interval` since the frame before it, both in milliseconds.
    /// Frames drawn for a finger, a flight or a hand-driven train are not
    /// looked at: those are never slowed down.
    public mutating func noteFrame(work: Double, interval: Double, _ now: Conditions, at time: Double) {
        guard !now.isHidden, !isTouched(at: time), !now.isDriving, !now.isFlying else {
            lateFrames = 0
            return
        }
        let wanted = Self.rate(now, touched: false)
        let shown = min(wanted, lagRate ?? wanted)
        let expected = 1_000 / Double(shown)
        if let since = sinceStepUp { sinceStepUp = since + 1 < Self.relapseFrames ? since + 1 : nil }
        // The screen's own beat makes an interval a little longer than asked.
        let missed = interval > max(expected * 1.4, Self.lateMilliseconds + 1)
        if missed || work > max(expected, Self.lateMilliseconds) {
            steadyFrames = 0
            lateFrames += 1
            if lateFrames > Self.lateFramesAllowed, let slower = Self.lagRates.first(where: { $0 < shown }) {
                lagRate = slower
                lateFrames = 0
                if sinceStepUp != nil { steadyNeeded = min(steadyNeeded * 2, Self.mostSteadyFramesNeeded) }
                sinceStepUp = nil
            }
            return
        }
        lateFrames = 0
        guard let lagRate else {
            // A while without a relapse: quick to step up again.
            if sinceStepUp == nil { steadyNeeded = Self.steadyFramesNeeded }
            return
        }
        // Steady only when the work would fit the next rate up.
        let faster = Self.lagRates.last { $0 > lagRate }
        let room = max(1_000 / Double(faster ?? Self.fullRate), Self.lateMilliseconds) * 0.9
        steadyFrames = work < room ? steadyFrames + 1 : 0
        if steadyFrames >= steadyNeeded {
            self.lagRate = faster
            steadyFrames = 0
            sinceStepUp = 0
        }
    }

    // MARK: - Pixels

    /// The most pixels a point: two by two; High Quality on a cool phone
    /// keeps a little more, and a hot phone draws fewer.
    public static let mostScale = 2.0
    public static let sharpestScale = 2.25
    public static let hotScale = 1.5

    /// The most pixels a point to draw on a screen of `nativeScale`.
    /// `sharpest`: the player asked for High Quality. `ride`: the tier of a
    /// view that follows something (decision 2001), which may draw fewer.
    public static func effectiveContentScale(nativeScale: Double, thermalState: Map3DQuality.Heat, powerSaver: Bool,
                                             sharpest: Bool = false, ride: Map3DRideTier? = nil) -> Double {
        let most: Double
        if thermalState >= .serious {
            most = hotScale
        } else if sharpest, !powerSaver, thermalState == .nominal {
            most = sharpestScale
        } else {
            most = mostScale
        }
        return min(nativeScale, most, ride?.mostScale ?? most)
    }

    // MARK: - The sun's shadow map

    /// The sun turned this far (radians, two degrees) with it high up draws
    /// its shadow map again.
    public static let sunTurn: Float = 2 * .pi / 180

    /// How far the sun may turn before its map is drawn again, with it
    /// toward `sun`: lower down the shadows are longer and run faster, so
    /// less, until ``Map3DSunShadow/turn``, as before.
    public static func sunTurnAllowed(sun: Map3DPoint) -> Float {
        let rise = Map3DSunShadow.sunWay(sun).y
        return min(max(sunTurn * 2 * rise * rise, Map3DSunShadow.turn), sunTurn)
    }

    /// Whether the sun's shadow map `drawn` still does for `wanted`: the
    /// same square, the sun hardly turned. The rain's shelter, looking
    /// straight down, is not the sun's.
    public static func keepsSunMap(_ drawn: Map3DSunShadow.Region, for wanted: Map3DSunShadow.Region) -> Bool {
        guard drawn.extent == wanted.extent, drawn.size == wanted.size, drawn.centre == wanted.centre,
              !Map3DShelter.looksDown(drawn), !Map3DShelter.looksDown(wanted) else { return false }
        // The chord between the two ways: exact enough for small turns,
        // where a cosine in Float is not.
        let apart = drawn.sun - wanted.sun
        let allowed = sunTurnAllowed(sun: wanted.sun)
        return apart.dot(apart) <= allowed * allowed
    }
}
