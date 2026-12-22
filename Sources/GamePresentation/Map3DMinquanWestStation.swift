import Foundation
import GameCore
import Map3DMeshData

/// Decision 1819: Minquan West Road station, Taipei, storey by storey, from
/// the owner's own model of it: the hall on the ground (`1F`) and the exits'
/// shelters (`GL`), the Red Line's island (`B1`), the transfer hall (`B2`)
/// and the Orange Line's island (`B3`), crossing under it.
///
/// ``mesh(_:)`` gives any of its storeys and parts as they were modelled,
/// for a view that looks into the station. On the map its underground
/// storeys stand in place of the generic station boxes wherever the two
/// lines' islands are laid as the real ones are (``Placement``), and are
/// fitted to them: the platforms' edges, their length and the track either
/// side are the game's, so no train meets a wall whatever was laid.
public enum Map3DMinquanWestStation {
    /// Its storeys, from the top.
    public enum Storey: String, CaseIterable, Sendable {
        case exits = "GL"
        case hall = "1F"
        case redPlatform = "B1"
        case transfer = "B2"
        case orangePlatform = "B3"

        public var isUnderground: Bool { self != .exits && self != .hall }
    }

    /// What a group is a part of.
    public enum Part: String, CaseIterable, Sendable {
        case shelter = "pav"
        case sign
        case slab
        case platform = "plat"
        case wall
        case outerWall = "dwall"
        case column = "col"
        case ceiling = "ceil"
        case roof
        /// Stairs, escalators and lifts, with their glass and handrails.
        case vertical = "vert"
        /// The fare gates, and on the two platforms the screen doors.
        case gate
        case furniture = "furn"
        case room
        case services = "mep"
        case track
        case tunnel
    }

    /// The triangles of one storey, part and material, in the model's own
    /// metres (x east, y up from the street, z south).
    struct Group: Sendable {
        let storey: Storey
        let part: Part
        let material: String
        let points: [Map3DPoint]
        let triangles: [[Int]]
    }

    /// Every group, from ``Map3DMinquanWestMesh`` in its order; one that
    /// does not decode is left out (`Map3DMinquanWestStationTests` keeps
    /// that from happening).
    static let groups: [Group] = Map3DMinquanWestMesh.groups.compactMap { decoded(name: $0.name, mesh: $0.mesh) }

    static func decoded(name: String, mesh: String) -> Group? {
        let names = name.split(separator: "|").map(String.init)
        guard names.count == 3, let storey = Storey(rawValue: names[0]), let part = Part(rawValue: names[1]),
              let data = Data(base64Encoded: mesh, options: .ignoreUnknownCharacters) else { return nil }
        let bytes = Array(data)
        func word(_ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
        guard bytes.count >= 2 else { return nil }
        let count = Int(word(0)), after = 2 + 6 * count
        guard bytes.count >= after + 2, bytes.count == after + 2 + 6 * Int(word(after)) else { return nil }
        func metres(_ at: Int) -> Float { Float(Int16(bitPattern: word(at))) / 100 }
        let points = (0..<count).map { Map3DPoint(metres(2 + 6 * $0), metres(4 + 6 * $0), metres(6 + 6 * $0)) }
        let triangles = (0..<Int(word(after))).map { number in (0..<3).map { Int(word(after + 2 + 6 * number + 2 * $0)) } }
        guard triangles.allSatisfy({ $0.allSatisfy { $0 < count } }) else { return nil }
        return Group(storey: storey, part: part, material: names[2], points: points, triangles: triangles)
    }

    // MARK: Looking in

    /// Which of the station is shown.
    public struct Cutaway: Hashable, Sendable {
        public var storeys: Set<Storey>
        public var parts: Set<Part>

        public init(storeys: Set<Storey> = Set(Storey.allCases), parts: Set<Part> = Set(Part.allCases)) {
            self.storeys = storeys
            self.parts = parts
        }

        /// What stands on the street, and what is under it.
        public static let surface = Cutaway(storeys: Set(Storey.allCases.filter { !$0.isUnderground }))
        public static let underground = Cutaway(storeys: Set(Storey.allCases.filter(\.isUnderground)))
        /// One storey, open from above.
        public static func only(_ storey: Storey) -> Cutaway {
            Cutaway(storeys: [storey], parts: Set(Part.allCases).subtracting([.ceiling, .roof]))
        }

        func shows(_ group: Group) -> Bool { storeys.contains(group.storey) && parts.contains(group.part) }
    }

    /// What `cutaway` shows of the station as it was modelled.
    public static func mesh(_ cutaway: Cutaway = Cutaway()) -> Map3DMesh {
        var mesh = Map3DMesh()
        for group in groups where cutaway.shows(group) {
            let colour = colour(of: group.material)
            for triangle in group.triangles { mesh.addFacet(triangle.map { group.points[$0] }, color: colour) }
        }
        return mesh
    }

    // MARK: Colours

    /// Each of the model's materials in ``Map3DPalette``'s colours.
    static let palette: [String: UInt32] = [
        "white": Map3DPalette.tileWhite, "granite": Map3DPalette.limestoneWarm, "floor1": Map3DPalette.concrete,
        "blackg": Map3DPalette.dark, "steel": Map3DPalette.dark, "rail": Map3DPalette.dark, "boothb": Map3DPalette.dark,
        "mull": Map3DPalette.tankSteel, "gatefix": Map3DPalette.tankSteel, "steelL": Map3DPalette.steel,
        "roofglass": Map3DPalette.glazing, "pavglass": Map3DPalette.glazing, "glass": Map3DPalette.glazing,
        "gateO": Map3DPalette.glazing, "liftglass": Map3DPalette.glazing, "liftcar": Map3DPalette.trimBlue,
        "fare": Map3DPalette.playerRim, "room": Map3DPalette.patinaGreen,
        "red": Map3DPalette.pushPullRed, "lineR": Map3DPalette.pushPullRed, "lineO": Map3DPalette.signs[2],
        "yellow": Map3DPalette.platformEdge,
        "floorR": Map3DPalette.platform, "floorO": Map3DPalette.platform, "floorB2": Map3DPalette.terrazzo,
        "bed": Map3DPalette.ballast, "conc": Map3DPalette.concrete, "ceil": Map3DPalette.tunnelLining, "mep": Map3DPalette.tunnelLining,
        "wallB2": Map3DPalette.tunnelWall, "wallR": Map3DPalette.templeWall, "wallO": Map3DPalette.gold,
        "tubeR": Map3DPalette.templeWall, "tubeO": Map3DPalette.gold,
        "esc": Map3DPalette.arcade, "escbody": Map3DPalette.steel, "stair": Map3DPalette.stone,
    ]

    static func colour(of material: String) -> UInt32 { palette[material] ?? Map3DPalette.concrete }

    // MARK: The two lines in the model

    /// A line's platform as it was modelled: a point of its island's middle
    /// line, the way along it and across it, where along it the island's
    /// middle is, and how far from the middle line its platform's edge and
    /// its tracks are (metres; seen from above, x east and z south).
    struct Line: Sendable {
        let point: (x: Float, z: Float)
        let way: (x: Float, z: Float)
        let across: (x: Float, z: Float)
        let middle: Float
        let edge: Float
        let track: Float

        /// Half the platform's length.
        static let halfLength: Float = 70.5

        /// Where `p` lies: from the platform's middle along, and across.
        func locate(_ p: Map3DPoint) -> (along: Float, across: Float) {
            let dx = p.x - point.x, dz = p.z - point.z
            return (dx * way.x + dz * way.z - middle, dx * across.x + dz * across.z)
        }
    }

    static let red = Line(point: (-19, 15), way: (0.35837, 0.93358), across: (0.93358, -0.35837), middle: 55.5, edge: 4.5, track: 6.2)
    static let orange = Line(point: (0, -2), way: (1, 0), across: (0, 1), middle: -3.5, edge: 7, track: 8.7)
    /// Where the transfer hall's arm under the Red Line begins and ends
    /// (metres south).
    static let transferArm: ClosedRange<Float> = 11...85

    // MARK: Whether the game's station is this one

    /// How far the two lines may turn from the model's ways (the cosine,
    /// 6°), and the one's island stand from where the model has it beside
    /// the other's (metres; the real ones' tracks stand some 11 m off it):
    /// further, the stairs between them would lean into the track.
    static let sameWay: Float = 0.9945
    static let samePlace: Float = 12.5
    /// How far apart an island's two tracks may be: room for its stairs,
    /// and no further than the game takes for one island.
    static let spacing: ClosedRange<Float> = 11.2...15
    /// How far the Red Line's rails are over the Orange Line's: room for
    /// the transfer hall between them.
    static let rise: ClosedRange<Float> = 10.9...20
    /// The least ground over the Red Line's rails.
    static let leastCover: Float = 7.2
    /// How far a platform's track may bend or climb along the island.
    static let mostBend: Float = 0.6
    static let mostClimb: Float = 0.5

    /// One line's island as the game laid it.
    struct Island: Equatable, Sendable {
        /// Its middle, at the rails' height.
        let middle: Map3DPoint
        let way: Map3DPoint
        let across: Map3DPoint
        let halfLength: Float
        /// From its middle line to the platform's edges, and to its tracks.
        let edge: Float
        let track: Float

        func point(along: Float, across: Float, y: Float) -> Map3DPoint {
            let p = middle + way * along + self.across * across
            return Map3DPoint(p.x, y, p.z)
        }

        /// The island between the tracks `a` and `b`, laid as `line` runs;
        /// `nil` where they are not an island's.
        init?(_ a: [Map3DPoint], _ b: [Map3DPoint], as line: Line) {
            let modelled = Map3DPoint(line.way.x, 0, line.way.z)
            func chord(_ track: [Map3DPoint]) -> (middle: Map3DPoint, way: Map3DPoint, length: Float)? {
                guard let first = track.first, let last = track.last else { return nil }
                let span = Map3DPoint(last.x - first.x, 0, last.z - first.z)
                guard let way = span.normalized else { return nil }
                return ((first + last) * 0.5, way.dot(modelled) < 0 ? -way : way, span.length)
            }
            guard let one = chord(a), let other = chord(b), let way = (one.way + other.way).normalized,
                  way.dot(modelled) >= sameWay else { return nil }
            // The same hand as the model's.
            let right = Map3DPoint(-way.z, 0, way.x)
            let across = right.dot(Map3DPoint(line.across.x, 0, line.across.z)) < 0 ? -right : right
            let middle = (one.middle + other.middle) * 0.5
            let sides = [a, b].map { $0.map { ($0 - middle).dot(across) } }
            guard let nearest = sides.joined().map(abs).min(), let furthest = sides.joined().map(abs).max(),
                  sides.allSatisfy({ side in side.allSatisfy { $0 > 0 } || side.allSatisfy { $0 < 0 } }), sides[0][0] * sides[1][0] < 0,
                  furthest - nearest <= mostBend, spacing.contains(2 * nearest), spacing.contains(2 * furthest) else { return nil }
            let heights = (a + b).map(\.y)
            guard let low = heights.min(), let high = heights.max(), high - low <= mostClimb else { return nil }
            // As long as both its platforms stand beside each other.
            let apart = abs((one.middle - other.middle).dot(way))
            self.middle = Map3DPoint(middle.x, (low + high) / 2, middle.z)
            self.way = way
            self.across = across
            halfLength = min(one.length, other.length) / 2 - apart / 2
            edge = nearest - Map3DScene.Builder.platformEdge
            track = (nearest + furthest) / 2
            guard halfLength >= 40 else { return nil }
        }
    }

    /// The station where the game laid its two islands.
    struct Placement: Equatable, Sendable {
        let station: StationID
        let red: Island
        let orange: Island
        /// The street over it: the lowest drawn ground over the Red Line's
        /// platforms.
        let ground: Float
    }

    /// The station among `platforms` (every underground platform laid: its
    /// station and its track's line at the rails' height) that is this one,
    /// with the drawn ground from `cover`: the one whose four tracks are two
    /// islands, one over the other, running and crossing as the real Red and
    /// Orange Lines do. Its name is not asked: the player may change it, and
    /// where it stands says it better.
    static func placement(of platforms: [(station: StationID, line: [Map3DPoint])], cover: Map3DTrackCover) -> Placement? {
        for (station, laid) in Dictionary(grouping: platforms, by: \.station).sorted(by: { $0.key < $1.key }) where laid.count == 4 {
            let tracks = laid.map(\.line).filter { $0.count > 1 }.sorted { $0[$0.count / 2].y > $1[$1.count / 2].y }
            guard tracks.count == 4, let over = Island(tracks[0], tracks[1], as: red), let under = Island(tracks[2], tracks[3], as: orange),
                  rise.contains(over.middle.y - under.middle.y) else { continue }
            // The two islands' middles beside each other as in the model.
            let modelled = Map3DPoint(red.point.x + red.way.x * red.middle - orange.point.x - orange.middle, 0,
                                      red.point.z + red.way.z * red.middle - orange.point.z)
            let apart = Map3DPoint(over.middle.x - under.middle.x, 0, over.middle.z - under.middle.z)
            guard (apart - modelled).length <= samePlace else { continue }
            let grounds = (tracks[0] + tracks[1]).compactMap { cover.ground(at: $0)?.height }
            guard let ground = grounds.min(), ground - over.middle.y >= leastCover else { continue }
            return Placement(station: station, red: over, orange: under, ground: ground)
        }
        return nil
    }
}

// MARK: - Fitted to the game's track

extension Map3DMinquanWestStation.Placement {
    typealias Station = Map3DMinquanWestStation
    typealias Builder = Map3DScene.Builder

    /// How far under the street its tops are kept: what the model has over
    /// the street (the exits' stairs and lifts) is the game's own there.
    static let underStreet: Float = 0.3

    var middle: Map3DPoint { red.middle }

    /// How high the model's heights stand here: each line's floor, platform
    /// and track where the game's are, the transfer hall and the stairs
    /// between them taking up the difference.
    private var levels: [(model: Float, scene: Float)] {
        let top = Builder.platformHeight, bed = -Builder.bedDrop - 0.05, floor = -Builder.boreFloor
        let r = red.middle.y, o = orange.middle.y
        return [(-20.2, o + floor), (-19.6, o + bed), (-18.3, o + top), (-12, o + top + 6.3),
                (-7.9, r + floor), (-7.3, r + bed), (-6, r + top), (0, ground)]
    }

    func height(_ y: Float) -> Float {
        let levels = levels
        guard let first = levels.first, y > first.model else { return levels[0].scene + y - levels[0].model }
        for (low, high) in zip(levels, levels.dropFirst()) where y <= high.model {
            return low.scene + (high.scene - low.scene) * (y - low.model) / (high.model - low.model)
        }
        return ground + y
    }

    /// The model's `p` where it stands by `island`, laid for `line`: the
    /// platform as long as the game's, its edge and the tracks where the
    /// game's are, what is beyond them moved as far as they are; with
    /// `ends`, nothing past the station's end walls, and which of the two
    /// it is at (-1 or 1; 0 between them).
    private func place(_ p: Map3DPoint, _ line: Station.Line, _ island: Station.Island, ends: Bool) -> (point: Map3DPoint, end: Int) {
        let at = line.locate(p), half = Station.Line.halfLength, limit = island.halfLength + Map3DUndergroundStations.endRoom
        let far = abs(at.along), out = abs(at.across)
        var along = far <= half ? far * island.halfLength / half : island.halfLength + far - half
        let end = ends && along >= limit - 0.001 ? (at.along < 0 ? -1 : 1) : 0
        if ends { along = min(along, limit) }
        let across: Float
        if out <= line.edge {
            across = out * island.edge / line.edge
        } else if out <= line.track {
            across = island.edge + (island.track - island.edge) * (out - line.edge) / (line.track - line.edge)
        } else {
            across = island.track + out - line.track
        }
        return (island.point(along: at.along < 0 ? -along : along, across: at.across < 0 ? -across : across, y: height(p.y)), end)
    }

    /// Which piece of a group is meant: a lift between the two lines runs
    /// up through both, and is stood on each in turn.
    private enum Shaft { case whole, lower, upper }

    /// `group`'s triangles where they stand here, those with no area left
    /// (past an end wall, over the street) left out.
    func triangles(of group: Station.Group) -> [[Map3DPoint]] {
        // The transfer lift, from the Orange Line's platform to the Red's.
        if group.storey == .orangePlatform, group.part == .vertical, ["liftglass", "steel"].contains(group.material) {
            return triangles(of: group, .lower) + triangles(of: group, .upper)
        }
        return triangles(of: group, .whole)
    }

    private func triangles(of group: Station.Group, _ shaft: Shaft) -> [[Map3DPoint]] {
        // The passage and stairs of exit 5 are modelled on B1 but join the
        // transfer hall.
        func isPassage(_ p: Map3DPoint) -> Bool { group.storey == .redPlatform && p.x < -55 }
        /// How far `p` goes with the Red Line rather than the Orange Line
        /// (1 to 0): the transfer hall's arm under the Red Line turns from
        /// the one to the other along its length, and a stair's upper end
        /// by the Red Line's platform is where that is.
        func share(_ p: Map3DPoint) -> Float {
            switch group.storey {
            case .orangePlatform: return shaft == .upper ? 1 : 0
            case .transfer:
                let at = Station.red.locate(p)
                if group.part == .vertical, p.y > -7, abs(at.along) <= Station.Line.halfLength + 2, abs(at.across) <= 22 { return 1 }
                let arm = Station.transferArm
                return min(max((p.z - arm.lowerBound) / (arm.upperBound - arm.lowerBound), 0), 1)
            default: return isPassage(p) ? 0 : 1
            }
        }
        let walled = group.storey != .transfer
        let placed = group.points.map { p -> (point: Map3DPoint, end: Int) in
            var p = p
            switch shaft {
            case .whole: break
            case .lower: p.y = min(p.y, -7.9)
            case .upper: p.y = max(p.y, -6)
            }
            let share = share(p)
            var at = share == 1 ? place(p, Station.red, red, ends: walled) : place(p, Station.orange, orange, ends: walled && !isPassage(p))
            if share > 0, share < 1 { at.point = at.point + (place(p, Station.red, red, ends: false).point - at.point) * share }
            at.point.y = min(at.point.y, ground - Self.underStreet)
            return at
        }
        return group.triangles.compactMap { corners in
            // What closed the model's ends: the end walls here have the
            // tracks' openings (``addEndWalls(to:)``).
            let end = placed[corners[0]].end
            if end != 0, corners.allSatisfy({ placed[$0].end == end }) { return nil }
            let points = corners.map { placed[$0].point }
            return (points[1] - points[0]).cross(points[2] - points[0]).length > 0.001 ? points : nil
        }
    }

    // MARK: Solid

    /// Whether the map draws `group` underground itself: the track, its
    /// tunnels and the platforms' screen doors.
    static func isTheGames(_ group: Station.Group) -> Bool {
        group.part == .track || group.part == .tunnel || (group.part == .gate && group.storey != .transfer)
    }

    /// Its underground storeys, solid, as the generic boxes they stand in
    /// place of are drawn: their walls bare, the platforms' edge lines and
    /// the lamps over the platforms always lit.
    func addSolid(to mesh: inout Map3DMesh) {
        for group in Station.groups where group.storey.isUnderground && !Self.isTheGames(group) {
            let isWall = group.part == .outerWall
            let colour = isWall ? Map3DPalette.tunnelWall : Station.colour(of: group.material)
            let start = mesh.vertices.count
            for triangle in triangles(of: group) { mesh.addFacet(triangle, color: colour, paint: isWall ? Builder.concrete : nil) }
            if group.part == .platform, group.material.hasPrefix("line") { mesh.makeGlowing(from: start) }
        }
        addEndWalls(to: &mesh)
        // Closed under the street, over the stairs' openings in the Red
        // Line's ceiling: the hall they lead to is not drawn here.
        let half = red.halfLength + Map3DUndergroundStations.endRoom, wall = rooms[0].wall
        let lid = [(-half, -wall), (half, -wall), (half, wall), (-half, wall)]
            .map { red.point(along: $0.0, across: $0.1, y: ground - Self.underStreet) }
        let looksDown = (lid[1] - lid[0]).cross(lid[3] - lid[0]).y < 0
        mesh.addFacet(looksDown ? lid : lid.reversed(), color: Map3DPalette.tunnelLining)
        addLamps(to: &mesh)
    }

    /// Each island, with how high over its rails its ceiling is and how far
    /// from its middle its walls are.
    private var rooms: [(island: Station.Island, ceiling: Float, wall: Float)] {
        [(red, height(-0.75) - red.middle.y, red.track + 9.9 - Station.red.track),
         (orange, height(-12.6) - orange.middle.y, orange.track + 13 - Station.orange.track)]
    }

    /// The walls across both ends of each line's platforms, round its two
    /// tunnels' openings.
    private func addEndWalls(to mesh: inout Map3DMesh) {
        for (island, ceiling, wall) in rooms {
            let crown = min(Builder.boreCrown, ceiling)
            for end: Float in [-1, 1] {
                let along = end * (island.halfLength + Map3DUndergroundStations.endRoom)
                func at(_ u: Float, _ y: Float) -> Map3DPoint { island.point(along: along, across: u, y: island.middle.y + y) }
                let facing = island.way * -end
                Builder.addHeadWall(&mesh, at: at, left: -wall, right: wall, floor: -Builder.boreFloor, ceiling: crown,
                                    openings: [-island.track, island.track], facing: facing)
                guard ceiling - crown > 0.01 else { continue }
                let band = [at(-wall, crown), at(wall, crown), at(wall, ceiling), at(-wall, ceiling)]
                let turned = (band[1] - band[0]).cross(band[3] - band[0]).dot(facing) < 0 ? Array(band.reversed()) : band
                mesh.addFacet(turned, color: Map3DPalette.tunnelWall, paint: Builder.concrete)
            }
        }
    }

    /// Lamps in the ceiling over each half of both islands, as the generic
    /// boxes have.
    private func addLamps(to mesh: inout Map3DMesh) {
        typealias Generic = Map3DUndergroundStations
        for (island, ceiling, _) in rooms {
            let length = 2 * island.halfLength, count = max(1, Int(length / Generic.lampEvery))
            for number in 0..<count {
                let along = length * (Float(number) + 0.5) / Float(count) - island.halfLength
                for side: Float in [-1, 1] {
                    let start = mesh.vertices.count
                    mesh.addBox(base: island.point(along: along, across: side * island.edge / 2, y: island.middle.y + ceiling - 0.12),
                                forward: island.way, length: Generic.lampLength, width: 0.3, height: 0.1,
                                top: Map3DPalette.tunnelLamp, side: Map3DPalette.tunnelLamp)
                    mesh.makeGlowing(from: start)
                }
            }
        }
    }

    // MARK: Through the ground

    /// How much of `group` shows through the ground (0–255), `nil` for what
    /// the see-through view leaves out: two floors over each other let some
    /// two fifths of the ground through, the walls stay faint.
    static func opacity(of group: Station.Group) -> UInt32? {
        switch group.part {
        case .platform: group.material.hasPrefix("line") ? 230 : 95
        case .slab: group.material == "bed" ? nil : 95
        case .outerWall: 46
        case .column: 130
        case .vertical: ["stair", "esc", "liftcar", "liftglass"].contains(group.material) ? 130 : nil
        default: nil
        }
    }

    /// Its underground storeys as the see-through view draws them. Nothing
    /// there is tested for depth, so the deepest storey comes first, in each
    /// the floors before the walls and what stands in them, and the
    /// platforms' edges in their lines' colours last.
    func addXRay(to mesh: inout Map3DMesh) {
        func order(_ group: Station.Group) -> Int {
            let storey = switch group.storey {
            case .orangePlatform: 0
            case .transfer: 10
            default: 20
            }
            if group.material.hasPrefix("line") { return 100 + storey }
            let part = switch group.part {
            case .slab: 0
            case .platform: 1
            case .outerWall: 2
            case .column: 3
            default: 4
            }
            return storey + part
        }
        let shown = Station.groups.enumerated().filter { $0.element.storey.isUnderground && Self.opacity(of: $0.element) != nil }
            .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }
        for (_, group) in shown {
            let colour = Station.colour(of: group.material), opacity = Self.opacity(of: group) ?? 0
            for triangle in triangles(of: group) {
                guard let normal = (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).normalized, normal.y > -0.5 else { continue }
                // From over the ground no underside is seen; the sides a
                // shade darker, as the see-through platforms'.
                mesh.addFacet(triangle, color: Map3DXRay.seen(normal.y > 0.5 ? colour : Map3DColor.shaded(colour, 0.8), opacity))
            }
        }
    }
}
