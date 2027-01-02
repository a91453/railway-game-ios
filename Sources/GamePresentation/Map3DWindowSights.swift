import Foundation
import GameCore

// Decision 2583: what there is to see out of the train the player rides in,
// told a little before it comes by. The rules are here, on values alone; what
// they read of a world is in `Map3DWindowSights+World.swift`. Only drawing:
// nothing here is written back into the world or saved. Android's twin is
// `Map3DWindowSightsEngine.kt`: change this first, its tests lock this file.

/// Decision 2583: the sights along the way a train will run.
public enum Map3DWindowSights {
    // MARK: The switch

    /// Kept on the device, in no save.
    public static let storageKey = "map.windowSights"
    public static let defaultEnabled = true

    /// From where a sight is pointed out: the two views that ride in the
    /// train and look out of it.
    public static func allows(view: Map3DFollow.View?) -> Bool { view == .window || view == .cab }

    // MARK: The numbers

    /// How often the way ahead is looked from, and how far of it, metres:
    /// a little more than the fastest train runs in ``lead``.
    static let step = 200.0
    static let reach = 16_000.0
    /// A landmark this near the way is always told.
    static let near = 300.0
    /// The farthest one told; past ``near`` only one that stands out
    /// (``Landmark/isLead``, or ``tall`` metres high).
    static let far = 1_500.0
    static let tall = 30.0
    /// The farthest in a city, where houses stand in between.
    static let farInCity = 600.0

    /// Game seconds before it comes by that a sight is told, and the least
    /// between one told and the next.
    static let lead = 180.0
    static let pause = 180.0

    // MARK: A sight

    /// What may be told: a postcard's landmark (``PostcardCatalogue``), in
    /// metres on the world's plan, whose y runs south.
    public struct Landmark: Hashable, Sendable {
        public let id: String
        public let title: RailPassportText
        let x: Double
        let y: Double
        /// Over the ground, metres.
        let height: Double
        /// One whose postcard is taken out of a train's window.
        let isLead: Bool
    }

    /// A place on the way ahead, as ``Map3DWindowSeatOutlook/Spot`` but in
    /// metres, `along` the way from where the train is.
    struct Spot: Hashable, Sendable {
        let along: Double
        let x: Double, y: Double
        let dx: Double, dy: Double
        let inTunnel: Bool
        let isTurned: Bool
    }

    /// A landmark where the way comes nearest to it.
    public struct Sight: Hashable, Sendable {
        public let id: String
        public let title: RailPassportText
        /// The side of the train as it runs by.
        public let side: Map3DWindowSide
        /// Metres along the way to there, and from there to the landmark.
        public let along: Double
        public let away: Double
        /// The game second it comes by.
        public let passAt: Double
    }

    /// A station's own building: the train's announcements call it already.
    static func isStation(_ id: String) -> Bool { id.contains("station") }

    /// Whether a landmark `away` metres from the way is worth telling.
    static func isWorthTelling(height: Double, isLead: Bool, away: Double, inCity: Bool) -> Bool {
        if away <= near { return true }
        return away <= (inCity ? farInCity : far) && (isLead || height >= tall)
    }

    /// The sights along `spots`, the first to come by first. Nothing is seen
    /// from a tunnel. Only as far as the train runs on without turning back:
    /// past there its left is its right, and it is looked at again once it
    /// has turned. `endsOpen` where the way goes on past the last place, so
    /// that what is nearest there may be nearer still farther on.
    static func sights(of landmarks: [Landmark], along spots: [Spot], endsOpen: Bool, inCity: (Spot) -> Bool,
                       passAt: (_ along: Double) -> Double) -> [Sight] {
        let ahead = Array(spots.prefix { !$0.isTurned })
        guard let last = ahead.last else { return [] }
        var found: [Sight] = []
        for landmark in landmarks where !isStation(landmark.id) {
            var best: (spot: Spot, along: Double, away: Double, forward: Double, across: Double)?
            for (index, spot) in ahead.enumerated() where !spot.inTunnel {
                // On to the next place, straight; to its own way at the last.
                var way = (x: spot.dx, y: spot.dy), length = 0.0
                if index + 1 < ahead.count, !ahead[index + 1].inTunnel {
                    let next = ahead[index + 1], run = (x: next.x - spot.x, y: next.y - spot.y), long = hypot(run.x, run.y)
                    if long > 1 { way = (run.x / long, run.y / long); length = long }
                }
                let to = (x: landmark.x - spot.x, y: landmark.y - spot.y)
                let forward = to.x * way.x + to.y * way.y
                let onto = min(max(forward, 0), length)
                let away = hypot(to.x - way.x * onto, to.y - way.y * onto)
                if let best, best.away <= away { continue }
                // The left of (dx, dy) is (dy, -dx), for y runs south.
                best = (spot, spot.along + onto, away, forward, to.x * way.y - to.y * way.x)
            }
            // Not one behind already where the train is now or comes out of
            // a tunnel, nor one ahead where the way ends: out of neither side.
            guard let best, best.forward >= 0, abs(best.across) >= best.away / 2, !(endsOpen && best.along > last.along - step),
                  isWorthTelling(height: landmark.height, isLead: landmark.isLead, away: best.away, inCity: best.away > farInCity && inCity(best.spot))
            else { continue }
            found.append(Sight(id: landmark.id, title: landmark.title, side: best.across >= 0 ? .left : .right, along: best.along, away: best.away,
                               passAt: passAt(best.along)))
        }
        return found.sorted { ($0.passAt, $0.away, $0.id) < ($1.passAt, $1.away, $1.id) }
    }

    // MARK: What is told

    /// One way of a train's service, from one turning back to the next: a
    /// landmark is told once in it, and again on the way back.
    public struct Trip: Hashable, Sendable {
        let train: Int
        let cycle: Int64
        /// How many times it turned back in this round of its timetable.
        let turns: Int
    }

    /// The one line shown.
    public struct Line: Hashable, Sendable {
        public enum Stage: Hashable, Sendable {
            /// It comes by in about so many minutes.
            case ahead(minutes: Int)
            case soon
            /// It is beside the train.
            case beside
        }

        public let id: String
        public let title: RailPassportText
        public let side: Map3DWindowSide
        public let stage: Stage

        public func text(in language: DisplayLanguage) -> String {
            let isLeft = side == .left, name = title.text(in: language)
            switch language {
            case .english:
                let side = isLeft ? "Left" : "Right"
                return switch stage {
                case .ahead(let minutes): "\(side), in about \(minutes) min: \(name)"
                case .soon: "\(side), coming up: \(name)"
                case .beside: "\(side): \(name)"
                }
            case .traditionalChinese:
                let side = isLeft ? "左側" : "右側"
                return switch stage {
                case .ahead(let minutes): "\(side)，約 \(minutes) 分鐘後：\(name)"
                case .soon: "\(side)，快到了：\(name)"
                case .beside: "\(side)：\(name)"
                }
            case .japanese:
                let side = isLeft ? "左側" : "右側"
                return switch stage {
                case .ahead(let minutes): "\(side)、約\(minutes)分後：\(name)"
                case .soon: "\(side)、まもなく：\(name)"
                case .beside: "\(side)：\(name)"
                }
            }
        }
    }

    /// What the train does now.
    public struct Moment: Hashable, Sendable {
        let trip: Trip
        /// Game seconds.
        let now: Double
        /// Tenths of a game second a tick (``GameSpeed/tenthsPerTick``), the
        /// clock's own speed while it is paused.
        let tenthsPerTick: Int64
        let inTunnel: Bool
    }

    /// Chooses what is told, one landmark at a time: each once a trip, and
    /// none sooner than ``pause`` after the one before.
    public struct Guide: Hashable, Sendable {
        private var trip: Trip?
        private var told: Set<String> = []
        private var toldAt: Double?
        private var shown: Sight?

        public init() {}

        /// At 60× and faster a landmark is gone before its name is read.
        static func isReadable(tenthsPerTick: Int64) -> Bool { tenthsPerTick < GameSpeed.x60.tenthsPerTick }

        /// How many game seconds before and after coming by a landmark is
        /// beside the train: some four of the player's own at 10×.
        static func beside(tenthsPerTick: Int64) -> Double { tenthsPerTick > GameSpeed.x1.tenthsPerTick ? 40 : 20 }

        /// The line shown `moment`, of the `sights` ahead; `nil` for none.
        public mutating func line(at moment: Moment, of sights: [Sight], isEnabled: Bool = true) -> Line? {
            // Another train, or the clock put back: all from the start.
            if !isEnabled || trip.map({ $0.train != moment.trip.train }) ?? false || toldAt.map({ $0 > moment.now }) ?? false { self = Guide() }
            guard isEnabled else { return nil }
            if trip != moment.trip {
                trip = moment.trip
                told = []
                // One the train has just come by is seen out.
                if let shown, shown.passAt > moment.now { self.shown = nil }
            }
            let beside = Self.beside(tenthsPerTick: moment.tenthsPerTick)
            if let old = shown {
                if let again = sights.first(where: { $0.id == old.id }), old.passAt > moment.now {
                    shown = again
                } else if moment.now > old.passAt + beside || old.passAt > moment.now + beside {
                    // Gone by, or no longer on the way.
                    shown = nil
                }
            }
            guard Self.isReadable(tenthsPerTick: moment.tenthsPerTick), !moment.inTunnel else { return nil }
            if shown == nil, toldAt.map({ moment.now - $0 >= Map3DWindowSights.pause }) ?? true,
               let next = sights.first(where: { $0.passAt > moment.now && $0.passAt <= moment.now + Map3DWindowSights.lead && !told.contains($0.id) }) {
                shown = next
                told.insert(next.id)
                toldAt = moment.now
            }
            guard let shown else { return nil }
            return Line(id: shown.id, title: shown.title, side: shown.side,
                        stage: Self.stage(seconds: shown.passAt - moment.now, tenthsPerTick: moment.tenthsPerTick))
        }

        /// What is said of a landmark that comes by in `seconds`.
        static func stage(seconds: Double, tenthsPerTick: Int64) -> Line.Stage {
            if seconds <= beside(tenthsPerTick: tenthsPerTick) { return .beside }
            // At 10× a minute is six seconds: no use counting them.
            guard tenthsPerTick <= GameSpeed.x1.tenthsPerTick, seconds >= 45 else { return .soon }
            return .ahead(minutes: max(1, Int((seconds / 60).rounded())))
        }
    }

    // MARK: Words

    public static func settingTitle(in language: DisplayLanguage) -> String {
        RailPassportText("Window Sights", "窗外看點預告", "車窓の見どころ").text(in: language)
    }

    public static func hint(isLooking: Bool, in language: DisplayLanguage) -> String {
        (isLooking ? RailPassportText("Turns back to the view before.", "轉回原本的視角。", "元の視点に戻ります。")
            : RailPassportText("Looks that way for a moment.", "暫時轉過去看。", "少しの間そちらを向きます。")).text(in: language)
    }
}

// MARK: - Looking at it

extension Map3DWindowSights {
    /// How long the view stays turned to a landmark, the player's own
    /// seconds.
    public static let lookSeconds = 6.0

    /// The farthest the view turns aside, in radians: from a seat not along
    /// the car's own side, from the cab not back at the train.
    static func mostTurn(from view: Map3DFollow.View) -> Float { (view == .window ? 70 : 95) * .pi / 180 }
    /// The farthest it looks up and down from level.
    static let mostUp: Float = 35 * .pi / 180
    static let mostDown: Float = 20 * .pi / 180

    /// `camera`, riding in the train in `view`, turned where its eye is to
    /// look at `point`, as far as it turns.
    public static func looking(_ camera: Map3DCamera, at point: Map3DPoint, from view: Map3DFollow.View) -> Map3DCamera {
        let eye = camera.eye, to = point - eye, level = Map3DPoint(to.x, 0, to.z).length
        guard level > 1 else { return camera }
        let most = mostTurn(from: view)
        let turn = min(max(Map3DCamera.turnFromNorth(Map3DFollow.heading(of: to) - camera.heading), -most), most)
        let up = min(max(atan2f(to.y, level), -mostDown), mostUp)
        var next = camera
        next.heading = Map3DCamera.turnFromNorth(camera.heading + turn)
        next.pitch = .pi / 2 + up
        next.roll = 0
        next.target = eye + Map3DPoint(sinf(next.heading), 0, -cosf(next.heading)) * (next.distance * cosf(up)) + Map3DPoint(0, next.distance * sinf(up), 0)
        return next
    }
}
