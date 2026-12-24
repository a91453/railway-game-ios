import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): verifies pure-palette 3D cab mesh decoding,
/// geometry/bounds/winding, train-to-cab variant mapping, toggle localization,
/// cross-platform windshield raindrop & wiper kinematics, and reversed-Z depth partitioning.
final class Map3DCabInteriorTests: XCTestCase {
    private static let expectedBaseTriangles: [Map3DCabVariant: Int] = [
        .standard: 3_154,
        .airport: 2_515,
        .maglev: 2_222,
        .meiji: 5_844,
        .slim: 3_384,
        .steam: 9_442,
    ]

    func testAllSixCabModelsDecodeOnExistingPaletteWithinExpectedBounds() throws {
        let allowedPalette = Set(Map3DCabModels.meshPalette)
        XCTAssertEqual(Map3DCabModels.all.count, Map3DCabVariant.allCases.count)

        for variant in Map3DCabVariant.allCases {
            let model = try XCTUnwrap(Map3DCabModels.model(for: variant), "Missing cab model \(variant.rawValue)")
            let enclosure = Map3DCabModels.enclosureVertices(for: variant)
            let expectedTris = try XCTUnwrap(Self.expectedBaseTriangles[variant]) + enclosure.count / 3
            XCTAssertEqual(model.name, variant.rawValue)
            XCTAssertEqual(model.triangleCount, expectedTris)
            XCTAssertEqual(model.vertices.count, expectedTris * 3)
            XCTAssertGreaterThan(model.maximum.x, model.minimum.x)
            XCTAssertGreaterThan(model.maximum.y, model.minimum.y)
            XCTAssertGreaterThan(model.maximum.z, model.minimum.z)

            var glowCount = 0
            for vertex in model.vertices {
                XCTAssertTrue(allowedPalette.contains(vertex.color), "Cab \(variant.rawValue) emitted unapproved color \(vertex.color)")
                let normalLength = Map3DPoint(vertex.nx, vertex.ny, vertex.nz).length
                XCTAssertEqual(normalLength, 1.0, accuracy: 0.02, "Cab \(variant.rawValue) normal must be unit length")
                if vertex.layer == Map3DVertex.glowing {
                    glowCount += 1
                } else {
                    XCTAssertEqual(vertex.layer, Map3DVertex.plain)
                }
            }
            XCTAssertGreaterThan(glowCount, 0, "Cab \(variant.rawValue) should highlight instrument/lamp indicators at night")
            XCTAssertLessThan(glowCount, model.vertices.count / 4, "Glow indicators should only be a small console accent")
        }
    }

    func testCabEyeOffsetAndWindshieldGeometrySitInsideAperture() throws {
        for variant in Map3DCabVariant.allCases {
            let model = try XCTUnwrap(Map3DCabModels.model(for: variant))
            let spec = variant.spec
            let frame = spec.windshield

            // Driver eye sits strictly behind the front glass and within horizontal cabin span.
            XCTAssertLessThan(spec.eyeOffset.x, frame.bottomX, "\(variant.rawValue) eye must be behind sill")
            XCTAssertLessThan(spec.eyeOffset.x, frame.topX, "\(variant.rawValue) eye must be behind header")
            XCTAssertGreaterThan(spec.eyeOffset.x, model.minimum.x, "\(variant.rawValue) eye inside cab front bounds")
            XCTAssertGreaterThan(spec.eyeOffset.y, frame.rightY)
            XCTAssertLessThan(spec.eyeOffset.y, frame.leftY)
            XCTAssertGreaterThan(spec.eyeOffset.z, model.minimum.z)
            XCTAssertLessThan(spec.eyeOffset.z, model.maximum.z)

            // Windshield opening dimensions and inward driver-facing normal.
            XCTAssertGreaterThan(frame.width, 0.5)
            XCTAssertGreaterThan(frame.heightAlongGlass, 0.45)
            XCTAssertLessThan(frame.inwardNormal.x, -0.5, "\(variant.rawValue) windshield normal should point toward driver")

            // Quad vertices must wind CCW matching `inwardNormal` for portable backface culling.
            let quad = Map3DCabWindshieldGeometry.glassQuadTriangles(for: frame)
            XCTAssertEqual(quad.count, 6)
            for triStart in stride(from: 0, to: quad.count, by: 3) {
                let a = quad[triStart].position
                let b = quad[triStart + 1].position
                let c = quad[triStart + 2].position
                let cross = try XCTUnwrap((b - a).cross(c - a).normalized)
                XCTAssertGreaterThan(cross.dot(frame.inwardNormal), 0.99)
            }

            // Authentic steam locomotives (e.g. CT273 / C57) have no swing-arm windshield wiper;
            // all modern/electric/tram cabs mount wipers horizontally within the windshield bounds.
            if variant == .steam {
                XCTAssertTrue(spec.wipers.isEmpty, "Steam cab spectacle window should not mount a modern wiper")
            } else {
                XCTAssertFalse(spec.wipers.isEmpty)
                for wiper in spec.wipers {
                    XCTAssertGreaterThan(wiper.pivotY, frame.rightY)
                    XCTAssertLessThan(wiper.pivotY, frame.leftY)
                    XCTAssertGreaterThan(wiper.bladeLength, 0.25)
                }
            }
        }
    }

    func testTrainCategoriesAndSetKeysMapDeterministicallyToSixCabVariants() {
        // Every built-in TrainType must map consistently without crashing.
        for trainType in TrainType.allCases {
            let mapped = Map3DCabModels.variant(forTrainType: trainType)
            XCTAssertTrue(Map3DCabVariant.allCases.contains(mapped))
        }

        // Verify semantic pairings across player TrainTypes.
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .steam), .steam)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .midsummerFormosa), .steam)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .highSpeed), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .maglev), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .taroko), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .puyuma), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .emu3000), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .apm), .airport)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .skyRail), .airport)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .monorail), .airport)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .alishan), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .blueTrain), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .emu100), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .a), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .emu800), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .c381), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .e200ChuKuang), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .e500ChuKuang), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .r200ChuKuang), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forTrainType: .pushPull), .standard)

        // Verify Far-LOD and real train keys resolve identically to their base keys.
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: "tarokoFar"), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: "emu800Far"), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: "taoyuanAirport2000Far"), .airport)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DMTRAirportLine.expressKey), .airport)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DN700SKamome.key), .maglev)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKumamotoTram.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNagasakiTram.Unit.type3000.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKagoshimaTram.Unit.type1000.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushuAsoboy.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushuKawasemiYamasemi.key), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushuKawasemiYamasemi.key + "Far"), .meiji)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushu783.key), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKyushu783.key + "Far"), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKeihan3000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKeihan3000.key + "Far"), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKeihan13000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DKeihan13000.key + "Far"), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNankai12000.key), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DNankai12000.key + "Far"), .slim)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DTrainSet.freightKey), .standard)
        XCTAssertEqual(Map3DCabModels.variant(forModelKey: Map3DFinlandSr2.key), .standard)

        // Non-train vehicles default `cabVariant` to nil on Pose so buses/cabins/ferries/aircraft stay unobstructed.
        let nonTrainPose = Map3DFollow.Pose(forward: Map3DPoint(1, 0, 0), nose: .zero, rail: .zero)
        XCTAssertNil(nonTrainPose.cabVariant)

        // Player train heads carry the configured cab variant through to Pose.
        let steamHead = Map3DTrains.Head(train: TrainID(rawValue: 7), point: .zero, cabVariant: .steam)
        XCTAssertEqual(steamHead.pose.cabVariant, .steam)
    }

    func testWindshieldRaindropAndWiperKinematicsRespectWeatherAndReduceMotion() {
        let dry = Map3DCabWindshieldState(rainAmount: 0, elapsedSeconds: 1.2)
        XCTAssertFalse(dry.drawsRaindrops)
        XCTAssertFalse(dry.wipersAreActive)
        XCTAssertEqual(dry.sweepProgress, 0)

        let snow = Map3DCabWindshieldState(rainAmount: 1.25, isSnow: true, elapsedSeconds: 1.2)
        XCTAssertFalse(snow.drawsRaindrops)
        XCTAssertFalse(snow.wipersAreActive)

        let underground = Map3DCabWindshieldState(rainAmount: 1.25, isUnderground: true, elapsedSeconds: 1.2)
        XCTAssertFalse(underground.drawsRaindrops)
        XCTAssertFalse(underground.wipersAreActive)

        let rain = Map3DCabWindshieldState(rainAmount: 1.0, elapsedSeconds: 1.2)
        let storm = Map3DCabWindshieldState(rainAmount: 1.25, elapsedSeconds: 1.2)
        let typhoon = Map3DCabWindshieldState(rainAmount: 1.5, elapsedSeconds: 1.2)
        XCTAssertTrue(rain.drawsRaindrops)
        XCTAssertTrue(rain.wipersAreActive)
        XCTAssertGreaterThan(rain.wiperCycleSeconds, storm.wiperCycleSeconds)
        XCTAssertGreaterThan(storm.wiperCycleSeconds, typhoon.wiperCycleSeconds)

        // Reduce motion disables wiper oscillation while keeping static droplet detection clean.
        let reduced = Map3DCabWindshieldState(rainAmount: 1.5, reduceMotion: true, elapsedSeconds: 0.55)
        XCTAssertTrue(reduced.drawsRaindrops)
        XCTAssertFalse(reduced.wipersAreActive)
        XCTAssertEqual(reduced.sweepProgress, 0)

        // Sampling across one full typhoon cycle sweeps past midpoint (>= 0.95) and returns near 0.
        var maxSweep: Float = 0
        var sawReturn = false
        let spec = Map3DCabVariant.maglev.spec
        let pivot = spec.wipers[0]
        var angles: [Float] = []
        for step in 0...40 {
            let t = Double(step) * typhoon.wiperCycleSeconds / 40.0
            let sample = Map3DCabWindshieldState(rainAmount: 1.5, elapsedSeconds: t)
            maxSweep = max(maxSweep, sample.sweepProgress)
            if sample.isReturningStroke { sawReturn = true }
            angles.append(sample.wiperAngle(for: pivot))
        }
        XCTAssertGreaterThan(maxSweep, 0.95)
        XCTAssertTrue(sawReturn)
        XCTAssertGreaterThan((angles.max() ?? 0) - (angles.min() ?? 0), 1.0)

        // Generated wiper blade triangles and shader parameters remain well-formed for every cab.
        for variant in Map3DCabVariant.allCases {
            let s = variant.spec
            let verts = Map3DCabWindshieldGeometry.wiperVertices(for: s, state: typhoon)
            XCTAssertEqual(verts.count, s.wipers.count * 12)
            let packed = Map3DCabWindshieldGeometry.shaderWipers(for: s, state: typhoon)
            XCTAssertGreaterThan(packed.glassSizeMetres.width, 0.5)
            XCTAssertGreaterThan(packed.glassSizeMetres.height, 0.45)
            if variant == .steam {
                XCTAssertEqual(packed.pivot0.lengthMetres, 0)
            } else {
                XCTAssertGreaterThan(packed.pivot0.lengthMetres, 0.25)
                XCTAssertGreaterThanOrEqual(packed.pivot0.xMetres, 0)
                XCTAssertLessThanOrEqual(packed.pivot0.xMetres, packed.glassSizeMetres.width)
            }
        }
    }

    func testReversedZDepthPartitionSeparatesWorldFromCloseCabAndLocalizesToggle() {
        var camera = Map3DCamera(
            target: Map3DPoint(0, 0, -60),
            distance: Map3DCamera.nearest,
            heading: 0,
            viewport: (width: 1_179, height: 2_556)
        )
        camera.pitch = .pi / 2 - Map3DFollow.cabLookDown
        camera.lens = Map3DFollow.cabLens

        func clipDepth(_ matrix: Map3DMatrix, atViewZ viewZ: Float) -> Float {
            // Eye-space point (0, 0, -viewZ, 1) -> `clip.z / clip.w` directly via col2 & col3.
            let wz = -viewZ
            let clipZ = matrix[2, 2] * wz + matrix[2, 3]
            let clipW = matrix[3, 2] * wz + matrix[3, 3]
            return clipZ / clipW
        }

        let worldProj = camera.scaledProjection(depthScale: Map3DCabViewMode.worldDepthScale)
        let worldNearZ = clipDepth(worldProj, atViewZ: camera.depthRange.near)
        let worldMidZ = clipDepth(worldProj, atViewZ: 120)
        let worldFarZ = clipDepth(worldProj, atViewZ: camera.depthRange.far)
        XCTAssertEqual(worldNearZ, Map3DCabViewMode.worldDepthScale, accuracy: 1e-4)
        XCTAssertLessThanOrEqual(worldMidZ, Map3DCabViewMode.worldDepthScale)
        XCTAssertEqual(worldFarZ, 0, accuracy: 1e-5)
        XCTAssertGreaterThan(worldNearZ, worldMidZ)
        XCTAssertGreaterThan(worldMidZ, worldFarZ)

        // Construct cab projection directly using the same scale/bias formula for view-space check.
        let aspect = max(camera.viewport.width, 1) / max(camera.viewport.height, 1)
        let f = 1 / tanf(camera.fieldOfViewTall / 2)
        let cabNear = Map3DCabViewMode.cabNear
        let cabFar = Map3DCabViewMode.cabFar
        let cabScale = Map3DCabViewMode.cabDepthScale
        let cabBias = Map3DCabViewMode.cabDepthBias
        let cabProj = Map3DMatrix(columns: [
            f / aspect, 0, 0, 0,
            0, f, 0, 0,
            0, 0, cabScale * (cabNear / (cabFar - cabNear)) - cabBias, -1,
            0, 0, cabScale * (cabNear * cabFar / (cabFar - cabNear)), 0,
        ])
        let cabNearZ = clipDepth(cabProj, atViewZ: cabNear)
        let cabDashZ = clipDepth(cabProj, atViewZ: 1.15)
        let cabBoilerZ = clipDepth(cabProj, atViewZ: 10.0)
        let cabFarZ = clipDepth(cabProj, atViewZ: cabFar)

        XCTAssertEqual(cabNearZ, 1.0, accuracy: 1e-4)
        XCTAssertEqual(cabFarZ, Map3DCabViewMode.cabDepthBias, accuracy: 1e-4)
        XCTAssertGreaterThan(cabBoilerZ, worldNearZ, "Entire cab depth band must sit strictly in front of world near plane")
        XCTAssertGreaterThan(cabDashZ, cabBoilerZ)
        XCTAssertGreaterThan(cabNearZ, cabDashZ)

        // User-facing toggle localization across zh-Hant, en, and ja.
        XCTAssertEqual(Map3DCabViewMode.toggleTitle(in: .traditionalChinese), "顯示駕駛台／純淨視野")
        XCTAssertEqual(Map3DCabViewMode.toggleTitle(in: .english), "Show Cab / Clean View")
        XCTAssertNotEqual(Map3DCabViewMode.toggleTitle(in: .japanese), "Show Cab / Clean View")
        XCTAssertEqual(Map3DCabViewMode.statusText(showsCab: true, in: .traditionalChinese), "純淨視野")
        XCTAssertEqual(Map3DCabViewMode.statusText(showsCab: false, in: .traditionalChinese), "顯示駕駛台")
        XCTAssertEqual(Map3DCabViewMode.modeLabel(showsCab: true, in: .english), "Cab Visible")
        XCTAssertEqual(Map3DCabViewMode.modeLabel(showsCab: false, in: .english), "Clean View")
        XCTAssertTrue(Map3DCabViewMode.defaultShowsCabInterior)
    }

    func testCabEnclosurePanelsSealWithoutObstructingWindshield() throws {
        let allowedPalette = Set(Map3DCabModels.meshPalette)

        func rayHitsTriangle(origin: Map3DPoint, direction: Map3DPoint, a: Map3DPoint, b: Map3DPoint, c: Map3DPoint) -> Float? {
            let e1 = b - a
            let e2 = c - a
            let h = direction.cross(e2)
            let det = e1.dot(h)
            guard abs(det) > 1e-6 else { return nil }
            let invDet = 1.0 / det
            let s = origin - a
            let u = s.dot(h) * invDet
            guard u >= 0, u <= 1 else { return nil }
            let q = s.cross(e1)
            let v = direction.dot(q) * invDet
            guard v >= 0, u + v <= 1 else { return nil }
            let t = e2.dot(q) * invDet
            return t > 1e-4 ? t : nil
        }

        func hitsAnyEnclosure(origin: Map3DPoint, target: Map3DPoint, vertices: [Map3DVertex]) -> Bool {
            guard let dir = (target - origin).normalized else { return false }
            for i in stride(from: 0, to: vertices.count, by: 3) {
                let a = Map3DPoint(vertices[i].x, vertices[i].y, vertices[i].z)
                let b = Map3DPoint(vertices[i + 1].x, vertices[i + 1].y, vertices[i + 1].z)
                let c = Map3DPoint(vertices[i + 2].x, vertices[i + 2].y, vertices[i + 2].z)
                if rayHitsTriangle(origin: origin, direction: dir, a: a, b: b, c: c) != nil {
                    return true
                }
            }
            return false
        }

        for variant in Map3DCabVariant.allCases {
            let spec = variant.spec
            let frame = spec.windshield
            let enclosure = Map3DCabModels.enclosureVertices(for: variant)

            XCTAssertFalse(enclosure.isEmpty, "Cab \(variant.rawValue) must include enclosure panels")
            XCTAssertEqual(enclosure.count % 3, 0, "Cab \(variant.rawValue) enclosure must be complete triangles")

            for i in stride(from: 0, to: enclosure.count, by: 3) {
                let v0 = enclosure[i]
                let v1 = enclosure[i + 1]
                let v2 = enclosure[i + 2]
                for v in [v0, v1, v2] {
                    XCTAssertTrue(allowedPalette.contains(v.color), "Enclosure color must come from Map3DPalette")
                    XCTAssertEqual(v.layer, Map3DVertex.plain, "Enclosure panels must not glow")
                }
                let a = Map3DPoint(v0.x, v0.y, v0.z)
                let b = Map3DPoint(v1.x, v1.y, v1.z)
                let c = Map3DPoint(v2.x, v2.y, v2.z)
                let cross = (b - a).cross(c - a)
                XCTAssertGreaterThan(cross.length, 1e-5, "Cab \(variant.rawValue) enclosure triangle must be non-degenerate")
                let unitNormal = try XCTUnwrap(cross.normalized)
                let storedNormal = Map3DPoint(v0.nx, v0.ny, v0.nz)
                XCTAssertEqual(storedNormal.length, 1.0, accuracy: 0.01)
                XCTAssertGreaterThan(storedNormal.dot(unitNormal), 0.99)

                // Every enclosure face winds inward toward the driver eye for portable backface culling.
                let centroid = Map3DPoint((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3, (a.z + b.z + c.z) / 3)
                let toEye = spec.eyeOffset - centroid
                XCTAssertGreaterThan(unitNormal.dot(toEye), 0, "Cab \(variant.rawValue) enclosure tri \(i / 3) should face inward toward driver")
            }

            // Rays from the driver eye through the interior of the windshield must NOT be blocked by enclosure panels.
            for u: Float in [0.25, 0.5, 0.75] {
                for v: Float in [0.25, 0.5, 0.75] {
                    let target = frame.point(u: u, v: v)
                    XCTAssertFalse(
                        hitsAnyEnclosure(origin: spec.eyeOffset, target: target, vertices: enclosure),
                        "Cab \(variant.rawValue) enclosure must not obstruct windshield at uv=(\(u), \(v))"
                    )
                }
            }
        }

        // Verify key previously exposed gaps are sealed by the procedural enclosure panels.
        for variant: Map3DCabVariant in [.standard, .slim, .maglev] {
            let spec = variant.spec
            let enclosure = Map3DCabModels.enclosureVertices(for: variant)
            let belowSillTarget = Map3DPoint(spec.windshield.bottomX, spec.eyeOffset.y, spec.windshield.bottomZ - 0.35)
            XCTAssertTrue(
                hitsAnyEnclosure(origin: spec.eyeOffset, target: belowSillTarget, vertices: enclosure),
                "Cab \(variant.rawValue) lower nose apron should seal below the front sill"
            )
            let outsideLeftTarget = Map3DPoint(spec.eyeOffset.x + 0.45, spec.windshield.leftY + 0.65, spec.eyeOffset.z)
            XCTAssertTrue(
                hitsAnyEnclosure(origin: spec.eyeOffset, target: outsideLeftTarget, vertices: enclosure),
                "Cab \(variant.rawValue) left cab wall should seal outside the left A-pillar"
            )
        }

        // Steam cab seals the open outer-left edge outside the left spectacle pillar while keeping forward eye close to glass.
        let steamSpec = Map3DCabVariant.steam.spec
        let steamEnclosure = Map3DCabModels.enclosureVertices(for: .steam)
        XCTAssertLessThan(steamSpec.windshield.bottomX - steamSpec.eyeOffset.x, 0.75, "Steam cab eye should sit close behind the spectacle window")
        let steamOutsideLeft = Map3DPoint(steamSpec.eyeOffset.x + 0.30, steamSpec.windshield.leftY + 0.45, steamSpec.eyeOffset.z)
        XCTAssertTrue(
            hitsAnyEnclosure(origin: steamSpec.eyeOffset, target: steamOutsideLeft, vertices: steamEnclosure),
            "Steam cab outer-left bulkhead should seal outside the left spectacle pillar"
        )
    }
}
