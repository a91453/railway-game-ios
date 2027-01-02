@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2581 (H5): the photo mode flies to the scenic spots, so none of
/// them may stand in a landmark or have one in its way. Each spot's camera
/// stands over its map's real ground, with every landmark the game stands
/// near it where the game stands it.
final class Map3DScenicPresetClearanceTests: XCTestCase {
    /// The least room between the camera and a landmark's box, metres.
    static let room: Float = 25
    /// How much of the way to what it looks at must be clear: nearer than
    /// that a landmark is in the way, beyond it it is what the spot shows
    /// (a station's roof is met before the ground it stands on: Kumamoto's,
    /// the nearest, at four fifths of the way).
    static let clearShare: Float = 0.7
    /// The most of the picture a landmark nearer than half of the way may
    /// take.
    static let mostInFront: Float = 0.1

    private struct Landmark {
        let id: String
        let mesh: Map3DMesh
        let low: Map3DPoint, high: Map3DPoint

        init?(id: String, mesh: Map3DMesh) {
            guard let first = mesh.vertices.first?.position else { return nil }
            var low = first, high = first
            for p in mesh.vertices.map(\.position) {
                low = Map3DPoint(min(low.x, p.x), min(low.y, p.y), min(low.z, p.z))
                high = Map3DPoint(max(high.x, p.x), max(high.y, p.y), max(high.z, p.z))
            }
            (self.id, self.mesh, self.low, self.high) = (id, mesh, low, high)
        }

        /// How far `point` is from its box; 0 inside it.
        func distance(to point: Map3DPoint) -> Float {
            func gap(_ v: Float, _ a: Float, _ b: Float) -> Float { max(a - v, 0, v - b) }
            return Map3DPoint(gap(point.x, low.x, high.x), gap(point.y, low.y, high.y), gap(point.z, low.z, high.z)).length
        }

        /// How far along `ray` its nearest face is, or `nil` past it.
        func hit(_ ray: Map3DRay) -> Float? {
            var near: Float = 0, far = Float.infinity
            for (o, d, a, b) in [(ray.origin.x, ray.direction.x, low.x, high.x), (ray.origin.y, ray.direction.y, low.y, high.y),
                                 (ray.origin.z, ray.direction.z, low.z, high.z)] {
                if abs(d) < 1e-9 { if o < a || o > b { return nil } else { continue } }
                let t = ((a - o) / d, (b - o) / d)
                near = max(near, min(t.0, t.1)); far = min(far, max(t.0, t.1))
            }
            guard near <= far else { return nil }
            var best: Float?
            for start in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let a = mesh.vertices[Int(mesh.indices[start])].position
                let ab = mesh.vertices[Int(mesh.indices[start + 1])].position - a
                let ac = mesh.vertices[Int(mesh.indices[start + 2])].position - a
                let p = ray.direction.cross(ac), det = ab.dot(p)
                guard abs(det) > 1e-9 else { continue }
                let s = ray.origin - a, u = s.dot(p) / det
                guard u >= 0, u <= 1 else { continue }
                let q = s.cross(ab), v = ray.direction.dot(q) / det
                guard v >= 0, u + v <= 1 else { continue }
                let t = ac.dot(q) / det
                if t > 0, t < best ?? .infinity { best = t }
            }
            return best
        }
    }

    /// A spot's camera in a scene whose middle is what it looks at, and the
    /// landmarks within `reach` metres of there.
    private func stage(_ preset: Map3DScenicPreset) throws -> (camera: Map3DCamera, landmarks: [Landmark]) {
        let reach = Float(preset.distanceMeters) + 400
        let map = preset.mapID.overseasMap?.packFolder ?? "taiwan"
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: map, latitude: preset.latitude, longitude: preset.longitude,
                                                                           half: Double(reach))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let middle = frame.worldPosition(latitude: preset.latitude, longitude: preset.longitude)
        func place(_ latitude: Double, _ longitude: Double) -> Map3DPoint? {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            let point = Map3DPoint(Float((at.x - middle.x) / metre), 0, Float((at.y - middle.y) / metre))
            return point.length <= reach ? point : nil
        }

        var landmarks: [Landmark?] = []
        for landmark in Map3DLandmarkRegistry.landmarks where landmark.map == map {
            guard let at = place(landmark.latitude, landmark.longitude) else { continue }
            let model = landmark.model(full: true)
            var ground = builder.drawnGround(x: at.x, z: at.z) + landmark.baseHeight - landmark.sink
            if landmark.station == nil, !landmark.drapes {
                let body = landmark.body.map { $0.map { Map3DPoint(at.x + $0.x, 0, at.z - $0.y) } }
                    ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: at, rotation: 0)
                ground = builder.landmarkFooting(of: model, body: body, centre: at, baseHeight: landmark.baseHeight, sink: landmark.sink,
                                                 deck: landmark.deck, registration: landmark).ground
            }
            landmarks.append(Landmark(id: landmark.id, mesh: model.placed(origin: at, ground: ground, rotation: 0)))
        }
        if map == "taiwan" {
            for landmark in Map3DTaipeiLandmark.allCases {
                guard let at = place(landmark.latitude, landmark.longitude) else { continue }
                landmarks.append(Landmark(id: "\(landmark)", mesh: landmark.model(full: true)
                        .placed(origin: at, ground: builder.drawnGround(x: at.x, z: at.z), rotation: landmark.rotation)))
            }
            for landmark in Map3DSunMoonLandmark.all {
                guard let anchor = place(landmark.latitude, landmark.longitude) else { continue }
                let at = landmark.origin(anchor: anchor)
                landmarks.append(Landmark(id: landmark.name, mesh: landmark.model.mesh(full: true)
                        .placed(origin: at, ground: builder.drawnGround(x: at.x, z: at.z), rotation: landmark.rotation + landmark.turn)))
            }
            for study in Map3DExteriorStudy.allCases {
                guard let at = place(study.origin.latitude, study.origin.longitude) else { continue }
                let mesh = study.sceneMesh(detail: .near), ground = builder.drawnGround(x: at.x, z: at.z)
                landmarks.append(Landmark(id: study.rawValue, mesh: Map3DMesh(vertices: mesh.vertices.map {
                    Map3DVertex($0.position + Map3DPoint(at.x, ground, at.z), normal: Map3DPoint($0.nx, $0.ny, $0.nz), color: $0.color, layer: $0.layer)
                }, indices: mesh.indices)))
            }
        } else if map == OverseasMap.hongKong.packFolder {
            for landmark in Map3DHongKongLandmark.allCases {
                guard let at = place(landmark.latitude, landmark.longitude) else { continue }
                landmarks.append(Landmark(id: landmark.rawValue, mesh: landmark.model(full: true)
                        .placed(origin: at, ground: builder.drawnGround(x: at.x, z: at.z) + landmark.baseHeight, rotation: 0)))
            }
        }

        let camera = preset.camera(lookingAt: Map3DPoint(0, builder.drawnGround(x: 0, z: 0), 0)) { x, z in builder.drawnGround(x: x, z: z) }
        return (camera, landmarks.compactMap { $0 })
    }

    func testNoScenicSpotStandsInALandmarkOrHasOneInItsWay() throws {
        XCTAssertEqual(Map3DScenicPresetCatalog.all.count, 12)
        var near = 0
        for preset in Map3DScenicPresetCatalog.all {
            let (camera, landmarks) = try stage(preset)
            near += landmarks.count
            let eye = camera.eye, look = Map3DRay(origin: eye, direction: camera.target - eye)
            let closest = landmarks.map { ($0.id, $0.distance(to: eye)) }.min { $0.1 < $1.1 }
            var report = "SCENIC_CLEARANCE \(preset.id) landmarks \(landmarks.count) eye \(Int(eye.y - camera.target.y)) m"
            for landmark in landmarks {
                XCTAssertGreaterThan(landmark.distance(to: eye), Self.room, "\(preset.id): the camera stands in or by \(landmark.id)")
                if let hit = landmark.hit(look) {
                    report += " sees \(landmark.id) at \(Int(hit)) m"
                    XCTAssertGreaterThan(hit, camera.distance * Self.clearShare, "\(preset.id): \(landmark.id) hides what it looks at")
                }
            }
            // The whole picture, upright and lying down: 15 by 15 looks.
            for viewport in [(390, 844), (844, 390)] as [(Float, Float)] {
                var framed = camera
                framed.viewport = viewport
                var blocked = 0, looks = 0
                for row in 0..<15 {
                    for column in 0..<15 {
                        let ray = framed.ray(throughX: viewport.0 * (Float(column) + 0.5) / 15, y: viewport.1 * (Float(row) + 0.5) / 15)
                        looks += 1
                        if landmarks.contains(where: { $0.hit(ray).map { $0 < camera.distance * 0.5 } ?? false }) { blocked += 1 }
                    }
                }
                XCTAssertLessThan(Float(blocked) / Float(looks), Self.mostInFront, "\(preset.id): a landmark fills the front of the picture")
            }
            if let closest { report += " closest \(closest.0) \(Int(closest.1)) m" }
            print(report)
        }
        XCTAssertGreaterThan(near, 10, "the spots do stand among landmarks")
    }

    /// The measure itself: a camera in a landmark, and one behind it.
    func testTheMeasureFindsALandmarkInTheWay() throws {
        let preset = try XCTUnwrap(Map3DScenicPresetCatalog.all.first { $0.id == "hk-victoria-harbour" })
        let box = try XCTUnwrap(Landmark(id: "box", mesh: {
            var mesh = Map3DMesh()
            mesh.addBox(base: .zero, forward: Map3DPoint(1, 0, 0), length: 40, width: 40, height: 60, top: 0, side: 0)
            return mesh
        }()))
        XCTAssertEqual(box.distance(to: Map3DPoint(0, 30, 0)), 0)
        XCTAssertEqual(box.distance(to: Map3DPoint(50, 30, 0)), 30, accuracy: 0.01)
        let camera = preset.camera(lookingAt: Map3DPoint(0, 0, 0))
        XCTAssertNotNil(box.hit(Map3DRay(origin: camera.eye, direction: camera.target - camera.eye)))
        XCTAssertNil(box.hit(Map3DRay(origin: camera.eye, direction: camera.eye - camera.target)))
    }
}
