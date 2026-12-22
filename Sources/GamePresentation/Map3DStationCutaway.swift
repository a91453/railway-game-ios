// Decision 1825: the rules of the station cutaway, a view that takes a
// station of several storeys apart: one storey alone, the storeys drawn
// apart, a cut through them, the walks through the station and its labels.
// Values and arithmetic only (no Metal, UIKit or SwiftUI), so every
// platform's view follows the same rules; nothing here is saved and nothing
// changes the ``GameWorld``. A view uploads each piece's mesh once and asks
// ``Map3DStationCutaway/Plan`` what to draw, where and in which order:
// no switch, slider or cut builds geometry again.

/// The station cutaway's rules. Metres; x east, y up from the street, z
/// south, as the station's own model has them.
public enum Map3DStationCutaway {
    // MARK: - Storeys

    /// A storey by the code on its sign. The five of the demonstration
    /// station are named here; a station may have any others.
    public struct StoreyID: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        /// The street: the exits' shelters.
        public static let ground = StoreyID(rawValue: "GL")
        /// The hall that stands on the street.
        public static let hall = StoreyID(rawValue: "1F")
        public static let b1 = StoreyID(rawValue: "B1")
        public static let b2 = StoreyID(rawValue: "B2")
        public static let b3 = StoreyID(rawValue: "B3")
    }

    /// An upright box.
    public struct Bounds: Hashable, Sendable {
        public let minimum: Map3DPoint
        public let maximum: Map3DPoint

        /// The box between two opposite corners, in either order.
        public init(_ a: Map3DPoint, _ b: Map3DPoint) {
            minimum = Map3DPoint(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z))
            maximum = Map3DPoint(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z))
        }

        public var centre: Map3DPoint { (minimum + maximum) * 0.5 }

        func raised(by lift: Float) -> Bounds {
            Bounds(minimum + Map3DPoint(0, lift, 0), maximum + Map3DPoint(0, lift, 0))
        }

        func union(_ other: Bounds) -> Bounds {
            Bounds(Map3DPoint(min(minimum.x, other.minimum.x), min(minimum.y, other.minimum.y), min(minimum.z, other.minimum.z)),
                   Map3DPoint(max(maximum.x, other.maximum.x), max(maximum.y, other.maximum.y), max(maximum.z, other.maximum.z)))
        }

        /// The least and the most of `normal`·p over the box.
        func span(along normal: Map3DPoint) -> (low: Float, high: Float) {
            let near = Map3DPoint(normal.x < 0 ? maximum.x : minimum.x, normal.y < 0 ? maximum.y : minimum.y, normal.z < 0 ? maximum.z : minimum.z)
            let far = Map3DPoint(normal.x < 0 ? minimum.x : maximum.x, normal.y < 0 ? minimum.y : maximum.y, normal.z < 0 ? minimum.z : maximum.z)
            return (normal.dot(near), normal.dot(far))
        }
    }

    /// One storey of a station.
    public struct Storey: Hashable, Sendable {
        public let id: StoreyID
        /// Its place from the top: the street 0, the first storey under it
        /// -1. Storeys that stand beside each other share one, and move
        /// together when the station is drawn apart.
        public let level: Int
        /// Where people walk.
        public let floor: Float
        /// Everything that belongs to it, its stairs up to the next storey
        /// included.
        public let bounds: Bounds
        /// How far it moves up when the station is fully apart.
        public let lift: Float

        public init(id: StoreyID, level: Int, floor: Float, bounds: Bounds, lift: Float = 0) {
            self.id = id
            self.level = level
            self.floor = floor
            self.bounds = bounds
            self.lift = lift.isFinite ? lift : 0
        }
    }

    // MARK: - Parts

    /// What a piece of the station is.
    public enum Part: UInt8, CaseIterable, Sendable, Codable {
        case slab, wall, column, ceiling, platform, vertical, gate, roof, room, sign, mall

        /// The part a station model's group belongs to, by the middle of its
        /// `storey|part|material` name; `nil` for what a view does not take
        /// from the model (its trains, people, track, tunnels and ground).
        public init?(modelName: String) {
            switch modelName {
            case "slab": self = .slab
            case "wall", "dwall": self = .wall
            case "col": self = .column
            case "ceil", "mep": self = .ceiling
            case "plat": self = .platform
            case "vert": self = .vertical
            case "gate": self = .gate
            case "roof": self = .roof
            case "room", "furn", "pav": self = .room
            case "sign": self = .sign
            case "mall": self = .mall
            default: return nil
            }
        }

        /// The switch that puts it away; `nil` for what always stays.
        public var toggle: PartToggle? {
            switch self {
            case .ceiling, .roof: .covers
            case .wall: .walls
            case .column: .columns
            case .vertical: .vertical
            case .mall: .shops
            case .slab, .platform, .gate, .room, .sign: nil
            }
        }

        /// Whether it covers a storey from above, and so is lifted off the
        /// one storey a player looks into.
        public var isCover: Bool { toggle == .covers }
    }

    /// The five switches a player has over the parts.
    public enum PartToggle: UInt8, CaseIterable, Sendable, Codable {
        /// Ceilings and roofs.
        case covers
        case walls
        case columns
        /// Stairs, escalators and lifts.
        case vertical
        case shops
    }

    /// One mesh of the station: a part of a storey, all opaque or all of one
    /// opacity. A storey's glass that stands on two sides of it is best two
    /// pieces, so that each is put in its own place in the order.
    public struct Piece: Hashable, Sendable {
        public let storey: StoreyID
        public let part: Part
        /// Where it stands before anything moves.
        public let bounds: Bounds
        /// 1 is opaque. One outside 0–1 counts as its nearest end, one that
        /// is not a number as opaque.
        public let opacity: Float

        public init(storey: StoreyID, part: Part, bounds: Bounds, opacity: Float = 1) {
            self.storey = storey
            self.part = part
            self.bounds = bounds
            self.opacity = opacity.isNaN ? 1 : min(max(opacity, 0), 1)
        }

        public var isTranslucent: Bool { opacity < 1 }
    }

    // MARK: - The cut

    /// A plane that cuts the station: what lies before it is not drawn.
    public struct ClipPlane: Hashable, Sendable {
        /// One metre long, towards what stays.
        public let normal: Map3DPoint
        public let offset: Float

        public init(normal: Map3DPoint, offset: Float) {
            self.normal = normal
            self.offset = offset
        }

        /// How far behind the plane `p` is; negative for what is cut away.
        public func distance(to p: Map3DPoint) -> Float { normal.dot(p) - offset }
        public func keeps(_ p: Map3DPoint) -> Bool { distance(to: p) >= 0 }

        /// As a shader takes it: `dot(vector, (p, 1)) >= 0` stays.
        public var vector: SIMD4<Float> { SIMD4(normal.x, normal.y, normal.z, -offset) }

        public enum Side: Sendable { case kept, crossed, removed }

        /// Whether the plane leaves `bounds` whole, cuts through it or takes
        /// it away.
        public func side(of bounds: Bounds) -> Side {
            let span = bounds.span(along: normal)
            return span.low >= offset ? .kept : span.high <= offset ? .removed : .crossed
        }
    }

    /// Which way a cut goes through the station.
    public enum ClipAxis: Hashable, Sendable {
        /// An upright cut, of the plan's ``Plan/sections`` by index.
        case section(Int)
        /// A level cut, taking the station away from the top.
        case height
    }

    /// Where the player has the cut.
    public struct Clip: Hashable, Sendable {
        public var axis: ClipAxis
        /// -1 leaves the whole station, 1 takes all of it away. Outside that
        /// it counts as the nearest end, and as -1 when not a number.
        public var position: Float { didSet { position = Clip.bounded(position) } }

        public init(axis: ClipAxis, position: Float = 0) {
            self.axis = axis
            self.position = Clip.bounded(position)
        }

        private static func bounded(_ position: Float) -> Float { position.isNaN ? -1 : min(max(position, -1), 1) }
    }

    // MARK: - What the player chose

    /// How the player has the station: which of it shows and how. Not saved.
    public struct State: Hashable, Sendable {
        /// The one storey shown alone, open from above; `nil` for them all.
        public private(set) var solo: StoreyID?
        /// The storeys switched off while they all show.
        public var hiddenStoreys: Set<StoreyID>
        public var hiddenParts: Set<PartToggle>
        /// How far apart the storeys are drawn, 0 as built to 1. Outside
        /// that it counts as the nearest end, and as 0 when not a number.
        public var explode: Float { didSet { explode = State.bounded(explode) } }
        public var clip: Clip?
        /// The walk shown, of the plan's ``Plan/routes`` by index.
        public private(set) var route: Int?

        public init(solo: StoreyID? = nil, hiddenStoreys: Set<StoreyID> = [], hiddenParts: Set<PartToggle> = [],
                    explode: Float = 0, clip: Clip? = nil, route: Int? = nil) {
            self.solo = solo
            self.hiddenStoreys = hiddenStoreys
            self.hiddenParts = hiddenParts
            self.explode = State.bounded(explode)
            self.clip = clip
            self.route = route
        }

        private static func bounded(_ explode: Float) -> Float { explode.isNaN ? 0 : min(max(explode, 0), 1) }

        /// How far apart the storeys are drawn for a walk chosen while they
        /// are together: a walk between storeys drawn as built is hidden in
        /// them.
        public static let explodeForRoute: Float = 0.55

        /// Shows `storey` alone, or all of them again when it already is.
        public mutating func toggleSolo(_ storey: StoreyID) { solo = solo == storey ? nil : storey }
        public mutating func showAllStoreys() {
            solo = nil
            hiddenStoreys = []
        }

        /// Switches one storey on or off among them all.
        public mutating func toggle(_ storey: StoreyID) {
            solo = nil
            if hiddenStoreys.remove(storey) == nil { hiddenStoreys.insert(storey) }
        }

        public mutating func toggle(_ part: PartToggle) {
            if hiddenParts.remove(part) == nil { hiddenParts.insert(part) }
        }

        /// Shows a walk (`nil` for none, the same one again puts it away):
        /// it goes through several storeys, so they all show, and apart.
        public mutating func toggleRoute(_ index: Int?) {
            route = route == index ? nil : index
            guard route != nil else { return }
            showAllStoreys()
            if explode < 0.05 { explode = State.explodeForRoute }
        }

        public func shows(_ storey: StoreyID) -> Bool {
            if let solo { return solo == storey }
            return !hiddenStoreys.contains(storey)
        }

        public func shows(_ part: Part) -> Bool {
            if solo != nil, part.isCover { return false }
            return part.toggle.map { !hiddenParts.contains($0) } ?? true
        }
    }

    // MARK: - Walks

    /// A place on a walk.
    public struct Waypoint: Hashable, Sendable {
        public enum Kind: String, Sendable, CaseIterable { case exit, gate, concourse, stairs, lift, platform }

        public let kind: Kind
        /// On the floor.
        public let point: Map3DPoint
        public let storey: StoreyID

        public init(_ kind: Kind, _ point: Map3DPoint, _ storey: StoreyID) {
            self.kind = kind
            self.point = point
            self.storey = storey
        }
    }

    /// A walk through the station.
    public struct Route: Hashable, Sendable {
        public let waypoints: [Waypoint]
        /// The exit it begins at, when it comes from the street.
        public let exit: Int?
        /// Whether it takes no stairs.
        public var isStepFree: Bool { !waypoints.contains { $0.kind == .stairs } }

        public init(waypoints: [Waypoint], exit: Int? = nil) {
            self.waypoints = waypoints
            self.exit = exit
        }

        /// How far it goes on the level, and how far up and down, as built.
        public var levelMetres: Float { legs.reduce(0) { $0 + Map3DPoint($1.x, 0, $1.z).length } }
        public var climbMetres: Float { legs.reduce(0) { $0 + abs($1.y) } }
        private var legs: [Map3DPoint] { zip(waypoints.dropFirst(), waypoints).map { $0.point - $1.point } }

        /// The walk on the level at 5 km/h, without its stairs and lifts.
        public var levelWalkSeconds: Float { levelMetres / (5_000 / 3_600) }
    }

    /// A line through points, with a place on it by share of its length.
    public struct Polyline: Hashable, Sendable {
        public let points: [Map3DPoint]

        public init(points: [Map3DPoint]) { self.points = points }

        public var length: Float { zip(points.dropFirst(), points).reduce(0) { $0 + ($1.0 - $1.1).length } }

        /// The place `share` (0–1) of the way along; `nil` with no points.
        public func point(at share: Float) -> Map3DPoint? {
            guard let last = points.last else { return nil }
            var left = (share.isNaN ? 0 : min(max(share, 0), 1)) * length
            for (from, to) in zip(points, points.dropFirst()) {
                let leg = (to - from).length
                if left < leg { return from + (to - from) * (left / leg) }
                left -= leg
            }
            return last
        }
    }

    /// The light that runs along a walk: one run, and the rest at its end.
    public static let routeRunSeconds: Double = 9
    public static let routeRestSeconds: Double = 1.2

    /// How far along its walk the light is, `seconds` after it began.
    public static func routeShare(after seconds: Double) -> Float {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        let inRun = seconds.truncatingRemainder(dividingBy: routeRunSeconds + routeRestSeconds)
        return Float(min(inRun / routeRunSeconds, 1))
    }

    // MARK: - Labels

    /// A label's place on the station. Its text is a number or a code, the
    /// same in every language.
    public struct Label: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case storey
            case exit(number: Int, isStepFree: Bool)
        }

        public let kind: Kind
        public let storey: StoreyID
        public let point: Map3DPoint

        public init(_ kind: Kind, storey: StoreyID, point: Map3DPoint) {
            self.kind = kind
            self.storey = storey
            self.point = point
        }

        public var text: String {
            switch kind {
            case .storey: storey.rawValue
            case .exit(let number, _): String(number)
            }
        }
    }

    // MARK: - What to draw

    /// One piece to draw.
    public struct DrawItem: Hashable, Sendable {
        /// Its index in the pieces asked about.
        public let piece: Int
        /// How far up it is moved.
        public let lift: Float
        /// Drawn after everything opaque, testing the depth and not writing it.
        public let isTranslucent: Bool
        /// Whether the cut goes through it, so it needs the clip plane.
        public let isCut: Bool
    }

    // MARK: - A station

    /// A station's storeys, cuts, walks and labels.
    public struct Plan: Hashable, Sendable {
        /// From the top.
        public let storeys: [Storey]
        /// The ways of its upright cuts: level, one metre long, towards what
        /// stays.
        public let sections: [Map3DPoint]
        public let routes: [Route]
        public let labels: [Label]

        /// The first of two storeys with the same code counts; a section
        /// with no level way is left out, and what stands on a storey the
        /// station does not have.
        public init(storeys: [Storey], sections: [Map3DPoint] = [], routes: [Route] = [], labels: [Label] = []) {
            var seen: Set<StoreyID> = []
            let kept = storeys.filter { seen.insert($0.id).inserted }
            self.storeys = kept.enumerated().sorted { ($1.element.level, $0.offset) < ($0.element.level, $1.offset) }.map(\.element)
            self.sections = sections.compactMap { Map3DPoint($0.x, 0, $0.z).normalized }
            self.routes = routes.filter { $0.waypoints.allSatisfy { seen.contains($0.storey) } }
            self.labels = labels.filter { seen.contains($0.storey) }
        }

        public func storey(_ id: StoreyID) -> Storey? { storeys.first { $0.id == id } }

        /// How far up `storey` is drawn from where it was built.
        public func lift(of storey: StoreyID, in state: State) -> Float { (self.storey(storey)?.lift ?? 0) * state.explode }

        /// Where `storey` is drawn.
        public func bounds(of storey: StoreyID, in state: State) -> Bounds? {
            self.storey(storey).map { $0.bounds.raised(by: $0.lift * state.explode) }
        }

        /// The plane of the player's cut; `nil` with none, or for a section
        /// the station does not have. It stands still as the storeys move
        /// apart: only its slider moves it.
        public func clipPlane(in state: State) -> ClipPlane? {
            guard let clip = state.clip, let first = storeys.first else { return nil }
            let normal: Map3DPoint
            switch clip.axis {
            case .section(let index):
                guard sections.indices.contains(index) else { return nil }
                normal = sections[index]
            case .height:
                normal = Map3DPoint(0, -1, 0)
            }
            let whole = storeys.reduce(first.bounds.raised(by: first.lift * state.explode)) {
                $0.union($1.bounds.raised(by: $1.lift * state.explode))
            }
            let span = whole.span(along: normal)
            return ClipPlane(normal: normal, offset: span.low + (clip.position + 1) / 2 * (span.high - span.low))
        }

        /// What to draw of `pieces` and in which order: everything opaque,
        /// then what is translucent from the furthest to the nearest as
        /// `eye` sees it.
        ///
        /// Storeys lie over one another, so of two at different heights the
        /// one whose floor is further from the eye's height is behind
        /// wherever they meet on the screen, however near its nearest wall
        /// is; pieces of one level go by their middles' distance. Pieces that
        /// tie keep to one order, whatever order they came in. An `eye` that
        /// is not a place counts as far above.
        public func drawOrder(of pieces: [Piece], in state: State, eye: Map3DPoint) -> [DrawItem] {
            struct Placed {
                let item: DrawItem
                let piece: Piece
                let storey: Int
                let levelGap: Float
                let distance: Float
            }
            let sees = eye.x.isFinite && eye.y.isFinite && eye.z.isFinite
            let plane = clipPlane(in: state)
            var levelFloors: [Int: Float] = [:]
            for storey in storeys { levelFloors[storey.level] = min(levelFloors[storey.level] ?? .infinity, storey.floor + storey.lift * state.explode) }
            let places = Dictionary(uniqueKeysWithValues: storeys.enumerated().map { ($0.element.id, $0.offset) })

            let placed: [Placed] = pieces.enumerated().compactMap { index, piece in
                guard let place = places[piece.storey], piece.opacity > 0, state.shows(piece.storey), state.shows(piece.part) else { return nil }
                let storey = storeys[place]
                let lift = storey.lift * state.explode
                let bounds = piece.bounds.raised(by: lift)
                let side = plane?.side(of: bounds) ?? .kept
                guard side != .removed else { return nil }
                return Placed(item: DrawItem(piece: index, lift: lift, isTranslucent: piece.isTranslucent, isCut: side == .crossed),
                              piece: piece, storey: place,
                              levelGap: sees ? abs(eye.y - (levelFloors[storey.level] ?? 0)) : 0,
                              distance: sees ? (bounds.centre - eye).length : 0)
            }

            /// The order of what ties, or need not be sorted by the eye.
            func settled(_ a: Placed, _ b: Placed) -> Bool {
                if a.storey != b.storey { return a.storey > b.storey }
                if a.piece.part != b.piece.part { return a.piece.part.rawValue < b.piece.part.rawValue }
                for (one, other) in zip(a.piece.bounds.numbers, b.piece.bounds.numbers) where one != other { return one < other }
                if a.piece.opacity != b.piece.opacity { return a.piece.opacity > b.piece.opacity }
                return a.item.piece < b.item.piece
            }
            let opaque = placed.filter { !$0.item.isTranslucent }.sorted(by: settled)
            let translucent = placed.filter(\.item.isTranslucent).sorted { a, b in
                let levels = (storeys[a.storey].level, storeys[b.storey].level)
                if levels.0 != levels.1 { return a.levelGap != b.levelGap ? a.levelGap > b.levelGap : levels.0 < levels.1 }
                return a.distance != b.distance ? a.distance > b.distance : settled(a, b)
            }
            return (opaque + translucent).map(\.item)
        }

        /// How far over the floor a walk is drawn.
        public static let routeHeight: Float = 1

        /// The player's walk as drawn, each place moved with its own storey;
        /// `nil` with none chosen. It is drawn over everything, uncut.
        public func routeLine(in state: State) -> Polyline? {
            guard let index = state.route, routes.indices.contains(index) else { return nil }
            return Polyline(points: routes[index].waypoints.map {
                $0.point + Map3DPoint(0, Plan.routeHeight + lift(of: $0.storey, in: state), 0)
            })
        }

        /// The labels that show, where they are drawn, the first to keep its
        /// place when two do not fit: the exit the player's walk begins at,
        /// the storeys, the exits with no steps, then the others by number.
        public func labels(in state: State) -> [(label: Label, point: Map3DPoint)] {
            let plane = clipPlane(in: state)
            let exit = state.route.flatMap { routes.indices.contains($0) ? routes[$0].exit : nil }
            func rank(_ label: Label) -> (Int, Int) {
                switch label.kind {
                case .exit(let number, _) where number == exit: (0, number)
                case .storey: (1, 0)
                case .exit(let number, isStepFree: true): (2, number)
                case .exit(let number, isStepFree: false): (3, number)
                }
            }
            return labels.enumerated()
                .filter { state.shows($0.element.storey) }
                .map { (offset: $0.offset, label: $0.element, point: $0.element.point + Map3DPoint(0, lift(of: $0.element.storey, in: state), 0)) }
                .filter { plane?.keeps($0.point) ?? true }
                .sorted { a, b in
                    let (one, other) = (rank(a.label), rank(b.label))
                    return one != other ? one < other : a.offset < b.offset
                }
                .map { ($0.label, $0.point) }
        }

        // MARK: Drawing apart

        /// `storeys` with the least lifts that leave `gap` metres between
        /// every two levels when fully apart, stairs included; the level of
        /// `anchor` (else the lowest) stays where it is.
        public static func spaced(_ storeys: [Storey], around anchor: StoreyID? = nil, gap: Float = 12) -> [Storey] {
            let gap = gap.isFinite ? max(gap, 0) : 0
            var spans: [Int: (low: Float, high: Float)] = [:]
            for storey in storeys {
                let own = (low: storey.bounds.minimum.y, high: storey.bounds.maximum.y)
                let known = spans[storey.level] ?? own
                spans[storey.level] = (min(known.low, own.low), max(known.high, own.high))
            }
            let levels = spans.keys.sorted()
            guard let lowest = levels.first else { return [] }
            let still = storeys.first { $0.id == anchor }?.level ?? lowest
            var lifts: [Int: Float] = [still: 0]
            for (below, level) in zip(levels, levels.dropFirst()) where below >= still {
                guard let under = spans[below], let own = spans[level], let from = lifts[below] else { continue }
                lifts[level] = max(from, under.high + from + gap - own.low)
            }
            for (level, above) in zip(levels, levels.dropFirst()).reversed() where above <= still {
                guard let over = spans[above], let own = spans[level], let from = lifts[above] else { continue }
                lifts[level] = min(from, over.low + from - gap - own.high)
            }
            return storeys.map {
                Storey(id: $0.id, level: $0.level, floor: $0.floor, bounds: $0.bounds, lift: lifts[$0.level] ?? 0)
            }
        }
    }
}

private extension Map3DStationCutaway.Bounds {
    var numbers: [Float] { [minimum.x, minimum.y, minimum.z, maximum.x, maximum.y, maximum.z] }
}

// MARK: - The demonstration station

extension Map3DStationCutaway.Plan {
    /// Minquan West Road station, from the owner's own model of it: two
    /// lines' islands crossing, a hall between them, ten exits. The heights,
    /// the lifts, the walks and the exits are the model's
    /// (docs/decisions/1825.md).
    public static let minquanWest: Map3DStationCutaway.Plan = {
        typealias Cutaway = Map3DStationCutaway
        typealias Waypoint = Cutaway.Waypoint
        func box(_ x: ClosedRange<Float>, _ y: ClosedRange<Float>, _ z: ClosedRange<Float>) -> Cutaway.Bounds {
            Cutaway.Bounds(Map3DPoint(x.lowerBound, y.lowerBound, z.lowerBound), Map3DPoint(x.upperBound, y.upperBound, z.upperBound))
        }
        /// A place `along` the red island's middle line and `across` it.
        func red(_ along: Float, _ across: Float, _ y: Float) -> Map3DPoint {
            Map3DPoint(-19 + along * 0.35837 + across * 0.93358, y, 15 + along * 0.93358 - across * 0.35837)
        }
        func at(_ x: Float, _ z: Float, _ y: Float) -> Map3DPoint { Map3DPoint(x, y, z) }

        let hall: Float = 0.9, redPlatform: Float = -6, transfer: Float = -12, orangePlatform: Float = -18.3
        // The stairs and escalators the walks take, top then foot.
        let redToTransfer = [Waypoint(.stairs, at(-8.897, 41.320, redPlatform), .b1), Waypoint(.stairs, at(-12.621, 31.618, transfer), .b2)]
        let hallToTransfer = [Waypoint(.stairs, at(-11.805, 80.624, hall), .hall), Waypoint(.stairs, at(-19.812, 59.764, transfer), .b2)]
        let transferToOrange = [Waypoint(.stairs, at(-1.456, -2, transfer), .b2), Waypoint(.stairs, at(9.456, -2, orangePlatform), .b3)]
        let streetLift = (x: Float(77), z: Float(-26)), platformLift = (x: Float(-23.659), z: Float(2.863))

        let redToOrange = Cutaway.Route(waypoints: [
            Waypoint(.platform, red(62, 3.3, redPlatform), .b1), Waypoint(.platform, red(36, 3.3, redPlatform), .b1),
            Waypoint(.platform, red(30, 0, redPlatform), .b1),
        ] + redToTransfer + [
            Waypoint(.concourse, red(10, 3.5, transfer), .b2), Waypoint(.concourse, at(-9, -2, transfer), .b2),
        ] + transferToOrange + [
            Waypoint(.platform, at(14, -2, orangePlatform), .b3), Waypoint(.platform, at(22, -7.2, orangePlatform), .b3),
        ])
        let exitToOrange = Cutaway.Route(waypoints: [
            Waypoint(.exit, at(-20.075, 12.199, 0), .hall), Waypoint(.concourse, red(4, -2, hall), .hall),
            Waypoint(.gate, red(26, -4, hall), .hall), Waypoint(.concourse, red(46, -7, hall), .hall),
            Waypoint(.concourse, red(67, -11, hall), .hall), Waypoint(.concourse, red(67, -16.8, hall), .hall),
        ] + hallToTransfer + [
            Waypoint(.concourse, red(34, -14, transfer), .b2), Waypoint(.concourse, at(-21, 4, transfer), .b2),
            Waypoint(.concourse, at(-9, -2, transfer), .b2),
        ] + transferToOrange + [
            Waypoint(.platform, at(14, -2, orangePlatform), .b3), Waypoint(.platform, at(20, 3.2, orangePlatform), .b3),
        ], exit: 1)
        let exitToRed = Cutaway.Route(waypoints: [
            Waypoint(.exit, at(77, -30, 0), .ground), Waypoint(.lift, at(streetLift.x, streetLift.z, 0), .ground),
            Waypoint(.lift, at(streetLift.x, streetLift.z, transfer), .b2), Waypoint(.concourse, at(72, -20, transfer), .b2),
            Waypoint(.gate, at(66, -10, transfer), .b2), Waypoint(.concourse, at(56, -9.5, transfer), .b2),
            Waypoint(.concourse, at(14, -6, transfer), .b2), Waypoint(.concourse, at(-18, -5, transfer), .b2),
            Waypoint(.lift, at(platformLift.x, platformLift.z, transfer), .b2), Waypoint(.lift, at(platformLift.x, platformLift.z, redPlatform), .b1),
            Waypoint(.platform, red(-9, 0, redPlatform), .b1), Waypoint(.platform, red(0, 3.4, redPlatform), .b1),
            Waypoint(.platform, red(14, 3.4, redPlatform), .b1),
        ], exit: 10)

        let exits: [(number: Int, storey: Cutaway.StoreyID, x: Float, z: Float)] = [
            (1, .hall, -20.075, 12.199), (2, .hall, 4.309, 107.811), (3, .hall, 26.230, 127.246), (4, .hall, 29.982, 97.956),
            (5, .ground, -112, -50.652), (6, .ground, -107.152, 14.5), (7, .ground, 58.456, 14.5), (8, .ground, 114.544, 14.5),
            (9, .ground, 117.544, -26), (10, .ground, 45.456, -26),
        ]
        return Cutaway.Plan(
            storeys: [
                Cutaway.Storey(id: .ground, level: 0, floor: 0, bounds: box(-114.14...117.54, 0...3.8, -50.65...16.64), lift: 46),
                Cutaway.Storey(id: .hall, level: 0, floor: hall, bounds: box(-43.96...36.51, 0...10.06, 6.34...129.4), lift: 46),
                Cutaway.Storey(id: .b1, level: -1, floor: redPlatform, bounds: box(-114.4...38.94, -8.6...4.1, -50.05...145.42), lift: 24),
                Cutaway.Storey(id: .b2, level: -2, floor: transfer, bounds: box(-110...125, -12.6...3.4, -29.8...85), lift: 0),
                Cutaway.Storey(id: .b3, level: -3, floor: orangePlatform, bounds: box(-110...125, -22 ... -2.8, -15...11), lift: -24),
            ],
            // Along the red island, seen from the west; along the orange
            // one, seen from the south.
            sections: [Map3DPoint(0.93358, 0, -0.35837), Map3DPoint(0, 0, -1)],
            routes: [redToOrange, exitToOrange, exitToRed],
            labels: [
                Cutaway.Label(.storey, storey: .ground, point: at(-60, -9, 1)),
                Cutaway.Label(.storey, storey: .hall, point: red(50, 0, 4)),
                Cutaway.Label(.storey, storey: .b1, point: at(18.27, 112.092, -3)),
                Cutaway.Label(.storey, storey: .b2, point: at(0.653, 43.875, -9)),
                Cutaway.Label(.storey, storey: .b3, point: at(-62, -2, -15)),
            ] + exits.map {
                Cutaway.Label(.exit(number: $0.number, isStepFree: $0.number == 1 || $0.number == 10), storey: $0.storey,
                              point: at($0.x, $0.z, $0.storey == .hall ? ($0.number == 1 ? 11 : 7) : 5.6))
            })
    }()
}
