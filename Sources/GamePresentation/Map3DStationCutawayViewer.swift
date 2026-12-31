import Foundation
import GameCore

// Decision 2516: what the station cutaway's screen decides and shows: which
// station has one, the camera a finger turns, where the labels go and every
// word on it. The app draws it (`Map3DStationCutawayView`); Android's is
// `StationCutawayScreen.kt` (decision 1853). Nothing here is saved.

// MARK: - Which station has one

extension Map3DStationCutaway {
    /// A real station with a cutaway of its own.
    public struct Exhibit: Hashable, Sendable, Identifiable {
        public let id: String
        public let plan: Plan
        /// Its names in the game's three languages.
        let names: [String]
        let place: RealRailways.Coordinate

        /// How far from its place a station of its name is still it: the
        /// real stations' own transfer distance.
        static let reachMetres = 450.0

        public static let minquanWest = Exhibit(
            id: "minquan-west", plan: .minquanWest, names: ["民權西路", "民権西路", "Minquan W. Rd.", "Minquan West Road"],
            place: RealRailways.Coordinate(latitude: 25.06237, longitude: 121.519644)
        )
        public static let all = [minquanWest]

        /// The one a station named `name` at `place` is. Both are asked: a
        /// name may be given to any station, and a map with no place on the
        /// Earth (`nil`) or one of another country has none of them.
        public static func of(stationNamed name: String, at place: RealRailways.Coordinate?) -> Exhibit? {
            guard let place, place.latitude.isFinite, place.longitude.isFinite else { return nil }
            let key = key(name)
            return all.first { exhibit in
                exhibit.names.contains { Self.key($0) == key } && RealStationTransfers.distanceMetres(exhibit.place, place) < reachMetres
            }
        }

        /// As the real stations' names are compared, without the word for a
        /// station in any of the three languages.
        private static func key(_ name: String) -> String {
            var key = RealRailways.stationKey(name)
            for word in ["駅", "station"] where key.hasSuffix(word) { key.removeLast(word.count) }
            return key
        }

        /// Its model (``Model/minquanWest(plan:)``); `nil` when it cannot be read.
        public func model() -> Model? { Model.minquanWest(plan: plan) }
    }
}

extension GameSession {
    /// Decision 2516: the cutaway of station `id`, where it is a real
    /// station that has one; `nil` for any other, and on a map that is not
    /// of the real world.
    public func stationCutaway(of id: StationID) -> Map3DStationCutaway.Exhibit? {
        guard let station = world.station(id: id), !station.isDepot else { return nil }
        return .of(stationNamed: station.name, at: realCoordinate(of: station.location))
    }
}

// MARK: - Moving

extension Map3DStationCutaway {
    /// How long the storeys take to where a button sends them.
    public static let explodeSeconds = MotionRule.cardIn.seconds

    /// How far apart the storeys are drawn `seconds` into a move from one
    /// opening to another: quick at first, settling at the end, never past
    /// it. With `reduceMotion` they are there at once.
    public static func explode(after seconds: Double, from: Float, to: Float, reduceMotion: Bool) -> Float {
        guard !reduceMotion, seconds < explodeSeconds else { return to }
        guard seconds > 0 else { return from }
        let left = Float(1 - seconds / explodeSeconds)
        return from + (to - from) * (1 - left * left * left)
    }

    /// Where the player looks at the station from: a turn around ``target``.
    public struct Viewpoint: Hashable, Sendable {
        public private(set) var target: Map3DPoint
        /// Degrees, clockwise from facing north.
        public private(set) var turn: Double
        /// Degrees over the level; under it the station is seen from below.
        public private(set) var height: Double
        /// Metres.
        public private(set) var distance: Double

        /// The whole demonstration station, together or apart, with its
        /// labels.
        public static let whole = Viewpoint(target: Map3DPoint(-30, 12, 50), turn: 30, height: 36, distance: 360)

        /// From under the platforms to straight above, but for the last
        /// degrees, where the view has no up.
        public static let heights = -30.0...88.0
        public static let distances = 40.0...700.0
        /// How far from the station's middle the view may be moved.
        static let panReach: Float = 220
        /// Degrees a point under one finger.
        public static let turnPerPoint = 0.6
        /// One press of a button.
        public static let turnStep = 30.0
        public static let zoomStep = 1.3

        public mutating func turn(by degrees: Double, height change: Double = 0) {
            guard degrees.isFinite, change.isFinite else { return }
            turn = (turn + degrees).truncatingRemainder(dividingBy: 360)
            height = min(max(height + change, Self.heights.lowerBound), Self.heights.upperBound)
        }

        /// `factor` times as large on the screen.
        public mutating func zoom(by factor: Double) {
            guard factor.isFinite, factor > 0 else { return }
            distance = min(max(distance / factor, Self.distances.lowerBound), Self.distances.upperBound)
        }

        /// Moves over the ground as fingers that went `x`, `y` points drag
        /// it in a view of `viewport` points: the station goes with them.
        public mutating func pan(x: Double, y: Double, viewport: (width: Float, height: Float)) {
            guard x.isFinite, y.isFinite, viewport.height > 0 else { return }
            let metres = 2 * distance * tan(Double(Self.lens(viewport)) / 2) / Double(viewport.height)
            let angle = turn * .pi / 180
            func bounded(_ value: Double) -> Float { min(max(Float(value), -Self.panReach), Self.panReach) }
            target = Map3DPoint(bounded(Double(target.x) + (y * sin(angle) - x * cos(angle)) * metres), target.y,
                                bounded(Double(target.z) - (y * cos(angle) + x * sin(angle)) * metres))
        }

        /// The view's height as an angle: 42°, and on a view taller than
        /// wide as much more (to 72°) as keeps the station's width in it.
        static func lens(_ viewport: (width: Float, height: Float)) -> Float {
            let base: Float = 42 * .pi / 180, most: Float = 72 * .pi / 180
            let aspect = viewport.width / viewport.height
            guard aspect.isFinite, aspect > 0, aspect < 1 else { return base }
            return min(2 * atanf(tanf(base / 2) / aspect), most)
        }

        /// The 3D map's camera there, whose matrices the view draws with.
        public func camera(viewport: (width: Float, height: Float)) -> Map3DCamera {
            var camera = Map3DCamera(target: target, heading: Float(turn * .pi / 180), viewport: viewport)
            // Closer than the map's own camera comes.
            camera.distance = Float(distance)
            camera.pitch = Float((90 - height) * .pi / 180)
            camera.lens = Self.lens(viewport)
            return camera
        }
    }

    // MARK: - Labels on the screen

    /// A label on the screen, by its middle in points.
    public struct ScreenLabel: Hashable, Sendable, Identifiable {
        public let label: Label
        public let x: Float
        public let y: Float
        public var id: String { label.text }
    }

    /// The labels that fit, in the order they keep their place
    /// (``Plan/labels(in:)``): one whose box of `width` by `height` points
    /// would touch one already there, or leave the view, is left out.
    public static func place(_ labels: [(label: Label, point: Map3DPoint)], camera: Map3DCamera, width: Float, height: Float) -> [ScreenLabel] {
        let matrix = camera.viewProjection
        var placed: [ScreenLabel] = []
        for (label, point) in labels {
            guard let at = matrix.project(point) else { continue }
            let x = (at.x + 1) / 2 * camera.viewport.width, y = (1 - at.y) / 2 * camera.viewport.height
            guard x >= width / 2, x <= camera.viewport.width - width / 2, y >= height / 2, y <= camera.viewport.height - height / 2,
                  !placed.contains(where: { abs($0.x - x) < width && abs($0.y - y) < height }) else { continue }
            placed.append(ScreenLabel(label: label, x: x, y: y))
        }
        return placed
    }
}

// MARK: - Words

extension Map3DStationCutaway.Exhibit {
    /// What a storey is, beside the code on its sign.
    public func storeyName(_ id: Map3DStationCutaway.StoreyID, in language: DisplayLanguage) -> String {
        switch id {
        case .ground: language.text("Street exits", "地面出入口")
        case .hall: language.text("Station hall", "大廳")
        case .b1: language.text("Red Line platforms", "紅線月台")
        case .b2: language.text("Transfer level", "轉乘層")
        case .b3: language.text("Orange Line platforms", "橘線月台")
        default: id.rawValue
        }
    }

    /// The line an upright cut runs along, by the plan's sections.
    public func sectionName(_ index: Int, in language: DisplayLanguage) -> String {
        index == 0 ? language.text("Red Line", "紅線") : language.text("Orange Line", "橘線")
    }

    /// A walk, by the plan's routes.
    public func walkName(_ index: Int, in language: DisplayLanguage) -> String {
        switch index {
        case 0: language.text("Red Line to Orange Line", "紅線轉橘線")
        case 1: language.text("Exit 1 to Orange Line", "出口 1 到橘線")
        default: language.text("Exit 10 to Red Line", "出口 10 到紅線")
        }
    }
}

extension Map3DStationCutaway.PartToggle {
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .covers: language.text("Ceilings and roofs", "頂版與屋頂")
        case .walls: language.text("Walls", "牆")
        case .columns: language.text("Columns", "柱")
        case .vertical: language.text("Stairs and lifts", "樓梯與電梯")
        case .shops: language.text("Shopfronts", "店面")
        }
    }
}

extension Map3DStationCutaway.Route {
    /// How long the walk is, and whether it takes stairs.
    public func summary(in language: DisplayLanguage) -> String {
        let level = Int(levelMetres.rounded()), climb = Int(climbMetres.rounded())
        return isStepFree
            ? language.text("\(level) m on the level, \(climb) m by lift, no stairs", "平面走 \(level) 公尺，搭電梯上下 \(climb) 公尺，不用走樓梯")
            : language.text("\(level) m on the level, \(climb) m up and down", "平面走 \(level) 公尺，上下 \(climb) 公尺")
    }
}

/// The rest of the screen's words.
public enum Map3DStationCutawayText {
    public static func title(in language: DisplayLanguage) -> String { language.text("Station Cutaway", "車站立體剖視圖") }
    public static func openHint(in language: DisplayLanguage) -> String {
        language.text("See inside, storey by storey: take the station apart, cut through it, follow a way to change lines.",
                      "一層一層看車站內部：展開、剖開，跟著動線走一趟轉乘。")
    }
    public static func close(in language: DisplayLanguage) -> String { language.text("Close", "關閉") }
    public static func unavailable(in language: DisplayLanguage) -> String {
        language.text("This device could not show the station.", "這台裝置無法顯示車站剖視圖。")
    }
    public static func loading(in language: DisplayLanguage) -> String { language.text("Opening the station…", "正在打開車站…") }
    public static func view(in language: DisplayLanguage) -> String {
        language.text("3D model of the station. Choose storeys, cuts and walks with the controls that follow.",
                      "車站的 3D 模型。用後面的控制項選樓層、剖切和動線。")
    }
    public static func turnLeft(in language: DisplayLanguage) -> String { language.text("Turn View Left", "視角左轉") }
    public static func turnRight(in language: DisplayLanguage) -> String { language.text("Turn View Right", "視角右轉") }
    public static func zoomIn(in language: DisplayLanguage) -> String { language.text("Zoom in", "放大") }
    public static func zoomOut(in language: DisplayLanguage) -> String { language.text("Zoom out", "縮小") }
    public static func reset(in language: DisplayLanguage) -> String { language.text("Show the whole station", "顯示整座車站") }

    public static func solo(in language: DisplayLanguage) -> String { language.text("One storey", "只看一層") }
    public static func allStoreys(in language: DisplayLanguage) -> String { language.text("All", "全部") }
    public static func storeys(in language: DisplayLanguage) -> String { language.text("Storeys shown", "顯示的樓層") }
    public static func explode(in language: DisplayLanguage) -> String { language.text("Spread the storeys", "樓層展開") }
    public static func apart(in language: DisplayLanguage) -> String { language.text("Spread out", "全部展開") }
    public static func together(in language: DisplayLanguage) -> String { language.text("Put back together", "合起來") }
    public static func parts(in language: DisplayLanguage) -> String { language.text("Parts shown", "顯示的構件") }
    public static func cut(in language: DisplayLanguage) -> String { language.text("Cut through", "剖切") }
    public static func cutUpright(in language: DisplayLanguage) -> String { language.text("Along a line’s platform", "沿月台直切") }
    public static func cutLevel(in language: DisplayLanguage) -> String { language.text("Level, from the top", "由上往下平切") }
    public static func walks(in language: DisplayLanguage) -> String { language.text("Ways through", "動線") }
}
