import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DTrainDoorsTests: XCTestCase {
    typealias Doors = Map3DTrainDoors
    private let station = StationID(rawValue: 1)
    private let budget = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .standard)

    func testDwellAndFrameInterpolation() {
        func amount(_ now: Int64, closing: Bool = false, elapsed: Double = 0, speed: GameSpeed = .x10,
                    moving: Bool = false, distance: Float = 220, reduce: Bool = false, paused: Bool = false) -> Float {
            let times = ServiceTimes(arrival: .init(seconds: 100), exchangeEnd: now >= 108 ? .init(seconds: 115) : nil,
                                     closing: closing ? .init(seconds: 130) : nil)
            var clock = GameClock(now: .init(seconds: now), speed: speed)
            if paused { clock.pause() }
            let stop = Doors.Stop(station: station, times: times, clock: clock)
            let mode = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .standard, reduceMotion: reduce)
            return stop.openAmount(elapsed: elapsed, moving: moving, distance: distance, budget: mode)
        }
        XCTAssertEqual(amount(100), 0)
        XCTAssertEqual(amount(102), 0.15625)
        XCTAssertEqual(amount(104), 0.5)
        XCTAssertEqual(amount(104, elapsed: 0.05), amount(104, elapsed: 0.5, speed: .x1))
        XCTAssertGreaterThan(amount(104, elapsed: 0.05), 0.5)
        XCTAssertEqual(amount(104, elapsed: 1, paused: true), 0.5)
        XCTAssertEqual(amount(108), 1)
        XCTAssertEqual(amount(129), 1)
        XCTAssertEqual(amount(130, closing: true), 1)
        XCTAssertEqual(amount(134, closing: true, elapsed: 0.05), 0.5)
        XCTAssertEqual(amount(139, closing: true), 0)
        XCTAssertEqual(amount(180, closing: true), 0)
        XCTAssertEqual(amount(120, moving: true), 0)
        XCTAssertEqual(amount(120, distance: 221), 0)
        XCTAssertEqual(amount(120, reduce: true), 0)
        XCTAssertEqual(amount(120, speed: .x60), 1)
        for speed in [GameSpeed.normal, .double, .fast] { XCTAssertEqual(amount(120, speed: speed), 0) }
    }

    func testSidesUseThePlacedCarAndRejectOtherTracksAndFloors() {
        func guide(_ offset: Float, y: Float = 0, z: Float = 0) -> Map3DScene.PlatformGuide {
            .init(station: station, edge: .edge(1), line: [.init(-120, y, z), .init(120, y, z)], offset: offset)
        }
        let model = Map3DModelPack.Model(name: "", vertices: [], minimum: .zero, maximum: .zero)
        let west = Map3DPoint(-10, 0, 0), east = -west
        for reversed in [false, true] {
            for turned in [false, true] {
                let flip = reversed != turned
                let car = Map3DTrains.instance(of: model, index: 0, from: flip ? east : west, to: flip ? west : east, stripe: 0)
                func sides(_ guides: [Map3DScene.PlatformGuide]) -> Doors.Sides {
                    Doors.sides(at: .zero, transform: car.transform, guides: guides)
                }
                XCTAssertEqual(sides([guide(-2)]), flip ? .right : .left)
                XCTAssertEqual(sides([guide(2)]), flip ? .left : .right)
                XCTAssertEqual(sides([guide(-2), guide(2)]), [.left, .right])
                XCTAssertEqual(sides([guide(2, y: 5), guide(-2, z: 5)]), [])
                XCTAssertEqual(sides([]), [])
            }
        }
    }

    // MARK: - Decision 2495: pure door-side geometry engine regression & cross-platform golden parity

    /// Builds an iOS Metal 4×4 column-major car transform with explicit `left`
    /// vector in column 1 (`t[4..6]`), matching `Map3DTrains.instance`.
    private func swiftCarTransform(left: Map3DPoint, origin: Map3DPoint = .zero) -> [Float] {
        [
            1, 0, 0, 0,
            left.x, left.y, left.z, 0,
            0, 1, 0, 0,
            origin.x, origin.y, origin.z, 1,
        ]
    }

    /// Decision 2495: Spanish-solution dual platforms (both sides open on the
    /// same level) and multi-storey stacked platform exclusion (`Δy >= 1.5 m`).
    func testSpanishDualPlatformsAndStackedStoreysExclusion() {
        let model = Map3DModelPack.Model(name: "", vertices: [], minimum: .zero, maximum: .zero)
        let eastCar = Map3DTrains.instance(of: model, index: 0, from: .init(-10, 0, 0), to: .init(10, 0, 0), stripe: 0)
        let westCar = Map3DTrains.instance(of: model, index: 0, from: .init(10, 0, 0), to: .init(-10, 0, 0), stripe: 0)

        func sceneGuide(_ line: [Map3DPoint], offset: Float) -> Map3DScene.PlatformGuide {
            .init(station: station, edge: .edge(1), line: line, offset: offset)
        }

        // Same-level, same-direction Spanish-solution dual guides.
        let sameDirDual = [
            sceneGuide([.init(-120, 0, 0), .init(120, 0, 0)], offset: -2.0),
            sceneGuide([.init(-120, 0, 0), .init(120, 0, 0)], offset: 2.0),
        ]
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastCar.transform, guides: sameDirDual), [.left, .right])
        XCTAssertEqual(Doors.sides(at: .zero, transform: westCar.transform, guides: sameDirDual), [.left, .right])

        // Opposite-direction polylines representing the two faces of a Spanish station.
        let oppositeDirDual = [
            sceneGuide([.init(-120, 0, 0), .init(120, 0, 0)], offset: -2.0),
            sceneGuide([.init(120, 0, 0), .init(-120, 0, 0)], offset: -2.0),
        ]
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastCar.transform, guides: oppositeDirDual), [.left, .right])
        XCTAssertEqual(Doors.sides(at: .zero, transform: westCar.transform, guides: oppositeDirDual), [.left, .right])

        // Stacked storeys (Δy = ±5.0 m and exact ±1.5 m boundary) must be excluded.
        let stackedOnly = [
            sceneGuide([.init(-120, 5.0, 0), .init(120, 5.0, 0)], offset: -2.0),
            sceneGuide([.init(-120, -5.0, 0), .init(120, -5.0, 0)], offset: 2.0),
            sceneGuide([.init(-120, 1.5, 0), .init(120, 1.5, 0)], offset: -2.0),
            sceneGuide([.init(-120, -1.5, 0), .init(120, -1.5, 0)], offset: 2.0),
        ]
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastCar.transform, guides: stackedOnly), [])

        // Stacked upper/lower platforms alongside one same-level platform open only the same-level side.
        let mixedStoreys = [
            sceneGuide([.init(-120, 5.0, 0), .init(120, 5.0, 0)], offset: 2.0),
            sceneGuide([.init(-120, -5.0, 0), .init(120, -5.0, 0)], offset: 2.0),
            sceneGuide([.init(-120, 0.75, 0), .init(120, 0.75, 0)], offset: -2.0),
        ]
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastCar.transform, guides: mixedStoreys), .left)

        // Vertical difference strictly below 1.5 m (Δy = ±1.49 m) is accepted.
        let insideVertical = [
            sceneGuide([.init(-120, 1.49, 0), .init(120, 1.49, 0)], offset: -2.0),
            sceneGuide([.init(-120, -1.49, 0), .init(120, -1.49, 0)], offset: 2.0),
        ]
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastCar.transform, guides: insideVertical), [.left, .right])
    }

    /// Decision 2495: boundary conditions (empty guides, lateral bounds, horizontal
    /// reach, crossing angle, degenerate segments, malformed transforms, non-finite values).
    func testDoorSideBoundaryConditionsAndDefensiveGuards() {
        let eastLeft = Map3DPoint(0, 0, -1)
        let eastTransform = swiftCarTransform(left: eastLeft)
        let lineEW = [Map3DPoint(-100, 0, 0), Map3DPoint(100, 0, 0)]

        func eval(_ guides: [TrainDoorSideEngine.PlatformGuideGeometry], base: Map3DPoint = .zero, left: Map3DPoint = eastLeft) -> Doors.Sides {
            TrainDoorSideEngine.sides(at: base, left: left, guides: guides)
        }

        // Empty guides.
        XCTAssertEqual(eval([]), [])
        XCTAssertEqual(Doors.sides(at: .zero, transform: eastTransform, guides: []), [])

        // Lateral distance bounds: strictly 0.3 < |lateral| < 8.0.
        XCTAssertEqual(eval([.init(line: lineEW, offset: 0.0)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: 0.3)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: -0.3)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: 8.0)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: -8.0)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: 12.0)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: -0.31)]), .left)
        XCTAssertEqual(eval([.init(line: lineEW, offset: 0.31)]), .right)
        XCTAssertEqual(eval([.init(line: lineEW, offset: -7.99)]), .left)
        XCTAssertEqual(eval([.init(line: lineEW, offset: 7.99)]), .right)

        // Horizontal distance to guide centreline: strictly < 2.5 m.
        XCTAssertEqual(eval([.init(line: [.init(-100, 0, 2.5), .init(100, 0, 2.5)], offset: 2.0)]), [])
        XCTAssertEqual(eval([.init(line: [.init(-100, 0, -2.5), .init(100, 0, -2.5)], offset: -2.0)]), [])
        XCTAssertEqual(eval([.init(line: [.init(-100, 0, -2.49), .init(100, 0, -2.49)], offset: -2.0)]), .left)

        // Crossing angle alignment: strictly abs(across · left) > 0.8.
        let perpNS = [Map3DPoint(0, 0, -100), Map3DPoint(0, 0, 100)]
        XCTAssertEqual(eval([.init(line: perpNS, offset: -2.0)]), [])
        let diag45 = [Map3DPoint(-100, 0, -100), Map3DPoint(100, 0, 100)]
        XCTAssertEqual(eval([.init(line: diag45, offset: -2.0)]), [])
        // Exact 3-4-5 skew gives |across · left| = 4/5 = 0.8 (not strictly > 0.8).
        let exact08 = [Map3DPoint(-40, 0, -30), Map3DPoint(40, 0, 30)]
        XCTAssertEqual(eval([.init(line: exact08, offset: -2.0)]), [])
        // Gentler skew (~26.57°, cos = 2/sqrt(5) ≈ 0.8944 > 0.8) is accepted.
        let gentleSkew = [Map3DPoint(-100, 0, -50), Map3DPoint(100, 0, 50)]
        XCTAssertEqual(eval([.init(line: gentleSkew, offset: -2.0)]), .left)

        // Degenerate polylines and zero-length / vertical-only segments.
        XCTAssertEqual(eval([.init(line: [], offset: -2.0)]), [])
        XCTAssertEqual(eval([.init(line: [.zero], offset: -2.0)]), [])
        XCTAssertEqual(eval([.init(line: [.zero, .zero], offset: -2.0)]), [])
        XCTAssertEqual(eval([.init(line: [.init(0, 0, 0), .init(0, 10, 0)], offset: -2.0)]), [])
        // A degenerate zero-length prefix segment does not hide a valid segment after it.
        XCTAssertEqual(eval([.init(line: [.zero, .zero, .init(100, 0, 0)], offset: -2.0)]), .left)

        // Malformed transforms (< 7 floats) and zero/non-finite vectors must never trap.
        let validSceneGuide = [Map3DScene.PlatformGuide(station: station, edge: .edge(1), line: lineEW, offset: -2.0)]
        XCTAssertEqual(Doors.sides(at: .zero, transform: [], guides: validSceneGuide), [])
        XCTAssertEqual(Doors.sides(at: .zero, transform: [1, 0, 0, 0, 0, 0], guides: validSceneGuide), [])
        XCTAssertEqual(TrainDoorSideEngine.sides(at: .zero, left: .zero, guides: [.init(line: lineEW, offset: -2.0)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: .nan)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: .infinity)]), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: -2.0)], base: .init(.nan, 0, 0)), [])
        XCTAssertEqual(eval([.init(line: lineEW, offset: -2.0)], left: .init(0, 0, .infinity)), [])
        // Huge segment coordinates whose horizontal squared length overflows Float32 are safely skipped.
        let hugeLine = [Map3DPoint(-1e38, 0, 0), Map3DPoint(1e38, 0, 0)]
        XCTAssertEqual(eval([.init(line: hugeLine, offset: -2.0)]), [])
        // Non-finite vertex on one segment does not prevent a later valid segment on the same guide.
        let mixedNaN = [Map3DPoint(.nan, 0, 0), Map3DPoint(-100, 0, 0), Map3DPoint(100, 0, 0)]
        XCTAssertEqual(eval([.init(line: mixedNaN, offset: -2.0)]), .left)
    }

    /// Decision 2495: fixed-seed cross-platform golden case table (18 named
    /// scenarios + 64 deterministic SplitMix64 seeded cases) matched bit-for-bit
    /// by Android's `TrainDoorSideEngineTest`.
    func testCrossPlatformFixedSeedGoldenTableAndSweep() {
        struct GoldenCase {
            let id: String
            let base: Map3DPoint
            let left: Map3DPoint
            let guides: [TrainDoorSideEngine.PlatformGuideGeometry]
            let expected: Doors.Sides
        }

        let leftEast = TrainDoorSideEngine.leftVector(from: .init(-10, 0, 0), to: .init(10, 0, 0))
        let leftWest = TrainDoorSideEngine.leftVector(from: .init(10, 0, 0), to: .init(-10, 0, 0))
        let leftSouth = TrainDoorSideEngine.leftVector(from: .init(0, 0, -10), to: .init(0, 0, 10))
        let leftDiag345 = TrainDoorSideEngine.leftVector(from: .init(0, 0, 0), to: .init(30, 0, 40))
        let leftDiag51213 = TrainDoorSideEngine.leftVector(from: .init(0, 0, 0), to: .init(-50, 0, 120))
        let leftCanted8Deg = Map3DPoint(0, 0.1391731, -0.99026805)

        let cases: [GoldenCase] = [
            GoldenCase(
                id: "01_east_left_platform",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-120, 0, 0), .init(120, 0, 0)], offset: -2.0)],
                expected: .left
            ),
            GoldenCase(
                id: "02_east_right_platform",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-120, 0, 0), .init(120, 0, 0)], offset: 2.0)],
                expected: .right
            ),
            GoldenCase(
                id: "03_west_reversed_north_platform_is_right",
                base: .init(0, 0, 0),
                left: leftWest,
                guides: [.init(line: [.init(-120, 0, 0), .init(120, 0, 0)], offset: -2.0)],
                expected: .right
            ),
            GoldenCase(
                id: "04_west_reversed_south_platform_is_left",
                base: .init(0, 0, 0),
                left: leftWest,
                guides: [.init(line: [.init(-120, 0, 0), .init(120, 0, 0)], offset: 2.0)],
                expected: .left
            ),
            GoldenCase(
                id: "05_spanish_dual_same_level_same_dir",
                base: .init(12, 0, 0),
                left: leftEast,
                guides: [
                    .init(line: [.init(-100, 0, 0), .init(100, 0, 0)], offset: -1.8),
                    .init(line: [.init(-100, 0, 0), .init(100, 0, 0)], offset: 1.8),
                ],
                expected: [.left, .right]
            ),
            GoldenCase(
                id: "06_spanish_dual_opposite_guide_dirs",
                base: .init(-20, 0, 0),
                left: leftEast,
                guides: [
                    .init(line: [.init(-100, 0, 0), .init(100, 0, 0)], offset: -2.0),
                    .init(line: [.init(100, 0, 0), .init(-100, 0, 0)], offset: -2.0),
                ],
                expected: [.left, .right]
            ),
            GoldenCase(
                id: "07_stacked_upper_storey_excluded",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-120, 5.0, 0), .init(120, 5.0, 0)], offset: -2.0)],
                expected: []
            ),
            GoldenCase(
                id: "08_stacked_mixed_only_same_level_opens",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [
                    .init(line: [.init(-120, 5.0, 0), .init(120, 5.0, 0)], offset: 2.0),
                    .init(line: [.init(-120, -5.0, 0), .init(120, -5.0, 0)], offset: 2.0),
                    .init(line: [.init(-120, 0.75, 0), .init(120, 0.75, 0)], offset: -2.0),
                ],
                expected: .left
            ),
            GoldenCase(
                id: "09_parallel_adjacent_track_rejected",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-120, 0, 3.8), .init(120, 0, 3.8)], offset: -2.0)],
                expected: []
            ),
            GoldenCase(
                id: "10_southbound_east_platform_is_left",
                base: .init(0, 4.0, 15),
                left: leftSouth,
                guides: [.init(line: [.init(0, 4.0, -80), .init(0, 4.0, 80)], offset: -2.1)],
                expected: .left
            ),
            GoldenCase(
                id: "11_diagonal_3_4_5_right_island",
                base: .init(30, 8.5, 40),
                left: leftDiag345,
                guides: [.init(line: [.init(0, 8.5, 0), .init(60, 8.5, 80)], offset: 1.9)],
                expected: .right
            ),
            GoldenCase(
                id: "12_diagonal_5_12_13_spanish_polyline",
                base: .init(-25, 12.0, 60),
                left: leftDiag51213,
                guides: [
                    .init(line: [.init(0, 12.0, 0), .init(-25, 12.0, 60), .init(-55, 12.0, 120)], offset: -1.65),
                    .init(line: [.init(0, 12.0, 0), .init(-25, 12.0, 60), .init(-55, 12.0, 120)], offset: 1.65),
                ],
                expected: [.left, .right]
            ),
            GoldenCase(
                id: "13_crossing_45deg_rejected",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-100, 0, -100), .init(100, 0, 100)], offset: -2.0)],
                expected: []
            ),
            GoldenCase(
                id: "14_crossing_90deg_rejected",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(0, 0, -100), .init(0, 0, 100)], offset: 2.0)],
                expected: []
            ),
            GoldenCase(
                id: "15_slight_skew_26deg_accepted",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [.init(line: [.init(-100, 0, -50), .init(100, 0, 50)], offset: -2.2)],
                expected: .left
            ),
            GoldenCase(
                id: "16_lateral_bounds_0_3_and_8_0_rejected",
                base: .init(0, 0, 0),
                left: leftEast,
                guides: [
                    .init(line: [.init(-100, 0, 0), .init(100, 0, 0)], offset: -0.3),
                    .init(line: [.init(-100, 0, 0), .init(100, 0, 0)], offset: 8.0),
                ],
                expected: []
            ),
            GoldenCase(
                id: "17_sloped_viaduct_and_degenerate_prefix",
                base: .init(50, 11.2, 0.5),
                left: leftEast,
                guides: [.init(line: [.init(0, 10, 0), .init(0, 10, 0), .init(100, 12, 0)], offset: -2.0)],
                expected: .left
            ),
            GoldenCase(
                id: "18_canted_8deg_opens_left",
                base: .init(0, 0, 0),
                left: leftCanted8Deg,
                guides: [.init(line: [.init(-50, 0, 0), .init(50, 0, 0)], offset: -2.0)],
                expected: .left
            ),
        ]

        var fnv: UInt64 = 0xcbf29ce484222325
        func feed(_ byte: UInt8) {
            fnv = (fnv ^ UInt64(byte)) &* 0x100000001b3
        }

        for item in cases {
            let transform = swiftCarTransform(left: item.left, origin: item.base)
            let sceneGuides = item.guides.map { Map3DScene.PlatformGuide(station: station, edge: .edge(1), line: $0.line, offset: $0.offset) }
            let viaLeft = TrainDoorSideEngine.sides(at: item.base, left: item.left, guides: item.guides)
            let viaTransform = TrainDoorSideEngine.sides(at: item.base, transform: transform, guides: item.guides)
            let viaDoors = Doors.sides(at: item.base, transform: transform, guides: sceneGuides)
            XCTAssertEqual(viaLeft, item.expected, item.id)
            XCTAssertEqual(viaTransform, item.expected, item.id)
            XCTAssertEqual(viaDoors, item.expected, item.id)
            feed(viaDoors.rawValue)
        }

        // Fixed-seed SplitMix64 sweep (64 cases) over quantized Float32 geometry.
        var state: UInt64 = 0x2495_D001_51DE_CAFE
        func nextU64() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        func q(_ range: Int, shift: Int = 0) -> Float {
            let raw = Int(nextU64() % UInt64(range)) - shift
            return Float(raw) * 0.0625 // exact 1/16 m steps in binary IEEE-754
        }

        let headingPairs: [(Float, Float)] = [
            (10, 0), (-10, 0), (0, 10), (0, -10),
            (6, 8), (-6, 8), (8, -6), (-5, 12),
        ]
        var sweepRaw: [UInt8] = []
        sweepRaw.reserveCapacity(64)
        for _ in 0..<64 {
            let h = headingPairs[Int(nextU64() % UInt64(headingPairs.count))]
            let base = Map3DPoint(q(128, shift: 64), q(64, shift: 32), q(128, shift: 64))
            let left = TrainDoorSideEngine.leftVector(from: .zero, to: .init(h.0, 0, h.1))
            let guideCount = Int(nextU64() % 4) // 0..3 guides
            var guides: [TrainDoorSideEngine.PlatformGuideGeometry] = []
            for _ in 0..<guideCount {
                let gh = headingPairs[Int(nextU64() % UInt64(headingPairs.count))]
                let dx = q(96, shift: 48) // ±3.0 m
                let dy = q(96, shift: 48) // ±3.0 m (covers same-level and stacked)
                let dz = q(96, shift: 48) // ±3.0 m
                let mid = Map3DPoint(base.x + dx, base.y + dy, base.z + dz)
                let a = Map3DPoint(mid.x - gh.0 * 6, mid.y, mid.z - gh.1 * 6)
                let b = Map3DPoint(mid.x + gh.0 * 6, mid.y, mid.z + gh.1 * 6)
                let offset = q(288, shift: 144) // ±9.0 m (covers too-close, normal, too-far)
                guides.append(.init(line: [a, b], offset: offset))
            }
            let result = TrainDoorSideEngine.sides(at: base, left: left, guides: guides)
            sweepRaw.append(result.rawValue)
            feed(result.rawValue)
        }
        // All four side outcomes (empty, left, right, Spanish dual) occur in the seeded sweep.
        XCTAssertEqual(Set(sweepRaw), Set([0, 1, 2, 3]))
        XCTAssertEqual(String(fnv, radix: 16), "95f0891e400ada68")
    }

    /// A two-car high-speed train on a line of two stations, its
    /// timetable set but its service not yet started.
    private func lineOfTwo() throws -> (world: GameWorld, train: TrainID, west: StationID, east: StationID) {
        var world = try makeWorld(width: 100_000, height: 32_768, balance: 100_000_000, speed: .x10)
        let a = try world.buildTrackNode(at: .init(x: 6_400, y: 16_384))
        let b = try world.buildTrackNode(at: .init(x: 90_000, y: 16_384))
        let edge = try world.buildTrackEdge(from: a, to: b, gauge: .shinkansen)
        let west = try world.buildStation(named: "West", at: .init(x: 24_000, y: 16_896)).id
        let east = try world.buildStation(named: "East", at: .init(x: 74_000, y: 16_896)).id
        try world.addTrackPlatform(west, on: edge, from: 6_400, to: 32_000)
        try world.addTrackPlatform(east, on: edge, from: 52_000, to: 77_600)
        let train = try world.purchaseTrain(named: "HSR", as: .highSpeed).id
        try world.setTrainCars(train, to: 2)
        try world.placeTrain(train, at: .onEdge(.init(edge: edge, direction: .forward), offset: 32_000))
        try world.setTrainContinuation(train, along: [], stoppingAt: 32_000)
        try world.setTrainMovementRate(train, to: 1_024)
        try world.setTrainTimetable(train, to: [
            .init(station: west, arrival: .zero, departure: .init(minutes: 2)),
            .init(station: east, arrival: .init(minutes: 6), departure: .init(minutes: 8)),
        ])
        return (world, train, west, east)
    }

    func testPlatformAndServiceThroughFrame() throws {
        let line = try lineOfTwo()
        var world = line.world
        let train = line.train, west = line.west, east = line.east
        XCTAssertNil(TrainMotion(world: world, time: 0).runs.first?.doorStop)
        try world.startTrainService(train)
        try world.advance(ticks: 12)
        let scene = Map3DScene(world: world)
        let eye = scene.point(worldX: 38_400, worldY: 16_384, height: 640)
        let motion = TrainMotion(world: world, time: 1.2)
        let pack = Map3DModelPack.standard.withoutVertices()
        let heights = Map3DTrains.Heights(world: world)
        func frame(_ motion: TrainMotion, _ mode: Map3DMicroAnim.Budget) -> Map3DTrains.Frame {
            Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye, second: 1.2, microAnim: mode)
        }
        let normal = frame(motion, budget), pushed = frame(motion.pushing([train]), budget)
        XCTAssertTrue(normal.hasOpenDoors)
        XCTAssertEqual(normal.instances.filter { $0.doorOpening == 1 }.map(\.doorSides), [.left, .left])
        XCTAssertEqual(pushed.instances.filter { $0.doorOpening == 1 }.map(\.doorSides), [.right, .right])
        XCTAssertEqual(normal.ends.count, 2)
        XCTAssertEqual(normal.ends, frame(motion, .off).ends)
        XCTAssertFalse(frame(motion, .off).hasOpenDoors)
        let critical = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .critical, tier: .higher)
        XCTAssertFalse(frame(motion, critical).hasOpenDoors)
        let distant = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack,
                                       eye: eye + Map3DPoint(0, 300, 0), second: 1.2, microAnim: budget)
        XCTAssertFalse(distant.hasOpenDoors)
        XCTAssertFalse(distant.instances.isEmpty)
        try world.advance(ticks: 110)
        let travelling = TrainMotion(world: world, previous: motion, time: 12.2)
        XCTAssertNil(travelling.runs.first?.doorStop)
        let track = try XCTUnwrap(ManualDriveTrack(train: XCTUnwrap(world.train(id: train)), in: world, remaining: 10_000))
        XCTAssertNil(motion.driving(on: track, metres: 5).runs.first?.doorStop)

        try world.setStationSignal(east, to: true)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: .init(bounds: world.bounds), world: world)
        builder.addPlatforms(world.railwaySnapshot(), suppressed: [west: .all])
        XCTAssertTrue(builder.state.platforms.laidPlatforms.isEmpty)
        XCTAssertEqual(builder.state.platforms.guides.map(\.station), [west])
    }

    /// P1-2: a train stopped at a station beyond the scene's own region
    /// opens its doors once the chunks there are streamed in, and no
    /// longer once they are let go.
    func testStreamedChunksCarryTheirPlatformGuides() throws {
        let line = try lineOfTwo()
        var world = line.world
        let west = line.west
        try world.startTrainService(line.train)
        try world.advance(ticks: 12)
        let whole = Map3DScene(world: world)
        // A scene of the east half only: the west platform (6,400 to
        // 32,000) is not in it.
        let eastHalf = WorldRegion(minX: 52_000, minY: 0, maxX: 100_000, maxY: 32_768)
        let east = Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (eastHalf, whole.originX, whole.originY),
                              baseMap: nil, cityTiles: [], heights: nil, lineBands: nil, railways: nil, temples: nil)
        XCTAssertNil(east.platformGuides[west])
        let own = try XCTUnwrap(whole.platformGuides[west])
        let grid = Map3DStreaming(scene: whole, map: WorldRegion(bounds: world.bounds))
        let keys = Set(own.map { grid.key(of: $0.middle) })
        let chunks = Map3DScene.chunks(keys, of: grid, world: world)
        let carried = chunks.flatMap(\.platformGuides)
        XCTAssertEqual(carried.filter { $0.station == west }.count, own.count)
        for chunk in chunks {
            let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
            XCTAssertTrue(chunk.platformGuides.allSatisfy { grid.key(of: $0.middle) == key })
        }

        let eye = whole.point(worldX: 38_400, worldY: 16_384, height: 640)
        let motion = TrainMotion(world: world, time: 1.2)
        let pack = Map3DModelPack.standard.withoutVertices()
        let heights = Map3DTrains.Heights(world: world)
        func frame(in scene: Map3DScene, _ streamed: Doors.StreamedPlatforms = .init()) -> Map3DTrains.Frame {
            Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye, second: 1.2,
                              microAnim: budget, streamedPlatforms: streamed)
        }
        func opened(_ frame: Map3DTrains.Frame) -> [Doors.Sides] { frame.instances.filter { $0.doorOpening == 1 }.map(\.doorSides) }
        XCTAssertFalse(frame(in: east).hasOpenDoors)
        var streamed = Doors.StreamedPlatforms()
        streamed.place(Doors.StreamedPlatforms(chunks), at: keys)
        XCTAssertTrue(frame(in: east, streamed).hasOpenDoors)
        XCTAssertEqual(opened(frame(in: east, streamed)), [.left, .left])
        // Beside the scene's own, the same guides streamed again are not
        // counted twice, and open the same side.
        let streamedOwn = try XCTUnwrap(streamed.byStation[west])
        XCTAssertEqual(streamed.guides(of: west, besides: streamedOwn)?.count, streamedOwn.count)
        XCTAssertEqual(opened(frame(in: whole, streamed)), opened(frame(in: whole)))
        // Placed again, the guides are replaced, not added.
        streamed.place(Doors.StreamedPlatforms(chunks), at: keys)
        XCTAssertEqual(streamed.byStation[west]?.count, own.count)
        // A chunk built again with nothing there takes its guides away;
        // so does a chunk let go, or a scene that keeps none of them.
        var emptied = streamed
        emptied.place(Doors.StreamedPlatforms(), at: keys)
        XCTAssertTrue(emptied.isEmpty)
        var gone = streamed
        gone.remove(keys)
        XCTAssertFalse(frame(in: east, gone).hasOpenDoors)
        var shown = streamed
        shown.keep(only: [])
        XCTAssertTrue(shown.isEmpty)
        XCTAssertEqual(streamed.restricted(to: keys).byStation[west]?.count, own.count)
    }

    private typealias Draw = (range: Range<Int>, pose: Map3DPackedInstance)

    /// What `rig` draws of `car`, call by call; no vertex drawn twice.
    private func draws(_ rig: Doors.Rig, _ car: Map3DInstance, _ name: String) -> [Draw] {
        var out: [Draw] = []
        rig.draw(car) { out.append(($0, $1)) }
        let ranges = out.map(\.range).sorted { $0.lowerBound < $1.lowerBound }
        for (a, b) in zip(ranges, ranges.dropFirst()) { XCTAssertLessThanOrEqual(a.upperBound, b.lowerBound, name) }
        XCTAssertFalse(ranges.contains(where: \.isEmpty), name)
        return out
    }

    /// The pose `range` is drawn with: that of the one call holding it.
    private func pose(of range: Range<Int>, in draws: [Draw]) -> Map3DPackedInstance? {
        draws.first { $0.range.lowerBound <= range.lowerBound && range.upperBound <= $0.range.upperBound }?.pose
    }

    /// P1-3: a side that stays shut is drawn with the body in one call,
    /// and only the opening side's leaves move, a run sliding the same way
    /// at a time; both sides open, both move. Every triangle is drawn
    /// once, but the shut side's backing.
    func testShutSideDrawsWithTheBodyAndOnlyTheOpeningSideSlides() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        var calls = 0, before = 0
        for (index, rig) in pack.doorRigs.sorted(by: { $0.key < $1.key }) {
            let name = pack.models[index].name
            var car = Map3DInstance(model: index, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (0.2, 0.3, 0.4))
            car.doorLight = 0xffeeeeee
            car.doorOpening = 0.5
            let base = car.packed
            var pane = base
            pane.stripeRGBA = car.doorLight
            for open in [Doors.Sides.left, .right, [.left, .right]] {
                car.doorSides = open
                let drawn = draws(rig, car, name)
                let hidden = [Doors.Sides.left, .right].filter { !open.contains($0) }.reduce(0) { $0 + (rig.backings[$1]?.count ?? 0) }
                XCTAssertEqual(drawn.reduce(0) { $0 + $1.range.count }, rig.mesh.vertexCount - hidden, name)
                for side in [Doors.Sides.left, .right] where !open.contains(side) {
                    let backing = try XCTUnwrap(rig.backings[side], name)
                    XCTAssertFalse(drawn.contains { $0.range.overlaps(backing) }, name)
                }
                // What stands still: one call, and one for its panes.
                XCTAssertEqual(drawn.filter { $0.pose == base }.count, 1, name)
                XCTAssertLessThanOrEqual(drawn.filter { $0.pose == pane }.count, 1, name)
                XCTAssertEqual(pose(of: rig.body, in: drawn), base, name)
                if !rig.windows.isEmpty { XCTAssertEqual(pose(of: rig.windows, in: drawn), pane, name) }
                for side in [Doors.Sides.left, .right] where open.contains(side) {
                    let backing = try XCTUnwrap(rig.backings[side], name)
                    XCTAssertEqual(pose(of: backing, in: drawn), base, name)
                }
                for leaf in rig.leaves {
                    let moves = open.contains(leaf.side)
                    let panel = try XCTUnwrap(pose(of: leaf.vertices, in: drawn), name)
                    XCTAssertEqual(panel == base, !moves, name)
                    if !leaf.windows.isEmpty {
                        let light = try XCTUnwrap(pose(of: leaf.windows, in: drawn), name)
                        XCTAssertEqual(light == pane, !moves, name)
                        XCTAssertEqual(light.c3x, panel.c3x, name)
                        XCTAssertEqual(light.c3y, panel.c3y, name)
                    }
                }
                // The opening side's leaves, a run at a time, each run's
                // leaves sliding the same way.
                let runs = rig.groups.filter { open.contains($0.side) }
                XCTAssertEqual(drawn.filter { $0.pose != base && $0.pose != pane }.count,
                               runs.reduce(0) { $0 + 1 + ($1.windows.isEmpty ? 0 : 1) }, name)
                for run in runs {
                    let members = rig.leaves.filter { $0.side == run.side && run.vertices.contains($0.vertices.lowerBound) }
                    XCTAssertFalse(members.isEmpty, name)
                    XCTAssertTrue(members.allSatisfy { $0.travel == run.travel }, name)
                    XCTAssertEqual(members.reduce(0) { $0 + $1.vertices.count }, run.vertices.count, name)
                }
                guard open != [.left, .right] else { continue }
                calls += drawn.count
                // Before: the body, the backing, the panes, and each leaf
                // of both sides with its pane, one call each.
                before += 3 + rig.leaves.reduce(0) { $0 + 1 + ($1.windows.isEmpty ? 0 : 1) }
            }
        }
        XCTAssertGreaterThan(before, 0)
        XCTAssertLessThan(Double(calls), 0.75 * Double(before))
    }

    private func area(_ vertices: [Map3DVertex]) -> Double {
        var area = 0.0
        for i in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[i].position
            area += Double((vertices[i + 1].position - a).cross(vertices[i + 2].position - a).length) / 2
        }
        return area
    }

    func testAllNearCarsPartitionOnlyPassengerDoorsAndKeepBounds() throws {
        let pack = Map3DModelPack.standard
        let keys = ["n700s", "n700st", "series700", "highSpeed", "kyushu800", "kyushu787",
                    "kyushu815", "kyushu883", "kyushu885", "kyushuKiha185", "kyushuKiha200", "kyushuKiha220", "keikyuNew1000"]
            + Self.studioFleet
        // Decision 1342: the Airport MRT express's baggage car, its tail,
        // has no passenger door; decision 1353: nor have the hauled
        // sets' locomotives and the CT273's tender.
        let expected = pack.models.filter {
            keys.contains(String($0.name.split(separator: "-").dropFirst().first ?? "")) && $0.name.hasPrefix("set-")
                && !Self.noPassengerDoor.contains($0.name)
        }
        XCTAssertEqual(Set(expected.map(\.name)), Set(Doors.definitions.keys))
        XCTAssertEqual(Set(pack.doorRigs.keys.map { pack.models[$0].name }), Set(Doors.definitions.keys))
        var singles = 0, doubles = 0, crew = 0
        for (index, rig) in pack.doorRigs {
            let model = pack.models[index], name = model.name, v = rig.mesh.vertices
            let doors = try XCTUnwrap(Doors.definitions[name])
            let body = Array(v[rig.body]) + rig.leaves.flatMap { v[$0.vertices] }
            XCTAssertEqual(area(body), area(model.vertices), accuracy: 0.0001, name)
            let panes = pack.lights[index]?.windows.map { pack.models[$0].vertices } ?? []
            let windows = Array(v[rig.windows]) + rig.leaves.flatMap { v[$0.windows] }
            XCTAssertEqual(area(windows), area(panes), accuracy: 0.0001, name)
            XCTAssertEqual(rig.backings.count, 2, name)
            for (side, range) in rig.backings {
                XCTAssertGreaterThanOrEqual(range.count, 6)
                XCTAssertTrue(v[range].allSatisfy { $0.color == Map3DPalette.dark && $0.position.length.isFinite })
                XCTAssertEqual(v[range.lowerBound].ny, side == .left ? 1 : -1, accuracy: 0.001)
            }
            var position = 0
            for door in doors {
                for sign: Float in [1, -1] where door.side == 0 || door.side == sign {
                    let range = door.triangles(side: sign)
                    let source = range.isEmpty ? (0..<model.triangleCount).filter { i in
                        model.vertices[3 * i].y * sign > 0 && model.vertices[3 * i..<3 * i + 3].allSatisfy { door.contains($0.position) }
                    } : Array(range)
                    XCTAssertFalse(source.isEmpty, name)
                    let original = source.flatMap { model.vertices[3 * $0..<3 * $0 + 3] }
                    if door.crew {
                        crew += 1
                        XCTAssertTrue(Set(original).isSubset(of: Set(v[rig.body])), name)
                        continue
                    }
                    let width = door.x.upperBound - door.x.lowerBound
                    let double = name.hasPrefix("set-meitetsu2000-") || (!Doors.singleLeaf(name) && width >= 1.15)
                    let mid = (door.x.upperBound + door.x.lowerBound) / 2
                    let travels: [Float] = double ? [0.42 * width, -0.42 * width] : [(mid >= 0 ? -1 : 1) * min(0.85 * width, 0.72)]
                    if double { doubles += 1 } else { singles += 1 }
                    var moved: [Map3DVertex] = []
                    for travel in travels {
                        let leaf = try XCTUnwrap(rig.leaves.dropFirst(position).first, name)
                        XCTAssertEqual(leaf.side, sign > 0 ? .left : .right, name)
                        XCTAssertEqual(leaf.travel, travel, accuracy: 0.0001, name)
                        XCTAssertFalse(leaf.vertices.isEmpty, name)
                        XCTAssertTrue(v[leaf.vertices].allSatisfy {
                            $0.y * sign > 0 && $0.x + travel >= model.minimum.x && $0.x + travel <= model.maximum.x
                        }, name)
                        if double {
                            // No triangle may bridge a double door’s seam.
                            for range in [leaf.vertices, leaf.windows] {
                                XCTAssertTrue(v[range].allSatisfy { travel > 0 ? $0.x >= mid : $0.x <= mid }, name)
                            }
                        }
                        moved += v[leaf.vertices]
                        position += 1
                    }
                    XCTAssertEqual(area(moved), area(original), accuracy: 0.0001, name)
                    XCTAssertTrue(Set(original).isSubset(of: Set(moved)), name)
                }
            }
            XCTAssertEqual(position, rig.leaves.count, name)
        }
        XCTAssertGreaterThan(min(singles, doubles, crew), 0)
    }

    func testKyushu800SlidesEachWholeWindowTowardTheCarCentre() throws {
        let pack = Map3DModelPack.standard
        let index = try XCTUnwrap(pack.index(of: "set-kyushu800-car"))
        let rig = try XCTUnwrap(pack.doorRigs[index])
        for side in [Doors.Sides.left, .right] {
            let leaves = rig.leaves.filter { $0.side == side }
            // The wide rear door is still a single panel with one window.
            XCTAssertEqual(leaves.count, 2)
            for leaf in leaves {
                let panel = rig.mesh.vertices[leaf.vertices]
                let mid = (try XCTUnwrap(panel.map(\.x).min()) + XCTUnwrap(panel.map(\.x).max())) / 2
                XCTAssertEqual(leaf.travel, mid < 0 ? 0.72 : -0.72, accuracy: 0.0001)
                let glass = rig.mesh.vertices[leaf.windows]
                XCTAssertTrue(glass.contains { $0.x < mid } && glass.contains { $0.x > mid })
            }
        }
    }

    func test700SeriesJambsFollowOnlyTheOpeningPerimeter() throws {
        let pack = Map3DModelPack.standard
        for (index, rig) in pack.doorRigs {
            let name = pack.models[index].name
            guard name.hasPrefix("set-highSpeed-") || name.hasPrefix("set-series700-") else { continue }
            let doors = try XCTUnwrap(Doors.definitions[name]).filter { !$0.crew }
            let vertices = rig.mesh.vertices
            for range in rig.backings.values {
                var perimeter: Float = 0
                // A fixed wall across the face of a recessed door draws a dark line.
                // Both ends of every jamb must be on the same outer edge.
                for i in stride(from: range.lowerBound, to: range.upperBound, by: 6) {
                    let a = vertices[i], b = vertices[i + 1]
                    if abs(a.ny) > 0.99 { continue } // Back plate
                    let outer = doors.contains { door in
                        (a.x == b.x && (a.x == door.x.lowerBound || a.x == door.x.upperBound)) ||
                        (a.z == b.z && (a.z == door.z.lowerBound || a.z == door.z.upperBound))
                    }
                    XCTAssertTrue(outer, name)
                    perimeter += abs(a.x - b.x) + abs(a.z - b.z)
                }
                let expected = doors.reduce(Float.zero) { sum, d in
                    sum + 2 * (d.x.upperBound - d.x.lowerBound + d.z.upperBound - d.z.lowerBound)
                }
                XCTAssertEqual(perimeter, expected, accuracy: 0.001, name)
            }
        }
    }

    func testPocketDoorsRecessBeforeSlidingOnEitherSide() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        let families = ["kyushu800", "highSpeed", "n700st", "n700s", "n700a", "kyushuN700", "series700", "n700sKamome", "shinkansen500",
                        Map3DTEMU2000.key]
        var covered: Set<String> = []
        for (index, rig) in pack.doorRigs {
            let name = pack.models[index].name
            guard let family = families.first(where: { name.hasPrefix("set-\($0)-") }) else {
                XCTAssertFalse(rig.slidesInside, name)
                continue
            }
            covered.insert(family)
            var car = Map3DInstance(model: index, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (0, 0, 0))
            car.doorLight = 0xffeeeeee
            for side in [Doors.Sides.left, .right, [.left, .right]] {
                car.doorSides = side
                for amount: Float in [0, 0.0125, 0.025, 0.5, 1] {
                    car.doorOpening = amount
                    let drawn = draws(rig, car, name)
                    for leaf in rig.leaves {
                        let panel = try XCTUnwrap(pose(of: leaf.vertices, in: drawn), name)
                        let opening = side.contains(leaf.side)
                        let depth: Float = !opening || amount == 0 ? 0 : (amount < 0.025 ? 0.02 : 0.04)
                        let slide = opening && amount > 0.025 ? leaf.travel * amount : 0
                        XCTAssertEqual(panel.c3x, slide, accuracy: 0.0001, name)
                        XCTAssertEqual(panel.c3y, leaf.side == .left ? -depth : depth, accuracy: 0.0001, name)
                        if !leaf.windows.isEmpty {
                            let pane = try XCTUnwrap(pose(of: leaf.windows, in: drawn), name)
                            XCTAssertEqual(pane.c3x, panel.c3x, name)
                            XCTAssertEqual(pane.c3y, panel.c3y, name)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(covered, Set(families))
    }

    func testNightPanesTravelWithTheirLeafAfterUpload() throws {
        var pack = Map3DModelPack.standard
        let index = try XCTUnwrap(pack.index(of: "set-kyushu815-head"))
        let count = try XCTUnwrap(pack.doorRigs[index]).mesh.vertexCount
        let slim = pack.withoutVertices()
        XCTAssertEqual(slim.doorRigs[index]?.mesh.vertices.count, 0)
        XCTAssertEqual(slim.doorRigs[index]?.mesh.vertexCount, count)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let mapped = try XCTUnwrap(pack.mapDoorVertices(in: directory))
        XCTAssertEqual(mapped.file.count, pack.doorRigs.count)
        XCTAssertTrue(pack.doorRigs.values.allSatisfy { $0.mesh.vertices.isEmpty })
        let slot = try XCTUnwrap(mapped.slots[index])
        XCTAssertEqual(mapped.file.vertices(of: slot).count, count)
        let rig = try XCTUnwrap(pack.doorRigs[index])
        XCTAssertTrue(rig.mesh.vertices.isEmpty)
        var unavailable = Map3DModelPack.standard
        XCTAssertNil(unavailable.mapDoorVertices(in: URL(fileURLWithPath: #filePath)))
        XCTAssertTrue(unavailable.doorRigs.isEmpty)
        XCTAssertEqual(unavailable.models[index].vertexCount, pack.models[index].vertexCount)
        var car = Map3DTrains.instance(of: pack.models[index], index: index, from: .init(-10, 0, 0), to: .init(10, 0, 0), stripe: 0)
        let closed = car.packed
        car.doorSides = .left
        car.doorOpening = 0.5
        XCTAssertEqual(car.packed, closed)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        var frame = Map3DTrains.Frame()
        frame.instances = [car]
        Map3DTrainLights.add(to: &frame, pack: pack, lights: 1)
        XCTAssertEqual(frame.instances.count, 1)
        let drawn = draws(rig, frame.instances[0], "set-kyushu815-head")
        let left = try XCTUnwrap(rig.backings[.left]), right = try XCTUnwrap(rig.backings[.right])
        XCTAssertNotNil(pose(of: left, in: drawn))
        XCTAssertFalse(drawn.contains { $0.range.overlaps(right) })
        XCTAssertTrue(rig.leaves.contains { $0.side == .left && !$0.windows.isEmpty })
        for leaf in rig.leaves {
            let panel = try XCTUnwrap(pose(of: leaf.vertices, in: drawn))
            if leaf.side == .left {
                XCTAssertEqual(panel.c3x, closed.c3x + closed.c0x * leaf.travel * 0.5, accuracy: 0.0001)
                XCTAssertEqual(panel.c3z, -0.018, accuracy: 0.0001)
            } else {
                XCTAssertEqual(panel, closed)
            }
            if !leaf.windows.isEmpty {
                let light = try XCTUnwrap(pose(of: leaf.windows, in: drawn))
                XCTAssertNotEqual(light.stripeRGBA, panel.stripeRGBA)
                XCTAssertEqual(light.c3x, panel.c3x)
                XCTAssertEqual(light.c3z, panel.c3z)
            }
        }
    }

    /// Decision 1342: the sets whose cars open the doors of
    /// ``Map3DTrainDoorTable`` (and the N700S Kamome's own).
    static let studioFleet = ["metroC381", "n700sKamome", "emu800", "emu900", "emu700", "emu3000", "taoyuanAirport1000",
                              "taoyuanAirport2000", "mtrSouthIslandLine", "MONORAIL", "jrWest223", "jrWest225",
                              "jrWest323", "jrWest281", "jrWest271", "osakaMetro30000", "hankyu2300", "hanshin1000",
                              // Decision 1347: the green tram, its cars two sections each.
                              "greenTram"]
        + phase2B + kansaiWave3 + [Map3DNankai8300.key, Map3DHankyu8000.key, Map3DHankyu9000.key, Map3DKitaOsaka8000.key, Map3DHankyu1300.key, Map3DOsakaMetro25.key, Map3DKintetsu9020.key, Map3DHanshin8000.key, Map3DOsakaMetro20.key, Map3DOsakaMetro30000A.key] + kitaOsakaHanshin + osakaMetro22And23
        + [Map3DJRCentral313.key, Map3DJRCentral315.key, Map3DNagoyaN1000.key, Map3DNagoya5050.key, Map3DNagoya2000.key, Map3DAonami1000.key, Map3DKintetsu5200.key, Map3DKintetsu2610.key, Map3DMeitetsu2000.key, Map3DMeitetsu3500.key]
        + [Map3DMeitetsu2200.key]
        + [Map3DJREastE235.key, Map3DJREastE2331000.key, Map3DJREastE2330.key, Map3DJREastE2333000.key]
        + [Map3DTokyoMetro1000.key, Map3DTokyoMetro2000.key]
        + [Map3DKeio5000.key, Map3DKeikyu2100.key, Map3DOdakyu5000.key, Map3DTokyu2020.key]
        + [Map3DKyushuKawasemiYamasemi.key]
        + [Map3DKyushu783.key]
        // Decision 2306: the Taroko.
        + [Map3DTEMU1000.key]
        + [Map3DKeihan3000.key]
        + [Map3DKeihan13000.key]
        + [Map3DNankai12000.key]
        + [Map3DN700A.key, Map3DKagoshimaTram9500.key, Map3DKumamotoTram1200.key, Map3DNagasakiTram300.key, Map3DKyushu305.key]
        // Decision 2239: Hong Kong's urban line train.
        + [Map3DMTRUrbanLine.key]
        // Decision 2251: and its East Rail line train.
        + [Map3DMTREastRailLine.key]
        // Decision 2292: and its airport railway's two.
        + [Map3DMTRAirportLine.expressKey, Map3DMTRAirportLine.tungChungKey]
        // Decision 2310: the Finnish intercity behind either locomotive.
        + [Map3DFinlandSr2.key, Map3DFinlandSr3.key]
        // Decision 2276: the Kyushu Shinkansen's N700.
        + [Map3DKyushuN700.key]
        // Decision 2301: the Puyuma.
        + [Map3DTEMU2000.key]
        // Decision 2347: the Finnish night train behind either locomotive.
        + finlandNight
        // Decision 2450: Evi, on the Alishan Forest Railway.
        + [Map3DAlishanEvi.key]

    /// Decision 2347: the Finnish night train's two sets.
    static let finlandNight = [Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key]

    /// Decision 1458: the eight Kansai cars of wave 3.
    static let kansaiWave3 = ["osakaMetro400", "osakaMetro66", "jrWest321", "jrWest207", "kintetsu5820", "kintetsu8A",
                              "hankyu1000", "kyotoSubway20"]

    /// Decision 1462: the Kita-Osaka 9000 and the Hanshin 5700.
    static let kitaOsakaHanshin = ["kitaOsaka9000", "hanshin5700"]

    /// Decision 1464: the Osaka Metro 22 and 23 series.
    static let osakaMetro22And23 = [Map3DOsakaMetro22.key, Map3DOsakaMetro23.key]

    /// Decision 1353: the sets of the second stage's 2B.
    static let phase2B = ["keihan8000", "kintetsu80000", "nankai50000", "shinkansen500", "kyushuTamatebako",
                          "kyushuYufuinNoMori", "kyushuAsoboy", "dieselExpress", "dieselRailcar"]
        + hauled + ["pushPull", "pushPullE1000", "BLUE", "danhaiLRT", "ankengLRT", "klrtCAF", "klrtCitadis",
                    "nagasakiTram3000", "nagasakiTram5000", "nagasakiTram6000",
                    "kagoshimaTram1000", "kagoshimaTram7500", "kagoshimaTram7000", "wenhuVAL256", "wenhu370"]

    /// Decision 1353: the sets of the Chu-Kuang coach behind a locomotive.
    static let hauled = ["E200CK", "E500CK", "R100CK", "R200CK", "STAR", "MINGRI", "SUMMER"]

    /// The cars of these sets with no door the passengers use: the Airport
    /// MRT express's baggage car (decision 1342) and Hong Kong's Airport
    /// Express's (decision 2292), the locomotives at the
    /// head of the hauled, push-pull and Blue Train sets and the CT273's
    /// tender (decision 1353), and the Finnish intercity's (decision 2310)
    /// and Evi's (decision 2450).
    static let noPassengerDoor: Set<String> = Set((hauled + ["pushPull", "pushPullE1000", Map3DFinlandSr2.key, Map3DFinlandSr3.key, "BLUE", Map3DAlishanEvi.key]).map { "set-\($0)-head" })
        .union(["set-taoyuanAirport2000-tail", "set-mtrAirportExpress-tail", "set-SUMMER-tender"])
        // Decision 2347: of the night train only the sleeping cars' doors open.
        .union(finlandNight.flatMap { key in ["head", "panto", "fourth", "centre", "tail"].map { "set-\(key)-\($0)" } })

    /// Decision 1342: each door of the table is its run of triangles, all
    /// on its wall and within its outline, the outline their very bounds
    /// (a new round of a mesh whose triangles move turns this red), the
    /// runs of one car apart; and every mesh of the table some car's.
    func testStudioDoorRangesAreTheirMeshesDoors() throws {
        let pack = Map3DModelPack.standard
        var used: Set<String> = []
        var doors = 0
        for key in Self.studioFleet {
            let names = Doors.definitions.keys.filter { $0.hasPrefix("set-\(key)-") }
            XCTAssertFalse(names.isEmpty, key)
            for name in names {
                let model = try XCTUnwrap(pack.index(of: name).map { pack.models[$0] }, name)
                var taken = IndexSet()
                for door in try XCTUnwrap(Doors.definitions[name]) {
                    let range = door.triangles(side: door.side)
                    XCTAssertTrue(door.triangles(side: -door.side).isEmpty, name)
                    XCTAssertFalse(range.isEmpty, name)
                    XCTAssertLessThanOrEqual(range.upperBound, model.triangleCount, name)
                    XCTAssertFalse(taken.intersects(integersIn: range), name)
                    taken.insert(integersIn: range)
                    let corners = model.vertices[3 * range.lowerBound..<3 * range.upperBound]
                    XCTAssertTrue(corners.allSatisfy { door.contains($0.position, margin: 0.0005) }, name)
                    XCTAssertEqual(try XCTUnwrap(corners.map(\.x).min()), door.x.lowerBound, accuracy: 0.0005, name)
                    XCTAssertEqual(try XCTUnwrap(corners.map(\.x).max()), door.x.upperBound, accuracy: 0.0005, name)
                    XCTAssertEqual(try XCTUnwrap(corners.map(\.z).min()), door.z.lowerBound, accuracy: 0.0005, name)
                    XCTAssertEqual(try XCTUnwrap(corners.map(\.z).max()), door.z.upperBound, accuracy: 0.0005, name)
                    doors += 1
                }
            }
        }
        for (mesh, meshDoors) in Map3DTrainDoorTable.doors {
            // Some car's doors are the mesh's, as they are or turned round;
            // decision 1347: or a run of them, their triangles after the
            // front section's (the green tram's cars, two sections each).
            let mine: [[Range<Int>]] = meshDoors.map { [$0.left, $0.right] }
            let found = Doors.definitions.values.contains { car in
                let asTheyAre: [[Range<Int>]] = car.map { [$0.left, $0.right] }
                let turned: [[Range<Int>]] = car.map { [$0.right, $0.left] }
                return Self.holds(asTheyAre, mine) || Self.holds(turned, mine)
            }
            XCTAssertTrue(found, mesh)
            used.insert(mesh)
        }
        // Decision 1353: and 2B's 53 (the light rail's halves two each)
        // and their roles' 314; plus decision 1347's 3 meshes and 24 doors;
        // decision 1458: and the Kansai wave 3's 26 meshes and their
        // roles' 248; decision 1461: the Nankai 8300's 2 meshes and its
        // three roles' 24; decision 1462: and the Kita-Osaka 9000's and
        // decision 1462: and the Kita-Osaka 9000's and
        // the Hanshin 5700's 5 meshes and their roles' 48; decision 1464:
        // and the Osaka Metro 22 and 23 series's 4 meshes and their roles' 48;
        // decision 1465: and the Hankyu 8000 series's 4 meshes and 24 doors;
        // decision 1466: and the Hankyu 9000 series's 4 meshes and 24 doors;
        // decision 1467: and the Kita-Osaka 8000 series's 2 meshes and 24 doors;
        // decision 1468: and the Hankyu 1300 series's 3 meshes and 24 doors;
        // decision 1469: and the Osaka Metro 25 series's 2 meshes and 24 doors;
        // decision 1470: and the Kintetsu 9020 series's 2 meshes and 16 doors;
        // decision 1473: and the Hanshin 8000 series's 2 meshes and 24 doors;
        // decision 1474: and the Osaka Metro 30000A series's 2 meshes and 24 doors;
        // decision 1475: and the Osaka Metro 20 series's 2 meshes and 24 doors;
        // decision 1550: the 315 series adds 3 meshes and 4 roles of 6 doors;
        // decision 1551: the N1000 adds 2 meshes and 6 doors each on head, car and tail;
        // decision 1552: the Nagoya 2000 adds 2 meshes and 6 doors for each of 3 roles;
        // decision 1553: the Aonami 1000 adds 2 meshes and 6 doors on each of four roles;
        // decision 1554: the Kintetsu 5200 adds 2 meshes and 6 doors for each of four roles;
        // decision 1555: and Mu-Sky's 4 meshes and 16 doors;
        // decision 1567: the 313 series adds 4 meshes and 6 roles of 6 doors;
        // decision 1587: the 5050 adds 2 meshes and 6 doors each on head, car and tail;
        // decision 1600: the Meitetsu 3500 adds 2 meshes and 5 roles of 6 doors;
        // decision 1588: the Kintetsu 2610 adds 4 meshes and 8 doors on each of four roles;
        // decision 1602: the 2200 series adds 5 meshes, 4 doors each on head and
        // fourth and 6 each on car, panto and tail;
        // decision 1691: the E235 series 0 adds 3 meshes and 8 doors on each of four roles;
        // decision 1695: the E233 series 1000 adds 3 meshes and 8 doors on each of four roles;
        // decision 1696: the E233-0 adds 4 meshes, 8 doors each on head, car,
        // panto and tail and 4 each on centre and fourth (the Green car);
        // decision 1697: the E233-3000 adds 4 meshes, 8 doors on each of six roles
        // and 4 on each of the two Green Car roles;
        // decision 1710: the Tokyo Metro 1000 adds 2 meshes and 6 doors on each of three roles;
        // decision 1718: the Tokyo Metro 2000 adds 2 meshes and 6 doors on each of three roles;
        // decision 1726: the Keio 5000 adds 3 meshes and 8 doors on each of four roles;
        // decision 1733: the Keikyu 2100 adds 3 meshes and 4 doors on each of four roles;
        // decision 1742: the Odakyu 5000 adds 3 meshes and 8 doors on each of four roles;
        // decision 1757: the Tokyu 2020 adds 4 meshes and 8 doors on each of five roles;
        // decision 1773: JR Kyushu's Kawasemi Yamasemi adds 2 meshes and 2 doors on each of two roles.
        // decision 1793: JR Kyushu's 783 series Hyper Saloon adds 4 meshes and 2 centre doors on each of four roles.
        // decision 1810: Keihan's 3000 series adds 4 meshes, 6 doors on each of four ordinary roles and 2 on each of two Premium Car roles.
        // decision 1813: Keihan's 13000 series adds 3 meshes and 6 doors on each of four roles.
        // decision 1817: Nankai's 12000 series adds 3 meshes and 2 single-leaf doors on each of four roles.
        // decision 1843: the five-train pack adds 9 meshes and 16 roles / 76 doors
        // (N700A 6 roles / 20 doors; Kagoshima 9500, Kumamoto 1200 and Nagasaki 300 each 2 roles / 8 doors; JR Kyushu 305 4 roles / 32 doors).
        // decision 2239: Hong Kong's urban line train adds 3 meshes and 10 doors on each of four roles.
        // decision 2245: the Taipei Metro C381 adds 3 meshes and 4 roles of 8 doors.
        // decision 2251: its East Rail line train adds 4 meshes, 10 doors on each of five roles and 4 on the first class car.
        // decision 2276: the Kyushu N700 adds 3 meshes, 6 doors on each cab car (2 of them crew doors) and 4 on each of four roles.
        // decision 2292: Hong Kong's airport railway adds 6 meshes, 4 doors on each of the Airport Express's three roles
        // and 10 on each of the Tung Chung line's four.
        // decision 2301: the TEMU2000 adds 3 meshes and 4 doors on each of six roles.
        // decision 2306: the TEMU1000 adds 3 meshes and 4 doors on each of four roles.
        // decision 2310: the Finnish intercity adds 2 meshes and 4 doors on the coach and the control car of each of its two sets.
        // decision 2347: the Finnish sleeping car adds 1 mesh and 2 doors on each of the night train's two sets.
        // decision 2450: Evi adds 2 meshes and 2 doors on each of two roles.
        XCTAssertEqual(used.count, 286)
        XCTAssertEqual(doors, 2436)
    }

    /// Decision 1347: whether `car`'s doors (each its left and right
    /// triangles) hold `mesh`'s one after another, all moved by the same
    /// number of triangles (none, for a car that is its mesh).
    static func holds(_ car: [[Range<Int>]], _ mesh: [[Range<Int>]]) -> Bool {
        guard let own = mesh.first?.first(where: { !$0.isEmpty }), car.count >= mesh.count else { return false }
        for start in 0...(car.count - mesh.count) {
            let run = Array(car[start ..< start + mesh.count])
            guard let at = run[0].first(where: { !$0.isEmpty }) else { continue }
            let offset = at.lowerBound - own.lowerBound
            var same = true
            for (a, b) in zip(run.joined(), mesh.joined()) where a.isEmpty != b.isEmpty
                || (!a.isEmpty && (a.lowerBound - offset != b.lowerBound || a.count != b.count)) {
                same = false
            }
            if same { return true }
        }
        return false
    }

    /// Decision 1342: cars a set turns round open their doors turned
    /// round, and cars that keep no door the passengers use open none.
    func testStudioRolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mirrored(_ name: String) throws -> [ClosedRange<Float>] {
            try xs(name).map { -$0.upperBound ... -$0.lowerBound }
        }
        // The EMU3000's tenth car is its seventh turned round, its tail its head.
        XCTAssertEqual(try xs("set-emu3000-ep10"), try mirrored("set-emu3000-ep7"))
        XCTAssertEqual(try xs("set-emu3000-tail"), try mirrored("set-emu3000-head"))
        XCTAssertEqual(try xs("set-emu3000-et"), try xs("set-emu3000-car"))
        XCTAssertEqual(try xs("set-emu800-centreBack"), try mirrored("set-emu800-centre"))
        XCTAssertEqual(try xs("set-emu900-fourthBack"), try mirrored("set-emu900-panto"))
        XCTAssertEqual(try xs("set-hanshin1000-centre").count, try xs("set-hanshin1000-fourth").count)
        // The 271's middle car runs turned round.
        XCTAssertEqual(try xs("set-jrWest271-car"),
                       try XCTUnwrap(Map3DTrainDoorTable.doors["jr-west-271-mid"]).map { -$0.x.upperBound ... -$0.x.lowerBound })
        // A turned car's left wall is its mesh's right.
        let head = try XCTUnwrap(table["set-emu3000-head"]), tail = try XCTUnwrap(table["set-emu3000-tail"])
        XCTAssertEqual(head.map(\.left), tail.map(\.right))
        XCTAssertEqual(head.map(\.side), tail.map { -$0.side })
        // The Airport MRT: the cab cars' crew doors stay shut, the baggage car's all.
        XCTAssertNil(table["set-taoyuanAirport2000-tail"])
        for key in ["taoyuanAirport1000", "taoyuanAirport2000"] {
            XCTAssertEqual(try XCTUnwrap(table["set-\(key)-head"]).filter(\.crew).count, 2, key)
            XCTAssertTrue(try XCTUnwrap(table["set-\(key)-car"]).allSatisfy { !$0.crew }, key)
        }
        XCTAssertEqual(try XCTUnwrap(table["set-taoyuanAirport1000-tail"]).filter(\.crew).count, 2)
    }

    /// Decision 1353: 2B's cars turn round with their sets, the coaches
    /// behind a locomotive open and the locomotive does not, crew doors
    /// stay shut, a light rail train's halves open their own doors, and
    /// each door splits as wide as it is (the Blue Train's as one leaf).
    func testPhase2BRolesCrewDoorsAndLeaves() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [ClosedRange<Float>] {
            try XCTUnwrap(Map3DTrainDoorTable.doors[name], name).map(\.x)
        }
        func mirrored(_ ranges: [ClosedRange<Float>]) -> [ClosedRange<Float>] { ranges.map { -$0.upperBound ... -$0.lowerBound } }
        // The Rapi:t's cars 4 and 5 and its Super Seat car, the 500's car
        // 7 and the tails run turned round; the 500's car 6 does not.
        XCTAssertEqual(try xs("set-nankai50000-centre"), mirrored(try mesh("nankai-50000-mid")))
        XCTAssertEqual(try xs("set-nankai50000-fourth"), mirrored(try mesh("nankai-50000-mid-panto")))
        XCTAssertEqual(try xs("set-nankai50000-tail"), mirrored(try mesh("nankai-50000-cab-super")))
        XCTAssertEqual(try xs("set-shinkansen500-fourth"), mirrored(try mesh("shinkansen-500-mid-panto-car7")))
        XCTAssertEqual(try xs("set-shinkansen500-centre"), try mesh("shinkansen-500-mid-car6"))
        XCTAssertEqual(try xs("set-keihan8000-tail"), mirrored(try mesh("keihan-8000-cab")))
        XCTAssertEqual(try xs("set-dieselRailcar-tail"), mirrored(try xs("set-dieselRailcar-single")))
        // The hauled sets: the coaches, the last one facing forward too,
        // and not the locomotive (or the tender).
        for key in Self.hauled {
            XCTAssertEqual(try xs("set-\(key)-tail"), try xs("set-\(key)-car"), key)
        }
        for name in Self.noPassengerDoor { XCTAssertNil(table[name], name) }
        // The Yufuin no Mori's cab cars keep their two crew doors shut.
        for role in ["head", "tail"] {
            XCTAssertEqual(try XCTUnwrap(table["set-kyushuYufuinNoMori-\(role)"]).filter(\.crew).count, 2, role)
        }
        for role in ["car", "centre"] {
            XCTAssertTrue(try XCTUnwrap(table["set-kyushuYufuinNoMori-\(role)"]).allSatisfy { !$0.crew }, role)
        }
        // A light rail train's front half opens the doors ahead of its
        // middle, its back half those behind.
        for key in ["danhaiLRT", "ankengLRT", "klrtCAF", "klrtCitadis"] {
            let head = try XCTUnwrap(table["set-\(key)-head"], key), tail = try XCTUnwrap(table["set-\(key)-tail"], key)
            XCTAssertEqual(head.count, 4, key)
            XCTAssertEqual(tail.count, 4, key)
            XCTAssertTrue(head.allSatisfy { $0.x.lowerBound > 0 }, key)
            XCTAssertTrue(tail.allSatisfy { $0.x.upperBound < 0 }, key)
        }
        let pack = Map3DModelPack.standard.withoutVertices()
        func leaves(_ name: String) throws -> [Doors.Leaf] {
            try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
        }
        // The Blue Train's 1.28 m doors are one leaf each, sliding 0.72 m.
        for role in ["car", "panto", "tail"] {
            let blue = try leaves("set-BLUE-\(role)")
            XCTAssertEqual(blue.count, 4, role)
            for leaf in blue { XCTAssertEqual(abs(leaf.travel), 0.72, accuracy: 0.0001, role) }
        }
        // Two leaves a door on the Wenhu line's 2 m doors and the light
        // rail's; the Nagasaki 3000's 1.138 m end doors one, its middle
        // door two; the Chu-Kuang coach's and the PP coach's one.
        XCTAssertEqual(try leaves("set-wenhuVAL256-head").count, 8)
        XCTAssertEqual(try leaves("set-danhaiLRT-head").count, 8)
        XCTAssertEqual(try leaves("set-nagasakiTram3000-head").count, 6)
        XCTAssertEqual(try leaves("set-E500CK-car").count, 4)
        XCTAssertEqual(try leaves("set-pushPull-car").count, 4)
        XCTAssertEqual(try leaves("set-kyushuYufuinNoMori-head").count, 2)
    }

    /// Decision 1458: the Kansai wave 3's cars open their meshes' doors,
    /// the tails (and the 207's car 4) turned round, the 207's car 5 as
    /// it is; every door two leaves, none a crew door.
    func testKansaiWave3RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [ClosedRange<Float>] {
            try XCTUnwrap(Map3DTrainDoorTable.doors[name], name).map(\.x)
        }
        func mirrored(_ ranges: [ClosedRange<Float>]) -> [ClosedRange<Float>] { ranges.map { -$0.upperBound ... -$0.lowerBound } }
        let sets: [(key: String, prefix: String, tail: String, doors: Int)] = [
            ("osakaMetro400", "osaka-metro-400", "cab", 4), ("osakaMetro66", "osaka-metro-66", "cab", 3),
            ("jrWest321", "jr-west-321", "cab-panto", 4), ("jrWest207", "jr-west-207", "cab-panto", 4),
            ("kintetsu5820", "kintetsu-5820", "cab", 4), ("kintetsu8A", "kintetsu-8a", "cab-panto", 4),
            ("hankyu1000", "hankyu-1000", "cab", 3), ("kyotoSubway20", "kyoto-subway-20", "cab", 4),
        ]
        XCTAssertEqual(sets.map(\.key), Self.kansaiWave3)
        let pack = Map3DModelPack.standard.withoutVertices()
        for set in sets {
            XCTAssertEqual(try xs("set-\(set.key)-head"), try mesh("\(set.prefix)-cab"), set.key)
            XCTAssertEqual(try xs("set-\(set.key)-car"), try mesh("\(set.prefix)-mid"), set.key)
            XCTAssertEqual(try xs("set-\(set.key)-tail"), mirrored(try mesh("\(set.prefix)-\(set.tail)")), set.key)
            if set.key != "osakaMetro400" {
                XCTAssertEqual(try xs("set-\(set.key)-panto"), try mesh("\(set.prefix)-mid-panto"), set.key)
            }
            for name in table.keys where name.hasPrefix("set-\(set.key)-") {
                let doors = try XCTUnwrap(table[name], name)
                XCTAssertEqual(doors.count, 2 * set.doors, name)
                XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
                let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
                XCTAssertEqual(leaves.count, 4 * set.doors, name)
            }
        }
        // The 207's car 4 runs turned round, nose to nose with car 5.
        XCTAssertEqual(try xs("set-jrWest207-centre"), mirrored(try mesh("jr-west-207-cab-panto")))
        XCTAssertEqual(try xs("set-jrWest207-fourth"), try mesh("jr-west-207-cab"))
        XCTAssertNil(table["set-osakaMetro400-panto"])
    }

    /// Decision 1462: the Kita-Osaka 9000's and the Hanshin 5700's cars
    /// open their meshes' doors, the tails turned round (the same spans,
    /// as the doors stand evenly about the car's middle, but each side's
    /// triangles the other's); every door two leaves, none a crew door.
    func testKitaOsaka9000AndHanshin5700RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let sets: [(key: String, meshes: [String: String], doors: Int)] = [
            ("kitaOsaka9000", ["head": "kita-osaka-9000-cab", "car": "kita-osaka-9000-mid", "tail": "kita-osaka-9000-cab"], 4),
            ("hanshin5700", ["head": "hanshin-5700-cab", "car": "hanshin-5700-mid-1panto", "panto": "hanshin-5700-mid-2panto",
                             "tail": "hanshin-5700-cab"], 3),
        ]
        XCTAssertEqual(sets.map(\.key), Self.kitaOsakaHanshin)
        let pack = Map3DModelPack.standard.withoutVertices()
        for set in sets {
            XCTAssertEqual(Set(table.keys.filter { $0.hasPrefix("set-\(set.key)-") }),
                           Set(set.meshes.keys.map { "set-\(set.key)-\($0)" }), set.key)
            for (role, name) in set.meshes {
                let car = try XCTUnwrap(table["set-\(set.key)-\(role)"], role), own = try mesh(name)
                XCTAssertEqual(car.count, 2 * set.doors, "\(set.key) \(role)")
                if role == "tail" {
                    XCTAssertEqual(car.map(\.x), own.map { -$0.x.upperBound ... -$0.x.lowerBound }, set.key)
                    XCTAssertEqual(car.map(\.left), own.map(\.right), set.key)
                    XCTAssertEqual(car.map(\.side), own.map { -$0.side }, set.key)
                } else {
                    XCTAssertEqual(car, own, "\(set.key) \(role)")
                }
                XCTAssertTrue(car.allSatisfy { !$0.crew }, "\(set.key) \(role)")
                let rig = pack.index(of: "set-\(set.key)-\(role)").flatMap { pack.doorRigs[$0] }
                XCTAssertEqual(try XCTUnwrap(rig, "\(set.key) \(role)").leaves.count, 4 * set.doors, "\(set.key) \(role)")
            }
        }
        XCTAssertNil(table["set-kitaOsaka9000-panto"])
        XCTAssertNil(table["set-kitaOsaka9000Far-head"])
        XCTAssertNil(table["set-hanshin5700Far-head"])
    }

    /// Decision 1461: the Nankai 8300's cab car opens its mesh's doors at
    /// the front and turned round at the back, its middle cars theirs;
    /// four double doors a side, none a crew door, no pantograph role.
    func testNankai8300RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [ClosedRange<Float>] {
            try XCTUnwrap(Map3DTrainDoorTable.doors[name], name).map(\.x)
        }
        let key = Map3DNankai8300.key
        XCTAssertEqual(try xs("set-\(key)-head"), try mesh("nankai-8300-cab"))
        XCTAssertEqual(try xs("set-\(key)-car"), try mesh("nankai-8300-mid"))
        XCTAssertEqual(try xs("set-\(key)-tail"), try mesh("nankai-8300-cab").map { -$0.upperBound ... -$0.lowerBound })
        // Turned round, its doors fall where they stood: they are even about the middle.
        XCTAssertEqual(Set(try xs("set-\(key)-tail").map { [$0.lowerBound, $0.upperBound] }),
                       Set(try xs("set-\(key)-head").map { [$0.lowerBound, $0.upperBound] }))
        let head = try XCTUnwrap(table["set-\(key)-head"]), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(head.map(\.left), tail.map(\.right))
        XCTAssertEqual(head.map(\.side), tail.map { -$0.side })
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }

    /// Decision 1464: the Osaka Metro 22 and 23 series's cab cars open
    /// their meshes' doors at the front and turned round at the back,
    /// their middle cars theirs; four double doors a side, none a crew
    /// door, no pantograph role.
    func testOsakaMetro22And23RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let sets: [(key: String, cab: String, mid: String)] = [
            (Map3DOsakaMetro22.key, "osaka-metro-22-cab", "osaka-metro-22-mid"),
            (Map3DOsakaMetro23.key, "osaka-metro-23-cab", "osaka-metro-23-mid"),
        ]
        XCTAssertEqual(sets.map(\.key), Self.osakaMetro22And23)
        let pack = Map3DModelPack.standard.withoutVertices()
        for set in sets {
            let names = table.keys.filter { $0.hasPrefix("set-\(set.key)-") }.sorted()
            XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(set.key)-\($0)" }, set.key)
            XCTAssertNil(table["set-\(set.key)-panto"], set.key)
            XCTAssertNil(table["set-\(set.key)Far-head"], "far cars keep their doors shut")
            XCTAssertEqual(table["set-\(set.key)-head"], try mesh(set.cab), set.key)
            XCTAssertEqual(table["set-\(set.key)-car"], try mesh(set.mid), set.key)
            let cab = try mesh(set.cab), tail = try XCTUnwrap(table["set-\(set.key)-tail"], set.key)
            XCTAssertEqual(try xs("set-\(set.key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound }, set.key)
            XCTAssertEqual(tail.map(\.left), cab.map(\.right), set.key)
            XCTAssertEqual(tail.map(\.side), cab.map { -$0.side }, set.key)
            for name in names {
                let doors = try XCTUnwrap(table[name], name)
                XCTAssertEqual(doors.count, 8, name)
                XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
                XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
                let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
                XCTAssertEqual(leaves.count, 16, name)
            }
        }
    }

    /// Decision 1465: the Hankyu 8000's four units open their meshes'
    /// doors, with its pantograph-less cab car turned round at the tail;
    /// three double doors a side, none a crew door.
    func testHankyu8000RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DHankyu8000.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "panto", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("hankyu-8000-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("hankyu-8000-mid"))
        XCTAssertEqual(table["set-\(key)-panto"], try mesh("hankyu-8000-mid-panto"))
        let cabNoPanto = try mesh("hankyu-8000-cab-nopanto"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cabNoPanto.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cabNoPanto.map(\.right))
        XCTAssertEqual(tail.map(\.side), cabNoPanto.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 6, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 12, name)
        }
    }

    /// Decision 1468: the Hankyu 1300's four units open their meshes'
    /// doors, with its cab car turned round at the tail; three double
    /// doors a side, none a crew door.
    func testHankyu1300RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DHankyu1300.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "panto", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("hankyu-1300-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("hankyu-1300-mid"))
        XCTAssertEqual(table["set-\(key)-panto"], try mesh("hankyu-1300-mid-panto"))
        let cab = try mesh("hankyu-1300-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 6, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 12, name)
        }
    }

    /// Decision 1466: the Hankyu 9000's four units open their meshes'
    /// doors, with its pantograph-less cab car turned round at the tail;
    /// three double doors a side, none a crew door.
    func testHankyu9000RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DHankyu9000.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "panto", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("hankyu-9000-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("hankyu-9000-mid"))
        XCTAssertEqual(table["set-\(key)-panto"], try mesh("hankyu-9000-mid-panto"))
        let cabNoPanto = try mesh("hankyu-9000-cab-nopanto"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cabNoPanto.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cabNoPanto.map(\.right))
        XCTAssertEqual(tail.map(\.side), cabNoPanto.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 6, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 12, name)
        }
    }

    /// Decision 1467: the Kita-Osaka 8000's three roles open their meshes'
    /// doors, the tail cab car turned round at the back; four double doors
    /// a side, none a crew door.
    func testKitaOsaka8000RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DKitaOsaka8000.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-panto"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("kita-osaka-8000-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("kita-osaka-8000-mid"))
        let cab = try mesh("kita-osaka-8000-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }

    func testAonami1000TurnsOnlyTheRearCabsDoors() throws {
        let table = Doors.definitions
        let cab = try XCTUnwrap(Map3DTrainDoorTable.doors["aonami-1000-cab"])
        let mid = try XCTUnwrap(Map3DTrainDoorTable.doors["aonami-1000-mid-panto"])
        XCTAssertEqual(table["set-aonami1000-head"], cab)
        XCTAssertEqual(table["set-aonami1000-car"], mid)
        XCTAssertEqual(table["set-aonami1000-panto"], mid)
        let tail = try XCTUnwrap(table["set-aonami1000-tail"])
        XCTAssertEqual(tail.map(\.x), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.right), cab.map(\.left))
        for doors in [cab, mid] {
            XCTAssertEqual(doors.map(\.side), [-1, -1, -1, 1, 1, 1])
            for door in doors {
                XCTAssertFalse(door.crew)
                XCTAssertEqual(door.wall, 1.312)
                XCTAssertEqual(door.x.upperBound - door.x.lowerBound, 1.30, accuracy: 0.001)
                XCTAssertEqual(door.triangles(side: door.side).count, 50)
            }
        }
    }

    /// Decision 1474: the Osaka Metro 30000A's three roles open their
    /// meshes' doors, the tail cab car turned round at the back; four
    /// double doors a side, none a crew door.
    func testOsakaMetro30000ARolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DOsakaMetro30000A.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-panto"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("osaka-metro-30000a-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("osaka-metro-30000a-mid"))
        let cab = try mesh("osaka-metro-30000a-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }

    func testKintetsu5200TurnsOnlyTheTrailingCabsDoors() throws {
        let prefix = "set-\(Map3DKintetsu5200.key)-"
        let cab = try XCTUnwrap(Map3DTrainDoorTable.doors["kintetsu-5200-cab"])
        let panto = try XCTUnwrap(Map3DTrainDoorTable.doors["kintetsu-5200-mid-panto"])
        XCTAssertEqual(Doors.definitions[prefix + "head"], cab)
        XCTAssertEqual(Doors.definitions[prefix + "car"], panto)
        XCTAssertEqual(Doors.definitions[prefix + "panto"], panto)
        let tail = try XCTUnwrap(Doors.definitions[prefix + "tail"])
        XCTAssertEqual(tail.map(\.x), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.right), cab.map(\.left))
        for doors in [cab, panto] {
            XCTAssertEqual(doors.map(\.side), [-1, -1, -1, 1, 1, 1])
            XCTAssertTrue(doors.allSatisfy { !$0.crew && $0.wall == 1.310 })
        }
    }

    /// Decision 1470: the Kintetsu 9020's two cab cars open their meshes' doors
    /// (`Mc 9020` at the head, pantograph-less `Tc 9120` turned round at the tail);
    /// four double doors a side, none a crew door.
    func testKintetsu9020RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DKintetsu9020.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-car"])
        XCTAssertNil(table["set-\(key)-panto"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("kintetsu-9020-cab-panto"))
        let cab = try mesh("kintetsu-9020-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }

    /// Decision 1469: the Osaka Metro 25's three roles open their meshes'
    /// doors, the tail cab car turned round at the back; four double doors
    /// a side, none a crew door.
    func testOsakaMetro25RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DOsakaMetro25.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-panto"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("osaka-metro-25-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("osaka-metro-25-mid"))
        let cab = try mesh("osaka-metro-25-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }

    /// Decision 1473: the Hanshin 8000's four roles (`head`, `panto`, `pantoBack`, `tail`)
    /// open their meshes' doors, with both `pantoBack` and `tail` turned round;
    /// three double doors a side, none a crew door.
    func testHanshin8000RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DHanshin8000.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["head", "panto", "pantoBack", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-car"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        let cab = try mesh("hanshin-8000-cab"), mid = try mesh("hanshin-8000-mid-panto")
        XCTAssertEqual(table["set-\(key)-head"], cab)
        XCTAssertEqual(table["set-\(key)-panto"], mid)
        let pantoBack = try XCTUnwrap(table["set-\(key)-pantoBack"])
        XCTAssertEqual(try xs("set-\(key)-pantoBack"), mid.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(pantoBack.map(\.left), mid.map(\.right))
        XCTAssertEqual(pantoBack.map(\.side), mid.map { -$0.side })
        let tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 6, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 12, name)
        }
    }

    /// Decision 1475: the Osaka Metro 20 series's cab car opens its
    /// mesh's doors at the front and turned round at the back, its middle
    /// cars theirs; four double doors a side, none a crew door, no
    /// pantograph role.
    func testOsakaMetro20RolesTurnWithTheirCars() throws {
        let table = Doors.definitions
        func xs(_ name: String) throws -> [ClosedRange<Float>] { try XCTUnwrap(table[name], name).map(\.x) }
        func mesh(_ name: String) throws -> [Map3DCarDoor] { try XCTUnwrap(Map3DTrainDoorTable.doors[name], name) }
        let key = Map3DOsakaMetro20.key
        let names = table.keys.filter { $0.hasPrefix("set-\(key)-") }.sorted()
        XCTAssertEqual(names, ["car", "head", "tail"].map { "set-\(key)-\($0)" })
        XCTAssertNil(table["set-\(key)-panto"])
        XCTAssertNil(table["set-\(key)Far-head"], "far cars keep their doors shut")
        XCTAssertEqual(table["set-\(key)-head"], try mesh("osaka-metro-20-cab"))
        XCTAssertEqual(table["set-\(key)-car"], try mesh("osaka-metro-20-mid"))
        let cab = try mesh("osaka-metro-20-cab"), tail = try XCTUnwrap(table["set-\(key)-tail"])
        XCTAssertEqual(try xs("set-\(key)-tail"), cab.map { -$0.x.upperBound ... -$0.x.lowerBound })
        XCTAssertEqual(tail.map(\.left), cab.map(\.right))
        XCTAssertEqual(tail.map(\.side), cab.map { -$0.side })
        let pack = Map3DModelPack.standard.withoutVertices()
        for name in names {
            let doors = try XCTUnwrap(table[name], name)
            XCTAssertEqual(doors.count, 8, name)
            XCTAssertTrue(doors.allSatisfy { !$0.crew }, name)
            XCTAssertTrue(doors.allSatisfy { abs($0.x.upperBound - $0.x.lowerBound - 1.30) < 0.001 }, name)
            let leaves = try XCTUnwrap(pack.index(of: name).flatMap { pack.doorRigs[$0] }, name).leaves
            XCTAssertEqual(leaves.count, 16, name)
        }
    }
}
