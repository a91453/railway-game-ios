import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 1378 (`QUAD-TRACK-PHASE2B-D7-ANDROID-CAR-POSES`): the versioned
/// per-car pose buffer (`RGCarPoseHeaderV1` + `RGCarPose3DV1`), its two-phase
/// count + copy protocol, the per-car sampler's agreement with
/// `QuadVehiclePose` (decision 1355), and the Kansai asset context that never
/// takes a Taipei model.
final class QuadCarPosesTests: XCTestCase {
    private let unit = Double(WorldCoordinate.unitsPerMetre)

    private func metres(_ value: Double) -> Double { value * unit }

    private func coord(_ xMetres: Double, _ yMetres: Double, _ zMetres: Double = 0) -> WorldCoordinate {
        WorldCoordinate(
            x: Int64((xMetres * unit).rounded()),
            y: Int64((yMetres * unit).rounded()),
            z: Int64((zMetres * unit).rounded())
        )
    }

    private func makeWorld() throws -> GameWorld {
        GameWorld(
            bounds: try WorldBounds(width: 65_536, height: 32_768),
            economy: GameEconomy(balance: 1_000_000_000_000)
        )
    }

    /// The absolute difference of two angles in radians, in degrees.
    private func angleDegrees(_ a: Double, _ b: Double) -> Double {
        var difference = (a - b) * 180 / Double.pi
        while difference > 180 { difference -= 360 }
        while difference < -180 { difference += 360 }
        return abs(difference)
    }

    private func distanceMetres(_ a: QuadCarSampler.Point, _ b: QuadVehiclePose.Point3D) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz).squareRoot() / unit
    }

    private func sceneDistance(_ x: Float, _ y: Float, _ z: Float, _ point: QuadVehiclePose.ScenePoint) -> Double {
        let dx = Double(x) - Double(point.x)
        let dy = Double(y) - Double(point.y)
        let dz = Double(z) - Double(point.z)
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }

    private static let blankPose = RGCarPose3DV1(
        trainID: -1, carIndex: 0, carRole: .middle, tunnelVisibility: .hidden, modelClass: 0, flags: 0,
        frontX: 0, frontY: 0, frontZ: 0, backX: 0, backY: 0, backZ: 0
    )

    // MARK: - 1. Fixed layout, no padding

    func testFixedLayoutRecordsHaveNoPadding() {
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.size, 48)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.stride, 48)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.alignment, 8)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.version), 0)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.carCount), 4)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.snapshotSeq), 8)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.originX), 16)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.originY), 24)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.worldSeconds), 32)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.flags), 40)
        XCTAssertEqual(MemoryLayout<RGCarPoseHeaderV1>.offset(of: \.reserved), 44)
        XCTAssertEqual(4 + 4 + 8 + 8 + 8 + 8 + 4 + 4, MemoryLayout<RGCarPoseHeaderV1>.size, "no padding in the header")

        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.size, 36)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.stride, 36)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.alignment, 4)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.trainID), 0)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.carIndex), 4)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.carRole), 6)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.tunnelVisibility), 7)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.modelClass), 8)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.flags), 10)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.frontX), 12)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.frontY), 16)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.frontZ), 20)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.backX), 24)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.backY), 28)
        XCTAssertEqual(MemoryLayout<RGCarPose3DV1>.offset(of: \.backZ), 32)
        XCTAssertEqual(4 + 2 + 1 + 1 + 2 + 2 + 6 * 4, MemoryLayout<RGCarPose3DV1>.size, "no padding in a car record")
        XCTAssertEqual(QuadCarPoseStream.version, 1)
        XCTAssertEqual(RGCarPoseHeaderV1().version, 1)
    }

    // MARK: - 2. 12 cars on a curve and a grade agree with QuadVehiclePose

    func testTwelveCarsOnCurvedGradeMatchQuadVehiclePose() throws {
        // A 90° arc of radius 400 m climbing 25‰ along its length.
        let radius = metres(400)
        let centre = (x: metres(500), y: metres(500))
        var mine: [QuadCarSampler.Point] = []
        var reference: [QuadVehiclePose.Point3D] = []
        for step in 0...180 {
            let angle = Double(step) * Double.pi / 360
            let x = centre.x + radius * cos(angle)
            let y = centre.y + radius * sin(angle)
            // Chainage runs nose (step 0) to tail (step 180), so height decreases with step for a +25‰ climb.
            let z = radius * (Double.pi / 2 - angle) * 0.025
            mine.append(QuadCarSampler.Point(x: x, y: y, z: z))
            reference.append(QuadVehiclePose.Point3D(x: x, y: y, z: z))
        }
        let spine = QuadCarSampler.Spine(points: mine)
        let path = QuadVehiclePose.Path(points: reference)
        XCTAssertEqual(spine.length, path.length, accuracy: 1e-6)

        let cars = QuadCarSampler.uniform(spine: spine, count: 12, carLength: metres(20), gap: metres(0.6), startChainage: metres(10))
        let pose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: path, count: 12, carLength: metres(20), gap: metres(0.6), startChainage: metres(10)
        ))
        XCTAssertEqual(cars.count, 12)
        XCTAssertEqual(pose.cars.count, 12)
        var yaws: [Double] = []
        for (car, expected) in zip(cars, pose.cars) {
            XCTAssertEqual(car.carIndex, expected.carIndex)
            XCTAssertLessThanOrEqual(distanceMetres(car.front, expected.front), 0.05, "car \(car.carIndex) front")
            XCTAssertLessThanOrEqual(distanceMetres(car.back, expected.back), 0.05, "car \(car.carIndex) back")
            let yaw = atan2(car.front.y - car.back.y, car.front.x - car.back.x)
            XCTAssertLessThanOrEqual(angleDegrees(yaw, atan2(expected.headingY, expected.headingX)), 0.2, "car \(car.carIndex) yaw")
            let dx = car.front.x - car.back.x
            let dy = car.front.y - car.back.y
            let pitch = atan2(car.front.z - car.back.z, (dx * dx + dy * dy).squareRoot())
            XCTAssertLessThanOrEqual(angleDegrees(pitch, atan(expected.grade)), 0.2, "car \(car.carIndex) pitch")
            XCTAssertLessThanOrEqual(angleDegrees(pitch, atan(0.025)), 0.2, "every car climbs the grade itself")
            yaws.append(yaw)
        }
        // Each car turns on its own: the head's yaw is not the tail's.
        let first = try XCTUnwrap(yaws.first)
        let last = try XCTUnwrap(yaws.last)
        XCTAssertGreaterThan(angleDegrees(first, last), 5)

        // The nose-and-tail spine is built as QuadVehiclePose builds it.
        let heading = (x: -sin(Double.pi / 2), y: cos(Double.pi / 2))
        let extended = try XCTUnwrap(QuadCarSampler.Spine.extended(
            body: Array(mine.reversed()), heading: heading, lead: metres(10), needed: metres(700)
        ))
        let referenceSpine = try XCTUnwrap(QuadVehiclePose.Path.spine(
            ahead: [], behind: Array(reference.reversed()), heading: heading, lead: metres(10), needed: metres(700)
        ))
        XCTAssertEqual(extended.points.count, referenceSpine.points.count)
        for (a, b) in zip(extended.points, referenceSpine.points) {
            XCTAssertLessThanOrEqual(distanceMetres(a, b), 1e-6)
        }
        XCTAssertEqual(extended.length, referenceSpine.length, accuracy: 1e-6)
    }

    // MARK: - 3. A crossing at one plan XY never swaps levels

    func testGradeSeparatedSameXYCrossingLocksHeightToOwnChainage() throws {
        // Lower pass east along y = 200 m at z = 0; a ramp up to 9 m; back
        // west; then south along x = 200 m at z = 9, over (200, 200) again.
        let corners: [(Double, Double, Double)] = [
            (0, 200, 0), (400, 200, 0), (400, 500, 9), (200, 500, 9), (200, 0, 9),
        ]
        let mine = corners.map { QuadCarSampler.Point(x: metres($0.0), y: metres($0.1), z: metres($0.2)) }
        let reference = corners.map { QuadVehiclePose.Point3D(x: metres($0.0), y: metres($0.1), z: metres($0.2)) }
        let spine = QuadCarSampler.Spine(points: mine)
        let path = QuadVehiclePose.Path(points: reference)

        for (start, level) in [(100.0, 0.0), (1_100.0, 9.0)] {
            let cars = QuadCarSampler.uniform(spine: spine, count: 12, carLength: metres(20), startChainage: metres(start))
            let pose = try XCTUnwrap(QuadVehiclePose.evaluateUniform(path: path, count: 12, carLength: metres(20), startChainage: metres(start)))
            XCTAssertEqual(cars.count, 12)
            var nearCrossing = 0
            for (car, expected) in zip(cars, pose.cars) {
                XCTAssertEqual(car.front.z / unit, level, accuracy: 1e-9, "start \(start) m car \(car.carIndex) front stays on its level")
                XCTAssertEqual(car.back.z / unit, level, accuracy: 1e-9, "start \(start) m car \(car.carIndex) back stays on its level")
                XCTAssertLessThanOrEqual(distanceMetres(car.front, expected.front), 0.05)
                XCTAssertLessThanOrEqual(distanceMetres(car.back, expected.back), 0.05)
                let dx = (car.front.x + car.back.x) / 2 - metres(200)
                let dy = (car.front.y + car.back.y) / 2 - metres(200)
                if (dx * dx + dy * dy).squareRoot() < metres(15) { nearCrossing += 1 }
            }
            XCTAssertGreaterThan(nearCrossing, 0, "a car of the formation starting at \(start) m stands over the crossing")
        }
    }

    // MARK: - 4. Count + copy on a real world, and parity with QuadVehiclePose

    func testCountCopyProtocolRejectsStaleSnapshotAndRetriesOnSmallBuffer() throws {
        var world = try makeWorld()
        let west = try world.buildTrackNode(at: coord(100, 100))
        let east = try world.buildTrackNode(at: coord(900, 100))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let id = try world.purchaseTrain(named: "Kansai-A").id
        try world.setTrainCars(id, to: 12)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: Int64(metres(500))))

        let request = QuadCarPoseStream.Request(quadTrains: [id], originX: metres(100), originY: metres(100))
        var header = RGCarPoseHeaderV1()
        let counted = QuadCarPoseStream.query(world: world, request: request, expectedSnapshotSeq: nil, header: &header, poses: nil)
        guard case .counted(let required, let seq) = counted else { return XCTFail("count phase gave \(counted)") }
        XCTAssertEqual(required, 12)
        XCTAssertEqual(header.carCount, 12)
        XCTAssertEqual(header.snapshotSeq, seq)
        XCTAssertNotEqual(seq, 0)
        XCTAssertEqual(header.flags & RGCarPoseHeaderV1.flagQuadActive, RGCarPoseHeaderV1.flagQuadActive)
        XCTAssertEqual(header.region, .kansaiQuad)

        // Too small: nothing copied, the caller is told how many to make room for.
        var small = [RGCarPose3DV1](repeating: Self.blankPose, count: 5)
        let tooSmall = small.withUnsafeMutableBufferPointer { buffer in
            QuadCarPoseStream.query(world: world, request: request, expectedSnapshotSeq: seq, header: &header, poses: buffer)
        }
        XCTAssertEqual(tooSmall, .insufficientCapacity(required: 12, snapshotSeq: seq))
        XCTAssertTrue(small.allSatisfy { $0 == Self.blankPose })

        // Another snapshot's number, or none: discarded, nothing written.
        var poses = [RGCarPose3DV1](repeating: Self.blankPose, count: 12)
        let stale = poses.withUnsafeMutableBufferPointer { buffer in
            QuadCarPoseStream.query(world: world, request: request, expectedSnapshotSeq: seq &+ 1, header: &header, poses: buffer)
        }
        XCTAssertEqual(stale, .staleSnapshot(expected: seq &+ 1, current: seq))
        let unnamed = poses.withUnsafeMutableBufferPointer { buffer in
            QuadCarPoseStream.query(world: world, request: request, expectedSnapshotSeq: nil, header: &header, poses: buffer)
        }
        XCTAssertEqual(unnamed, .staleSnapshot(expected: nil, current: seq))
        XCTAssertTrue(poses.allSatisfy { $0 == Self.blankPose })

        // The retry with room for all and the same number copies.
        let copied = poses.withUnsafeMutableBufferPointer { buffer in
            QuadCarPoseStream.query(world: world, request: request, expectedSnapshotSeq: seq, header: &header, poses: buffer)
        }
        XCTAssertEqual(copied, .copied(count: 12, snapshotSeq: seq))
        XCTAssertEqual(poses, QuadCarPoseStream.snapshot(world: world, request: request).poses)

        // The world changes between count and copy: the old number is stale.
        let moved = QuadCarPoseStream.Request(quadTrains: [id], originX: metres(120), originY: metres(100))
        let afterMove = poses.withUnsafeMutableBufferPointer { buffer in
            QuadCarPoseStream.query(world: world, request: moved, expectedSnapshotSeq: seq, header: &header, poses: buffer)
        }
        guard case .staleSnapshot(let expected, let current) = afterMove else { return XCTFail("gave \(afterMove)") }
        XCTAssertEqual(expected, seq)
        XCTAssertNotEqual(current, seq)
        let south = try world.buildTrackNode(at: coord(100, 300))
        let southEast = try world.buildTrackNode(at: coord(900, 300))
        let southEdge = try world.buildTrackEdge(from: south, to: southEast)
        let second = try world.purchaseTrain(named: "Kansai-B").id
        try world.setTrainCars(second, to: 8)
        try world.placeTrain(second, at: .onEdge(TrackTraversal(edge: southEdge, direction: .forward), offset: Int64(metres(400))))
        let both = QuadCarPoseStream.Request(quadTrains: [id, second], originX: metres(100), originY: metres(100))
        let grown = QuadCarPoseStream.query(world: world, request: both, expectedSnapshotSeq: seq, header: &header, poses: nil)
        guard case .counted(let grownCount, let grownSeq) = grown else { return XCTFail("gave \(grown)") }
        XCTAssertEqual(grownCount, 20)
        XCTAssertNotEqual(grownSeq, seq)

        // Parity with QuadVehiclePose on the same body path and spine.
        let train = try XCTUnwrap(world.train(id: id))
        let position = try XCTUnwrap(train.position)
        let location = try XCTUnwrap(world.location(of: position))
        let pitch = Double(train.carPitch)
        let body = world.bodyPath(of: id).map { QuadVehiclePose.Point3D($0) }
        let referenceSpine = try XCTUnwrap(QuadVehiclePose.Path.spine(
            ahead: [], behind: body,
            heading: (Double(location.direction.dx), Double(location.direction.dy)),
            lead: pitch / 2, needed: 12 * pitch
        ))
        let reference = try XCTUnwrap(QuadVehiclePose.evaluateUniform(
            path: referenceSpine, count: 12, carLength: pitch, gap: QuadCarPoseStream.defaultGap
        ))
        XCTAssertEqual(reference.cars.count, poses.count)
        for (car, expected) in zip(poses, reference.cars) {
            let scene = expected.sceneGeometry(
                originX: metres(100), originY: metres(100), railLiftMetres: QuadCarPoseStream.defaultRailLiftMetres
            )
            XCTAssertLessThanOrEqual(sceneDistance(car.frontX, car.frontY, car.frontZ, scene.front), 0.05)
            XCTAssertLessThanOrEqual(sceneDistance(car.backX, car.backY, car.backZ, scene.back), 0.05)
            XCTAssertLessThanOrEqual(sceneDistance(car.centerX, car.centerY, car.centerZ, scene.center), 0.05)
            XCTAssertLessThanOrEqual(angleDegrees(car.yawRadians, atan2(expected.headingY, expected.headingX)), 0.2)
            XCTAssertLessThanOrEqual(angleDegrees(car.pitchRadians, atan(expected.grade)), 0.2)
            XCTAssertEqual(car.trainID, Int32(id.rawValue))
            XCTAssertEqual(car.visibility, .visible)
        }
        // Car 0's centre stands at the head (the first car's centre), less
        // half of the half-gap trimmed from its back end (0.15 m).
        let head = try XCTUnwrap(poses.first)
        XCTAssertEqual(Double(head.centerX), (Double(location.position.x) - metres(100)) / unit, accuracy: 0.2)
        XCTAssertEqual(Double(head.centerZ), (Double(location.position.y) - metres(100)) / unit, accuracy: 0.2)
    }

    // MARK: - 5. No four-track train: an empty count, the old stream untouched

    func testNoQuadTrainsGiveAnEmptyCountAndLeaveTheOldStream() throws {
        var world = try makeWorld()
        let west = try world.buildTrackNode(at: coord(100, 100))
        let east = try world.buildTrackNode(at: coord(900, 100))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let id = try world.purchaseTrain(named: "Legacy").id
        try world.setTrainCars(id, to: 6)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: Int64(metres(300))))

        let none = QuadCarPoseStream.Request(quadTrains: [], originX: 0, originY: 0)
        XCTAssertFalse(none.isActive)
        let snapshot = QuadCarPoseStream.snapshot(world: world, request: none)
        XCTAssertTrue(snapshot.poses.isEmpty)
        XCTAssertEqual(snapshot.header.carCount, 0)
        XCTAssertEqual(snapshot.header.flags & RGCarPoseHeaderV1.flagQuadActive, 0)
        XCTAssertTrue(QuadCarPoseStream.legacyTrainIDsToSkip(world: world, request: none).isEmpty)
        var header = RGCarPoseHeaderV1()
        let counted = QuadCarPoseStream.query(world: world, request: none, expectedSnapshotSeq: nil, header: &header, poses: nil)
        XCTAssertEqual(counted, .counted(required: 0, snapshotSeq: snapshot.header.snapshotSeq))

        // Through the C interface: the old 8-float stream still has the
        // train, and the new one hands it over only when asked for.
        let data = try JSONEncoder().encode(SavedGame(world: world))
        var error = [CChar](repeating: 0, count: 512)
        let handle = try XCTUnwrap(data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        })
        defer { worldFree(handle) }
        var legacy = [Float](repeating: 0, count: train3DStride)
        XCTAssertEqual(worldTrains3D(handle, &legacy, 1), 1)
        XCTAssertEqual(legacy[0], Float(id.rawValue))
        XCTAssertEqual(legacy[6], 6)

        var cHeader = RGCarPoseHeaderV1()
        var required: Int32 = -1
        var seq: UInt64 = 0
        XCTAssertEqual(worldCarPoses3DV1(handle, nil, 0, 1, 0, &cHeader, nil, 0, &required, &seq), carPoses3DStatusOK)
        XCTAssertEqual(required, 0)
        XCTAssertEqual(cHeader.carCount, 0)
        XCTAssertEqual(worldCarPoses3DV1(handle, nil, 0, 9, 0, &cHeader, nil, 0, &required, &seq), carPoses3DStatusInvalid)

        let ids: [Int32] = [Int32(id.rawValue)]
        let status = ids.withUnsafeBufferPointer { buffer in
            worldCarPoses3DV1(handle, buffer.baseAddress, 1, 1, 0, &cHeader, nil, 0, &required, &seq)
        }
        XCTAssertEqual(status, carPoses3DStatusOK)
        XCTAssertEqual(required, 6)
        var cPoses = [RGCarPose3DV1](repeating: Self.blankPose, count: 6)
        var smallRequired: Int32 = -1
        var smallSeq: UInt64 = 0
        let small = ids.withUnsafeBufferPointer { buffer in
            cPoses.withUnsafeMutableBytes { raw in
                worldCarPoses3DV1(handle, buffer.baseAddress, 1, 1, seq, &cHeader, raw.baseAddress, 3, &smallRequired, &smallSeq)
            }
        }
        XCTAssertEqual(small, carPoses3DStatusInsufficientCapacity)
        XCTAssertEqual(smallRequired, 6)
        let stale = ids.withUnsafeBufferPointer { buffer in
            cPoses.withUnsafeMutableBytes { raw in
                worldCarPoses3DV1(handle, buffer.baseAddress, 1, 1, seq &+ 1, &cHeader, raw.baseAddress, 6, &smallRequired, &smallSeq)
            }
        }
        XCTAssertEqual(stale, carPoses3DStatusStale)
        XCTAssertTrue(cPoses.allSatisfy { $0 == Self.blankPose })
        let copied = ids.withUnsafeBufferPointer { buffer in
            cPoses.withUnsafeMutableBytes { raw in
                worldCarPoses3DV1(handle, buffer.baseAddress, 1, 1, seq, &cHeader, raw.baseAddress, 6, &smallRequired, &smallSeq)
            }
        }
        XCTAssertEqual(copied, carPoses3DStatusOK)
        XCTAssertEqual(smallSeq, seq)
        XCTAssertEqual(cHeader.carCount, 6)
        XCTAssertEqual(cPoses.map(\.trainID), [Int32](repeating: Int32(id.rawValue), count: 6))
        XCTAssertEqual(cPoses.map(\.carIndex), [0, 1, 2, 3, 4, 5])

        // The old stream still writes the same train; its renderer skips it.
        XCTAssertEqual(worldTrains3D(handle, &legacy, 1), 1)
        let quad = QuadCarPoseStream.Request(quadTrains: [id], originX: 0, originY: 0)
        XCTAssertEqual(QuadCarPoseStream.legacyTrainIDsToSkip(world: world, request: quad), [Int32(id.rawValue)])
    }

    // MARK: - 6. Tunnel visibility, roles, and the rear cab flips only its model

    func testTunnelVisibilityRolesAndRearCabFlip() throws {
        var world = try makeWorld()
        let start = try world.buildTrackNode(at: coord(100, 100))
        let portal = try world.buildTrackNode(at: coord(400, 100))
        let east = try world.buildTrackNode(at: coord(700, 100))
        _ = try world.buildTrackEdge(from: start, to: portal, structure: .surface)
        let tunnel = try world.buildTrackEdge(from: portal, to: east, structure: .tunnel)
        let id = try world.purchaseTrain(named: "Into-Tunnel").id
        try world.setTrainCars(id, to: 12)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: tunnel, direction: .forward), offset: Int64(metres(100))))

        let request = QuadCarPoseStream.Request(quadTrains: [id], originX: 0, originY: 0)
        let poses = QuadCarPoseStream.snapshot(world: world, request: request).poses
        XCTAssertEqual(poses.count, 12)
        XCTAssertEqual(poses.compactMap(\.role), [.cabFront] + [RGCarRole](repeating: .middle, count: 10) + [.cabRear])
        XCTAssertEqual(poses.map(\.isModelFlipped), [Bool](repeating: false, count: 11) + [true])

        let visibilities = poses.compactMap(\.visibility)
        XCTAssertEqual(visibilities.count, 12)
        XCTAssertEqual(visibilities.first, .hidden, "the leading car is in the tunnel")
        XCTAssertEqual(visibilities.last, .visible, "the last car is outside")
        XCTAssertLessThanOrEqual(visibilities.filter { $0 == .partial }.count, 1)
        for (a, b) in zip(visibilities, visibilities.dropFirst()) {
            XCTAssertLessThanOrEqual(a.rawValue, b.rawValue, "hidden, then partial, then visible from the front back")
        }
        // The rear cab's yaw is its own ends' (heading east here), not
        // turned round with its model.
        let rear = try XCTUnwrap(poses.last)
        XCTAssertLessThanOrEqual(angleDegrees(rear.yawRadians, 0), 0.2)
    }

    // MARK: - 7. The Kansai context refuses every Taipei asset

    func testKansaiContextRefusesEveryTaipeiAsset() throws {
        let kansai = AndroidScene3DAssetContext.kansaiQuad
        let taipei = AndroidScene3DAssetContext.taipeiDemo
        let proxy = AndroidScene3DProxySize(
            lengthMetres: 20,
            widthMetres: AndroidScene3DAssetContext.kansaiCarProxyWidthMetres,
            heightMetres: AndroidScene3DAssetContext.kansaiCarProxyHeightMetres
        )
        let taipeiEntries = AndroidScene3DAssetContext.catalog.filter { $0.region == .taipeiDemo }
        XCTAssertTrue(taipeiEntries.contains { $0.kind == .train })
        XCTAssertTrue(taipeiEntries.contains { $0.kind == .bridge })
        XCTAssertTrue(taipeiEntries.contains { $0.kind == .landmark })
        XCTAssertTrue(kansai.entries.isEmpty)

        for entry in taipeiEntries {
            XCTAssertFalse(kansai.allows(entry.id), entry.id)
            for kind in AndroidScene3DAssetKind.allCases {
                let resolved = kansai.resolve(entry.id, kind: kind, proxy: proxy)
                XCTAssertNil(resolved.assetID, "\(entry.id) as \(kind)")
                XCTAssertTrue(resolved.isProxy)
                XCTAssertTrue(resolved.rejectedCrossRegion)
                XCTAssertFalse(resolved.visualAcceptanceVerified)
                XCTAssertEqual(resolved.proxy, proxy)
            }
            let own = taipei.resolve(entry.id, kind: entry.kind, proxy: proxy)
            XCTAssertEqual(own.assetID, entry.id)
            XCTAssertFalse(own.rejectedCrossRegion)
            XCTAssertNil(own.proxy)
        }
        let missing = kansai.resolve("jr_west_225_cab", kind: .train, proxy: proxy)
        XCTAssertNil(missing.assetID)
        XCTAssertFalse(missing.rejectedCrossRegion)
        XCTAssertFalse(missing.visualAcceptanceVerified)
        for role in RGCarRole.allCases {
            XCTAssertEqual(kansai.trainModelClass(for: role), AndroidScene3DAssetContext.proxyModelClass)
            XCTAssertNotEqual(taipei.trainModelClass(for: role), AndroidScene3DAssetContext.proxyModelClass)
        }

        // A Kansai stream draws proxies only, and says so in its header.
        var world = try makeWorld()
        let west = try world.buildTrackNode(at: coord(100, 100))
        let east = try world.buildTrackNode(at: coord(900, 100))
        let edge = try world.buildTrackEdge(from: west, to: east)
        let id = try world.purchaseTrain(named: "Kansai-Proxy").id
        try world.setTrainCars(id, to: 12)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: Int64(metres(500))))
        let snapshot = QuadCarPoseStream.snapshot(
            world: world, request: QuadCarPoseStream.Request(quadTrains: [id], context: kansai, originX: 0, originY: 0)
        )
        XCTAssertEqual(snapshot.poses.count, 12)
        XCTAssertEqual(snapshot.header.region, .kansaiQuad)
        XCTAssertEqual(snapshot.header.flags & RGCarPoseHeaderV1.flagContainsProxyModels, RGCarPoseHeaderV1.flagContainsProxyModels)
        for pose in snapshot.poses {
            XCTAssertEqual(pose.modelClass, AndroidScene3DAssetContext.proxyModelClass)
            XCTAssertEqual(pose.flags & RGCarPose3DV1.flagProxyModel, RGCarPose3DV1.flagProxyModel)
        }
    }
}
