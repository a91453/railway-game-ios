import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2357: the tallest landmarks seen past the built ground, 3 to
/// 12 km off. `Map3DSkylineBeaconsEngineTest` on Android holds the same
/// numbers (``golden``).
final class Map3DSkylineBeaconsTests: XCTestCase {
    typealias Beacons = Map3DSkylineBeacons

    static let grandHotel = (latitude: 25.0785629, longitude: 121.5262637)

    static func beacon(_ id: String) throws -> Beacons.Beacon { try XCTUnwrap(Beacons.catalog.first { $0.id == id }, id) }

    /// A map file's text, read from this file's place.
    static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: - Which landmarks

    /// Every landmark of the game that is tall enough and stands by itself,
    /// found from the landmarks themselves.
    func testTheListIsEveryTallLandmark() throws {
        struct Found: Equatable { let id: String, map: String, latitude: Double, longitude: Double, height: Float, triangles: Int }
        func found(_ id: String, _ map: String, _ latitude: Double, _ longitude: Double, sink: Float, _ model: (Bool) -> LandmarkMesh) -> Found? {
            let top = (model(true).vertices.map(\.z).max() ?? 0) - sink
            guard top >= Beacons.leastHeight else { return nil }
            return Found(id: id, map: map, latitude: latitude, longitude: longitude, height: top, triangles: model(false).indices.count / 3)
        }
        var all = Map3DTaipeiLandmark.allCases.compactMap { found("\($0)", "taiwan", $0.latitude, $0.longitude, sink: 0, $0.model(full:)) }
        all += Map3DHongKongLandmark.allCases.compactMap { found($0.rawValue, "hongkong", $0.latitude, $0.longitude, sink: 0, $0.model(full:)) }
        all += Map3DLandmarkRegistry.landmarks.filter {
            $0.station == nil && $0.deck == nil && $0.railDeck == nil && !$0.drapes && $0.sharedMesh == nil && $0.turning.isEmpty
        }.compactMap { found($0.id, $0.map, $0.latitude, $0.longitude, sink: $0.sink, $0.model(full:)) }

        XCTAssertEqual(Set(all.map(\.id)), Set(Beacons.catalog.map(\.id)))
        XCTAssertEqual(all.count, Beacons.catalog.count)
        for one in all {
            let beacon = try Self.beacon(one.id)
            XCTAssertEqual(beacon.map, one.map, one.id)
            XCTAssertEqual(beacon.latitude, one.latitude, one.id)
            XCTAssertEqual(beacon.longitude, one.longitude, one.id)
            XCTAssertEqual(beacon.height, one.height, accuracy: 0.05, one.id)
            XCTAssertTrue(Beacons.holds(one.id))
        }
        for (map, group) in Dictionary(grouping: all, by: \.map) {
            XCTAssertLessThanOrEqual(group.count, Beacons.mostOnAMap, map)
            XCTAssertLessThan(group.reduce(0) { $0 + $1.triangles }, Beacons.mostTriangles, map)
        }
        XCTAssertEqual(Dictionary(grouping: all, by: \.map).mapValues(\.count),
                       ["taiwan": 5, "hongkong": 8, "fukuoka": 2, "kansai": 4, "tokyo": 2], "none in Rovaniemi")
        XCTAssertFalse(Beacons.holds("grandHotel"))
        XCTAssertFalse(Beacons.holds(""))
    }

    // MARK: - From the Grand Hotel to Taipei 101

    func testTaipei101FromTheGrandHotel() throws {
        let tower = try Self.beacon("taipei101")
        let way = Beacons.offset(from: Self.grandHotel, to: (tower.latitude, tower.longitude))
        let away = Float((way.x * way.x + way.z * way.z).squareRoot())
        XCTAssertGreaterThan(way.x, 0, "to the east")
        XCTAssertGreaterThan(way.z, 0, "to the south: a scene's z grows southward")
        XCTAssertEqual(away, 6_290, accuracy: 15)
        XCTAssertEqual(Beacons.bearing(x: way.x, z: way.z), 142.1, accuracy: 0.5, "south-east")
        let clear = Beacons.clarity(distance: away)
        XCTAssertGreaterThan(clear, 0.35)
        XCTAssertLessThan(clear, 0.65)
        XCTAssertTrue(Beacons.shows(away: away, eyeHeight: 60, floor: tower.floor, height: tower.height))
        XCTAssertTrue(Beacons.shows(away: away, eyeHeight: 60, floor: tower.floor, height: tower.height, visibility: Beacons.visibility(fogFar: 0.76)))
        // Its lights still show at night, faint.
        let glow = Map3DGrade.glowVisibility(fog: 1 - clear)
        XCTAssertGreaterThan(glow, 0.3)
        XCTAssertLessThan(glow, 1)
    }

    /// The camera as a phone would hold it there: 101 is in view, and past
    /// the far plane until the layer widens it.
    func testTheCameraReachesIt() throws {
        let tower = try Self.beacon("taipei101")
        let way = Beacons.offset(from: Self.grandHotel, to: (tower.latitude, tower.longitude))
        let camera = Map3DCamera(target: .zero, distance: 300, heading: Float(Beacons.bearing(x: way.x, z: way.z) * .pi / 180)).leaned(toTilt: Map3DCamera.mostLean)
        let x = Float(way.x), z = Float(way.z)
        let low = Map3DPoint(x - 40, 0, z - 40), high = Map3DPoint(x + 40, tower.height, z + 40)
        XCTAssertFalse(Map3DCamera.sees(minimum: low, maximum: high, through: camera.viewProjection))
        var reaching = camera
        reaching.skylineReach = Beacons.drawsTo
        XCTAssertTrue(Map3DCamera.sees(minimum: low, maximum: high, through: reaching.viewProjection))
        XCTAssertEqual(reaching.depthRange.near, camera.depthRange.near)
        XCTAssertEqual(reaching.depthRange.far, 15_000)
        XCTAssertNotEqual(reaching, camera)
        // A camera that sees farther by itself is left as it is.
        var far = Map3DCamera(distance: Map3DCamera.farthest)
        let range = far.depthRange.far
        far.skylineReach = Beacons.drawsTo
        XCTAssertEqual(far.depthRange.far, range)
    }

    /// The wider far plane takes nothing from the depth near by: a float's
    /// steps, from the nearest thing drawn out to the farthest.
    func testTheDepthStaysAsFine() {
        for distance: Float in [60, 150, 300, 800, 1_200] {
            var camera = Map3DCamera(distance: distance)
            let (near, far) = camera.depthRange
            camera.skylineReach = Beacons.drawsTo
            let wide = camera.depthRange.far
            func step(_ depth: Float, _ far: Float) -> Double {
                let z = near * (far - depth) / (depth * (far - near))
                // How many metres one step of the float is.
                return Double(z.ulp) * Double(depth) * Double(depth) * Double(far - near) / (Double(near) * Double(far))
            }
            for depth: Float in [near * 1.5, 100, 500, 1_000, 3_000] where depth < far * 0.9 {
                XCTAssertLessThan(step(depth, wide), max(step(depth, far) * 2.1, 0.001), "\(distance) \(depth)")
            }
            XCTAssertLessThan(step(12_000, wide), 1.0, "\(distance): still under a metre 12 km off")
        }
    }

    // MARK: - The air

    func testItFadesEvenlyToNothing() {
        XCTAssertEqual(Beacons.clarity(distance: 0), 1)
        XCTAssertEqual(Beacons.clarity(distance: 1_500), 1)
        var was: Float = 1
        for metres in stride(from: Float(1_500), through: 12_600, by: 25) {
            let now = Beacons.clarity(distance: metres)
            XCTAssertLessThanOrEqual(now, was, "\(metres)")
            XCTAssertLessThan(was - now, 0.012, "\(metres): no step")
            was = now
        }
        for metres: Float in [6_000, 7_000, 8_000] {
            XCTAssertGreaterThanOrEqual(Beacons.clarity(distance: metres), 0.40, "\(metres)")
            XCTAssertLessThanOrEqual(Beacons.clarity(distance: metres), 0.55, "\(metres)")
        }
        for metres: Float in [12_000, 12_500, 12_501, 20_000, 1e9] { XCTAssertEqual(Beacons.clarity(distance: metres), 0, "\(metres)") }
        XCTAssertFalse(Beacons.shows(away: 12_501, eyeHeight: 60, floor: 0, height: 508))
        XCTAssertGreaterThan(Beacons.drawsTo, Beacons.looksTo)
    }

    /// Rain and snow bring it nearer, by day more than at night; no
    /// distance or weather makes a number that is none.
    func testWeatherBringsItIn() throws {
        func visibility(_ weather: Map3DWeather, night: Bool) -> Float {
            var light = Map3DLighting(minute: night ? 23 * 60 : 13 * 60)
            light.weather = weather
            return Beacons.visibility(fogFar: light.fogScale.far)
        }
        XCTAssertEqual(visibility(.clear, night: false), 1)
        XCTAssertEqual(visibility(.clear, night: true), 1)
        let rain = visibility(.rain, night: false), nightRain = visibility(.rain, night: true)
        XCTAssertLessThan(rain, 0.65)
        XCTAssertLessThan(rain, nightRain)
        let clear = Beacons.clarity(distance: 6_285), wet = Beacons.clarity(distance: 6_285, visibility: rain)
        XCTAssertLessThan(wet, clear * 0.7)
        XCTAssertGreaterThan(wet, 0)
        XCTAssertEqual(Beacons.clarity(distance: 8_000, visibility: rain), 0)

        for bad: Float in [.nan, .infinity, -.infinity] {
            XCTAssertEqual(Beacons.clarity(distance: bad), 0)
            XCTAssertEqual(Beacons.clarity(distance: 5_000, visibility: bad), 0)
            XCTAssertEqual(Beacons.overMist(rayY: bad), 0)
            XCTAssertFalse(Beacons.shows(away: bad, eyeHeight: 10, floor: 0, height: 500))
            XCTAssertFalse(Beacons.shows(away: 5_000, eyeHeight: bad, floor: 0, height: 500))
            XCTAssertTrue(Beacons.visibility(fogFar: bad).isFinite)
        }
        XCTAssertEqual(Beacons.clarity(distance: 5_000, visibility: 0), 0)
        XCTAssertEqual(Beacons.clarity(distance: 5_000, visibility: -1), 0)
        XCTAssertGreaterThan(Beacons.visibility(fogFar: 0), 0)
        XCTAssertEqual(Beacons.clarity(distance: -5), 1)
        XCTAssertTrue(Beacons.shows(away: 0, eyeHeight: 508, floor: 0, height: 508), "the eye on its very top")
    }

    /// Near the eye nothing changes; where a block could leave, the fog no
    /// longer hangs on what the built ground has.
    func testTheFogMeetsAtTheBuiltGroundsEdge() {
        for land: Float in [0, 0.2, 0.7, 1] {
            for metres: Float in [0, 60, 500, 1_000] { XCTAssertEqual(Beacons.fog(land: land, distance: metres, rayY: 0), land) }
        }
        for metres: Float in [2_500, 3_000, 5_000] {
            let air = 1 - Beacons.clarity(distance: metres)
            XCTAssertEqual(Beacons.fog(land: 1, distance: metres, rayY: 0.02), air, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(Beacons.fog(land: 0.05, distance: metres, rayY: 0.02), 0.05, "never more than the land's")
        }
        var was = Beacons.fog(land: 1, distance: 900, rayY: 0)
        for metres in stride(from: Float(900), through: 12_100, by: 20) {
            let now = Beacons.fog(land: 1, distance: metres, rayY: 0)
            XCTAssertLessThan(abs(now - was), 0.03, "\(metres)")
            was = now
        }
        // Its foot, seen down past the horizon, is all haze.
        XCTAssertEqual(Beacons.fog(land: 1, distance: 5_000, rayY: -0.03), 1)
        XCTAssertEqual(Beacons.overMist(rayY: 0), 1)
        XCTAssertEqual(Beacons.overMist(rayY: 0.5), 1)
    }

    // MARK: - The same on both platforms

    /// Places, and what the layer makes of them: `Map3DSkylineBeaconsEngineTest`
    /// holds these rows too.
    struct Golden {
        let from: (latitude: Double, longitude: Double), to: String, eyeHeight: Float, fogFar: Float
        let x: Double, z: Double, away: Double, bearing: Double, clarity: Float, fog: Float, shows: Bool
    }

    func testGoldenPoints() throws {
        for golden in Self.golden {
            let beacon = try Self.beacon(golden.to)
            let way = Beacons.offset(from: golden.from, to: (beacon.latitude, beacon.longitude))
            let away = (way.x * way.x + way.z * way.z).squareRoot()
            let visibility = Beacons.visibility(fogFar: golden.fogFar)
            let clarity = Beacons.clarity(distance: Float(away), visibility: visibility)
            let fog = Beacons.fog(land: 0.9, distance: Float(away), rayY: -0.01, visibility: visibility)
            let shows = Beacons.shows(away: Float(away), eyeHeight: golden.eyeHeight, floor: beacon.floor, height: beacon.height, visibility: visibility)
            let bearing = Beacons.bearing(x: way.x, z: way.z)
            XCTAssertEqual(way.x, golden.x, accuracy: 1e-4, golden.to)
            XCTAssertEqual(way.z, golden.z, accuracy: 1e-4, golden.to)
            XCTAssertEqual(away, golden.away, accuracy: 1e-4, golden.to)
            XCTAssertEqual(bearing, golden.bearing, accuracy: 1e-4, golden.to)
            XCTAssertEqual(clarity, golden.clarity, accuracy: 1e-4, golden.to)
            XCTAssertEqual(fog, golden.fog, accuracy: 1e-4, golden.to)
            XCTAssertEqual(shows, golden.shows, golden.to)
        }
    }

    static let golden: [Golden] = [
        Golden(from: grandHotel, to: "taipei101", eyeHeight: 60, fogFar: 1, x: 3860.738261, z: 4965.792145, away: 6290.023175, bearing: 142.136122, clarity: 0.5164934, fog: 0.6174123, shows: true),
        Golden(from: grandHotel, to: "taipei101", eyeHeight: 60, fogFar: 0.76, x: 3860.738261, z: 4965.792145, away: 6290.023175, bearing: 142.136122, clarity: 0.27385333, fog: 0.79714566, shows: true),
        Golden(from: grandHotel, to: "shinKongLifeTower", eyeHeight: 60, fogFar: 0.84, x: -1104.289384, z: 3625.926762, away: 3790.356174, bearing: 196.938308, clarity: 0.5862293, fog: 0.5657561, shows: true),
        Golden(from: (25.033946307135494, 121.56455513294843), to: "taipei101", eyeHeight: 60, fogFar: 1, x: 0.000000, z: 0.000000, away: 0.000000, bearing: 0.000000, clarity: 1.0, fog: 0.9, shows: true),
        Golden(from: (22.2937, 114.1688), to: "hk-landmark-two-ifc", eyeHeight: 20, fogFar: 1, x: -980.514618, z: 935.335631, away: 1355.087325, bearing: 226.350881, clarity: 1.0, fog: 0.80928105, shows: true),
        Golden(from: (22.2937, 114.1688), to: "hk-landmark-nina-tower", eyeHeight: 20, fogFar: 1, x: -5772.623721, z: -8317.473920, away: 10124.404034, bearing: 325.237972, clarity: 0.30435118, fog: 0.77455467, shows: true),
        Golden(from: (35.6812, 139.7671), to: "jp-landmark-tokyo-skytree", eyeHeight: 40, fogFar: 1, x: 3945.493136, z: -3215.733975, away: 5089.976531, bearing: 50.818595, clarity: 0.6094678, fog: 0.5485424, shows: true),
        Golden(from: (34.7025, 135.4959), to: "kansai-abeno-harukas", eyeHeight: 40, fogFar: 0.76, x: 1694.746605, z: 6315.906284, away: 6539.330107, bearing: 164.979649, clarity: 0.19514553, fog: 0.85544777, shows: true),
        Golden(from: (66.5039, 25.7294), to: "taipei101", eyeHeight: 40, fogFar: 1, x: 4253316.982998, z: 2845117.751654, away: 5117167.222071, bearing: 123.779253, clarity: 0.0, fog: 0.9, shows: false),
    ]

    /// The air itself, from the eye to where nothing is left: distance, the
    /// ray's slope and the fog's end, then `clarity`, `overMist` and `fog`
    /// over a land of 0.95. Android's test holds these rows too.
    func testGoldenAir() {
        for (distance, rayY, fogFar, clarity, mist, fog) in Self.goldenAir {
            let visibility = Beacons.visibility(fogFar: fogFar), at = "\(distance) \(rayY) \(fogFar)"
            XCTAssertEqual(Beacons.clarity(distance: distance, visibility: visibility), clarity, accuracy: 1e-4, at)
            XCTAssertEqual(Beacons.overMist(rayY: rayY), mist, accuracy: 1e-4, at)
            XCTAssertEqual(Beacons.fog(land: 0.95, distance: distance, rayY: rayY, visibility: visibility), fog, accuracy: 1e-4, at)
        }
    }

    static let goldenAir: [(Float, Float, Float, Float, Float, Float)] = [
        (0, 0.02, 1, 1.000000, 1.000000, 0.950000),
        (0, -0.012, 0.84, 1.000000, 0.648000, 0.950000),
        (0, 0, 0.76, 1.000000, 1.000000, 0.950000),
        (900, 0.02, 1, 1.000000, 1.000000, 0.950000),
        (900, -0.012, 0.84, 1.000000, 0.648000, 0.950000),
        (900, 0, 0.76, 0.992008, 1.000000, 0.950000),
        (1700, 0.02, 1, 0.972791, 1.000000, 0.534676),
        (1700, -0.012, 0.84, 0.882126, 0.648000, 0.715233),
        (1700, 0, 0.76, 0.819498, 1.000000, 0.603669),
        (2600, 0.02, 1, 0.859225, 1.000000, 0.140775),
        (2600, -0.012, 0.84, 0.739817, 0.648000, 0.520599),
        (2600, 0, 0.76, 0.661011, 1.000000, 0.338989),
        (3000, 0.02, 1, 0.813104, 1.000000, 0.186896),
        (3000, -0.012, 0.84, 0.684173, 0.648000, 0.556656),
        (3000, 0, 0.76, 0.600793, 1.000000, 0.399207),
        (4400, 0.02, 1, 0.670320, 1.000000, 0.329680),
        (4400, -0.012, 0.84, 0.520369, 0.648000, 0.662801),
        (4400, 0, 0.76, 0.430063, 1.000000, 0.569937),
        (6290, 0.02, 1, 0.516495, 1.000000, 0.483505),
        (6290, -0.012, 0.84, 0.359631, 0.648000, 0.766959),
        (6290, 0, 0.76, 0.273855, 1.000000, 0.726145),
        (8000, 0.02, 1, 0.407974, 1.000000, 0.592026),
        (8000, -0.012, 0.84, 0.189138, 0.648000, 0.877438),
        (8000, 0, 0.76, 0.000000, 1.000000, 0.950000),
        (10000, 0.02, 1, 0.309619, 1.000000, 0.690381),
        (10000, -0.012, 0.84, 0.000000, 0.648000, 0.950000),
        (10000, 0, 0.76, 0.000000, 1.000000, 0.950000),
        (11500, 0.02, 1, 0.125876, 1.000000, 0.874124),
        (11500, -0.012, 0.84, 0.000000, 0.648000, 0.950000),
        (11500, 0, 0.76, 0.000000, 1.000000, 0.950000),
        (12000, 0.02, 1, 0.000000, 1.000000, 0.950000),
        (12000, -0.012, 0.84, 0.000000, 0.648000, 0.950000),
        (12000, 0, 0.76, 0.000000, 1.000000, 0.950000),
    ]

    func testTheWayRunsEastAndSouth() {
        let here = (latitude: 25.0, longitude: 121.5)
        let north = Beacons.offset(from: here, to: (25.01, 121.5)), south = Beacons.offset(from: here, to: (24.99, 121.5))
        let east = Beacons.offset(from: here, to: (25, 121.51)), west = Beacons.offset(from: here, to: (25, 121.49))
        XCTAssertLessThan(north.z, -1_000)
        XCTAssertGreaterThan(south.z, 1_000)
        XCTAssertGreaterThan(east.x, 1_000)
        XCTAssertLessThan(west.x, -1_000)
        for (way, bearing) in [(north, 0.0), (east, 90), (south, 180), (west, 270)] {
            XCTAssertEqual(Beacons.bearing(x: way.x, z: way.z), bearing, accuracy: 1e-6)
        }
        XCTAssertEqual(Beacons.bearing(x: 0, z: 0), 0)
        XCTAssertEqual(Beacons.bearing(x: .nan, z: 1), 0)
        XCTAssertTrue(Beacons.offset(from: (95, 0), to: (-95, 0)).z.isFinite, "past the poles")
    }

    // MARK: - Which are drawn

    /// A placed one made of a plain box, `x` metres east and `z` south.
    private func placed(_ id: String = "taipei101", x: Float, z: Float, height: Float = 500, triangles: Int = 12) throws -> Beacons.Placed {
        var mesh = Map3DMesh()
        func corner(_ i: Int) -> Map3DVertex {
            Map3DVertex(Map3DPoint(x + (i & 1 == 0 ? -20 : 20), i & 2 == 0 ? 0 : height, z + (i & 4 == 0 ? -20 : 20)), normal: .up, color: 0xFF80_8080)
        }
        mesh = Map3DMesh(vertices: (0..<8).map(corner), indices: (0..<triangles * 3).map { UInt32($0 % 8) })
        return try XCTUnwrap(Beacons.Placed(id: id, key: Map3DStreaming.Key(column: Int((x / 512).rounded(.down)), row: Int((z / 512).rounded(.down))),
                                            mesh: mesh, floor: 0))
    }

    private func north() -> Map3DCamera {
        var camera = Map3DCamera(distance: 300).leaned(toTilt: Map3DCamera.mostLean)
        camera.skylineReach = Beacons.drawsTo
        return camera
    }

    /// A landmark is its chunk's or the layer's, whichever way its chunk
    /// comes and goes, never both's and never neither's.
    func testItsChunkOrTheLayerNeverBoth() throws {
        let camera = north(), matrix = camera.viewProjection
        for metres in stride(from: Float(2_000), through: 11_000, by: 100) {
            let one = try placed(x: 0, z: -metres)
            for built in [true, false] {
                let layer = Beacons.drawn(of: [one], eye: camera.eye, visibility: 1, through: matrix) { _ in built }
                XCTAssertEqual(layer.count + (built ? 1 : 0), 1, "\(metres) \(built)")
            }
        }
    }

    func testOnlyWhatIsInViewWithinTheBudget() throws {
        let camera = north(), matrix = camera.viewProjection
        func drawn(_ all: [Beacons.Placed], visibility: Float = 1) -> [Int] {
            Beacons.drawn(of: all, eye: camera.eye, visibility: visibility, through: matrix) { _ in false }
        }
        XCTAssertEqual(drawn([]), [], "a map with none")
        XCTAssertEqual(drawn([try placed(x: 0, z: 5_000)]), [], "behind")
        XCTAssertEqual(drawn([try placed(x: 0, z: -13_000)]), [], "too far")
        XCTAssertEqual(drawn([try placed(x: 0, z: -5_000)], visibility: 0), [])
        XCTAssertEqual(drawn([try placed(x: 0, z: -5_000)], visibility: .nan), [])
        XCTAssertEqual(drawn([try placed(x: 0, z: -8_000), try placed(x: 100, z: -5_000)]), [1, 0], "the nearest first")
        let many = try (0..<30).map { try placed(x: 0, z: -4_000 - Float($0) * 100) }
        XCTAssertEqual(drawn(many).count, Beacons.mostOnAMap)
        let heavy = try (0..<6).map { try placed(x: 0, z: -4_000 - Float($0) * 100, triangles: 4_500) }
        XCTAssertEqual(drawn(heavy), [0, 1, 2], "within 16,000 triangles")
        XCTAssertNil(Beacons.Placed(id: "none", key: .init(column: 0, row: 0), mesh: Map3DMesh(), floor: 0))
        XCTAssertEqual(try placed(x: 0, z: 0).withoutMesh.triangles, 12)
        XCTAssertTrue(try placed(x: 0, z: 0).withoutMesh.mesh.isEmpty)
    }

    /// Each stands as its chunk stands it, and carries the mark; its base
    /// too. A made-up map has none.
    func testEachStandsOnItsGround() throws {
        for beacon in Beacons.catalog {
            let middle = Map3DPoint(1_000, 0, -2_000)
            let flat = try XCTUnwrap(Beacons.stood(beacon, middle: middle, key: .init(column: 1, row: -4)) { _, _ in 25 }, beacon.id)
            XCTAssertEqual(flat.maximum.y, max(flat.floor, 25) + beacon.height, accuracy: 6, beacon.id)
            XCTAssertLessThan(abs(flat.middle.x - middle.x), 150, beacon.id)
            XCTAssertLessThan(abs(flat.middle.z - middle.z), 150, beacon.id)
            XCTAssertTrue(flat.mesh.vertices.allSatisfy { $0.color >> 24 == Beacons.mark }, beacon.id)
            XCTAssertLessThan(flat.triangles, 3_100, beacon.id)
            // On a slope it still reaches the ground.
            let sloped = try XCTUnwrap(Beacons.stood(beacon, middle: middle, key: .init(column: 1, row: -4)) { x, _ in 25 + (x - 1_000) * 0.05 }, beacon.id)
            XCTAssertGreaterThan(sloped.maximum.y, 25, beacon.id)
        }
    }

    /// The mark leaves every colour as it was, and nothing else of a chunk has it.
    func testTheMark() {
        let mesh = Map3DMesh(vertices: [0xFF12_3456, 0xFFFF_FFFF].map { Map3DVertex(.zero, normal: .up, color: $0) }, indices: [0, 1, 0])
        XCTAssertFalse(Beacons.isMarked(mesh))
        let marked = Beacons.marked(mesh)
        XCTAssertTrue(Beacons.isMarked(marked))
        XCTAssertEqual(marked.vertices.map { $0.color | 0xFF00_0000 }, mesh.vertices.map(\.color))
        XCTAssertFalse(Beacons.isMarked(Map3DMesh()))
    }

    // MARK: - The shader and the view

    func testTheShaderHoldsTheSameNumbers() throws {
        let metal = try Self.source("RailwayGameApp/Views/Map3D/Map3DShaders.metal")
        for line in [
            "constant float4 skylineAir = {1500.0, 7250.0, 11000.0, 12000.0};",
            "constant float3 skylineFoot = {0.03, 1000.0, 2500.0};",
            "if (skyline) { fog = map3dSkylineFog(fog, far, way.y, uniforms.shade.w); }",
            "if (in.color.a > 0.9941 && in.color.a < 0.9980) { out.lit = skylineLit; }",
            "in.lit = max(in.lit, 0.0);",
        ] { XCTAssertTrue(metal.contains(line), line) }
        XCTAssertEqual([Beacons.clearTo, Beacons.airScale, Beacons.fadesFrom, Beacons.farthest], [1_500, 7_250, 11_000, 12_000])
        XCTAssertEqual([Beacons.mistSlope, Beacons.ownAir.from, Beacons.ownAir.whole], [0.03, 1_000, 2_500])
        let mark = Float(Beacons.mark) / 255
        XCTAssertGreaterThan(mark, 0.9941)
        XCTAssertLessThan(mark, 0.9980)
        XCTAssertLessThan(Float(253) / 255, 0.9941)
        XCTAssertEqual(metal.components(separatedBy: "!map3dIsSkyline(in.lit) && reveal <").count - 1, 2, "neither reveal takes it away")
        // One the shader draws by the same sum as the rule.
        for (land, far, rayY, visibility) in [(Float(0.9), Float(6_285), Float(0.01), Float(1)), (1, 3_000, -0.01, 0.5776), (0.4, 1_700, 0, 1)] {
            let seen = far / visibility
            var clear = expf(-max(seen - 1_500, 0) / 7_250) * (1 - Map3DSeeThrough.smoothstep(11_000, 12_000, seen))
            clear *= 1 - Map3DSeeThrough.smoothstep(0, 0.03, -rayY)
            let fog = land - max(land - (1 - clear), 0) * Map3DSeeThrough.smoothstep(1_000, 2_500, far)
            XCTAssertEqual(Beacons.fog(land: land, distance: far, rayY: rayY, visibility: visibility), fog, accuracy: 1e-6)
        }
    }

    func testTheViewDrawsIt() throws {
        let view = try Self.source("RailwayGameApp/Views/Map3D/Map3DMetalView.swift")
        XCTAssertTrue(view.contains("made.holdsSkyline = Map3DSkylineBeacons.isMarked(chunk.far)"))
        XCTAssertTrue(view.contains("for chunk in drawn where chunk.holdsSkyline && (chunk.detailed || chunk.share < .ground) {"))
        XCTAssertTrue(view.contains("skyline: below ? 0 : skylineVisibility)"))
        XCTAssertTrue(try Self.source("RailwayGameApp/Views/Map3D/Map3DViewRepresentable.swift").contains("view.showSkyline(of: world, scene: scene)"))
    }
}
