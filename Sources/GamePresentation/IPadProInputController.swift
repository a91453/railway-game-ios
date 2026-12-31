import Foundation
import GameCore

// Decision 2500: what an iPad's hardware keyboard, trackpad and Apple
// Pencil do on the 3D map, worked out here so it is tested on Linux; the
// app (`IPadProInputBridge`) only turns UIKit's events into these. Nothing
// here is saved, and every change to the game goes through the commands
// the buttons on the screen use.

// MARK: - Actions

/// One thing a key, or the pencil, does on the 3D map.
public enum IPadProAction: Hashable, Sendable {
    /// Moving the view, for as long as the key is held.
    case moveForward, moveBack, moveLeft, moveRight
    case turnLeft, turnRight
    case raiseView, lowerView

    case togglePause
    case speed(GameSpeed)
    case tool(Map3DQuickBuildTool)
    case layer(TrackLayer)
    case undo, redo
    /// Lets go of what is picked, then the tool, then what is open.
    case cancel
    case nextTrain

    /// The handle of the train driven by hand, a notch at a time.
    case power, brake
    case emergencyBrake
    case horn
    case doors
    case headlights
    case changeView

    /// Whether it goes on for as long as the key is held, once a frame.
    public var movesView: Bool {
        switch self {
        case .moveForward, .moveBack, .moveLeft, .moveRight, .turnLeft, .turnRight, .raiseView, .lowerView: true
        default: false
        }
    }

    /// Whether a key held down asks for it again and again: the handle
    /// goes on moving, and the horn on sounding (a tap is a short blast).
    public var repeats: Bool {
        switch self {
        case .power, .brake, .horn: true
        default: movesView
        }
    }

    /// What the system's list of shortcuts (⌘ held) calls it.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .moveForward: language.text("Move Forward", "往前移動")
        case .moveBack: language.text("Move Back", "往後移動")
        case .moveLeft: language.text("Move Left", "往左移動")
        case .moveRight: language.text("Move Right", "往右移動")
        case .turnLeft: language.text("Turn View Left", "視角左轉")
        case .turnRight: language.text("Turn View Right", "視角右轉")
        case .raiseView: language.text("Raise View", "拉高視角")
        case .lowerView: language.text("Lower View", "壓低視角")
        case .togglePause: language.text("Pause or Resume", "暫停或繼續")
        case .speed(let speed): language.text("Speed: \(speed.label(in: language))", "速度：\(speed.label(in: language))")
        case .tool(let tool): tool.title(in: language)
        case .layer(let layer): layer.keyTitle(in: language)
        case .undo: language.text("Undo", "復原")
        case .redo: language.text("Redo", "重做")
        case .cancel: language.text("Cancel or Close", "取消或收起")
        case .nextTrain: language.text("Follow Next Train", "跟下一班列車")
        case .power: ManualDrive.powerText(in: language)
        case .brake: ManualDrive.brakeText(in: language)
        case .emergencyBrake: ManualDrive.emergencyText(in: language)
        case .horn: language.text("Horn", "鳴笛")
        case .doors: language.text("Open or Close Doors", "開關車門")
        case .headlights: language.text("Headlights On or Off", "開關頭燈")
        case .changeView: language.text("Change View", "切換視角")
        }
    }
}

/// Where new track goes: over the ground, on it or under it, by the height
/// control the building bar has.
public enum TrackLayer: CaseIterable, Hashable, Sendable {
    case elevated, ground, underground

    /// The layer of track laid at `height` over the ground.
    public init(height: Int64) {
        self = height > 0 ? .elevated : height < 0 ? .underground : .ground
    }

    /// The height the layer's key gives track now at `height`: the first
    /// one clear of the ground, and one storey further each time after,
    /// as the bar's + and − go.
    public func height(from height: Int64) -> Int64 {
        let step = TrackStructure.clearance
        let wanted: Int64 = switch self {
        case .elevated: max(height, 0) + step
        case .ground: 0
        case .underground: min(height, 0) - step
        }
        return min(max(wanted, NetworkBuilding.heightRange.lowerBound), NetworkBuilding.heightRange.upperBound)
    }

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .elevated: language.text("Elevated", "高架")
        case .ground: language.text("Ground", "地面")
        case .underground: language.text("Underground", "地下")
        }
    }

    func keyTitle(in language: DisplayLanguage) -> String {
        switch self {
        case .elevated: language.text("Elevated Track", "高架軌道")
        case .ground: language.text("Track on the Ground", "地面軌道")
        case .underground: language.text("Underground Track", "地下軌道")
        }
    }
}

// MARK: - The keyboard

/// What the 3D map is doing, which decides what the keys do.
public enum IPadProInputMode: CaseIterable, Hashable, Sendable {
    /// Nothing is taken: something covers the map, or the idle mode runs.
    case off
    /// The map is only looked at (the settings' preview, a lesson, the
    /// photo mode): the keys move the view.
    case viewing
    /// The company is run from the map, a tool out or not.
    case map
    /// A train or another vehicle is followed: the camera is on it.
    case following
    /// A train is driven by hand: the keyboard is its console.
    case driving

    public init(isCovered: Bool, canManage: Bool, isPhotographing: Bool, isFollowing: Bool, isDriving: Bool) {
        self = isCovered ? .off
            : isPhotographing ? .viewing
            : isDriving ? .driving
            : !canManage ? .viewing
            : isFollowing ? .following : .map
    }
}

/// A key and what it does.
public struct IPadProKeyBinding: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        /// The letter or digit on the key, in lower case.
        case character(Character)
        case up, down, left, right
        case space, escape, tab
    }

    public let key: Key
    public var command = false
    public var shift = false
    public let action: IPadProAction

    init(_ key: Key, _ action: IPadProAction, command: Bool = false, shift: Bool = false) {
        self.key = key
        self.action = action
        self.command = command
        self.shift = shift
    }

    init(_ character: Character, _ action: IPadProAction) {
        self.init(.character(character), action)
    }

    /// The speeds of the keys 1 to 4.
    static let speeds: [GameSpeed] = [.x1, .x10, .x60, .normal]

    private static let view: [Self] = [
        .init("w", .moveForward), .init("s", .moveBack), .init("a", .moveLeft), .init("d", .moveRight),
        .init(.up, .moveForward), .init(.down, .moveBack), .init(.left, .moveLeft), .init(.right, .moveRight),
        .init("q", .turnLeft), .init("e", .turnRight), .init("r", .raiseView), .init("f", .lowerView),
    ]
    private static let time: [Self] = [.init(.space, .togglePause)]
        + zip("1234", speeds).map { .init($0, .speed($1)) }
    /// S moves the view back, so a station is on P, for its platform.
    private static let build: [Self] = [
        .init("t", .tool(.track)), .init("p", .tool(.station)), .init("x", .tool(.remove)),
        .init("h", .layer(.elevated)), .init("g", .layer(.ground)), .init("u", .layer(.underground)),
        .init(.character("z"), .undo, command: true), .init(.character("z"), .redo, command: true, shift: true),
    ]
    private static let leave: [Self] = [.init(.tab, .nextTrain), .init(.escape, .cancel)]
    private static let console: [Self] = [
        .init("w", .power), .init(.up, .power), .init("s", .brake), .init(.down, .brake), .init("b", .emergencyBrake),
        .init(.space, .horn), .init("o", .doors), .init("l", .headlights), .init("c", .changeView),
    ]

    /// The keys of `mode`, in the order the system lists them. No key is in
    /// one mode's list twice.
    public static func all(in mode: IPadProInputMode) -> [Self] {
        switch mode {
        case .off: []
        case .viewing: view
        case .map: view + time + build + leave
        case .following: time + build + leave
        case .driving: console
        }
    }

    /// What `key` does in `mode`; `nil` for a key that does nothing there.
    public static func action(for key: Key, command: Bool = false, shift: Bool = false, in mode: IPadProInputMode) -> IPadProAction? {
        all(in: mode).first { $0.key == key && $0.command == command && $0.shift == shift }?.action
    }
}

/// How far the held keys move the view in a stretch of time.
public struct KeyboardCameraStep: Equatable, Sendable {
    /// As a finger drags the ground, in points.
    public var dragX = 0.0
    public var dragY = 0.0
    /// Clockwise, in radians.
    public var turn = 0.0
    /// As two fingers lean the map, in points down the screen.
    public var leanY = 0.0

    static let pointsPerSecond = 720.0
    static let radiansPerSecond = 1.2
    static let leanPointsPerSecond = 300.0

    public init() {}

    /// The step of `held` over `seconds`; opposite keys cancel out, and two
    /// together go no faster than one.
    public init(_ held: some Collection<IPadProAction>, seconds: Double) {
        // A frame late (the app came back) is not a leap across the map.
        let seconds = min(max(seconds, 0), 0.1)
        func axis(_ plus: IPadProAction, _ minus: IPadProAction) -> Double {
            (held.contains(plus) ? 1 : 0) - (held.contains(minus) ? 1 : 0)
        }
        let x = axis(.moveLeft, .moveRight), y = axis(.moveForward, .moveBack)
        let reach = x != 0 && y != 0 ? 0.5.squareRoot() : 1
        dragX = x * reach * Self.pointsPerSecond * seconds
        dragY = y * reach * Self.pointsPerSecond * seconds
        turn = axis(.turnRight, .turnLeft) * Self.radiansPerSecond * seconds
        leanY = axis(.raiseView, .lowerView) * Self.leanPointsPerSecond * seconds
    }

    public var isStill: Bool { self == Self() }
}

// MARK: - The pencil: double tap and squeeze

/// What the player's settings have the pencil's double tap, or its squeeze,
/// do (`UIPencilPreferredAction`).
public enum PencilPreference: CaseIterable, Hashable, Sendable {
    case ignore, switchEraser, switchPrevious, showPalette, runShortcut
}

/// What a double tap or a squeeze comes to on the map.
public enum PencilGestureResult: Hashable, Sendable {
    case none
    case choose(Map3DQuickBuildTool)
    case togglePalette
}

/// The tool in hand and the one before it, for the pencil's double tap.
public struct PencilToolMemory: Hashable, Sendable {
    public private(set) var current: Map3DQuickBuildTool?
    public private(set) var previous: Map3DQuickBuildTool?

    public init() {}

    /// `tool` is out now, whoever chose it; `nil` when it was put away,
    /// which leaves it the one to go back to.
    public mutating func note(_ tool: Map3DQuickBuildTool?) {
        guard tool != current else { return }
        if let current { previous = current }
        current = tool
    }

    /// The tool a pencil turned over is: the remover, and from it back to
    /// the last tool that builds (track, before there was one).
    var turnedOver: Map3DQuickBuildTool {
        guard let current else { return previous ?? .track }
        guard current == .remove else { return .remove }
        return previous.flatMap { $0 == .remove ? nil : $0 } ?? .track
    }

    /// The tool before this one; the turned over one where there is none.
    var before: Map3DQuickBuildTool {
        previous.flatMap { $0 == current ? nil : $0 } ?? turnedOver
    }

    public func result(of preference: PencilPreference) -> PencilGestureResult {
        switch preference {
        case .ignore, .runShortcut: .none
        case .switchEraser: .choose(turnedOver)
        case .switchPrevious: .choose(before)
        case .showPalette: .togglePalette
        }
    }
}

// MARK: - The pencil: the round palette

/// The round palette of building tools a squeeze opens under the pencil's
/// tip: its geometry, in the map view's points.
public struct PencilRadialPalette: Hashable, Sendable {
    public enum Item: CaseIterable, Hashable, Sendable {
        case track, station, elevated, remove, underground, undo

        /// What it does with track now at `height`: a layer already chosen
        /// goes back to the ground.
        public func action(height: Int64) -> IPadProAction {
            switch self {
            case .track: .tool(.track)
            case .station: .tool(.station)
            case .remove: .tool(.remove)
            case .elevated: .layer(TrackLayer(height: height) == .elevated ? .ground : .elevated)
            case .underground: .layer(TrackLayer(height: height) == .underground ? .ground : .underground)
            case .undo: .undo
            }
        }

        /// Whether it is lit: the tool out, or the layer track goes on.
        public func isChosen(tool: Map3DQuickBuildTool?, height: Int64) -> Bool {
            switch self {
            case .track: tool == .track
            case .station: tool == .station
            case .remove: tool == .remove
            case .elevated: TrackLayer(height: height) == .elevated
            case .underground: TrackLayer(height: height) == .underground
            case .undo: false
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .track: Map3DQuickBuildTool.track.title(in: language)
            case .station: Map3DQuickBuildTool.station.title(in: language)
            case .remove: Map3DQuickBuildTool.remove.title(in: language)
            case .elevated: TrackLayer.elevated.title(in: language)
            case .underground: TrackLayer.underground.title(in: language)
            case .undo: IPadProAction.undo.title(in: language)
            }
        }
    }

    public struct Point: Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The part of the view clear of the screen's edges and corners.
    public struct Room: Hashable, Sendable {
        public var minX, minY, maxX, maxY: Double

        public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
            self.minX = minX
            self.minY = minY
            self.maxX = maxX
            self.maxY = maxY
        }
    }

    /// The ring's edge, the middle of its buttons, and the hole that
    /// chooses nothing, from the centre in points.
    public static let radius = 112.0
    public static let buttonRadius = 77.0
    public static let holeRadius = 36.0
    /// How far past the ring the pencil still points at a tool.
    static let outerSlack = 24.0
    static let margin = 8.0

    public let centre: Point

    /// Under the tip, moved in from the edges until all of it shows; in the
    /// middle of a room too small for it.
    public init(at tip: Point, in room: Room) {
        func held(_ value: Double, _ low: Double, _ high: Double) -> Double {
            let reach = Self.radius + Self.margin
            guard value.isFinite, high - low >= 2 * reach else { return (low + high) / 2 }
            return min(max(value, low + reach), high - reach)
        }
        centre = Point(x: held(tip.x, room.minX, room.maxX), y: held(tip.y, room.minY, room.maxY))
    }

    /// The middle of `item`'s button, from the view's corner: the first at
    /// the top, the rest clockwise.
    public func position(of item: Item) -> Point {
        let all = Item.allCases, index = all.firstIndex(of: item) ?? 0
        let angle = 2 * Double.pi * Double(index) / Double(all.count)
        return Point(x: centre.x + Self.buttonRadius * sin(angle), y: centre.y - Self.buttonRadius * cos(angle))
    }

    /// The tool `point` points at, by its direction from the centre; `nil`
    /// in the hole and well outside the ring.
    public func item(at point: Point) -> Item? {
        let dx = point.x - centre.x, dy = point.y - centre.y
        let away = (dx * dx + dy * dy).squareRoot()
        guard away >= Self.holeRadius, away <= Self.radius + Self.outerSlack else { return nil }
        let all = Item.allCases, share = 2 * Double.pi / Double(all.count)
        let clockwise = atan2(dx, -dy)
        let index = Int((clockwise / share).rounded())
        return all[(index + all.count) % all.count]
    }
}

// MARK: - The pencil: its roll

/// The pencil's barrel turned a click at a time, as a handle over its
/// notches. A click needs ``dead`` past the notch, so a hand that shakes on
/// the edge of one clicks once, not back and forth.
public struct PencilRollRatchet: Hashable, Sendable {
    /// The turn from one click to the next, in radians: 20°.
    public static let notch = Double.pi / 9
    /// 5° more, each way.
    public static let dead = Double.pi / 36
    /// A turn no hand makes between two samples: the pencil went to sleep
    /// and woke with its zero elsewhere.
    static let leap = Double.pi / 2

    private var anchor: Double?
    private var last: Double?

    public init() {}

    /// The pencil came near, or went: the next sample is where it starts.
    public mutating func reset() { self = Self() }

    /// The clicks to take for the barrel now at `roll` radians: clockwise
    /// more than 0.
    public mutating func clicks(at roll: Double) -> Int {
        guard roll.isFinite else { return 0 }
        defer { last = roll }
        guard let anchor, let last, abs(Self.turn(from: last, to: roll)) < Self.leap else {
            anchor = roll
            return 0
        }
        let turned = Self.turn(from: anchor, to: roll)
        let clicks = Int(max(0, abs(turned) - Self.dead) / Self.notch)
        guard clicks > 0 else { return 0 }
        let signed = turned > 0 ? clicks : -clicks
        self.anchor = anchor + Double(signed) * Self.notch
        return signed
    }

    /// The shorter way round from one angle to another.
    static func turn(from a: Double, to b: Double) -> Double {
        (b - a).remainder(dividingBy: 2 * .pi)
    }
}

/// The pencil's barrel turned smoothly, for the photo mode's camera. The
/// first few degrees are the hand settling, and turn nothing.
public struct PencilRollTurn: Hashable, Sendable {
    /// 4°.
    public static let dead = Double.pi / 45

    private var last: Double?
    /// How far it has turned while still settling; `nil` once it turns.
    private var settling: Double? = 0

    public init() {}

    public mutating func reset() { self = Self() }

    /// How far to turn for the barrel now at `roll` radians, clockwise.
    public mutating func turn(to roll: Double) -> Double {
        guard roll.isFinite else { return 0 }
        defer { last = roll }
        guard let last else { return 0 }
        let step = PencilRollRatchet.turn(from: last, to: roll)
        guard abs(step) < PencilRollRatchet.leap else { return 0 }
        guard let settled = settling else { return step }
        let sum = settled + step
        guard abs(sum) > Self.dead else {
            settling = sum
            return 0
        }
        settling = nil
        // Only what is past the dead zone, so nothing jumps.
        return sum - (sum > 0 ? Self.dead : -Self.dead)
    }
}

extension ManualDrive.Notch {
    /// The handle `clicks` towards power (less than 0: the brake) by a key
    /// or the pencil, which never reach the emergency brake: that is a key
    /// of its own, as on the screen.
    public func moved(by clicks: Int) -> ManualDrive.Notch {
        if isEmergency, clicks <= 0 { return self }
        return max(ManualDrive.Notch(step: step + clicks), .fullBrake)
    }
}

// MARK: - The pencil and the hand

/// Which touches the map takes while the pencil may be on it.
public enum PencilTouchRule {
    /// A hand resting on the screen while the pencil touches it moves
    /// nothing; the pencil and a pointer always count.
    public static func takes(isPencil: Bool, isFinger: Bool, pencilIsDown: Bool) -> Bool {
        isPencil || !isFinger || !pencilIsDown
    }

    /// Whether a one-finger drag draws: the pencil with any tool that
    /// draws, a finger once the bar's switch gives it the drawing.
    public static func draws(isPencil: Bool, fingerDraws: Bool) -> Bool {
        isPencil || fingerDraws
    }
}

// MARK: - The hover readout

/// The few figures beside the pencil's tip, or the pointer, held over the
/// map: a station's name, or what the track to here would come to.
public struct HoverReadout: Hashable, Sendable {
    public let text: String
    public var isProblem = false

    public init(text: String, isProblem: Bool = false) {
        self.text = text
        self.isProblem = isProblem
    }

    /// "Radius 320 m · 27‰ · $1.2M": only what there is to say; a length
    /// alone where nothing else is known, and nothing for no length.
    public init?(length: Int64, tightestRadius: Double?, perMille: Int64?, cost: Money?, in language: DisplayLanguage) {
        guard length > 0 else { return nil }
        let figures: [String?] = [
            tightestRadius.map { TrackCurvature.radiusText($0, in: language) } ?? NetworkBuilding.lengthText(length, in: language),
            perMille.map { "\($0)‰" },
            cost.map { $0.moneyText(in: .active) },
        ]
        self.init(text: figures.compactMap(\.self).joined(separator: " · "))
    }
}

// MARK: - The driven train's switches

/// What the driver's own switches do to the train as it is drawn: its
/// headlights put out, its doors shut while it stands. Only drawn: the
/// timetable and the passengers go by the game's own doors.
public struct CabSwitches: Hashable, Sendable {
    public private(set) var headlightsOff = false
    private var doorsShut = false
    private var doorsMoved = -Double.infinity

    public init() {}

    public mutating func toggleHeadlights() { headlightsOff.toggle() }

    /// `now` in seconds, on the clock ``doorShare(at:)`` is asked by.
    public mutating func toggleDoors(at now: Double) {
        let share = doorShare(at: now)
        doorsShut.toggle()
        // From where they are, when they are still moving.
        doorsMoved = now - Self.doorSeconds * (doorsShut ? 1 - share : share)
    }

    /// The train left: the next stop opens its doors as ever.
    public mutating func leaveStop() {
        doorsShut = false
        doorsMoved = -.infinity
    }

    static let doorSeconds = 2.5

    /// How much of the doors' opening is left them, 0 (shut) to 1.
    public func doorShare(at now: Double) -> Double {
        let done = min(max((now - doorsMoved) / Self.doorSeconds, 0), 1)
        return doorsShut ? 1 - done : done
    }

    /// Whether they change nothing.
    public func isIdle(at now: Double) -> Bool { !headlightsOff && doorShare(at: now) >= 1 }
}

extension Map3DTrains.Frame {
    /// The driver's switches on `train`'s cars in this frame.
    public mutating func work(_ switches: CabSwitches, on train: TrainID, at now: Double) {
        guard !switches.isIdle(at: now), let known = boardCars.first(where: { $0.train == .player(train) })?.instance else { return }
        // A train's ends come one after the other, its first car's and its
        // last one's, and its cars are the instances from one to the other.
        guard let head = ends.last(where: { !$0.isTail && $0.instance <= known })?.instance,
              let tail = ends.first(where: { $0.isTail && $0.instance >= known })?.instance, instances.indices.contains(tail) else { return }
        if switches.headlightsOff { ends.removeAll { !$0.isTail && $0.instance == head } }
        let share = Float(switches.doorShare(at: now))
        guard share < 1 else { return }
        for index in head...tail where instances[index].doorOpening > 0 {
            instances[index].doorOpening *= share
            if instances[index].doorOpening <= 0.001 {
                instances[index].doorOpening = 0
                instances[index].doorSides = []
            }
        }
    }
}

extension Map3DFollow.View {
    /// The view after this one on the driver's key: the cab, the window and
    /// behind the train, round and round; from any other, the cab.
    public var nextFromConsole: Map3DFollow.View {
        switch self {
        case .cab: .window
        case .window: .back
        case .back, .aboveBack, .side, .station: .cab
        }
    }
}

// MARK: - The session

extension GameSession {
    /// Puts new track on `layer`, with the track tool out if neither it nor
    /// the station's is.
    public func chooseTrackLayer(_ layer: TrackLayer) {
        guard tutorial == nil else { return }
        if map3DQuickBuildTool != .track, map3DQuickBuildTool != .station { chooseMap3DTool(.track) }
        networkStructure = .automatic
        networkHeight = layer.height(from: networkHeight)
    }

    /// Lets go of what the 3D map's tool has picked, as the bar's ✕ does,
    /// the tool kept. Returns whether there was anything.
    public func letGoOfMap3DDraft() -> Bool {
        switch map3DQuickBuildTool {
        case .track, .station:
            guard networkStart != nil || networkEnd != nil || networkEdgePoint != nil || platformSitePlanPoint != nil else { return false }
            clearNetworkDraft()
        case .city:
            guard buildingSite != nil else { return false }
            clearBuildingSite()
        case .remove:
            guard map3DRemoval != nil else { return false }
            cancelMap3DRemoval()
        case .train, .zoning, nil:
            return false
        case .bus, .passingLoop, .depot, .cableway, .sell, .expandMap:
            guard map3DToolDraft?.isBegun == true else { return false }
            cancelMap3DTool()
        }
        return true
    }

    /// The train after the one followed, round the company's trains on the
    /// map; `nil` with none to go to.
    public var nextTrainToFollow: TrainID? {
        let trains = world.trains.filter { $0.position != nil }.map(\.id).sorted()
        guard let first = trains.first else { return nil }
        guard let followed = followedTrain?.id else { return first }
        let next = trains.first { $0 > followed } ?? first
        return next == followed ? nil : next
    }

    /// Moves the driven train's handle by a key or the pencil. Returns
    /// whether it moved.
    @discardableResult
    public func moveManualDriveNotch(by clicks: Int) -> Bool {
        guard let notch = manualDriveRun?.driving?.drive.notch else { return false }
        let moved = notch.moved(by: clicks)
        guard moved != notch else { return false }
        setManualDriveNotch(moved)
        return true
    }

    /// Turns through the looks of the building being put up, a click of the
    /// pencil's barrel each. Returns whether there was another.
    @discardableResult
    public func turnBuildingLook(by clicks: Int) -> Bool {
        let looks = buildingKind.looks
        guard map3DQuickBuildTool == .city, looks > 1, clicks % looks != 0 else { return false }
        buildingLook = ((buildingLook + clicks) % looks + looks) % looks
        return true
    }

    /// Whether the driven train stands at its stop with its doors open, for
    /// the driver to shut them and open them again.
    public var canWorkDrivenDoors: Bool {
        guard manualDriveReading?.result?.outcome == .stopped, let train = followedTrain, case .waitingAtStop? = train.execution else { return false }
        return train.times?.closing == nil
    }

    /// What to say beside a pencil or pointer held over `point`.
    ///
    /// The track to here is priced on a copy of the world, as the bar's
    /// preview is, so ask at most a few times a second. A tool that follows
    /// the real railway lays another way than straight here, so only a
    /// station's name is said then.
    public func hoverReadout(at point: PlanPoint, reach: Int64) -> HoverReadout? {
        guard tutorial == nil else { return nil }
        if map3DQuickBuildTool == .track, let start = networkStart, networkEnd == nil, !tracesRealRailway, world.bounds.contains(point) {
            guard let found = preview(from: start, to: networkAnchor(at: point, reach: reach))?.0 else { return nil }
            if let problem = found.problemBrief ?? found.problem { return HoverReadout(text: problem, isProblem: true) }
            let marks = TrackPreviewMarks(found, curveSpeedLimits: world.curveSpeedLimits)
            return HoverReadout(length: found.length, tightestRadius: marks.tightest?.radius, perMille: marks.steepest?.perMille,
                                cost: found.cost, in: language)
        }
        return stationOnMap3D(at: point, reach: reach).flatMap { world.station(id: $0) }.map { HoverReadout(text: $0.name) }
    }
}
