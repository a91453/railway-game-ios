import Foundation
import GameCore

// Decision 2363: the real mountains round the native 3D map, 3 to 35 km
// off, past the land that is built (``Map3DStreaming/around``): four rings
// of upright curtains round the eye, each edge standing where the map's
// own heights file has its highest ground against the sky.
//
// This file is the numbers alone: what the heights are read into, where
// the curtains stand and what colour they are. The iOS map draws them
// (decision 2365, ``Map3DHorizonKeeper``); Android does not yet.
// Android's `Map3DHorizonRingsEngine.kt` works out the same numbers line
// by line; change both together (`horizon_rings_ios.txt` compares them).
//
// Everything is in the scene's metres: x east, y up, z south. A way round
// the horizon is in radians clockwise from north, so it runs along
// (sin, -cos).

// MARK: - The map laid over the Earth

/// Decision 2363: ``RealWorldFrame`` in the scene's metres: Web Mercator, a
/// metre of the scene to a metre at the anchor's latitude.
public struct Map3DHorizonProjection: Equatable, Sendable {
    public let anchorLatitude: Double
    public let anchorLongitude: Double
    /// Where in the scene the anchor lies.
    public let anchorX: Double
    public let anchorZ: Double

    public init(anchorLatitude: Double, anchorLongitude: Double, anchorX: Double, anchorZ: Double) {
        self.anchorLatitude = anchorLatitude
        self.anchorLongitude = anchorLongitude
        self.anchorX = anchorX
        self.anchorZ = anchorZ
    }

    /// Of a scene whose origin is the world point (`originX`, `originY`)
    /// (``Map3DScene/originX``).
    public init(frame: RealWorldFrame, originX: Double, originY: Double) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        self.init(anchorLatitude: frame.anchor.latitudeDegrees, anchorLongitude: frame.anchor.longitudeDegrees,
                  anchorX: (frame.middleX - originX) / metre, anchorZ: (frame.middleY - originY) / metre)
    }

    private static let radian = Double.pi / 180
    /// The Earth's radius times the cosine of the anchor's latitude: the
    /// scene's metres to a radian of longitude.
    private var scale: Double { RealWorldFrame.earthRadius * cos(anchorLatitude * Self.radian) }

    private static func mercator(_ latitude: Double) -> Double {
        let sine = sin(latitude * radian)
        return log((1 + sine) / (1 - sine)) / 2
    }

    public func x(longitude: Double) -> Double { anchorX + (longitude - anchorLongitude) * Self.radian * scale }
    public func z(latitude: Double) -> Double { anchorZ - (Self.mercator(latitude) - Self.mercator(anchorLatitude)) * scale }
    public func longitude(x: Double) -> Double { anchorLongitude + (x - anchorX) / scale / Self.radian }
    public func latitude(z: Double) -> Double { asin(tanh(Self.mercator(anchorLatitude) - (z - anchorZ) / scale)) / Self.radian }
}

// MARK: - The heights round the eye

/// Decision 2363: the heights ``radius`` round a place, the highest of each
/// 4 × 4 cells of the file (some 230 m), so no summit is lost between the
/// samples. Read once and good until the eye is
/// ``Map3DHorizonRings/windowSlack`` from its middle.
///
/// The squares are counted from the file's own corner, so two windows give
/// the same height for the same place.
public struct Map3DHorizonWindow: Equatable, Sendable {
    /// 35 km of rings and the 10 km the eye may go before it is read anew.
    public static let radius: Double = 45_000
    /// The file's cells a side of a square.
    public static let side = 4
    /// How far inside the file's edge the ground starts to sink, in metres,
    /// to the sea at the edge itself: the file's end is no cliff.
    public static let edgeFade: Double = 2_000

    public let centreX: Double
    public let centreZ: Double
    public let rows: Int
    public let columns: Int
    /// The highest height in each square, whole metres, row by row from the
    /// north-west.
    public let maxima: [Int16]
    /// The scene z of each row's north edge, and last the south edge of the
    /// last (Mercator's rows are not quite as tall as each other).
    let rowEdges: [Double]
    let west: Double
    let squareWidth: Double
    /// The file's four edges, in the scene's metres.
    let fileWest: Double, fileEast: Double, fileNorth: Double, fileSouth: Double

    /// The heights round (`centreX`, `centreZ`); `nil` where `grid` has
    /// none within ``radius``. ``HeightGrid/blockMaxima(rows:columns:side:)``
    /// reads them, so the rows the near ground is built from stay read.
    public init?(grid: HeightGrid, projection: Map3DHorizonProjection, centreX: Double, centreZ: Double) {
        guard centreX.isFinite, centreZ.isFinite else { return nil }
        let square = grid.cellDegrees * Double(Self.side)
        func squares(_ from: Double, _ to: Double, cells: Int) -> Range<Int>? {
            let first = max((from / square).rounded(.down), 0), last = min((to / square).rounded(.down), Double((cells - 1) / Self.side))
            return first <= last ? Int(first)..<(Int(last) + 1) : nil
        }
        guard let rows = squares(grid.north - projection.latitude(z: centreZ - Self.radius),
                                 grid.north - projection.latitude(z: centreZ + Self.radius), cells: grid.rows),
              let columns = squares(projection.longitude(x: centreX - Self.radius) - grid.west,
                                    projection.longitude(x: centreX + Self.radius) - grid.west, cells: grid.columns)
        else { return nil }
        self.centreX = centreX
        self.centreZ = centreZ
        self.rows = rows.count
        self.columns = columns.count
        maxima = grid.blockMaxima(rows: rows, columns: columns, side: Self.side)
        rowEdges = (rows.lowerBound...rows.upperBound).map { projection.z(latitude: grid.north - Double($0) * square) }
        west = projection.x(longitude: grid.west + Double(columns.lowerBound) * square)
        fileWest = projection.x(longitude: grid.west)
        fileEast = projection.x(longitude: grid.west + Double(grid.columns) * grid.cellDegrees)
        squareWidth = (fileEast - fileWest) / Double(grid.columns) * Double(Self.side)
        fileNorth = projection.z(latitude: grid.north)
        fileSouth = projection.z(latitude: grid.north - Double(grid.rows) * grid.cellDegrees)
    }

    /// The highest ground of the square (`x`, `z`) is in, sinking to 0 over
    /// the last ``edgeFade`` before the file's edge; 0 off the file and off
    /// the window.
    public func height(x: Double, z: Double) -> Double {
        let toEdge = min(min(x - fileWest, fileEast - x), min(z - fileNorth, fileSouth - z))
        guard toEdge > 0 else { return 0 }
        let column = Int(((x - west) / squareWidth).rounded(.down))
        guard column >= 0, column < columns, z >= rowEdges[0], z < rowEdges[rows] else { return 0 }
        // The rows are nearly even: a guess, then a step or two.
        var row = min(Int((z - rowEdges[0]) / (rowEdges[rows] - rowEdges[0]) * Double(rows)), rows - 1)
        while z < rowEdges[row] { row -= 1 }
        while z >= rowEdges[row + 1] { row += 1 }
        return Double(maxima[row * columns + column]) * Map3DHorizonRings.smoothstep(0, Self.edgeFade, toEdge)
    }
}

// MARK: - Where the curtains stand

/// Decision 2363: the four rings of mountains seen from one place:
/// ``segments`` columns to a ring, each a ridge, a shoulder and a foot.
public struct Map3DHorizonRings: Equatable, Sendable {
    // The shape.

    /// The rings, metres from the eye. The nearest is sampled from 3 km,
    /// where the built land ends: Victoria Peak stands no further than that
    /// from Tsim Sha Tsui.
    public static let bands: [ClosedRange<Double>] = [3_000...7_000, 7_000...13_000, 13_000...22_000, 22_000...35_000]
    public static let segments = 128
    /// The ways looked along in each segment.
    public static let raysPerSegment = 4
    /// The ridge, the shoulder and the foot.
    public static let rowsPerColumn = 3
    /// The first column stands again at the end of each ring, so that the
    /// rings close.
    public static let vertexCount = bands.count * (segments + 1) * rowsPerColumn
    public static let triangleCount = bands.count * segments * 4

    /// Each sample along a ray lies this much further than the one before.
    static func step(at distance: Double) -> Double { max(120, distance * 0.012) }

    /// The Earth's radius as light bends round it: 13 % of its curve is
    /// taken back by the air.
    public static let effectiveRadius: Double = 6_371_000 / (1 - 0.13)
    /// How far the Earth has curved away `distance` metres off.
    public static func drop(at distance: Double) -> Double { distance * distance / (2 * effectiveRadius) }

    /// How much of a peak's angle over the horizon the smoothing leaves at
    /// least.
    public static let peakKept: Double = 0.85
    /// Ground lower than this is the sea.
    static let seaLevel: Double = 1
    /// How far under the lowest ground a curtain reaches.
    static let footDepth: Double = 30
    static let shoulderShare: Double = 0.7
    /// The nearest a curtain stands, and how far past the built land.
    public static let nearestPlace: Double = 3_300
    public static let builtMargin: Double = 300
    /// How far apart rings pushed out to the same place stand, so that they
    /// do not flicker through each other.
    static let ringGap: Double = 25
    /// The furthest a curtain is pushed: within ``farPlane``.
    static let furthestPlace: Double = 39_000

    // When to work it out again, and whether to draw it.

    /// The far plane a view needs to hold the rings.
    public static let farPlane: Double = 40_000
    /// How far the eye goes, and how far up or down, before the rings are
    /// worked out again.
    public static let ringSlack: Double = 800
    public static let ringSlackUp: Double = 200
    /// How far the eye goes from a window's middle before it is read again.
    public static let windowSlack: Double = 10_000
    /// The rings are not drawn when the top of the picture looks further
    /// down than this, in degrees.
    public static let lowestTopRay: Double = -2

    public static func shouldRebuildRing(eyeMove: Double, eyeYDelta: Double) -> Bool {
        eyeMove > ringSlack || abs(eyeYDelta) > ringSlackUp
    }

    public static func shouldRebuildWindow(distanceFromWindowCentre: Double) -> Bool { distanceFromWindowCentre > windowSlack }

    /// `topRayElevation`: how far over the horizon the top of the picture
    /// looks, in degrees.
    public static func shouldDraw(topRayElevation: Double) -> Bool { topRayElevation >= lowestTopRay }

    // The land in front.

    /// Land built further out one way than the rest: the strip ahead of a
    /// followed train (``Map3DStreaming/ahead``, ``Map3DStreaming/aheadWidth``).
    public struct BuiltStrip: Equatable, Sendable {
        /// The way it runs from the eye, radians clockwise from north.
        public var azimuth: Double
        /// How far it reaches from the eye, and how wide it is each side.
        public var reach: Double
        public var halfWidth: Double

        public init(azimuth: Double, reach: Double, halfWidth: Double) {
            self.azimuth = azimuth
            self.reach = reach
            self.halfWidth = halfWidth
        }

        /// How far along `azimuth` the strip ends; 0 behind.
        func exit(along way: Double) -> Double {
            let ahead = cos(way - azimuth), aside = abs(sin(way - azimuth))
            guard ahead > 1e-9, reach > 0 else { return 0 }
            return min(reach / ahead, halfWidth / max(aside, 1e-9))
        }
    }

    /// The nearest a curtain may stand to the eye, so that it cuts through
    /// nothing built: `eyeToTarget` metres seen from above to the camera's
    /// target, round which the land is built `edgeReach` far
    /// (``Map3DGrade/edgeReach(of:)``).
    public static func placeMinimum(eyeToTarget: Double, edgeReach: Double) -> Double {
        max(nearestPlace, eyeToTarget + edgeReach + builtMargin)
    }

    // What came out.

    /// One upright of a ring.
    public struct Column: Equatable, Sendable {
        /// The way of the ray its highest point was found on.
        public let azimuth: Double
        /// How far off that point is, and its height over the sea.
        public let distance: Double
        public let ground: Double
        /// Its angle over the horizon as it is, and as drawn, in radians.
        public let rawElevation: Double
        public let elevation: Double
        /// Nothing but sea this way: drawn in the fog's own colour.
        public let isSea: Bool
        /// How far off it is drawn, and the scene heights there.
        public let place: Double
        public let ridge: Double
        public let shoulder: Double
        public let foot: Double
    }

    /// The eye they were worked out from. The vertices' x and z are counted
    /// from it (decision 1233: a float cannot hold a place 300 km from the
    /// map's origin); their y is the scene's.
    public let eyeX: Double
    public let eyeY: Double
    public let eyeZ: Double
    /// Ring by ring from the nearest, ``segments`` to each.
    public let columns: [Column]

    /// Whether any of it is land. All sea is the fog's colour throughout
    /// and need not be drawn.
    public var hasLand: Bool { columns.contains { !$0.isSea } }

    /// Every ray's way: its x and z a metre along, segment by segment.
    private static let rays: [(azimuth: Double, x: Double, z: Double)] = (0..<(segments * raysPerSegment)).map { ray in
        let azimuth = Double(ray) * 2 * Double.pi / Double(segments * raysPerSegment)
        return (azimuth, sin(azimuth), -cos(azimuth))
    }

    /// How far off each ring is sampled, and the Earth's drop there.
    private static let samples: [[(distance: Double, drop: Double)]] = bands.map { band in
        var out: [(Double, Double)] = [], distance = band.lowerBound
        while distance < band.upperBound {
            out.append((distance, drop(at: distance)))
            distance += step(at: distance)
        }
        return out
    }

    /// The rings seen from (`eyeX`, `eyeY`, `eyeZ`) over `window`'s ground,
    /// standing no nearer than `placeMinimum` (``placeMinimum(eyeToTarget:edgeReach:)``)
    /// nor than the end of `strip`. `nil` for an eye that is nowhere.
    public init?(window: Map3DHorizonWindow, eyeX: Double, eyeY: Double, eyeZ: Double, placeMinimum: Double = nearestPlace, strip: BuiltStrip? = nil) {
        guard eyeX.isFinite, eyeY.isFinite, eyeZ.isFinite, placeMinimum.isFinite else { return nil }
        self.eyeX = eyeX
        self.eyeY = eyeY
        self.eyeZ = eyeZ
        var columns: [Column] = []
        columns.reserveCapacity(Self.bands.count * Self.segments)
        for ring in Self.bands.indices {
            // The highest point against the sky of each segment, and its
            // lowest ground.
            var peaks: [(azimuth: Double, distance: Double, ground: Double, low: Double, elevation: Double)] = []
            peaks.reserveCapacity(Self.segments)
            for segment in 0..<Self.segments {
                var best = (slope: -Double.infinity, ray: 0, distance: 0.0, ground: 0.0, drop: 0.0), low = Double.infinity
                for ray in (segment * Self.raysPerSegment)..<((segment + 1) * Self.raysPerSegment) {
                    let way = Self.rays[ray]
                    for sample in Self.samples[ring] {
                        let ground = window.height(x: eyeX + way.x * sample.distance, z: eyeZ + way.z * sample.distance)
                        low = min(low, ground)
                        // The angle grows with its tangent, so the tangents
                        // are compared.
                        let slope = (ground - sample.drop - eyeY) / sample.distance
                        if slope > best.slope { best = (slope, ray, sample.distance, ground, sample.drop) }
                    }
                }
                peaks.append((Self.rays[best.ray].azimuth, best.distance, best.ground, low, atan2(best.ground - best.drop - eyeY, best.distance)))
            }
            for segment in 0..<Self.segments {
                let peak = peaks[segment]
                let isSea = peak.ground < Self.seaLevel
                var place = max(peak.distance, placeMinimum + Double(ring) * Self.ringGap)
                if let strip {
                    let exit = strip.exit(along: peak.azimuth)
                    if exit > 0 { place = max(place, exit + Self.builtMargin + Double(ring) * Self.ringGap) }
                }
                place = min(place, Self.furthestPlace + Double(ring) * Self.ringGap)
                let drop = Self.drop(at: place)
                var elevation = peak.elevation, ridge = -drop
                if !isSea {
                    // 1-2-1 with the segments either side, but a summit
                    // keeps most of its angle. Under the horizon the angle
                    // is negative, and "most of" is a little further down.
                    let before = peaks[(segment + Self.segments - 1) % Self.segments].elevation
                    let after = peaks[(segment + 1) % Self.segments].elevation
                    elevation = max((before + 2 * peak.elevation + after) / 4, peak.elevation - (1 - Self.peakKept) * abs(peak.elevation))
                    ridge = eyeY + tan(elevation) * place
                }
                let foot = min(peak.low - drop, ridge) - Self.footDepth
                columns.append(Column(azimuth: peak.azimuth, distance: peak.distance, ground: peak.ground, rawElevation: peak.elevation,
                                      elevation: elevation, isSea: isSea, place: place, ridge: ridge,
                                      shoulder: foot + (ridge - foot) * Self.shoulderShare, foot: foot))
            }
        }
        self.columns = columns
    }

    /// The triangles, the same for every ring built: three to a triangle,
    /// counter-clockwise seen from the eye. A vertex's number is its ring's
    /// × 387, its column's × 3 and its row (0 the ridge, 2 the foot).
    public static let indices: [UInt16] = {
        var out: [UInt16] = []
        out.reserveCapacity(triangleCount * 3)
        for ring in bands.indices {
            for segment in 0..<segments {
                for row in 0..<(rowsPerColumn - 1) {
                    let topLeft = UInt16((ring * (segments + 1) + segment) * rowsPerColumn + row)
                    let topRight = topLeft + UInt16(rowsPerColumn)
                    out += [topLeft, topLeft + 1, topRight + 1, topLeft, topRight + 1, topRight]
                }
            }
        }
        return out
    }()
}

// MARK: - What colour they are

/// Decision 2363: the air between the eye and the mountains.
public struct Map3DHorizonAir: Equatable, Sendable {
    /// The colour at the horizon (``Map3DLighting/fogColour``), 0–1.
    public var fogColour: SIMD3<Double>
    /// How far the weather lets one see, as a share of a clear day
    /// (``Map3DLighting/fogScale``'s far).
    public var fogFar: Double
    /// The mountains' own colour now (``Map3DHorizonRings/ridgeColour(_:night:)``).
    public var ridgeColour: SIMD3<Double>
    /// `nil` where the sun does not show.
    public var sun: Sun?

    /// Toward the sun, one long (``Map3DLighting/skySun``), and its colour.
    public struct Sun: Equatable, Sendable {
        public var direction: SIMD3<Double>
        public var colour: SIMD3<Double>

        public init(direction: SIMD3<Double>, colour: SIMD3<Double>) {
            self.direction = direction
            self.colour = colour
        }
    }

    public init(fogColour: SIMD3<Double>, fogFar: Double, ridgeColour: SIMD3<Double>, sun: Sun? = nil) {
        self.fogColour = fogColour
        self.fogFar = fogFar
        self.ridgeColour = ridgeColour
        self.sun = sun
    }
}

/// Decision 2363: a landmark seen against the sky this frame, whose colour
/// the mountain behind it must stand off from.
public struct Map3DHorizonBeacon: Equatable, Sendable {
    /// Radians clockwise from north, and metres from the eye.
    public var azimuth: Double
    public var distance: Double
    /// Its brightness on the screen, 0–1 (``Map3DHorizonRings/luma(_:)``).
    public var luma: Double

    public init(azimuth: Double, distance: Double, luma: Double) {
        self.azimuth = azimuth
        self.distance = distance
        self.luma = luma
    }
}

extension Map3DHorizonRings {
    /// The alpha every vertex carries, by which the shaders know a mountain
    /// (253/255; the landmarks on the skyline are 254, the rest 255): its
    /// colour has its air in it, so no light, fog or haze is put on it.
    public static let marker: UInt32 = 253

    /// Whose mountains they are.
    public enum Region: String, CaseIterable, Sendable {
        case taiwan, hongKong, kansai, kyushu, lapland

        /// The one a map at (`latitude`, `longitude`) is in.
        public init(latitude: Double, longitude: Double) {
            if latitude >= 59.5 {
                self = .lapland
            } else if (22.1...22.6).contains(latitude), (113.8...114.5).contains(longitude) {
                self = .hongKong
            } else if latitude >= 24, longitude >= 122.5 {
                self = longitude < 133.5 ? .kyushu : .kansai
            } else {
                self = .taiwan
            }
        }

        /// The woods on them by day, 0–1: Taiwan's broadleaf green, Hong
        /// Kong's paler scrub over granite, Kansai's dark cedar, Kyushu's
        /// between them, Lapland's fells under snow.
        var ridge: SIMD3<Double> {
            switch self {
            case .taiwan: SIMD3(0.36, 0.45, 0.42)
            case .hongKong: SIMD3(0.40, 0.47, 0.44)
            case .kansai: SIMD3(0.33, 0.41, 0.41)
            case .kyushu: SIMD3(0.35, 0.43, 0.41)
            case .lapland: SIMD3(0.47, 0.54, 0.63)
            }
        }
    }

    /// What is left of a mountain's own colour on a moonlit night, a
    /// channel: dark, the blue least.
    static let nightShare = SIMD3<Double>(0.24, 0.28, 0.36)

    /// The mountains' own colour, `night` from 0 by day to 1
    /// (``Map3DLighting/night``).
    public static func ridgeColour(_ region: Region, night: Double) -> SIMD3<Double> {
        let day = region.ridge
        return mix(day, day * nightShare, min(max(night, 0), 1))
    }

    /// How much of its own colour a mountain `distance` metres off keeps
    /// with the weather's ``Map3DHorizonAir/fogFar``.
    public static func clear(at distance: Double, fogFar: Double) -> Double {
        0.62 * exp(-max(distance - 3_500, 0) / (16_000 * max(fogFar * fogFar, 0.01)))
    }

    /// The ridge's, the shoulder's and the foot's share of that: 9 % and
    /// 18 % of it given to the mist lying on the ground.
    static let rowClear: [Double] = [1, 0.91, 0.82]

    /// The most of the sun's colour the air takes toward a low sun.
    static let scatterMost: Double = 0.35

    /// The share of the sun's colour in the air along `azimuth`, `clear`
    /// of the mountain showing through it: most toward a sun just over the
    /// horizon, none for one 30° high or well under it.
    static func scatter(azimuth: Double, clear: Double, sun: SIMD3<Double>) -> Double {
        let level = (sun.x * sun.x + sun.z * sun.z).squareRoot()
        guard level > 1e-6 else { return 0 }
        let low = smoothstep(-0.12, 0.02, sun.y) * (1 - smoothstep(0.1, 0.5, sun.y))
        let toward = max((sin(azimuth) * sun.x - cos(azimuth) * sun.z) / level, 0)
        let lobe = toward * toward * toward * toward
        return scatterMost * low * lobe * (1 - clear)
    }

    /// How far a mountain's brightness stands off from the landmark in
    /// front, and the most it is moved for it: from one side of the
    /// landmark's to the other.
    public static let beaconContrast: Double = 0.06
    public static let beaconMostPush: Double = 0.12
    /// The most landmarks looked at, the nearest first.
    public static let beaconLimit = 18

    public static func luma(_ c: SIMD3<Double>) -> Double { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }

    static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * t }

    static func smoothstep(_ low: Double, _ high: Double, _ x: Double) -> Double {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The vertices under `air`, ``vertexCount`` of them, each with ``marker``
    /// for its alpha: to be made again when the hour, the weather or
    /// the landmarks in sight change, without the ground being read again.
    /// Their x and z are counted from ``eyeX`` and ``eyeZ``.
    public func vertices(air: Map3DHorizonAir, beacons: [Map3DHorizonBeacon] = []) -> [Map3DCompactVertex] {
        let colours = colours(air: air)
        let pushes = pushes(colours: colours, beacons: beacons)
        var out: [Map3DCompactVertex] = []
        out.reserveCapacity(Self.vertexCount)
        for ring in Self.bands.indices {
            for segment in 0...Self.segments {
                let index = ring * Self.segments + segment % Self.segments
                let column = columns[index]
                let x = Float(sin(column.azimuth) * column.place), z = Float(-cos(column.azimuth) * column.place)
                for (row, y) in [column.ridge, column.shoulder, column.foot].enumerated() {
                    out.append(Map3DCompactVertex(Map3DPackedVertex(Map3DVertex(
                        Map3DPoint(x, Float(y), z), normal: .up, color: Self.packed(colours[index][row], push: pushes[index]), layer: Map3DVertex.plain
                    ))))
                }
            }
        }
        return out
    }

    /// Each column's three colours before the landmarks: the mountain's own
    /// through the air, and the low sun's in the air.
    func colours(air: Map3DHorizonAir) -> [[SIMD3<Double>]] {
        columns.map { column in
            guard !column.isSea else { return [SIMD3<Double>](repeating: air.fogColour, count: Self.rowsPerColumn) }
            let clear = Self.clear(at: column.distance, fogFar: air.fogFar)
            return Self.rowClear.map { share in
                let colour = Self.mix(air.fogColour, air.ridgeColour, clear * share)
                guard let sun = air.sun else { return colour }
                return Self.mix(colour, sun.colour, Self.scatter(azimuth: column.azimuth, clear: clear * share, sun: sun.direction))
            }
        }
    }

    /// Brightnesses a column keeps out of, and which way it leaves them.
    struct Push: Equatable, Sendable {
        let low: Double
        let high: Double
        let isUp: Bool
    }

    /// What each column keeps out of: the brightnesses within
    /// ``beaconContrast`` of the landmarks before it, those of a landmark's
    /// own segment and the one either side (so the whole width drawn
    /// between them does). Bands that meet are left as one.
    ///
    /// The way out is one for all of a band: that of the ridge behind the
    /// landmark, so no colour in between is drawn across it.
    func pushes(colours: [[SIMD3<Double>]], beacons: [Map3DHorizonBeacon]) -> [[Push]] {
        var out = [[Push]](repeating: [], count: columns.count)
        let near = beacons.filter { $0.azimuth.isFinite && $0.distance.isFinite && $0.luma.isFinite }
            .sorted { ($0.distance, $0.azimuth, $0.luma) < ($1.distance, $1.azimuth, $1.luma) }.prefix(Self.beaconLimit)
            .sorted { ($0.luma, $0.azimuth, $0.distance) < ($1.luma, $1.azimuth, $1.distance) }
        guard !near.isEmpty else { return out }
        let ahead = near.map { beacon -> Int in
            let turns = beacon.azimuth / (2 * Double.pi)
            return min(Int((turns - turns.rounded(.down)) * Double(Self.segments)), Self.segments - 1)
        }
        for ring in Self.bands.indices {
            for segment in 0..<Self.segments {
                let index = ring * Self.segments + segment
                guard !columns[index].isSea else { continue }
                var low = 0.0, high = 0.0, lumas = 0.0, count = 0
                func close() {
                    guard count > 0 else { return }
                    let middle = (low + high) / 2
                    let isUp = low < 0 || (high <= 1 && lumas / Double(count) >= middle)
                    out[index].append(Push(low: low, high: high, isUp: isUp))
                }
                for (beacon, segmentAhead) in zip(near, ahead) {
                    let apart = (segment - segmentAhead + Self.segments) % Self.segments
                    guard apart <= 1 || apart == Self.segments - 1, columns[index].distance > beacon.distance else { continue }
                    let from = beacon.luma - Self.beaconContrast, to = beacon.luma + Self.beaconContrast
                    if count > 0, from > high {
                        close()
                        count = 0
                    }
                    if count == 0 { (low, lumas) = (from, 0) }
                    high = to
                    lumas += Self.luma(colours[ring * Self.segments + segmentAhead][0])
                    count += 1
                }
                close()
            }
        }
        return out
    }

    /// `colour` moved out of the band of `push` it lies in, by at most
    /// ``beaconMostPush``, and packed as the vertices carry it (red lowest)
    /// with ``marker``. Brighter goes toward white and darker toward black,
    /// so the hue stays; the last step is rounded the way it goes, so the
    /// contrast is not lost to it.
    static func packed(_ colour: SIMD3<Double>, push: [Push]) -> UInt32 {
        let now = luma(colour)
        var moved = colour, rounding = 0.5
        if let push = push.first(where: { $0.low < now && now < $0.high }) {
            // The way the band leaves by, or the other where that is too far.
            var target = push.isUp ? push.high : push.low
            let other = push.isUp ? push.low : push.high
            if abs(target - now) > beaconMostPush, abs(other - now) <= beaconMostPush, other >= 0, other <= 1 { target = other }
            target = min(max(target, now - beaconMostPush, 0), now + beaconMostPush, 1)
            if target > now {
                moved = mix(colour, SIMD3(repeating: 1), (target - now) / (1 - now))
                rounding = 1 - 1e-6
            } else {
                moved = colour * (target / now)
                rounding = 1e-6
            }
        }
        func channel(_ value: Double) -> UInt32 { UInt32(min(max((value * 255 + rounding).rounded(.down), 0), 255)) }
        return channel(moved.x) | channel(moved.y) << 8 | channel(moved.z) << 16 | marker << 24
    }
}
