import Foundation
import GameCore

/// Decision 1384 (KANSAI-OSAKA-SHINOSAKA-STATION-ALIGNMENT): how a station
/// landmark's own platforms lie against the track the game draws through
/// it, measured: on each of its storeys, the angle between its platforms'
/// way and the track's (degrees) and how far across the track's middle is
/// from the platforms' (metres). Geometry only: nothing here moves a
/// model or a line; `KansaiStationTrackAlignmentTests` reads it, and the
/// numbers it prints are what the next changes to how Kansai's lines are
/// laid at Osaka and Shin-Osaka are measured against (decision 1384's
/// list).
///
/// A storey's platforms are found in the model by the line along their
/// edges (``Level/edge``): the upward faces of that colour, level, the
/// height of a platform over the storey's rails. Their way is the axis
/// they are longest along (the principal axis of their area), so a fan of
/// platforms or a curved one gives its mean chord.
///
/// Everything is in the model's own metres, east and north of its middle
/// (``Plan``) and up from its foot, which is how a registered landmark is
/// built (`--turn 0`); the scene's points are brought to that
/// (``segments(of:round:ground:)``): the scene's x is east, its z south.
enum Map3DKansaiStationAlignment {
    /// A point on the ground, metres east and north of a model's middle.
    struct Plan: Sendable, Equatable {
        var east: Float
        var north: Float

        static func - (a: Plan, b: Plan) -> Plan { Plan(east: a.east - b.east, north: a.north - b.north) }

        func dot(_ other: Plan) -> Float { east * other.east + north * other.north }

        /// To the right of this way, seen from above.
        var right: Plan { Plan(east: north, north: -east) }
    }

    /// A model as it was built, or as it would stand had its mesh been
    /// turned half round or mirrored on the way to the game: what
    /// ``misfits(of:levels:at:within:)`` tells apart.
    enum Turn: String, CaseIterable, Sendable {
        case asBuilt, halfTurn, mirroredEastWest, mirroredNorthSouth

        func turned(_ point: Plan) -> Plan {
            switch self {
            case .asBuilt: return point
            case .halfTurn: return Plan(east: -point.east, north: -point.north)
            case .mirroredEastWest: return Plan(east: -point.east, north: point.north)
            case .mirroredNorthSouth: return Plan(east: point.east, north: -point.north)
            }
        }
    }

    /// A storey of a station's model: the rails it was built round there.
    struct Level: Sendable, Equatable {
        let name: String
        /// Its rails over the model's foot (metres).
        let rails: Float
        /// The colour of the line along its platforms' edges.
        let edge: UInt32
        /// How high over its rails its platforms' tops are looked for.
        var tops: ClosedRange<Float> = 0.6...1.6
    }

    /// Osaka Station's (``Map3DOsakaStation``): its six island platforms
    /// on the 7.00 m viaduct, their tactile strips.
    static let osakaLevels = [Level(name: "JR", rails: 7.0, edge: Map3DPalette.thirdRailCover)]

    /// Shin-Osaka Station's (``Map3DShinOsakaStation``): the JR Kyoto
    /// Line's platforms on the ground, the Midosuji Line's island 5.90 m
    /// up and the Shinkansen's 12.35 m up, their yellow lines.
    static let shinOsakaLevels = [
        Level(name: "JR", rails: 0.05, edge: Map3DPalette.hallWalls[4]),
        Level(name: "Midosuji", rails: 5.9, edge: Map3DPalette.hallWalls[4]),
        Level(name: "Shinkansen", rails: 12.35, edge: Map3DPalette.hallWalls[4]),
    ]

    /// A storey's platforms: their middle, the way they run and how far
    /// they reach along and across it.
    struct Axis: Sendable, Equatable {
        /// The middle of their area.
        let centre: Plan
        /// The way they run, a unit length, the one with east in it.
        let way: Plan
        /// From ``centre`` along ``way`` (metres).
        let along: ClosedRange<Float>
        /// From ``centre`` to the right of ``way`` (metres).
        let across: ClosedRange<Float>
        /// Their tops over the model's foot (metres).
        let height: Float
        /// The area of the lines along their edges (square metres).
        let area: Float

        /// Degrees clockwise from north, from 0 up to 180.
        var bearing: Float {
            var degrees = atan2(way.east, way.north) * 180 / .pi
            if degrees < 0 { degrees += 180 }
            if degrees >= 180 { degrees -= 180 }
            return degrees
        }

        var length: Float { along.upperBound - along.lowerBound }
        var width: Float { across.upperBound - across.lowerBound }
    }

    /// How level a platform's top is: the most its corners differ (metres).
    static let flatness: Float = 0.05

    /// `level`'s platforms in `model`, `nil` where it has none; `turn`ed
    /// first, to ask what a turned or mirrored mesh would have given.
    static func axis(of model: LandmarkMesh, level: Level, turn: Turn = .asBuilt) -> Axis? {
        let low = level.rails + level.tops.lowerBound, high = level.rails + level.tops.upperBound
        var faces: [(corners: [Plan], area: Float, height: Float)] = []
        for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
            let a = model.vertices[Int(model.indices[at])], b = model.vertices[Int(model.indices[at + 1])]
            let c = model.vertices[Int(model.indices[at + 2])]
            guard a.color == level.edge, b.color == level.edge, c.color == level.edge else { continue }
            let lowest = min(a.z, b.z, c.z), highest = max(a.z, b.z, c.z)
            guard lowest >= low, highest <= high, highest - lowest <= Self.flatness else { continue }
            // Twice its area seen from above: over 0 for a face that
            // looks up (its corners in turn anticlockwise).
            let twice = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            guard twice > 1e-4 else { continue }
            let corners = [Plan(east: a.x, north: a.y), Plan(east: b.x, north: b.y), Plan(east: c.x, north: c.y)]
            faces.append((corners: corners.map { turn.turned($0) }, area: twice / 2, height: (lowest + highest) / 2))
        }
        var area = 0.0, east = 0.0, north = 0.0, height = 0.0
        for face in faces {
            let weight = Double(face.area)
            area += weight
            height += weight * Double(face.height)
            for corner in face.corners {
                east += weight * Double(corner.east) / 3
                north += weight * Double(corner.north) / 3
            }
        }
        guard area > 0 else { return nil }
        let centre = Plan(east: Float(east / area), north: Float(north / area))
        // The second moments of their area round its middle: a triangle's
        // is a twelfth of its area times its corners' squares and the
        // square of their sum.
        var eastEast = 0.0, northNorth = 0.0, eastNorth = 0.0
        for face in faces {
            var sumEast = 0.0, sumNorth = 0.0, squareEast = 0.0, squareNorth = 0.0, product = 0.0
            for corner in face.corners {
                let x = Double(corner.east - centre.east), y = Double(corner.north - centre.north)
                sumEast += x
                sumNorth += y
                squareEast += x * x
                squareNorth += y * y
                product += x * y
            }
            let weight = Double(face.area) / 12
            eastEast += weight * (squareEast + sumEast * sumEast)
            northNorth += weight * (squareNorth + sumNorth * sumNorth)
            eastNorth += weight * (product + sumEast * sumNorth)
        }
        let angle = 0.5 * atan2(2 * eastNorth, eastEast - northNorth)
        var way = Plan(east: Float(cos(angle)), north: Float(sin(angle)))
        if way.east < 0 { way = Plan(east: -way.east, north: -way.north) }
        let right = way.right
        var alongLow = Float.greatestFiniteMagnitude, alongHigh = -Float.greatestFiniteMagnitude
        var acrossLow = Float.greatestFiniteMagnitude, acrossHigh = -Float.greatestFiniteMagnitude
        for face in faces {
            for corner in face.corners {
                let from = corner - centre
                let along = from.dot(way), across = from.dot(right)
                alongLow = min(alongLow, along)
                alongHigh = max(alongHigh, along)
                acrossLow = min(acrossLow, across)
                acrossHigh = max(acrossHigh, across)
            }
        }
        return Axis(centre: centre, way: way, along: alongLow...alongHigh, across: acrossLow...acrossHigh,
                    height: Float(height / area), area: Float(area))
    }

    /// A stretch of a line on the ground round a model's middle, and its
    /// height over the model's ground (metres).
    struct Segment: Sendable, Equatable {
        let a: Plan
        let b: Plan
        let height: Float
    }

    /// The scene's `lines` (a track's or a platform's middle lines) round
    /// a model standing at `centre` on `ground`.
    static func segments(of lines: [[Map3DPoint]], round centre: Map3DPoint, ground: Float) -> [Segment] {
        var segments: [Segment] = []
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                segments.append(Segment(a: Plan(east: a.x - centre.x, north: centre.z - a.z),
                                        b: Plan(east: b.x - centre.x, north: centre.z - b.z),
                                        height: (a.y + b.y) / 2 - ground))
            }
        }
        return segments
    }

    /// The rails `room` holds (a car's width, no guideway's, as
    /// ``Map3DTrainRoom/railHeight(near:within:below:)`` reads them) round
    /// a model standing at `centre` on `ground`.
    static func segments(of room: Map3DTrainRoom, round centre: Map3DPoint, ground: Float) -> [Segment] {
        var segments: [Segment] = []
        for stretch in room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf && !stretch.guideway {
            segments.append(Segment(a: Plan(east: stretch.a.x - centre.x, north: centre.z - stretch.a.z),
                                    b: Plan(east: stretch.b.x - centre.x, north: centre.z - stretch.b.z),
                                    height: (stretch.a.y + stretch.b.y) / 2 - ground))
        }
        return segments
    }

    /// How lines lie against a storey's platforms.
    struct Reading: Sendable, Equatable {
        /// How far the lines' way is turned from the platforms' (degrees,
        /// over −90 up to 90; clockwise seen from above is over 0).
        let angle: Float
        /// How far the lines' middle is to the right of the platforms'
        /// middle line (metres; to its left under 0).
        let across: Float
        /// How far the lines' middle is along the platforms' way from
        /// their middle (metres).
        let along: Float
        /// The lines' height over the model's ground (metres).
        let height: Float
        /// How much line was read (metres).
        let length: Float
    }

    /// `degrees` as an angle between two undirected ways: over −90 up to 90.
    static func fold(_ degrees: Float) -> Float {
        var folded = degrees.truncatingRemainder(dividingBy: 180)
        if folded > 90 { folded -= 180 }
        if folded <= -90 { folded += 180 }
        return folded
    }

    /// How those of `segments` whose height is in `heights` lie against
    /// `axis`; `nil` where none is. With `beside`, only what of them is
    /// beside the platforms (between their two ends) is read, which is
    /// what a track running on past them asks; without, all of each, which
    /// is what another set of platforms asks (``Reading/along`` then says
    /// how far along the two sets' middles are apart).
    static func reading(of axis: Axis, against segments: [Segment], heights: ClosedRange<Float>, beside: Bool = true) -> Reading? {
        let right = axis.way.right
        var length = 0.0, across = 0.0, along = 0.0, height = 0.0, cosine = 0.0, sine = 0.0
        for segment in segments where heights.contains(segment.height) {
            var a = segment.a, b = segment.b
            if beside {
                let low = axis.along.lowerBound, high = axis.along.upperBound
                let alongA = (a - axis.centre).dot(axis.way), alongB = (b - axis.centre).dot(axis.way)
                guard max(alongA, alongB) > low, min(alongA, alongB) < high else { continue }
                if alongA != alongB {
                    func cut(_ along: Float) -> Plan {
                        let share = (min(max(along, low), high) - alongA) / (alongB - alongA)
                        return Plan(east: segment.a.east + (segment.b.east - segment.a.east) * share,
                                    north: segment.a.north + (segment.b.north - segment.a.north) * share)
                    }
                    a = cut(alongA)
                    b = cut(alongB)
                }
            }
            let run = b - a
            let size = Double(run.dot(run).squareRoot())
            guard size > 1e-4 else { continue }
            let middle = Plan(east: (a.east + b.east) / 2, north: (a.north + b.north) / 2) - axis.centre
            // Twice its angle, so the two ways along one line are one.
            let twice = 2 * Double(atan2(run.north, run.east))
            length += size
            across += size * Double(middle.dot(right))
            along += size * Double(middle.dot(axis.way))
            height += size * Double(segment.height)
            cosine += size * cos(twice)
            sine += size * sin(twice)
        }
        guard length > 0 else { return nil }
        let platforms = Double(atan2(axis.way.north, axis.way.east)), lines = 0.5 * atan2(sine, cosine)
        return Reading(angle: fold(Float((platforms - lines) * 180 / Double.pi)), across: Float(across / length),
                       along: Float(along / length), height: Float(height / length), length: Float(length))
    }

    /// How far the platforms' ends are from where `reading`'s lines would
    /// have them (metres): the lines' middle across from theirs, and half
    /// their length turned by the angle between the two.
    static func gap(_ reading: Reading, of axis: Axis) -> Float {
        abs(reading.across) + abs(sin(reading.angle * .pi / 180)) * axis.length / 2
    }

    /// How many times as tall what is between `keeps` and a model's rails
    /// stands once those rails (`model` over its foot) are put on the drawn
    /// ones (`drawn` over its ground), as
    /// ``Map3DScene/Builder/StationLandmarkPlace/stood(_:)`` stretches it.
    static func scale(model: Float, drawn: Float, keeps: Float) -> Float {
        let keeps = min(keeps, model / 2)
        return (drawn - keeps) / (model - keeps)
    }

    /// Where what is `up` over a model's foot stands over its ground once
    /// it is stood with `rails` and `keeps`
    /// (``Map3DScene/Builder/StationLandmarkPlace/stood(_:)``).
    static func stood(_ up: Float, rails: (model: Float, drawn: Float)?, keeps: Float) -> Float {
        guard let rails, rails.drawn != rails.model else { return up }
        let keeps = min(keeps, rails.model / 2)
        guard up > keeps else { return up }
        if up < rails.model {
            return keeps + (up - keeps) * scale(model: rails.model, drawn: rails.drawn, keeps: keeps)
        }
        return up + rails.drawn - rails.model
    }

    /// A storey of a model where it stands: its platforms, where its
    /// rails stand over the landmark's ground, and how the track drawn at
    /// that height lies against the platforms (`nil` with none drawn).
    struct Measure: Sendable, Equatable {
        let level: Level
        let axis: Axis
        let rails: Float
        let reading: Reading?
    }

    /// Each of `levels` of `model` (`turn`ed) standing at `place`, against
    /// the rails of `place`'s room drawn no more than `within` metres over
    /// or under where the storey's own rails stand; the levels the model
    /// has no platforms of are left out.
    static func measures(of model: LandmarkMesh, levels: [Level], at place: Map3DScene.Builder.StationLandmarkPlace,
                         turn: Turn = .asBuilt, within: Float = 3, beside: Bool = true) -> [Measure] {
        let track = Self.segments(of: place.room, round: place.centre, ground: place.ground)
        var measures: [Measure] = []
        for level in levels {
            guard let axis = Self.axis(of: model, level: level, turn: turn) else { continue }
            let rails = Self.stood(level.rails, rails: place.rails, keeps: place.keeps)
            let reading = Self.reading(of: axis, against: track, heights: (rails - within)...(rails + within), beside: beside)
            measures.append(Measure(level: level, axis: axis, rails: rails, reading: reading))
        }
        return measures
    }

    /// For the model as built and each way it could have been turned or
    /// mirrored: the sum over its storeys with track drawn of how far the
    /// platforms' ends are from that track (``gap(_:of:)``, all the track
    /// in the room read, so each turn is asked of the same rails), and how
    /// many storeys that is. The model as built having the least says its
    /// mesh came neither turned nor mirrored.
    static func misfits(of model: LandmarkMesh, levels: [Level], at place: Map3DScene.Builder.StationLandmarkPlace,
                        within: Float = 3) -> [(turn: Turn, gap: Float, levels: Int)] {
        var misfits: [(turn: Turn, gap: Float, levels: Int)] = []
        for turn in Turn.allCases {
            var gap: Float = 0, read = 0
            for measure in Self.measures(of: model, levels: levels, at: place, turn: turn, within: within, beside: false) {
                guard let reading = measure.reading else { continue }
                gap += Self.gap(reading, of: measure.axis)
                read += 1
            }
            misfits.append((turn: turn, gap: gap, levels: read))
        }
        return misfits
    }
}

extension Map3DScene.Builder.StationLandmarkPlace {
    /// Decision 1384: how many times as tall what is under its rails
    /// stands here (``Map3DKansaiStationAlignment/scale(model:drawn:keeps:)``);
    /// 1 where it stands as it was built.
    var verticalScale: Float {
        guard let rails, rails.drawn != rails.model else { return 1 }
        return Map3DKansaiStationAlignment.scale(model: rails.model, drawn: rails.drawn, keeps: keeps)
    }
}

extension Map3DScene.Builder {
    /// Decision 1384: the middle lines of `station`'s platforms not under
    /// the ground, as the scene draws them, for
    /// ``Map3DKansaiStationAlignment/segments(of:round:ground:)``.
    func stationPlatformLines(of station: StationID, in snapshot: RailwaySnapshot) -> [[Map3DPoint]] {
        var lines: [[Map3DPoint]] = []
        for platform in snapshot.platforms where platform.platform.station == station && platform.structure != .tunnel
            && platform.points.count > 1 {
            lines.append(platform.points.map { point($0) + Self.lifted })
        }
        return lines
    }
}
