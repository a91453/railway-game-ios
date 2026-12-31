import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2408: what must hold of the 3D map on each of the five maps,
/// asked of the maps' own files: the landmarks on the skyline stand on the
/// ground, the mountains close round the horizon, and no train's lit sign
/// covers a window or hangs on a streamlined nose. Each check is also given
/// something broken, which it must find.
final class FiveMaps3DInvariantsTests: XCTestCase {
    private typealias Beacons = Map3DSkylineBeacons
    private typealias Rings = Map3DHorizonRings
    private typealias Anchors = Map3DTrainBoardAnchors

    /// The five maps, by their landmarks' folder.
    private struct GameMap {
        let folder: String
        /// The heights file, under `Resources`.
        let heights: String
        /// Higher than any ground of the map, metres.
        let summit: Double
        /// Android's packs with its trains (``AndroidScene3DRegionalPacks/trainKeys(of:)``).
        let packs: [AndroidScene3DRegionPack]
        /// Where one looks round from, besides its landmarks.
        let places: [(name: String, latitude: Double, longitude: Double)]
    }

    private static let maps = [
        GameMap(folder: "taiwan", heights: "RealWorld/taiwan_heights.dat", summit: 3_960, packs: [.taipeiNorth, .taiwanSouth],
                places: [("臺中車站", 24.1369, 120.6869), ("花蓮車站", 23.9930, 121.6011), ("嘉義車站", 23.4791, 120.4411)]),
        GameMap(folder: "hongkong", heights: "MapPacks/hongkong/heights.dat", summit: 960, packs: [.hongKong],
                places: [("尖沙咀", 22.2932, 114.1685), ("大埔墟", 22.4445, 114.1705)]),
        GameMap(folder: "fukuoka", heights: "MapPacks/fukuoka/heights.dat", summit: 1_800, packs: [.kyushu],
                places: [("博多車站", 33.5898, 130.4207), ("熊本車站", 32.7898, 130.6885), ("鹿兒島中央", 31.5838, 130.5413)]),
        GameMap(folder: "kansai", heights: "MapPacks/kansai/heights.dat", summit: 1_920, packs: [.kansai],
                places: [("大阪車站", 34.7025, 135.4959), ("京都車站", 34.9856, 135.7571), ("三宮", 34.6946, 135.1950)]),
        GameMap(folder: "rovaniemi", heights: "MapPacks/rovaniemi/heights.dat", summit: 600, packs: [.rovaniemi],
                places: [("羅瓦涅米車站", 66.4978, 25.7063), ("聖誕老人村", 66.5436, 25.8473)]),
    ]

    private static func grid(_ map: GameMap) throws -> HeightGrid {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources")
        return try HeightGrid(data: Data(contentsOf: resources.appendingPathComponent(map.heights), options: .mappedIfSafe))
    }

    // MARK: - The skyline

    /// How far a landmark's foot may be over the ground under it, and how
    /// much of its height may be in the ground at its middle.
    private static let mostGap: Float = 0.5
    private static let mostBuried: Float = 0.1

    /// What is wrong with a landmark `height` metres tall standing as `mesh`
    /// on `ground`.
    ///
    /// `podium`: the top of the building it stands on, where it is not on
    /// the ground.
    private static func standingProblems(_ mesh: Map3DMesh, height: Float, podium: Float? = nil, ground: (Float, Float) -> Float) -> [String] {
        guard let first = mesh.vertices.first, mesh.triangleCount > 0 else { return ["nothing to draw"] }
        guard mesh.vertices.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return ["a corner that is nowhere"] }
        guard mesh.indices.allSatisfy({ Int($0) < mesh.vertices.count }) else { return ["a corner that is none"] }
        var low = SIMD3(first.x, first.y, first.z), high = low
        for v in mesh.vertices {
            low = pointwiseMin(low, SIMD3(v.x, v.y, v.z))
            high = pointwiseMax(high, SIMD3(v.x, v.y, v.z))
        }
        var problems: [String] = []
        let gap = mesh.vertices.filter { $0.y < low.y + 0.25 }.map { $0.y - (podium ?? ground($0.x, $0.z)) }.max() ?? 0
        if gap > mostGap { problems.append("floats \(gap) m over the ground") }
        let shown = high.y - ground((low.x + high.x) / 2, (low.z + high.z) / 2)
        if shown < height * (1 - mostBuried) { problems.append("only \(shown) m of \(height) over the ground") }
        if shown > height * (1 + mostBuried) + 6 { problems.append("reaches \(shown) m, not \(height)") }
        return problems
    }

    /// How far a landmark that stands on a building of the map's is over
    /// that building's roof, metres, as found on 2026-12-29 (decision 2408):
    /// the International Commerce Centre's foot is the surveyed 28.98 m,
    /// its podium is drawn as six storeys, 27.8 m. One not listed here
    /// stands on the ground.
    private static let overPodium: [String: Float] = ["international-commerce-centre": 1.18]

    /// The roof of the map's building that stands under all of the foot of
    /// `mesh` and is drawn though the landmarks stand; `nil` where none is.
    private static func podiumRoof(under mesh: Map3DMesh, in scene: Map3DScene.Builder, frame: RealWorldFrame) throws -> Float? {
        var builder = scene
        builder.target = .near
        _ = builder.addHongKongLandmarks(frame: frame)
        let low = mesh.vertices.map(\.y).min() ?? 0, feet = mesh.vertices.filter { $0.y < low + 0.25 }
        func heights(_ builder: Map3DScene.Builder) -> Set<Float> { Set((builder.meshes.values.flatMap(\.vertices) + builder.nearMeshes.values.flatMap(\.vertices)).map(\.y)) }
        let before = heights(builder)
        for building in Map3DFootprints(tiles: try HongKongBuildingsTests.tiles(), frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }.map { (x: Double($0.x), y: Double($0.z)) }
            guard feet.allSatisfy({ Map3DOceanParkRides.contains(ring, x: Double($0.x), y: Double($0.z)) }) else { continue }
            var with = builder
            with.addFootprints(Map3DFootprints(buildings: [building]), clearOf: [], takenBy: [])
            if let roof = heights(with).subtracting(before).max() { return roof }
        }
        return nil
    }

    func testTheSkylinesLandmarksStandOnEachMapsGround() throws {
        var counts: [String: Int] = [:]
        for map in Self.maps {
            for beacon in Beacons.catalog where beacon.map == map.folder {
                counts[map.folder, default: 0] += 1
                var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: map.folder, latitude: beacon.latitude, longitude: beacon.longitude,
                                                                                  half: 400)
                let place = frame.worldPosition(latitude: beacon.latitude, longitude: beacon.longitude)
                let ground: (Float, Float) -> Float = { builder.drawnGround(x: $0, z: $1) }
                let own = try XCTUnwrap(Beacons.stood(beacon, middle: builder.point(x: place.x, y: place.y, height: 0), key: .init(column: 0, row: 0),
                                                      ground: ground), beacon.id)
                var podium: Float?
                if let over = Self.overPodium[beacon.id] {
                    let roof = try XCTUnwrap(try Self.podiumRoof(under: own.mesh, in: builder, frame: frame), "\(beacon.id): no podium under it")
                    XCTAssertEqual((own.mesh.vertices.map(\.y).min() ?? 0) - roof, over, accuracy: 0.05, beacon.id)
                    podium = roof + over
                }
                func problems(_ mesh: Map3DMesh) -> [String] { Self.standingProblems(mesh, height: beacon.height, podium: podium, ground: ground) }
                XCTAssertEqual(problems(own.mesh), [], beacon.id)
                XCTAssertTrue(own.colour.x.isFinite && own.colour.y.isFinite && own.colour.z.isFinite, beacon.id)

                // Seen from all it is drawn from, near to its last metre.
                for away in stride(from: Float(0), through: Beacons.looksTo, by: 250) {
                    for eye: Float in [2, 60, 600] {
                        let rise = own.maximum.y - eye, distance = max((away * away + rise * rise).squareRoot(), 1)
                        let fog = Beacons.fog(land: 0.5, distance: distance, rayY: rise / distance)
                        XCTAssertTrue((0...1).contains(fog), "\(beacon.id) \(away) m off: \(fog)")
                    }
                }

                // Lifted, sunk or with a corner that is nowhere, it is found.
                func moved(by metres: Float) -> Map3DMesh {
                    Map3DMesh(vertices: own.mesh.vertices.map { var v = $0; v.y += metres; return v }, indices: own.mesh.indices)
                }
                XCTAssertFalse(problems(moved(by: 40)).isEmpty, "\(beacon.id) lifted")
                XCTAssertFalse(problems(moved(by: -beacon.height * 0.3)).isEmpty, "\(beacon.id) sunk")
                var vertices = own.mesh.vertices
                vertices[vertices.count / 2].y = .nan
                XCTAssertFalse(problems(Map3DMesh(vertices: vertices, indices: own.mesh.indices)).isEmpty)
            }
        }
        // Rovaniemi has nothing of 120 m (`Map3DSkylineBeaconsTests`).
        XCTAssertEqual(Set(counts.keys), ["taiwan", "hongkong", "fukuoka", "kansai"])
        XCTAssertEqual(counts.values.reduce(0, +), Beacons.catalog.filter { $0.map != "tokyo" }.count)
    }

    // MARK: - The horizon

    /// What is wrong with rings of `columns` drawn as `vertices`, on a map
    /// no ground of which is as high as `summit`.
    private static func ringProblems(_ columns: [Rings.Column], _ vertices: [Map3DCompactVertex], summit: Double) -> [String] {
        let segments = Rings.segments, across = (segments + 1) * Rings.rowsPerColumn
        guard columns.count == Rings.bands.count * segments, vertices.count == Rings.vertexCount else { return ["columns missing"] }
        var problems: [String] = []
        for ring in Rings.bands.indices {
            for segment in 0..<segments {
                let here = "ring \(ring) segment \(segment)"
                let column = columns[ring * segments + segment]
                let numbers = [column.azimuth, column.distance, column.ground, column.rawElevation, column.elevation, column.place, column.ridge,
                               column.shoulder, column.foot]
                guard numbers.allSatisfy(\.isFinite) else { problems.append("\(here): a number that is none"); continue }
                // One upright in each segment, so none of the 360° is without.
                let turn = 2 * Double.pi / Double(segments)
                if column.azimuth < Double(segment) * turn - 1e-9 || column.azimuth >= Double(segment + 1) * turn { problems.append("\(here): a gap") }
                if !(column.foot < column.shoulder && column.shoulder < column.ridge) { problems.append("\(here): upside down") }
                if column.ground > summit || column.ground < -10 { problems.append("\(here): ground at \(column.ground) m") }
            }
            // Its two ends are one upright, so with the triangles between
            // each upright and the next (``Map3DHorizonRings/indices``,
            // `testTheRingsAreOneBandRound`) it is one band all round.
            for row in 0..<Rings.rowsPerColumn where vertices[ring * across + row] != vertices[ring * across + segments * Rings.rowsPerColumn + row] {
                problems.append("ring \(ring): open at its end")
            }
        }
        if !vertices.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && hypotf($0.x, $0.z) < Float(Rings.farPlane) }) {
            problems.append("a corner that is nowhere")
        }
        return problems
    }

    /// How much sky shows between a ring's foot and the ridges in front of
    /// it, seen from `eyeY`: the most of any way looked, in degrees; 0 where
    /// each foot is hidden.
    private static func skyUnder(_ columns: [Rings.Column], eyeY: Double) -> Double {
        let segments = Rings.segments
        /// The angles of the ridge and the foot of `ring` looking along `way`.
        func seen(_ ring: Int, _ way: Double) -> (ridge: Double, foot: Double)? {
            let own = columns[(ring * segments)..<((ring + 1) * segments)]
            let after = own.firstIndex { $0.azimuth > way } ?? own.startIndex
            let a = own[after == own.startIndex ? own.endIndex - 1 : after - 1], b = own[after]
            // Where the way crosses the straight curtain between the two.
            let from = SIMD2(sin(a.azimuth), -cos(a.azimuth)) * a.place, along = SIMD2(sin(b.azimuth), -cos(b.azimuth)) * b.place - from
            let look = SIMD2(sin(way), -cos(way)), turn = look.y * along.x - look.x * along.y
            guard abs(turn) > 1e-9 else { return nil }
            let share = (look.x * from.y - look.y * from.x) / turn, at = from + along * share
            let away = (at.x * at.x + at.y * at.y).squareRoot()
            return (atan2(a.ridge + (b.ridge - a.ridge) * share - eyeY, away), atan2(a.foot + (b.foot - a.foot) * share - eyeY, away))
        }
        var most = 0.0
        for look in 0..<(segments * 4) {
            let way = (Double(look) + 0.37) * 2 * .pi / Double(segments * 4)
            var top = seen(0, way)?.ridge ?? -.pi / 2
            for ring in 1..<Rings.bands.count {
                guard let here = seen(ring, way) else { continue }
                most = max(most, (here.foot - top) * 180 / .pi)
                top = max(top, here.ridge)
            }
        }
        return most
    }
    /// Half the moon's width: from a street or a train no more sky than this
    /// shows under a mountain.
    private static let mostSky = 0.25

    /// The triangles of a ring join each upright to the next, the last to
    /// the first: every edge up an upright has a triangle each side.
    func testTheRingsAreOneBandRound() {
        let across = Rings.segments + 1, rows = Rings.rowsPerColumn
        func open(_ indices: [UInt16]) -> Int {
            var sides: [SIMD2<Int>: Int] = [:]
            func upright(_ vertex: UInt16) -> (ring: Int, column: Int, row: Int) {
                (Int(vertex) / (across * rows), Int(vertex) / rows % across % Rings.segments, Int(vertex) % rows)
            }
            for first in stride(from: 0, to: indices.count, by: 3) {
                for (a, b) in [(0, 1), (1, 2), (2, 0)] {
                    let from = upright(indices[first + a]), to = upright(indices[first + b])
                    guard from.ring == to.ring else { return .max }
                    guard from.column == to.column else { continue }
                    sides[SIMD2(from.ring * Rings.segments + from.column, min(from.row, to.row)), default: 0] += 1
                }
            }
            return Rings.bands.count * Rings.segments * (rows - 1) - sides.values.filter { $0 == 2 }.count
        }
        XCTAssertEqual(open(Rings.indices), 0)
        XCTAssertEqual(open(Array(Rings.indices.dropFirst(6))), 2, "a square left out is found")
    }

    func testTheMountainsCloseRoundEachMap() throws {
        for map in Self.maps {
            let grid = try Self.grid(map)
            let eyes = map.places + Beacons.catalog.filter { $0.map == map.folder }.prefix(2)
                .map { (name: $0.id, latitude: $0.latitude, longitude: $0.longitude) }
            var highest = 0.0, sky = (street: 0.0, high: 0.0)
            for (name, latitude, longitude) in eyes {
                let projection = Map3DHorizonProjection(anchorLatitude: latitude, anchorLongitude: longitude, anchorX: 0, anchorZ: 0)
                let window = try XCTUnwrap(Map3DHorizonWindow(grid: grid, projection: projection, centreX: 0, centreZ: 0), name)
                // The same ground read round a place 9 km off, as the eye
                // leaves it behind (``Map3DHorizonRings/windowSlack``).
                let other = try XCTUnwrap(Map3DHorizonWindow(grid: grid, projection: projection, centreX: 6_300, centreZ: -6_300), name)
                for up in [2.0, 600] {
                    let eyeY = grid.height(latitude: latitude, longitude: longitude) + up
                    let rings = try XCTUnwrap(Rings(window: window, eyeX: 0, eyeY: eyeY, eyeZ: 0), name)
                    let air = Map3DHorizonAir(fogColour: SIMD3(0.87, 0.9, 0.91), fogFar: 1,
                                              ridgeColour: Rings.ridgeColour(Rings.Region(latitude: latitude, longitude: longitude), night: 0))
                    let vertices = rings.vertices(air: air)
                    XCTAssertEqual(Self.ringProblems(rings.columns, vertices, summit: map.summit), [], "\(name) \(up)")
                    XCTAssertTrue(rings.hasLand, name)
                    highest = max(highest, rings.columns.map(\.ground).max() ?? 0)

                    // From high up the bare land between two rings shows,
                    // in the fog's colour; from the street none may.
                    let under = Self.skyUnder(rings.columns, eyeY: eyeY)
                    if up == 2 {
                        XCTAssertLessThan(under, Self.mostSky, "\(name): sky under a mountain")
                        sky.street = max(sky.street, under)
                    } else {
                        sky.high = max(sky.high, under)
                    }

                    // Nothing jumps as the window is read anew.
                    let again = try XCTUnwrap(Rings(window: other, eyeX: 0, eyeY: eyeY, eyeZ: 0), name)
                    for (a, b) in zip(rings.columns, again.columns) {
                        XCTAssertEqual(a.ridge, b.ridge, accuracy: 0.01, "\(name) \(up): \(a.azimuth)")
                        XCTAssertEqual(a.foot, b.foot, accuracy: 0.01, "\(name) \(up): \(a.azimuth)")
                    }
                }
            }
            print("Decision 2408: \(map.folder), \(eyes.count) places, the highest ground on the horizon \(highest) m, sky under it \(sky.street)° from the street, \(sky.high)° from 600 m")
        }
    }

    /// Rings with a gap, a tear, an open end, a height no mountain has or a
    /// number that is none are found.
    func testABrokenRingIsFound() throws {
        let map = Self.maps[1], place = map.places[0]
        let projection = Map3DHorizonProjection(anchorLatitude: place.latitude, anchorLongitude: place.longitude, anchorX: 0, anchorZ: 0)
        let window = try XCTUnwrap(Map3DHorizonWindow(grid: try Self.grid(map), projection: projection, centreX: 0, centreZ: 0))
        let rings = try XCTUnwrap(Rings(window: window, eyeX: 0, eyeY: 40, eyeZ: 0))
        let vertices = rings.vertices(air: Map3DHorizonAir(fogColour: SIMD3(0.87, 0.9, 0.91), fogFar: 1, ridgeColour: Rings.ridgeColour(.hongKong, night: 0)))
        XCTAssertEqual(Self.ringProblems(rings.columns, vertices, summit: map.summit), [])
        func columns(azimuth: Double = 0, ground: Double? = nil, up: Double = 0) -> [Rings.Column] {
            var columns = rings.columns
            let c = columns[200]
            columns[200] = Rings.Column(azimuth: c.azimuth + azimuth, distance: c.distance, ground: ground ?? c.ground, rawElevation: c.rawElevation,
                                        elevation: c.elevation, isSea: c.isSea, place: c.place, ridge: c.ridge + up, shoulder: c.shoulder + up, foot: c.foot + up)
            return columns
        }
        func broken(azimuth: Double = 0, ground: Double? = nil) -> [String] {
            Self.ringProblems(columns(azimuth: azimuth, ground: ground), vertices, summit: map.summit)
        }
        XCTAssertTrue(broken(azimuth: 0.2).contains { $0.contains("gap") })
        XCTAssertTrue(broken(ground: 32_767).contains { $0.contains("ground") })
        XCTAssertTrue(broken(ground: .nan).contains { $0.contains("none") })
        XCTAssertLessThan(Self.skyUnder(rings.columns, eyeY: 40), Self.mostSky)
        XCTAssertGreaterThan(Self.skyUnder(columns(up: 6_000), eyeY: 40), 5, "a mountain in the air is found")
        XCTAssertEqual(Self.ringProblems(Array(rings.columns.dropLast()), vertices, summit: map.summit), ["columns missing"])
        var open = vertices
        open[Rings.segments * Rings.rowsPerColumn].y += 1
        XCTAssertTrue(Self.ringProblems(rings.columns, open, summit: map.summit).contains { $0.contains("open") })
    }

    // MARK: - The trains' signs

    /// How much of a window's triangle a sign covers, looked at straight on,
    /// in square metres.
    private static func covered(_ window: [Map3DPoint], by sign: Map3DTrainBoardAnchor) -> Double {
        var part = window.map { corner -> SIMD2<Double> in
            let from = corner - sign.centre
            return SIMD2(Double(from.dot(sign.right)), Double(from.dot(sign.up)))
        }
        let half = SIMD2(Double(sign.width) / 2, Double(sign.height) / 2)
        // Cut down to the sign, a side at a time (Sutherland and Hodgman).
        for axis in 0..<2 {
            for side in [1.0, -1] {
                var kept: [SIMD2<Double>] = []
                for (index, a) in part.enumerated() {
                    let b = part[(index + 1) % part.count], here = half[axis] - side * a[axis], there = half[axis] - side * b[axis]
                    if here >= 0 { kept.append(a) }
                    if (here >= 0) != (there >= 0) { kept.append(a + (b - a) * (here / (here - there))) }
                }
                part = kept
            }
        }
        var twice = 0.0
        for index in part.indices {
            let a = part[index], b = part[(index + 1) % part.count]
            twice += a.x * b.y - b.x * a.y
        }
        return abs(twice) / 2
    }

    /// How far behind its foremost point a head car first stands four fifths
    /// as high as its roof, near its middle line: a flat cab's is under a
    /// metre. The roof is the middle one of the highest points of each
    /// metre of the car, so what stands on it does not count.
    private static func noseLength(of model: Map3DModelPack.Model) -> Float {
        var highest: [Int: Float] = [:]
        for v in model.vertices where abs(v.y) < 0.6 { highest[Int(v.x.rounded(.down)), default: 0] = max(highest[Int(v.x.rounded(.down))] ?? 0, v.z) }
        guard let front = model.vertices.map(\.x).max(), !highest.isEmpty else { return 0 }
        let roof = highest.values.sorted()[highest.count / 2]
        return front - (model.vertices.filter { abs($0.y) < 0.6 && $0.z >= roof * 0.8 }.map(\.x).max() ?? front)
    }

    /// Every train of each map's lines, near and far, as both apps draw
    /// them (`Map3DTrainBoardAnchorsTests` asks more of the near ones).
    func testNoSignCoversAWindowOnAnyMapsTrains() throws {
        for map in Self.maps {
            let keys = Set(map.packs.flatMap(AndroidScene3DRegionalPacks.trainKeys(of:)))
            XCTAssertGreaterThan(keys.count, 2, map.folder)
            var signs = 0, streamlined = 0, tried = false
            for key in keys.flatMap({ [$0, $0 + "Far"] }).sorted() {
                guard let set = Map3DTrainSet.byKey[key] else { continue }
                let all = Anchors.anchors(ofSet: key)
                for model in set.models() {
                    let own = all[model.name] ?? []
                    if Anchors.noFront.contains(key.hasSuffix("Far") ? String(key.dropLast(3)) : key) {
                        streamlined += 1
                        XCTAssertFalse(own.contains { $0.place == .front || $0.place == .back }, "\(map.folder) \(model.name): a sign on its nose")
                    }
                    let sides = own.filter { $0.place == .left || $0.place == .right }
                    guard !sides.isEmpty else { continue }
                    let marked = Map3DTrainMaterial.marked(model), doors = Map3DTrainDoors.definitions[model.name] ?? []
                    for sign in sides {
                        signs += 1
                        let windows = Anchors.passengerWindows(of: marked, sign.place, doors: doors)
                        XCTAssertLessThanOrEqual(windows.map { Self.covered($0, by: sign) }.max() ?? 0, 1e-6, "\(map.folder) \(model.name) \(sign.place): over a window")
                        // The same sign laid on a window is found.
                        if !tried, let window = windows.max(by: { Self.size($0) < Self.size($1) }) {
                            tried = true
                            let middle = (window[0] + window[1] + window[2]) * (1 / 3)
                            let over = Map3DTrainBoardAnchor(place: sign.place, centre: middle, right: sign.right, up: sign.up, normal: sign.normal,
                                                             width: sign.width, height: sign.height, depth: sign.depth)
                            XCTAssertGreaterThan(windows.map { Self.covered($0, by: over) }.reduce(0, +), 1e-3, "\(map.folder): a sign over a window goes unseen")
                        }
                    }
                }
            }
            XCTAssertTrue(tried, map.folder)
            print("Decision 2408: \(map.folder), \(keys.count) trains, \(signs) side signs, \(streamlined) cars of streamlined trains")
        }
    }

    private static func size(_ triangle: [Map3DPoint]) -> Float { (triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).length }

    /// Every nose longer than this is a high-speed train's; the longest of
    /// a train that has a sign in front is 3.11 m (2026-12-29).
    private static let longNose: Float = 3.2

    /// What is wrong with the front of a train whose nose is `nose` long:
    /// `isNamed` as one without a sign (``Map3DTrainBoardAnchors/noFront``).
    private static func noseProblems(_ nose: Float, hasSign: Bool, isNamed: Bool) -> [String] {
        guard nose > longNose else { return [] }
        return (hasSign ? ["a sign on its nose"] : []) + (isNamed ? [] : ["not named among those without"])
    }

    /// A train with a long nose is told to have no sign there, by name: one
    /// added later is not left to be measured to none.
    func testEveryLongNoseHasNoSignInFront() throws {
        var long: [String] = []
        for set in Map3DTrainSet.all where !set.key.hasSuffix("Far") {
            guard let head = set.models().first(where: { ["head", "single"].contains(set.unit(of: $0.name)) }) else { continue }
            let nose = Self.noseLength(of: head)
            guard nose > Self.longNose else { continue }
            long.append(set.key)
            let signs = Anchors.anchors(of: Map3DTrainMaterial.marked(head), unit: try XCTUnwrap(set.unit(of: head.name)), doors: [], rule: Anchors.rule(ofSet: set.key))
            XCTAssertEqual(Self.noseProblems(nose, hasSign: signs.contains { $0.place == .front }, isNamed: Anchors.noFront.contains(set.key)), [], set.key)
        }
        XCTAssertTrue(Set(long).isSuperset(of: ["shinkansen500", "series700", "n700a", "n700s", "kyushuN700", "kyushu800"]), "\(long)")
        XCTAssertEqual(Self.noseProblems(5, hasSign: true, isNamed: false).count, 2)
        XCTAssertEqual(Self.noseProblems(5, hasSign: false, isNamed: false).count, 1)
        XCTAssertEqual(Self.noseProblems(0.4, hasSign: true, isNamed: false), [])
    }
}
