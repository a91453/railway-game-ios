import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): verifies pure-palette 3D cab mesh decoding,
/// geometry/bounds/winding, train-to-cab variant mapping, toggle localization,
/// cross-platform windshield raindrop & wiper kinematics, and reversed-Z depth partitioning.
final class Map3DCabInteriorTests: XCTestCase {
    private static let expectedTriangles: [Map3DCabVariant: Int] = [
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
            XCTAssertEqual(model.name, variant.rawValue)
            XCTAssertEqual(model.triangleCount, Self.expectedTriangles[variant])
            XCTAssertEqual(model.vertices.count, (Self.expectedTriangles[variant] ?? 0) * 3)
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

            // All wipers sit horizontally within the windshield bounds.
            XCTAssertFalse(spec.wipers.isEmpty)
            for wiper in spec.wipers {
                XCTAssertGreaterThan(wiper.pivotY, frame.rightY)
                XCTAssertLessThan(wiper.pivotY, frame.leftY)
                XCTAssertGreaterThan(wiper.bladeLength, 0.25)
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
            XCTAssertGreaterThan(packed.pivot0.lengthMetres, 0.25)
            XCTAssertGreaterThanOrEqual(packed.pivot0.xMetres, 0)
            XCTAssertLessThanOrEqual(packed.pivot0.xMetres, packed.glassSizeMetres.width)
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
}
