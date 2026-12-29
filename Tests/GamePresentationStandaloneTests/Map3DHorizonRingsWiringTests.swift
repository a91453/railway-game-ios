import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2365: the mountains of decision 2363 on the map: how far the
/// camera reaches for them, what tells their vertices, when they are read,
/// worked out and painted again, and how the Metal view holds them.
final class Map3DHorizonRingsWiringTests: XCTestCase {
    typealias Rings = Map3DHorizonRings
    typealias Keeper = Map3DHorizonKeeper

    // MARK: - The camera

    func testTheCameraReachesTheMountainsOnlyWhenTheyAreDrawn() {
        for distance: Float in [60, 300, 1_200, 5_000] {
            let camera = Map3DCamera(distance: distance)
            XCTAssertEqual(camera.ringReach, 0)
            XCTAssertEqual(camera.depthRange.far, distance * 6 + 4_000, "as before for whoever draws none")
            var reaching = camera
            reaching.skylineReach = Map3DSkylineBeacons.drawsTo
            reaching.ringReach = Float(Rings.farPlane)
            XCTAssertEqual(reaching.depthRange.far, 40_000)
            XCTAssertEqual(reaching.depthRange.near, camera.depthRange.near)
            XCTAssertNotEqual(reaching, camera)
            XCTAssertNotEqual(reaching.hashValue, camera.hashValue)
            XCTAssertEqual(camera.eye, reaching.eye)
        }
        var far = Map3DCamera(distance: Map3DCamera.farthest)
        far.ringReach = Float(Rings.farPlane)
        XCTAssertEqual(far.depthRange.far, 76_000, "one that sees farther by itself is left as it is")
        // What the fog and the picture's edge are worked out from asks the frame's own camera.
        XCTAssertEqual(Map3DGrade.edgeReach(of: Map3DCamera(distance: 300)), 3_000)
    }

    /// Reversed Z: 40 km takes nothing from the depth near by, and the
    /// mountains themselves are well apart.
    func testTheDepthStaysAsFineNearBy() {
        for distance: Float in [60, 150, 300, 800, 1_200] {
            var camera = Map3DCamera(distance: distance)
            let (near, far) = camera.depthRange
            camera.ringReach = Float(Rings.farPlane)
            let wide = camera.depthRange.far
            func step(_ depth: Float, _ far: Float) -> Double {
                let z = near * (far - depth) / (depth * (far - near))
                return Double(z.ulp) * Double(depth) * Double(depth) * Double(far - near) / (Double(near) * Double(far))
            }
            for depth: Float in [near * 1.5, 100, 500, 1_000, 3_000] where depth < far * 0.9 {
                XCTAssertLessThan(step(depth, wide), max(step(depth, far) * 2.1, 0.001), "\(distance) \(depth)")
            }
            for depth: Float in [3_300, 12_000, 35_000] {
                XCTAssertLessThan(step(depth, wide), Rings.ringGap / 4, "\(distance) \(depth): rings pushed together stay apart")
            }
        }
    }

    func testHowHighThePictureLooks() {
        let half = Double(Map3DCamera.fieldOfView) * 90 / .pi
        var down = Map3DCamera(distance: 2_000)
        down.viewport = (400, 400)
        // Straight down, a corner looks out furthest.
        let corner = atan(tan(half * .pi / 180) * 2.0.squareRoot()) * 180 / .pi
        XCTAssertEqual(down.topRayElevation, corner - 90, accuracy: 0.01)
        XCTAssertFalse(Rings.shouldDraw(topRayElevation: down.topRayElevation))
        for heading: Float in [0, 1.3, -2.8] {
            let leaned = Map3DCamera(distance: 300, heading: heading).leaned(toTilt: Map3DCamera.mostLean)
            XCTAssertEqual(leaned.topRayElevation, half - 10, accuracy: 0.01)
            XCTAssertTrue(Rings.shouldDraw(topRayElevation: leaned.topRayElevation))
        }
        var rolled = Map3DCamera(distance: 300).leaned(toTilt: Map3DCamera.mostLean)
        rolled.roll = .pi
        XCTAssertEqual(rolled.topRayElevation, half - 10, accuracy: 0.01, "upside down the other edge is the top")
        var shifted = rolled
        shifted.roll = 0
        shifted.framingShift = CameraFramingShift(x: 0, y: 0.5)
        XCTAssertEqual(shifted.topRayElevation, atan(tan(half * .pi / 180) * 0.5) * 180 / .pi - 10, accuracy: 0.05, "the picture moved up shows less sky")
    }

    // MARK: - A made-up map

    /// A `TWHG` file 1.2° a side: ten metres high, with a cone 1,500 m tall
    /// some 9 km north of 23.4° N 121.6° E, and a sea to its east.
    private static let grid: HeightGrid = {
        let rows = 240, columns = 240
        var bytes = Array("TWHG".utf8), body: [UInt8] = [], offsets = [0]
        func little(_ value: UInt64, _ size: Int) { bytes += (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) } }
        func varint(_ value: Int) {
            var value = value
            while value >= 0x80 {
                body.append(UInt8(value & 0x7F) | 0x80)
                value >>= 7
            }
            body.append(UInt8(value))
        }
        for row in 0..<rows {
            var last = 0
            for column in 0..<columns {
                let down = row - 104, across = column - 120
                let now = column > 150 ? 0 : max(10, 1_500 - (down * down + across * across) * 12)
                if now == last { body += [0, 1] } else { varint(((now - last) << 1) ^ ((now - last) >> 63)) }
                last = now
            }
            offsets.append(body.count)
        }
        little(1, 2)
        little(0, 2)
        for number in [24.0, 121.0, 0.005] { little(number.bitPattern, 8) }
        little(UInt64(rows), 4)
        little(UInt64(columns), 4)
        for offset in offsets { little(UInt64(offset), 4) }
        return try! HeightGrid(data: Data(bytes + body))
    }()

    /// Its middle 250 km from the scene's origin.
    private static func land(anchorX: Double = 250_000) -> Map3DHorizonLand {
        Map3DHorizonLand(grid: grid, projection: Map3DHorizonProjection(anchorLatitude: 23.4, anchorLongitude: 121.6, anchorX: anchorX, anchorZ: 180_000))
    }

    private func camera(east: Float = 0, south: Float = 0, distance: Float = 300, height: Float = 10, tilt: Float = Map3DCamera.mostLean) -> Map3DCamera {
        Map3DCamera(target: Map3DPoint(250_000 + east, height, 180_000 + south), distance: distance).leaned(toTilt: tilt)
    }

    private func look(_ minute: Double = 12 * 60) -> Map3DHorizonLook {
        Map3DHorizonLook(lighting: Map3DLighting(minute: minute), region: .taiwan, camera: camera())
    }

    /// `keeper` with the mountains of `camera`'s place made.
    private func made(_ camera: Map3DCamera, look: Map3DHorizonLook? = nil) throws -> (keeper: Keeper, vertices: [Map3DCompactVertex]) {
        var keeper = Keeper()
        XCTAssertTrue(keeper.show(Self.land()))
        let light = look ?? self.look()
        let job = try XCTUnwrap(keeper.job(for: Map3DHorizonView(camera: camera), at: 0) { light })
        let vertices = try XCTUnwrap(keeper.finished(job.run()))
        return (keeper, vertices)
    }

    // MARK: - When

    func testNothingRunsWhileNothingChanges() throws {
        let first = try made(camera())
        var keeper = first.keeper
        XCTAssertEqual(first.vertices.count, Rings.vertexCount)
        XCTAssertTrue(keeper.holdsAny)
        for frame in 1...600 {
            XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera()), at: Double(frame) / 60, look: { look() }))
        }
        // Within the slack; turning round; looking down.
        XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera(east: 500, south: 500)), at: 20, look: { look() }))
        var down = camera(east: 30_000)
        down.pitch = 0
        XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: down), at: 30) {
            XCTFail("not even the light is looked at")
            return look()
        })
    }

    func testTheRingsAndTheWindowEachAtTheirOwnDistance() throws {
        for (east, up, reads, places) in [(Float(750), Float(0), false, false), (850, 0, false, true), (0, 150, false, false), (0, 250, false, true),
                                          (9_900, 0, false, true), (10_100, 0, true, true)] {
            var (keeper, _) = try made(camera())
            let job = keeper.job(for: Map3DHorizonView(camera: camera(east: east, height: 10 + up)), at: 1) { look() }
            XCTAssertEqual(job != nil, places, "\(east) \(up)")
            guard let job else { continue }
            XCTAssertEqual(job.window == nil, reads, "\(east) \(up)")
            XCTAssertFalse(job.onlyPaints)
            XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera(east: 25_000)), at: 2, look: { look() }), "one at a time")
            XCTAssertNotNil(keeper.finished(job.run()))
            XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera(east: east, height: 10 + up)), at: 3, look: { look() }), "and then it rests")
        }
    }

    func testAnotherLightOnlyPaints() throws {
        let first = try made(camera()), noon = first.vertices
        var keeper = first.keeper
        let view = Map3DHorizonView(camera: camera())
        XCTAssertNil(keeper.job(for: view, at: 0.05, look: { look(18 * 60) }), "no more than ten times a second")
        let job = try XCTUnwrap(keeper.job(for: view, at: 0.2) { look(18 * 60) })
        XCTAssertTrue(job.onlyPaints)
        let dusk = try XCTUnwrap(keeper.finished(job.run()))
        XCTAssertEqual(dusk.count, noon.count)
        XCTAssertTrue(zip(noon, dusk).allSatisfy { $0.x == $1.x && $0.y == $1.y && $0.z == $1.z }, "where they stand is not worked out again")
        XCTAssertNotEqual(noon.map(\.color), dusk.map(\.color))
        XCTAssertNil(keeper.job(for: view, at: 0.4, look: { look(18 * 60) }))
    }

    func testWhatMakesAnotherLook() {
        let noon = look(), step = SIMD3<Double>(repeating: 1.0 / 255)
        XCTAssertFalse(noon.differs(from: noon))
        var next = noon
        next.air.fogColour += step * 0.5
        XCTAssertFalse(noon.differs(from: next))
        next.air.fogColour += step * 0.6
        XCTAssertTrue(noon.differs(from: next))
        next = noon
        next.air.fogFar = 0.76
        XCTAssertTrue(noon.differs(from: next), "the rain")
        next = noon
        next.air.sun = nil
        XCTAssertTrue(noon.differs(from: next))
        next = noon
        next.beacons = [Map3DHorizonBeacon(azimuth: 3.14, distance: 6_000, luma: 0.5)]
        XCTAssertTrue(noon.differs(from: next), "a landmark came into sight")
        var turned = next
        turned.beacons[0].azimuth = -3.14
        XCTAssertFalse(next.differs(from: turned), "across the south")
        turned.beacons[0].azimuth = 3
        XCTAssertTrue(next.differs(from: turned))
        turned = next
        turned.air.fogColour.x = .nan
        XCTAssertTrue(next.differs(from: turned))
    }

    /// The city built round the target stays before the curtains all the way
    /// the eye may go until they are worked out again.
    func testTheyNeverStandInTheBuiltLand() throws {
        for distance: Float in [60, 300, 1_200, 4_000] {
            // The horizon just in sight, as photo mode and a follow view set it.
            func at(_ east: Float) -> Map3DCamera {
                var camera = camera(east: east, distance: distance)
                camera.pitch = 1.3
                return camera
            }
            let first = try made(at(0)), vertices = first.vertices
            var keeper = first.keeper
            for east in stride(from: Float(0), through: 1_600, by: 100) {
                let now = at(east)
                guard keeper.job(for: Map3DHorizonView(camera: now), at: 1, look: { look() }) == nil else {
                    XCTAssertGreaterThan(east, Float(Rings.ringSlack), "\(distance)")
                    break
                }
                let nearest = vertices.map { hypot($0.x - now.target.x, $0.z - now.target.z) }.min() ?? 0
                XCTAssertGreaterThan(nearest, Map3DGrade.edgeReach(of: now), "\(distance) \(east)")
            }
        }
    }

    func testTheStripAheadOfATrain() throws {
        let camera = camera()
        let still = Map3DHorizonView(camera: camera), north = Map3DHorizonView(camera: camera, forward: SIMD2(0, -1))
        XCTAssertNil(still.strip)
        XCTAssertEqual(try XCTUnwrap(north.strip).azimuth, 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(Map3DHorizonView(camera: camera, forward: SIMD2(1, 0)).strip).azimuth, .pi / 2, accuracy: 1e-9)
        XCTAssertGreaterThan(try XCTUnwrap(north.strip).reach, 6_000)
        XCTAssertNil(Map3DHorizonView(camera: camera, forward: .zero).strip)
        var (keeper, _) = try made(camera)
        let job = try XCTUnwrap(keeper.job(for: north, at: 1) { look() })
        let vertices = try XCTUnwrap(keeper.finished(job.run()))
        let ahead = vertices.filter { abs($0.x - camera.eye.x) < 1_000 && $0.z < camera.eye.z }
        XCTAssertFalse(ahead.isEmpty)
        XCTAssertGreaterThan(ahead.map { hypot($0.x - camera.eye.x, $0.z - camera.eye.z) }.min() ?? 0, 6_300)
        XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera, forward: SIMD2(0.1, -1)), at: 2, look: { look() }), "a slight curve")
        XCTAssertNil(keeper.job(for: still, at: 3, look: { look() }), "it stopped: they still clear it")
        XCTAssertNotNil(keeper.job(for: Map3DHorizonView(camera: camera, forward: SIMD2(1, -1)), at: 4) { look() })
    }

    // MARK: - Whose

    func testAnotherMapsWorkIsNotTaken() throws {
        var keeper = Keeper()
        XCTAssertFalse(keeper.show(nil))
        XCTAssertNil(keeper.job(for: Map3DHorizonView(camera: camera()), at: 0, look: { look() }), "a map without heights")
        XCTAssertTrue(keeper.show(Self.land()))
        let late = try XCTUnwrap(keeper.job(for: Map3DHorizonView(camera: camera()), at: 0) { look() }).run()
        XCTAssertFalse(keeper.show(Self.land()), "the same scene built again")
        XCTAssertTrue(keeper.show(Self.land(anchorX: 90_000)))
        XCTAssertNil(keeper.finished(late))
        XCTAssertFalse(keeper.holdsAny)
        // The other map's own work begins at once.
        XCTAssertNotNil(keeper.job(for: Map3DHorizonView(camera: camera()), at: 0) { look() })
        XCTAssertTrue(keeper.show(nil), "back to a made-up map")
        XCTAssertNil(keeper.land)
    }

    func testMemoryShortLetsAllGo() throws {
        var (keeper, _) = try made(camera())
        let before = keeper.generation
        // A coat of paint is on its way when it happens.
        let late = try XCTUnwrap(keeper.job(for: Map3DHorizonView(camera: camera()), at: 1) { look(18 * 60) }).run()
        keeper.letGo()
        XCTAssertGreaterThan(keeper.generation, before)
        XCTAssertFalse(keeper.holdsAny)
        XCTAssertNil(keeper.finished(late))
        XCTAssertFalse(keeper.holdsAny, "nor does the late one bring it back")
        let job = try XCTUnwrap(keeper.job(for: Map3DHorizonView(camera: camera()), at: 1) { look() })
        XCTAssertNil(job.window)
        XCTAssertFalse(job.onlyPaints)
    }

    func testMadeUpMapsAndPlacesOffTheFileHaveNone() throws {
        XCTAssertNil(Map3DHorizonLand(world: try makeWorld(), heights: Self.grid, originX: 0, originY: 0))
        // A real map's lies where the scene's own points do.
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.08, longitudeDegrees: 121.53)))
        XCTAssertNil(Map3DHorizonLand(world: world, heights: nil, originX: 0, originY: 0), "without its heights file")
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let land = try XCTUnwrap(Map3DHorizonLand(world: world, heights: Self.grid, originX: 1_024, originY: 2_048))
        XCTAssertEqual(land.region, .taiwan)
        let hill = frame.worldPosition(latitude: 25.17, longitude: 121.55)
        XCTAssertEqual(land.projection.x(longitude: 121.55), (hill.x - 1_024) / metre, accuracy: 0.5)
        XCTAssertEqual(land.projection.z(latitude: 25.17), (hill.y - 2_048) / metre, accuracy: 0.5)
        var keeper = Keeper()
        _ = keeper.show(Self.land())
        let off = Map3DHorizonView(camera: camera(east: 400_000))
        let job = try XCTUnwrap(keeper.job(for: off, at: 0) { look() })
        XCTAssertEqual(keeper.finished(job.run()), [])
        XCTAssertNil(keeper.job(for: off, at: 5, look: { look() }), "nor is it asked again and again")
        XCTAssertNotNil(keeper.job(for: Map3DHorizonView(camera: camera()), at: 6) { look() })
        // All sea: worked out, and not drawn.
        var sea = Keeper()
        _ = sea.show(Self.land())
        let offshore = Map3DHorizonView(camera: camera(east: 70_000))
        XCTAssertEqual(sea.finished(try XCTUnwrap(sea.job(for: offshore, at: 0) { look() }).run()), [])
        XCTAssertNil(sea.job(for: offshore, at: 5, look: { look(18 * 60) }))
    }

    // MARK: - What is drawn

    func testTheVerticesStandInTheScene() throws {
        let camera = camera()
        let (_, vertices) = try made(camera)
        XCTAssertTrue(vertices.allSatisfy { $0.color >> 24 == Rings.marker })
        // The cone, north (-z) of the eye.
        let top = try XCTUnwrap(vertices.max { $0.y < $1.y })
        XCTAssertEqual(top.x, camera.eye.x, accuracy: 700)
        // The slope before its top stands highest against the sky.
        XCTAssertEqual(Double(camera.eye.z - top.z), 8_000, accuracy: 1_000)
        XCTAssertEqual(top.y, 1_450, accuracy: 120)
        XCTAssertLessThan(Float(Rings.furthestPlace + 3 * Rings.ringGap) + Float(Rings.ringSlack), Float(Rings.farPlane))
    }

    /// From high up nothing stands before a curtain's foot: it ends in the
    /// fog's own colour, and its ridge keeps the mountain's.
    func testTheFootMeltsIntoTheFogSeenFromHighUp() throws {
        let light = look(), fog = Rings.packed(light.air.fogColour, push: [])
        for (height, melts) in [(Float(1_500), true), (0, false)] {
            let camera = camera(height: height)
            let (_, vertices) = try made(camera, look: light)
            let window = try XCTUnwrap(Map3DHorizonWindow(grid: Self.grid, projection: Self.land().projection, centreX: Double(camera.eye.x), centreZ: Double(camera.eye.z)))
            let rings = try XCTUnwrap(Rings(window: window, eyeX: Double(camera.eye.x), eyeY: Double(camera.eye.y), eyeZ: Double(camera.eye.z),
                                            placeMinimum: Keeper.placeMinimum(for: Map3DHorizonView(camera: camera))))
            let plain = rings.vertices(air: light.air)
            for index in vertices.indices where index % 3 != 2 { XCTAssertEqual(vertices[index].color, plain[index].color, "only the foot") }
            let nearFeet = (0..<Rings.segments).filter { !rings.columns[$0].isSea }.map { $0 * 3 + 2 }
            XCTAssertFalse(nearFeet.isEmpty)
            if melts {
                XCTAssertTrue(nearFeet.allSatisfy { vertices[$0].color == fog })
                XCTAssertTrue(nearFeet.allSatisfy { vertices[$0 - 2].color != fog })
            } else {
                XCTAssertTrue(nearFeet.allSatisfy { vertices[$0].color != fog })
            }
        }
    }

    /// The landmark's brightness the mountain stands off from: the wall's
    /// own colour in the day's light, and more of the fog the farther it is.
    func testALandmarksBrightness() throws {
        func tower(_ away: Float, _ colour: UInt32) throws -> Map3DSkylineBeacons.Placed {
            let x = 250_000 + away, corners = [(Float(0), Float(-20)), (0, 20), (500, 20), (500, -20)]
            let mesh = Map3DMesh(vertices: corners.map { Map3DVertex(Map3DPoint(x, $0.0, 180_000 + $0.1), normal: Map3DPoint(-1, 0, 0), color: colour) },
                                 indices: [0, 1, 2, 0, 2, 3])
            return try XCTUnwrap(Map3DSkylineBeacons.Placed(id: "taipei101", key: .init(column: 0, row: 0), mesh: mesh, floor: 0))
        }
        XCTAssertEqual(try tower(5_000, 0xFE00_80FF).colour, SIMD3(1, 128.0 / 255, 0))
        let camera = camera(), noon = Map3DLighting(minute: 12 * 60), night = Map3DLighting(minute: 0)
        func beacon(_ away: Float, _ colour: UInt32, _ light: Map3DLighting) throws -> Map3DHorizonBeacon? {
            Map3DHorizonLook.beacon(try tower(away, colour), lighting: light, camera: camera)
        }
        let dark = try XCTUnwrap(beacon(4_000, 0xFE40_4040, noon)), pale = try XCTUnwrap(beacon(4_000, 0xFEE0_E0E0, noon))
        XCTAssertEqual(dark.azimuth, .pi / 2, accuracy: 0.1, "east of the eye")
        XCTAssertEqual(dark.distance, 4_000, accuracy: 60)
        XCTAssertLessThan(dark.luma, pale.luma)
        XCTAssertLessThan(try XCTUnwrap(beacon(4_000, 0xFEE0_E0E0, night)).luma, pale.luma)
        let far = try XCTUnwrap(beacon(9_000, 0xFE40_4040, noon)), fog = Double(Map3DGrade.luminance(noon.fogColour))
        XCTAssertLessThan(abs(far.luma - fog), abs(dark.luma - fog))
        XCTAssertNil(try beacon(13_000, 0xFE40_4040, noon))
        XCTAssertEqual(Map3DHorizonLook(lighting: noon, region: .taiwan, landmarks: [try tower(4_000, 0xFE40_4040), try tower(13_000, 0xFE40_4040)],
                                        camera: camera).beacons, [dark])
    }

    /// Rain hides the sun; its colour goes into the fog's first.
    func testTheSunOfTheLook() {
        XCTAssertNotNil(look(17.5 * 60).air.sun)
        XCTAssertNil(look(0).air.sun)
        var rain = Map3DLighting(minute: 17.5 * 60)
        rain.weather = .rain
        let wet = Map3DHorizonLook(lighting: rain, region: .kansai, camera: camera())
        XCTAssertNil(wet.air.sun)
        XCTAssertLessThan(wet.air.fogFar, 1)
        XCTAssertEqual(wet.air.fogColour.x, Double(rain.fogColour.x))
    }

    // MARK: - The shader and the view

    func testTheShaderTellsThemApart() throws {
        let metal = try Self.source("Map3DShaders.metal")
        for line in [
            "if (in.color.a > 0.9941 && in.color.a < 0.9980) { out.lit = skylineLit; }",
            "if (in.color.a > 0.9902 && in.color.a < 0.9941) { out.lit = mountainLit; }",
            "constant float skylineLit = -1.0;", "constant float mountainLit = -2.0;",
            "static inline bool map3dIsSkyline(float lit) { return lit < -0.5 && lit > -1.5; }",
            "static inline bool map3dIsMountain(float lit) { return lit < -1.5; }",
        ] { XCTAssertTrue(metal.contains(line), line) }
        // Of the four alphas nearest whole, each is one thing only.
        let told = [252, 253, 254, 255].map { alpha -> String in
            let a = Float(alpha) / 255
            return (a > 0.9902 && a < 0.9941 ? "mountain" : "") + (a > 0.9941 && a < 0.9980 ? "skyline" : "")
        }
        XCTAssertEqual(told, ["", "mountain", "skyline", ""])
        XCTAssertEqual(Rings.marker, 253)
        // Before any light, fog or texture is worked out.
        let core = try XCTUnwrap(metal.range(of: "static inline half4 map3dShadeCore("))
        let mountain = try XCTUnwrap(metal.range(of: "if (map3dIsMountain(in.lit)) {", range: core.upperBound..<metal.endIndex))
        for later in ["bool skyline = map3dIsSkyline(in.lit);", "constexpr sampler", "map3dWeathered(", "return map3dLit("] {
            XCTAssertLessThan(mountain.lowerBound, try XCTUnwrap(metal.range(of: later, range: core.upperBound..<metal.endIndex)).lowerBound, later)
        }
        let body = metal[mountain.upperBound...].prefix { $0 != "}" }
        XCTAssertTrue(body.contains("map3dApplyIsometricInk(map3dFinish(in.color), "))
        for left in ["map3dLit", "map3dHaze", "map3dHorizonFade", "fogColor", "surfaces.sample"] { XCTAssertFalse(body.contains(left), left) }
    }

    func testTheViewDrawsThemLastBeforeTheSky() throws {
        let view = try Self.source("Map3DMetalView.swift")
        func function(_ head: String) throws -> Substring {
            let start = try XCTUnwrap(view.range(of: head), head).upperBound
            return view[start..<(try XCTUnwrap(view.range(of: "\n    }\n", range: start..<view.endIndex)).lowerBound)]
        }
        let draw = try function("override func draw(_ rect: CGRect) {")
        var at = draw.startIndex
        for step in [
            "let mountainsDrawn = below ? nil : mountainsDrawn(by: camera, at: start)",
            "if mountainsDrawn != nil { reaching.ringReach = Float(Map3DHorizonRings.farPlane) }",
            "for index in skyline {", "drawInstances(scratch.cars", "signPlan.instanceCount",
            "if let mountainsDrawn, let mountainIndices {", "encoder.setFragmentTexture(surfaces, index: 0)", "Self.bindVertices(mountainsDrawn.vertices",
            "encoder.setRenderPipelineState(skyPipeline)", "encoder.setRenderPipelineState(chunkShadowPipeline)",
        ] {
            at = try XCTUnwrap(draw.range(of: step, range: at..<draw.endIndex), step).upperBound
        }
        // The file is never read, nor a curtain worked out, on the frame's thread.
        for work in ["blockMaxima", "Map3DHorizonWindow(", "Map3DHorizonRings(", "job.run()"] { XCTAssertFalse(draw.contains(work), work) }
        XCTAssertTrue(try function("private func mountainsDrawn(").contains("await Task.detached(priority: .utility) { job.run() }.value"))
        XCTAssertEqual(view.components(separatedBy: "job.run()").count - 1, 1)
        // Its triangles once; its vertices in two buffers, neither written while the GPU reads it.
        XCTAssertEqual(view.components(separatedBy: "Map3DHorizonRings.indices").count - 1, 1)
        let fill = try function("private func fillMountains() {")
        XCTAssertTrue(fill.contains("if mountainIndices == nil {") && fill.contains("if mountainBuffers.isEmpty {"))
        XCTAssertTrue(fill.contains("$0 !== mountainsShown && $0.frames.withLock { $0 } == 0"))
        let short = try function("private func relieveMemory() {")
        XCTAssertTrue(short.contains("mountains.letGo()\n        letGoOfMountains()"))
        let go = try function("private func letGoOfMountains() {")
        for line in ["mountainBuffers = []", "mountainsShown = nil", "mountainsWaiting = nil"] { XCTAssertTrue(go.contains(line), line) }
        XCTAssertTrue(try Self.source("Map3DViewRepresentable.swift").contains("Map3DHorizonLand(world: $0.source.world, heights: $0.source.heights,"))
    }

    private static func source(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
    }
}
