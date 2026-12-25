import Foundation
import GameCore

// Decision 1954 (SANTA-DRONE): Santa's reindeer sleigh flown by the player
// over the 3D map, as a camera drone is, to see the city's skyline: taken
// over in the air from a pass of ``SantaFlight``, or called over the place
// looked at, while the winter event shows its decorations. The player turns
// it, takes it higher or lower, picks one of four speeds and one of three
// places to watch from; it leans into its turns, keeps off the ground
// whatever is asked of it and stays over the map.
//
// It is a picture only, as Santa's passes are: nothing of the game's rules
// reads it, nothing is saved, no random number decides it, and the same
// steps from the same place give the same flight. It is followed as an
// aircraft (``flight``) and drawn with the studio's sleigh
// (``SantaFlight/Model``). With Reduce Motion it is not offered; should
// Reduce Motion be turned on while it flies, it neither leans nor sways.
//
// Decision 2016: it answers the hand at once. How soon it turns and how
// slowly it leans are two things (``turnSeconds``, ``bankSeconds``), and the
// ground's bumps are smoothed apart from the player's climbing
// (``groundSeconds``), so neither is slowed for the other's sake.

public struct SantaSleighDrone: Equatable, Sendable {
    // MARK: - What the player chooses

    /// The four speeds.
    public enum Speed: Int, CaseIterable, Hashable, Sendable {
        /// Standing still in the air.
        case hover = 0
        case slow = 45
        case cruise = 110
        case dash = 200

        public var kilometresPerHour: Int { rawValue }
        public var metresPerSecond: Double { Double(rawValue) / 3.6 }

        /// Its button's name for VoiceOver; the button shows the number.
        public func text(in language: DisplayLanguage) -> String {
            self == .hover ? language.text("Wait in the Air", "停在空中") : "\(kilometresPerHour) km/h"
        }
    }

    /// Where the player watches from.
    public enum View: String, CaseIterable, Hashable, Sendable {
        /// Behind and above the whole team.
        case chase
        /// Just behind Santa, over the reindeer.
        case sleighSeat
        /// Beside it, the skyline going by behind.
        case side

        /// The follow camera's view it goes by (``Map3DFollow/aircraftViews``),
        /// so that a change flies from one to the other; the sleigh places
        /// its own camera (``Map3DFollow/Pose/Rig``).
        public var follow: Map3DFollow.View {
            switch self {
            case .chase: .back
            case .sleighSeat: .window
            case .side: .side
            }
        }

        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .chase: language.text("Behind", "後方")
            case .sleighSeat: language.text("With Santa", "雪橇上")
            case .side: language.text("Side", "旁邊")
            }
        }

        /// What its button does, for VoiceOver.
        public func hint(in language: DisplayLanguage) -> String {
            switch self {
            case .chase: SantaFlight.hint(.back, in: language)
            case .sleighSeat: language.text("Takes a seat behind Santa and looks ahead over the reindeer.", "坐在聖誕老人身後，越過馴鹿看前方。")
            case .side: SantaFlight.hint(.side, in: language)
            }
        }
    }

    /// The buttons held now: −1 left or down, 1 right or up, 0 neither.
    public struct Controls: Equatable, Sendable {
        public var turn: Int
        public var climb: Int

        public init(turn: Int = 0, climb: Int = 0) {
            self.turn = turn
            self.climb = climb
        }
    }

    // MARK: - How it flies

    /// How high over the ground the player may ask it to fly, metres.
    public static let heights: ClosedRange<Double> = 35...450
    /// How high it goes when called: as a pass flies (``SantaFlight/cruise``).
    public static let startHeight = Double(SantaFlight.cruise)
    /// How far inside the map's edge it is kept, metres.
    public static let edgeMargin = 150.0
    /// The most it leans into a turn, radians.
    public static let mostBank = 14 * Double.pi / 180
    /// Decision 2016: how soon it turns as the button is held or let go,
    /// and how long its lean, which only shows, takes to come and go (time
    /// constants, seconds). One of 0.45 did both, and it swung on after
    /// the button was let go.
    static let turnSeconds = 0.12
    static let bankSeconds = 0.3
    /// How fast it turns at its most, radians a second, at 45 km/h or less
    /// and at 200 km/h: slower when fast, so the city does not swing by.
    static let turnRates = (slow: 32 * Double.pi / 180, fast: 18 * Double.pi / 180)
    /// The most its nose goes up or down, radians: 10°.
    public static let mostPitch = 10 * Double.pi / 180
    /// How fast it gathers speed and slows, m/s². From its fastest it
    /// waits in the air 1.3 s after it is asked to (decision 2016: it took
    /// 4 s, as if the button had not been pressed).
    static let gathering = 9.0
    static let slowing = 42.0
    /// Decision 2016: how many times faster it flies as the game runs
    /// faster, and how soon it comes to that (a time constant, seconds). No
    /// more than 2.5, so that at the game's 10× it does not leave the map,
    /// or the city built round it, behind; it turns and climbs as at 1×.
    static let mostHurry = 2.5
    static let hurrySeconds = 0.5
    /// How fast a held button moves the height asked for, and the fastest it
    /// goes up or down by itself, metres a second.
    static let climbAsked = 28.0
    static let climbMost = 24.0
    /// Decision 2016: how soon it comes to the height asked for, how soon
    /// its rise answers, and how soon it follows the ground's own ups and
    /// downs (time constants, seconds). The second is under a quarter of the
    /// first, so it comes to a height without going past it. The third is
    /// slow, so it does not bob over every bump now that it climbs quickly.
    static let climbSeconds = 0.35
    static let riseSeconds = 0.085
    static let groundSeconds = 0.6
    /// How far ahead it looks for rising ground, seconds of its flight.
    static let lookAhead: [Double] = [0.75, 1.5, 2.5, 4]
    /// The longest one step moves it on, seconds: a frame after the map was
    /// away is not made up for.
    static let longestStep = 0.1
    /// How quickly the camera behind comes round after it, seconds: half of
    /// the way in a tenth of a second.
    static let chaseSeconds = 0.14
    /// Hanging in the air it rises and sinks a little.
    static let breath = (metres: 0.25, seconds: 4.0)
    /// One press of a button by VoiceOver turns it, or moves it up or down,
    /// by this much.
    public static let nudgeTurn = 15 * Double.pi / 180
    public static let nudgeClimb = 20.0

    // MARK: - Where it is

    /// The ground's place under it: metres east (`x`) and south (`z`) in the
    /// world, and its height over the world's datum. Not the scene's place:
    /// the scene is built again round another as it flies on.
    public private(set) var x: Double
    public private(set) var z: Double
    public private(set) var y: Double
    /// The way it faces, radians clockwise from north, and the way the
    /// camera behind it does.
    public private(set) var heading: Double
    public private(set) var chaseHeading: Double
    /// Its lean, right side down positive, and its nose's pitch up, radians.
    public private(set) var bank = 0.0
    public private(set) var pitch = 0.0
    /// Metres a second, along and up.
    public private(set) var speed: Double
    public private(set) var rise = 0.0
    /// How high over the ground it was last.
    public private(set) var heightOverGround: Double
    public private(set) var isAtEdge = false

    public var speedAsked: Speed
    public private(set) var heightAsked: Double
    public var view: View = .chase

    /// How much of the most it turns by now, −1…1: the button's push, eased;
    /// and how much of the most it leans.
    private var turning = 0.0
    private var leaning = 0.0
    /// The ground's height under it, its bumps smoothed: what the height
    /// asked for is measured from.
    private var level: Double
    /// What is left of a nudge's turn, radians.
    private var nudged = 0.0
    /// How many times faster it flies than ``speed``, by the game's speed.
    private var hurry = 1.0
    private var seconds = 0.0

    /// Called up over (`x`, `z`), whose ground is at `ground`: low over it,
    /// rising to ``startHeight``, facing `heading`.
    public init(x: Double, z: Double, ground: Double, heading: Double) {
        self.x = x
        self.z = z
        heightOverGround = Self.heights.lowerBound
        level = ground
        y = ground + Self.heights.lowerBound
        self.heading = Self.turned(heading)
        chaseHeading = self.heading
        speed = Speed.slow.metresPerSecond
        speedAsked = .cruise
        heightAsked = Self.startHeight
    }

    /// Taken over from Santa's pass: it goes on from where it is, `height`
    /// over the ground at `ground`, at the pass's own speed.
    public init(takingOver x: Double, z: Double, y: Double, ground: Double, heading: Double, pitch: Double = 0) {
        self.init(x: x, z: z, ground: ground, heading: heading)
        self.y = max(y, ground + Self.heights.lowerBound)
        heightOverGround = self.y - ground
        heightAsked = Self.clamped(heightOverGround, Self.heights)
        speed = Double(SantaFlight.speed)
        self.pitch = Self.clamped(pitch, -Self.mostPitch...Self.mostPitch)
    }

    /// Whether the player can call it up at `date`: during the winter event
    /// with the festive decorations on, and without Reduce Motion.
    public static func isOffered(at date: Date, festive: Bool, still: Bool, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        !still && WinterEvent.showsDecorations(at: date, switchedOn: festive, calendar: calendar)
    }

    /// Turned by (radians, clockwise) or moved up by (metres) one press.
    public mutating func nudge(turn: Double = 0, climb: Double = 0) {
        nudged = Self.clamped(nudged + (turn.isFinite ? turn : 0), -Double.pi...Double.pi)
        heightAsked = Self.clamped(heightAsked + (climb.isFinite ? climb : 0), Self.heights)
    }

    // MARK: - A step

    /// Decision 2016: how many times faster it flies at the game's `speed`;
    /// 0 while the game is paused, and it is not stepped then.
    public static func pace(at speed: GameSpeed) -> Double {
        guard speed != .paused else { return 0 }
        return min(Double(speed.tenthsPerTick) / Double(GameSpeed.x1.tenthsPerTick), mostHurry)
    }

    /// How fast it goes over the ground, metres a second.
    public var groundSpeed: Double { speed * hurry }

    /// Flies on by `elapsed` seconds with `controls` held, over the ground
    /// at a place (metres east and south; not a number where there is
    /// none), within `map` (its edges, the same way). `pace` is the game's
    /// (``pace(at:)``); `still` is Reduce Motion.
    public mutating func step(elapsed: Double, controls: Controls = .init(), pace: Double = 1, map: (x: ClosedRange<Double>, z: ClosedRange<Double>)? = nil,
                              still: Bool = false, ground: (Double, Double) -> Double) {
        guard elapsed.isFinite, elapsed > 0, pace > 0 else { return }
        let dt = min(elapsed, Self.longestStep)
        seconds = (seconds + dt).truncatingRemainder(dividingBy: Self.breath.seconds)
        func eased(_ value: Double, toward goal: Double, over constant: Double) -> Double {
            value + (goal - value) * (1 - exp(-dt / constant))
        }

        // Turning: the push builds up and dies away, and the lean after it.
        if controls.turn != 0 { nudged = 0 }
        let push = controls.turn != 0 ? Double(controls.turn.signum()) : Self.clamped(nudged / 0.25, -1...1)
        turning = eased(turning, toward: push, over: Self.turnSeconds)
        leaning = eased(leaning, toward: push, over: Self.bankSeconds)
        if push == 0, abs(turning) < 0.001 { turning = 0 }
        if push == 0, abs(leaning) < 0.001 { leaning = 0 }
        let fast = Self.clamped((speed - Speed.slow.metresPerSecond) / (Speed.dash.metresPerSecond - Speed.slow.metresPerSecond), 0...1)
        let turn = turning * (Self.turnRates.slow + (Self.turnRates.fast - Self.turnRates.slow) * fast) * dt
        heading = Self.turned(heading + turn)
        if nudged != 0 { nudged = nudged > 0 ? max(0, nudged - max(turn, 0)) : min(0, nudged - min(turn, 0)) }
        bank = still ? 0 : leaning * Self.mostBank
        chaseHeading = still ? heading : Self.turned(chaseHeading + Self.turned(heading - chaseHeading) * (1 - exp(-dt / Self.chaseSeconds)))

        // Along.
        let wanted = speedAsked.metresPerSecond
        speed = wanted > speed ? min(wanted, speed + Self.gathering * dt) : max(wanted, speed - Self.slowing * dt)
        hurry = eased(hurry, toward: min(pace, Self.mostHurry), over: Self.hurrySeconds)
        let along = groundSpeed
        let way = (x: sin(heading), z: -cos(heading))
        x += way.x * along * dt
        z += way.z * along * dt
        isAtEdge = false
        if let map {
            let kept = (x: Self.clamped(x, Self.inside(map.x)), z: Self.clamped(z, Self.inside(map.z)))
            isAtEdge = kept.x != x || kept.z != z
            (x, z) = (kept.x, kept.z)
        }

        // Up and down: at the height asked for over the ground, and in time
        // over any that rises ahead.
        askHeight(Double(controls.climb.signum()), dt)
        let read = ground(x, z)
        let here = read.isFinite ? read : y - heightOverGround
        let floor = here + Self.heights.lowerBound
        level = eased(level, toward: here, over: Self.groundSeconds)
        var goal = max(level + heightAsked, floor), most = Self.climbMost
        for ahead in Self.lookAhead {
            let there = ground(x + way.x * along * ahead, z + way.z * along * ahead)
            guard there.isFinite else { continue }
            goal = max(goal, there + Self.heights.lowerBound)
            most = max(most, (there + Self.heights.lowerBound - y) / ahead)
        }
        rise = eased(rise, toward: Self.clamped((goal - y) / Self.climbSeconds, -Self.climbMost...most), over: Self.riseSeconds)
        y += rise * dt
        if y < floor {
            y = floor
            rise = max(rise, 0)
        }
        heightOverGround = y - here
        pitch = still ? 0 : eased(pitch, toward: Self.clamped(atan2(rise, max(along, 18)), -Self.mostPitch...Self.mostPitch), over: 0.3)
    }

    /// The height asked for as a button is held (`way` 1 up, −1 down) for
    /// `dt` seconds. It goes from where the sleigh is when the height asked
    /// for lies behind it, so a sleigh going up turns down at once; and no
    /// farther ahead than the sleigh needs to go its fastest, so it stops
    /// soon after the button is let go, however long that was held.
    private mutating func askHeight(_ way: Double, _ dt: Double) {
        guard way != 0 else { return }
        let height = y - level, lead = Self.climbMost * Self.climbSeconds, moved = Self.climbAsked * dt
        if way > 0 {
            let from = max(heightAsked, height)
            heightAsked = max(from, min(from + moved, height + lead))
        } else {
            let from = min(heightAsked, height)
            heightAsked = min(from, max(from - moved, height - lead))
        }
        heightAsked = Self.clamped(heightAsked, Self.heights)
    }

    /// `range` less ``edgeMargin`` at both ends; its middle when it has no
    /// more than that.
    private static func inside(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        let low = range.lowerBound + edgeMargin, high = range.upperBound - edgeMargin
        guard low < high else {
            let middle = (range.lowerBound + range.upperBound) / 2
            return middle...middle
        }
        return low...high
    }

    private static func clamped(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// `angle` as a turn from north, −π…π.
    private static func turned(_ angle: Double) -> Double {
        angle.isFinite ? angle - (angle / (2 * .pi)).rounded() * 2 * .pi : 0
    }

    // MARK: - Drawn and followed

    /// The flight it is followed as: a pass no ``SantaFlight/moment(at:switchedOn:calendar:)``
    /// has.
    public static let flight = Map3DAircraft.FlightID(santa: -1)

    /// What the follow bar's state says of it: the same while it flies.
    public static let state = Map3DAircraft.State(flight: flight, kind: .commuter19, phase: .approach, airport: nil)

    /// The sleigh in a scene whose origin is at (`originX`, `originZ`),
    /// metres in the world; `still` (Reduce Motion) without its sway.
    public func drawn(originX: Double, originZ: Double, still: Bool) -> Map3DAircraft.Drawn {
        let sway = still ? 0 : sin(seconds / Self.breath.seconds * 2 * .pi)
        let forward = Map3DPoint(Float(sin(heading)), 0, Float(-cos(heading)))
        let ground = Map3DPoint(Float(x - originX), Float(y - heightOverGround), Float(z - originZ))
        var drawn = Map3DAircraft.Drawn(ground: ground, height: Float(heightOverGround + sway * Self.breath.metres), forward: forward,
                                        pitch: Float(pitch), kind: .commuter19, livery: 0, flying: true, flight: Self.flight, phase: .approach)
        drawn.bank = Float(bank)
        return drawn
    }

    /// Where the camera stands for each view, metres behind the middle of
    /// the team (negative), to its right, and over the middle's height; how
    /// far under level it looks; and its lens.
    ///
    /// Behind: 20 m back and 20° down, the team over the middle of the view
    /// and the skyline above it. With Santa: over his shoulder, 12° down,
    /// his cap under the middle and the leading reindeer's nose above it.
    static let rigs: [View: (ahead: Float, right: Float, up: Float, lookDown: Float, lens: Float)] = [
        .chase: (-20, 0, 6.4, 20 * .pi / 180, 68 * .pi / 180),
        .sleighSeat: (-8.9, 0, 2.1, 12 * .pi / 180, 68 * .pi / 180),
        .side: (0.3, 18, 1.6, 6 * .pi / 180, 58 * .pi / 180),
    ]

    /// The follow camera's reading of it, drawn as `drawn`, with the camera
    /// `view` places. The horizon stays level in all three.
    public func pose(of drawn: Map3DAircraft.Drawn) -> Map3DFollow.Pose {
        var pose = SantaFlight.pose(of: drawn)
        let rig = Self.rigs[view] ?? (-20, 0, 6.4, 0.35, 1.19)
        // Behind, it comes round after the sleigh; in it and beside it, it
        // turns with it at once.
        let facing = view == .chase ? chaseHeading : heading
        let ahead = Map3DPoint(Float(sin(facing)), 0, Float(-cos(facing))), right = Map3DPoint(-ahead.z, 0, ahead.x)
        // The middle of the team over its feet, without its lean or sway.
        let anchor = Map3DPoint(drawn.ground.x, Float(y) + SantaFlight.Model.height / 2, drawn.ground.z)
        pose.rig = .init(anchor: anchor, offset: ahead * rig.ahead + right * rig.right + Map3DPoint(0, rig.up, 0),
                         heading: Float(Self.turned(view == .side ? facing - .pi / 2 : facing)), lookDown: rig.lookDown, lens: rig.lens,
                         zooms: view != .sleighSeat)
        pose.tightFollow = true
        pose.speed = Float(groundSpeed)
        pose.skyReach = Map3DAircraft.skyReach(atHeight: Float(heightOverGround))
        return pose
    }

    /// The bells as heard by the player flying it, who sits in them: soft
    /// as it hangs in the air, fuller the faster the reindeer run.
    public var bells: SantaFlight.Sound {
        let share = Self.clamped(speed / Speed.dash.metresPerSecond, 0...1)
        // In steps, so the player's volume is not set again each frame.
        return SantaFlight.Sound(volume: ((0.25 + 0.4 * share) * 20).rounded() / 20, pan: 0)
    }

    // MARK: - What the controls show

    /// What the controls' layout reads of it: the same while nothing it
    /// shows changes. The height is told apart (``HeightShown``): it changes
    /// all through a climb, and the controls are not laid out again for it
    /// (decision 2016).
    public struct Reading: Equatable, Sendable {
        public var speedAsked: Speed
        public var view: View
        public var isAtEdge: Bool

        /// The line over the controls where the map ends.
        public static func edgeText(in language: DisplayLanguage) -> String {
            language.text("The map ends here. Turn around.", "地圖到這裡為止，請轉彎。")
        }
    }

    public var reading: Reading {
        Reading(speedAsked: speedAsked, view: view, isAtEdge: isAtEdge)
    }

    /// Decision 2016: the height the controls show, in steps of 5 m. It
    /// changes only once the sleigh is well past the middle between two
    /// steps, so it does not flicker there, and at most ten times a second.
    public struct HeightShown: Equatable, Sendable {
        static let step = 5
        /// How far from the height shown the sleigh is before another is.
        static let past = 3.5
        /// The least time between two changes, seconds.
        static let least = 0.1

        public private(set) var metres: Int
        private var changedAt = -Double.infinity

        public init(_ height: Double) {
            metres = Self.rounded(height)
        }

        /// Reads the sleigh's `height` at `now`, seconds on any clock.
        public mutating func read(_ height: Double, at now: Double) {
            guard height.isFinite, abs(height - Double(metres)) >= Self.past, abs(now - changedAt) >= Self.least else { return }
            metres = Self.rounded(height)
            changedAt = now
        }

        private static func rounded(_ height: Double) -> Int {
            Int((height / Double(step)).rounded()) * step
        }

        public static func text(_ height: Int, in language: DisplayLanguage) -> String {
            language.text("\(height) m up", "離地 \(height) m")
        }
    }

    /// Decision 2016: whether a finger at (`x`, `y`) in a round button
    /// `size` points across still holds it. A thumb slides as it holds, so
    /// a little way outside does; farther off lets go.
    public static func holds(atX x: Double, y: Double, size: Double) -> Bool {
        hypot(x - size / 2, y - size / 2) <= size / 2 + holdSlack
    }
    static let holdSlack = 20.0

    // MARK: - The event while it flies

    /// Decision 2016: whether the event still offers the sleigh as it flies,
    /// and which of Santa's passes flies meanwhile, read from the calendar
    /// once a second, or at once when the decorations are switched, and not
    /// for every frame.
    public struct Event: Sendable {
        static let every = 1.0

        public private(set) var isOffered = false
        /// The pass under way, not drawn beside the player's sleigh.
        public private(set) var pass: Map3DAircraft.FlightID?
        private var read: (at: Date, festive: Bool)?

        public init() {}

        /// `calendar` is made only when the event is read again.
        public mutating func look(at date: Date, festive: Bool, calendar: @autoclosure () -> Calendar = WinterEvent.calendar()) {
            if let read, read.festive == festive, abs(date.timeIntervalSince(read.at)) < Self.every { return }
            read = (date, festive)
            let calendar = calendar()
            isOffered = SantaSleighDrone.isOffered(at: date, festive: festive, still: false, calendar: calendar)
            pass = SantaFlight.moment(at: date, switchedOn: festive, calendar: calendar).map { Map3DAircraft.FlightID(santa: $0.pass, home: $0.home) }
        }
    }
}
