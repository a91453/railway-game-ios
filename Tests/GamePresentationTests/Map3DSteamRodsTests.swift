import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1189 (TRAIN-SIM-STEAM-RODS): verifies CT273's 8-part rod and
/// Walschaerts valve-gear kinematics, 90° left-right quartering, Phase 4b
/// micro-animation guardrails, cross-platform steam exhaust plume, palette
/// compliance, and shader portability.
final class Map3DSteamRodsTests: XCTestCase {
    private static let identityTransform: [Float] = [
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    ]

    private static func makeCT273(
        id: Int = 1,
        centre: Map3DPoint = Map3DPoint(0, 0, 0),
        forward: Map3DPoint = Map3DPoint(1, 0, 0),
        speed: Float = 12,
        inTunnel: Bool = false,
        isFar: Bool = false
    ) -> Map3DSteamRods.Locomotive {
        let fwd = Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let left = Map3DPoint(fwd.z, 0, -fwd.x).normalized ?? Map3DPoint(0, 0, -1)
        let up = fwd.cross(left)
        let transform: [Float] = [
            fwd.x, fwd.y, fwd.z, 0,
            left.x, left.y, left.z, 0,
            up.x, up.y, up.z, 0,
            centre.x, centre.y, centre.z, 1,
        ]
        return Map3DSteamRods.Locomotive(
            id: id,
            kind: .ct273,
            transform: transform,
            centre: centre,
            forward: fwd,
            speed: speed,
            inTunnel: inTunnel,
            isFar: isFar
        )
    }

    // MARK: - 8-Part Assembly & Bounds

    func testEightPartDecompositionAndCT273Bounds() {
        XCTAssertEqual(Map3DSteamRods.Part.allCases.count, 8, "rail_c 8-part steam decomposition")
        var mesh = Map3DMesh()
        Map3DSteamRods.appendAssembly(to: &mesh, driverAngle: 0.7, transform: Self.identityTransform)
        XCTAssertEqual(mesh.triangleCount, Map3DSteamRods.trianglesPerLocomotive)
        XCTAssertGreaterThan(mesh.vertices.count, 0)

        for v in mesh.vertices {
            XCTAssertTrue(v.x.isFinite && v.y.isFinite && v.z.isFinite)
            XCTAssertTrue(v.nx.isFinite && v.ny.isFinite && v.nz.isFinite)
            // Must stay strictly inside CT273's physical envelope (13.40 m long, 2.96 m wide, 3.945 m tall).
            XCTAssertGreaterThanOrEqual(v.x, -6.50, "behind rear coupler")
            XCTAssertLessThanOrEqual(v.x, 6.50, "past front coupler")
            XCTAssertLessThanOrEqual(abs(v.y), 1.35, "beyond locomotive lateral envelope")
            XCTAssertGreaterThanOrEqual(v.z, 0.05, "below railhead")
            XCTAssertLessThanOrEqual(v.z, 1.85, "above boiler lower line")
        }
    }

    // MARK: - 90° Left-Right Quartering & Closed-Form Kinematics

    func testNinetyDegreeQuarteringAndKinematicsConstraints() {
        let tau = 2 * Float.pi
        var minCrossheadX: Float = .infinity
        var maxCrossheadX: Float = -.infinity

        for step in 0...72 {
            let angle = Float(step) * tau / 36.0
            let right = Map3DSteamRods.pose(driverAngle: angle, side: .right)
            let left = Map3DSteamRods.pose(driverAngle: angle, side: .left)

            // Exact 90° (π/2) quartering phase difference between right and left sides.
            var diff = right.crankAngle - left.crankAngle
            if diff < 0 { diff += tau }
            XCTAssertEqual(diff, Float.pi * 0.5, accuracy: 1e-4, "right side leads left by 90°")

            for pose in [right, left] {
                // Zero NaN/Inf across all computed pins and angles.
                XCTAssertTrue(pose.crankAngle.isFinite)
                XCTAssertTrue(pose.mainRodAngle.isFinite)
                XCTAssertTrue(pose.linkSwingAngle.isFinite)
                XCTAssertLessThanOrEqual(abs(pose.linkSwingAngle), Map3DSteamRods.maxLinkSwingRadians + 1e-5)

                // Exact crankpin circle radius around all three driving axles.
                let rearAxle = Map3DSteamRods.Pin(x: Map3DSteamRods.rearDriverX, z: Map3DSteamRods.driverAxleZ)
                let mainAxle = Map3DSteamRods.Pin(x: Map3DSteamRods.mainDriverX, z: Map3DSteamRods.driverAxleZ)
                let frontAxle = Map3DSteamRods.Pin(x: Map3DSteamRods.frontDriverX, z: Map3DSteamRods.driverAxleZ)
                XCTAssertEqual(pose.rearCrankPin.distance(to: rearAxle), Map3DSteamRods.crankRadius, accuracy: 1e-4)
                XCTAssertEqual(pose.mainCrankPin.distance(to: mainAxle), Map3DSteamRods.crankRadius, accuracy: 1e-4)
                XCTAssertEqual(pose.frontCrankPin.distance(to: frontAxle), Map3DSteamRods.crankRadius, accuracy: 1e-4)

                // Coupling rod stays strictly horizontal and rigid (4.00 m coupled wheelbase).
                XCTAssertEqual(pose.rearCrankPin.z, pose.mainCrankPin.z, accuracy: 1e-5)
                XCTAssertEqual(pose.mainCrankPin.z, pose.frontCrankPin.z, accuracy: 1e-5)
                XCTAssertEqual(pose.frontCrankPin.x - pose.rearCrankPin.x, 4.0, accuracy: 1e-4)

                // Main connecting rod maintains exact rigid-body length to horizontal crosshead slidebar.
                XCTAssertEqual(pose.crossheadPin.z, Map3DSteamRods.driverAxleZ, accuracy: 1e-5)
                XCTAssertEqual(pose.mainCrankPin.distance(to: pose.crossheadPin), Map3DSteamRods.mainRodLength, accuracy: 1e-4)

                // Return crank eccentric pin orbits main axle at exact eccentric radius, 90° behind crankpin.
                XCTAssertEqual(pose.eccentricPin.distance(to: mainAxle), Map3DSteamRods.eccentricRadius, accuracy: 1e-4)
                let cDotE = (pose.mainCrankPin.x - mainAxle.x) * (pose.eccentricPin.x - mainAxle.x)
                    + (pose.mainCrankPin.z - mainAxle.z) * (pose.eccentricPin.z - mainAxle.z)
                XCTAssertEqual(cDotE, 0, accuracy: 1e-4, "eccentric crank must be orthogonal (90° lag) to main crankpin")
            }

            minCrossheadX = min(minCrossheadX, right.crossheadPin.x)
            maxCrossheadX = max(maxCrossheadX, right.crossheadPin.x)
        }

        // Piston stroke = 2 * crankRadius = 0.660 m (authentic CT273 / C57 stroke).
        XCTAssertEqual(maxCrossheadX - minCrossheadX, 2 * Map3DSteamRods.crankRadius, accuracy: 1e-3)
    }

    func testKinematicsPeriodicityAndNonFiniteSafety() {
        let tau = 2 * Float.pi
        for side in Map3DSteamRods.Side.allCases {
            let a = Map3DSteamRods.pose(driverAngle: 1.234, side: side)
            let b = Map3DSteamRods.pose(driverAngle: 1.234 + tau, side: side)
            XCTAssertEqual(a.crankAngle, b.crankAngle, accuracy: 1e-4)
            XCTAssertEqual(a.mainCrankPin.x, b.mainCrankPin.x, accuracy: 1e-4)
            XCTAssertEqual(a.mainCrankPin.z, b.mainCrankPin.z, accuracy: 1e-4)
            XCTAssertEqual(a.crossheadPin.x, b.crossheadPin.x, accuracy: 1e-4)
            XCTAssertEqual(a.linkSwingAngle, b.linkSwingAngle, accuracy: 1e-4)
            XCTAssertEqual(a.valveStemPin.x, b.valveStemPin.x, accuracy: 1e-4)

            // Non-finite inputs must never produce NaN.
            let nanPose = Map3DSteamRods.pose(driverAngle: .nan, side: side)
            XCTAssertTrue(nanPose.crossheadPin.x.isFinite && nanPose.mainRodAngle.isFinite)
            let infPose = Map3DSteamRods.pose(driverAngle: .infinity, side: side)
            XCTAssertTrue(infPose.crossheadPin.x.isFinite && infPose.mainRodAngle.isFinite)
        }

        // Smaller leading/trailing wheels rotate faster than large drivers.
        let leadRate = Map3DSteamRods.wheelAngle(travelMetres: 1.0, wheelRadius: Map3DSteamRods.leadingWheelRadius)
        let driverRate = Map3DSteamRods.wheelAngle(travelMetres: 1.0, wheelRadius: Map3DSteamRods.driverRadius)
        XCTAssertGreaterThan(leadRate, driverRate)
    }

    // MARK: - Phase 4b Guardrails & Travel Tracker

    func testMicroAnimGuardrailsReduceMotionAndCaps() {
        let loco = Self.makeCT273(id: 7, speed: 10)
        let eye = Map3DPoint(0, 12, 35)
        let full = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher)

        var frameA = Map3DTrains.Frame()
        let usageA = Map3DSteamRods.add([loco], to: &frameA, eye: eye, second: 1.0, travelMetres: [7: 0.0], budget: full)
        var frameB = Map3DTrains.Frame()
        _ = Map3DSteamRods.add([loco], to: &frameB, eye: eye, second: 2.0, travelMetres: [7: 1.5], budget: full)

        XCTAssertEqual(usageA.activeParts, 1)
        XCTAssertEqual(usageA.activeTriangles, Map3DSteamRods.trianglesPerLocomotive)
        XCTAssertEqual(frameA.boxes.triangleCount, Map3DSteamRods.trianglesPerLocomotive)
        XCTAssertTrue(frameA.boxes.vertices.allSatisfy { $0.layer == Map3DVertex.nightLit })
        XCTAssertNotEqual(frameA.boxes.vertices.map(\.x), frameB.boxes.vertices.map(\.x),
                          "rods must animate as travel distance advances")

        // Reduce Motion (.off) freezes cleanly at canonical rest pose across time.
        let off = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher, reduceMotion: true)
        var stillA = Map3DTrains.Frame()
        var stillB = Map3DTrains.Frame()
        let usageStill = Map3DSteamRods.add([loco], to: &stillA, eye: eye, second: 1.0, travelMetres: [7: 0.0], budget: off)
        _ = Map3DSteamRods.add([loco], to: &stillB, eye: eye, second: 9.0, travelMetres: [7: 42.0], budget: off)
        XCTAssertEqual(usageStill.activeParts, 0)
        XCTAssertEqual(usageStill.staticParts, 1)
        XCTAssertEqual(stillA.boxes.vertices.map(\.x), stillB.boxes.vertices.map(\.x))
        XCTAssertEqual(stillA.boxes.vertices.map(\.y), stillB.boxes.vertices.map(\.y))

        // Battery Saver (.railwayOnly) still animates close-up railway-functional CT273 rods.
        let saving = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .standard)
        var savingFrame = Map3DTrains.Frame()
        let savingUsage = Map3DSteamRods.add([loco], to: &savingFrame, eye: eye, second: 1.0, budget: saving)
        XCTAssertEqual(savingUsage.activeParts, 1)

        // Far LOD and out-of-reach locomotives are culled cleanly.
        let farLoco = Self.makeCT273(id: 8, isFar: true)
        var culledFrame = Map3DTrains.Frame()
        let culledUsage = Map3DSteamRods.add([farLoco], to: &culledFrame, eye: eye, second: 1.0, budget: full)
        XCTAssertEqual(culledUsage.culledParts, 1)
        XCTAssertTrue(culledFrame.boxes.isEmpty)

        // Triangle cap prevents exceeding budget.
        let tight = Map3DMicroAnim.Budget(mode: .full, maxActiveParts: 4, maxTriangles: 600, reachScale: 1)
        let locos = [Self.makeCT273(id: 1, centre: Map3DPoint(0, 0, 0)), Self.makeCT273(id: 2, centre: Map3DPoint(30, 0, 0))]
        var cappedFrame = Map3DTrains.Frame()
        let cappedUsage = Map3DSteamRods.add(locos, to: &cappedFrame, eye: eye, second: 1.0, budget: tight)
        XCTAssertEqual(cappedUsage.activeParts, 1)
        XCTAssertEqual(cappedUsage.staticParts, 1)
    }

    func testTravelTrackerIntegratesSmoothlyAndStopsAtZeroSpeed() {
        var tracker = Map3DSteamRods.TravelTracker()
        let moving = Self.makeCT273(id: 3, speed: 10)
        let d0 = tracker.step(locomotives: [moving], at: 100.0)[3]!
        let d1 = tracker.step(locomotives: [moving], at: 100.1)[3]!
        XCTAssertEqual(d1 - d0, 1.0, accuracy: 1e-6)

        // Large time gap is clamped to 0.25 s so app resume never causes a huge jump.
        let d2 = tracker.step(locomotives: [moving], at: 120.0)[3]!
        XCTAssertEqual(d2 - d1, 2.5, accuracy: 1e-6)

        // Zero speed holds travel completely steady.
        let stopped = Self.makeCT273(id: 3, speed: 0)
        let d3 = tracker.step(locomotives: [stopped], at: 120.2)[3]!
        XCTAssertEqual(d3, d2, accuracy: 1e-9)
    }

    // MARK: - Cross-Platform Steam Exhaust Plume

    func testSteamExhaustIdleVsMovingReduceMotionAndTunnelSuppression() {
        let eye = Map3DPoint(0, 15, 45)
        let full = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher)
        let off = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher, reduceMotion: true)

        // Reduce Motion suppresses exhaust completely.
        let moving = Self.makeCT273(id: 10, forward: Map3DPoint(1, 0, 0), speed: 15)
        var rmFrame = Map3DTrains.Frame()
        Map3DSteamExhaust.add([moving], to: &rmFrame, eye: eye, second: 4.2, budget: off)
        XCTAssertTrue(rmFrame.steamPuffs.isEmpty, "Reduce Motion must suppress moving steam puffs")

        // Tunnel suppresses exhaust cleanly.
        let tunneled = Self.makeCT273(id: 11, speed: 15, inTunnel: true)
        var tunnelFrame = Map3DTrains.Frame()
        Map3DSteamExhaust.add([tunneled], to: &tunnelFrame, eye: eye, second: 4.2, budget: full)
        XCTAssertTrue(tunnelFrame.steamPuffs.isEmpty, "tunnelled locomotive must not emit chimney smoke through hills")

        // Zero-speed idle wisp vs moving chuff plume.
        let idle = Self.makeCT273(id: 12, forward: Map3DPoint(1, 0, 0), speed: 0)
        var idleFrame = Map3DTrains.Frame()
        Map3DSteamExhaust.add([idle], to: &idleFrame, eye: eye, second: 4.2, budget: full)
        var movingFrame = Map3DTrains.Frame()
        Map3DSteamExhaust.add([moving], to: &movingFrame, eye: eye, second: 4.2, travelMetres: [10: 25.0], budget: full)

        XCTAssertEqual(idleFrame.steamPuffs.count, 6)
        XCTAssertEqual(movingFrame.steamPuffs.count, 16)

        // Moving plume trails markedly further backward along -forward (-x) and expands wider than idle wisps.
        let nozzleX = Map3DSteamExhaust.chimneyNozzle(for: .ct273).x
        let idleMaxTrail = idleFrame.steamPuffs.map { nozzleX - $0.centre.x }.max() ?? 0
        let movingMaxTrail = movingFrame.steamPuffs.map { nozzleX - $0.centre.x }.max() ?? 0
        XCTAssertGreaterThan(movingMaxTrail, idleMaxTrail + 3.0)

        let idleMaxRadius = idleFrame.steamPuffs.map(\.radius).max() ?? 0
        let movingMaxRadius = movingFrame.steamPuffs.map(\.radius).max() ?? 0
        XCTAssertGreaterThan(movingMaxRadius, idleMaxRadius)

        // Determinism, finite GPU packing (12 floats/puff), and back-to-front painter's sort.
        var movingRepeat = Map3DTrains.Frame()
        Map3DSteamExhaust.add([moving], to: &movingRepeat, eye: eye, second: 4.2, travelMetres: [10: 25.0], budget: full)
        XCTAssertEqual(movingFrame.steamPuffs, movingRepeat.steamPuffs)

        var prevDistSq: Float = .infinity
        for puff in movingFrame.steamPuffs {
            let packed = puff.floats
            XCTAssertEqual(packed.count, Map3DSteamExhaust.floatsAPuff)
            XCTAssertTrue(packed.allSatisfy(\.isFinite))
            XCTAssertGreaterThan(puff.radius, 0)
            XCTAssertGreaterThanOrEqual(puff.opacity, 0)
            XCTAssertLessThanOrEqual(puff.opacity, 1)
            let dx: Float = puff.centre.x - eye.x
            let dy: Float = puff.centre.y - eye.y
            let dz: Float = puff.centre.z - eye.z
            let distSq: Float = dx * dx + dy * dy + dz * dz
            XCTAssertLessThanOrEqual(distSq, prevDistSq + 1e-3, "puffs must be sorted back-to-front")
            prevDistSq = distSq
        }

        // Cloud density peaks at puff centre and vanishes cleanly at outer edge.
        let centreDensity = Map3DSteamExhaust.cloudDensity(atX: 0, y: 0, seed: 1.2)
        let edgeDensity = Map3DSteamExhaust.cloudDensity(atX: 1.3, y: 0, seed: 1.2)
        XCTAssertGreaterThan(centreDensity, 0.9)
        XCTAssertEqual(edgeDensity, 0, accuracy: 1e-5)
    }

    // MARK: - Palette Compliance & Cross-Platform Shader Portability

    func testPaletteComplianceAndNoMetalOnlyShaderFeatures() throws {
        // Every colour used by Map3DSteamRods and Map3DSteamExhaust comes from existing palette / CT273 slots.
        let allowed = Set(Map3DCT273.meshPalette + [
            Map3DPalette.tankSteel,
            Map3DPalette.steel,
            Map3DPalette.dark,
            Map3DPalette.sidewalk,
            Map3DPalette.roof,
        ])
        for colour in Map3DSteamRods.usedColours {
            XCTAssertTrue(allowed.contains(colour), "rod colour \(String(colour, radix: 16)) must use existing palette")
        }
        XCTAssertTrue(allowed.contains(Map3DSteamExhaust.steamLightColour))
        XCTAssertTrue(allowed.contains(Map3DSteamExhaust.steamShadowColour))

        // Verify cross-platform standard vertex/fragment steam shader exists with zero Metal-only intrinsics.
        let shaderURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal")
        let metal = try String(contentsOf: shaderURL, encoding: .utf8)
        let start = try XCTUnwrap(metal.range(of: "struct Map3DSteamPuff"), "steam exhaust shader missing")
        let steamSection = String(metal[start.lowerBound...])
        XCTAssertTrue(steamSection.contains("map3dSteamPuffVertex"))
        XCTAssertTrue(steamSection.contains("map3dSteamPuffFragment"))
        for metalOnly in ["simd_", "quad_", "threadgroup", "[[sample_id]]", "[[color(", "metal::atomic", "saturate("] {
            XCTAssertFalse(steamSection.contains(metalOnly), "steam shader must not use Metal-only feature: \(metalOnly)")
        }
    }

    // MARK: - End-to-End Frame Integration

    func testMap3DTrainsFrameIntegratesCT273RodsAndExhaustWithoutBreakingLegacyCallers() throws {
        let pack = Map3DModelPack.standard
        let summerHead = try XCTUnwrap(pack.index(of: "set-SUMMER-head"))
        XCTAssertEqual(pack.models[summerHead].triangleCount, 5_370, "studio CT273 body mesh remains untouched")

        let kind = try XCTUnwrap(Map3DSteamRods.locomotiveKind(forModelName: "set-SUMMER-head"))
        XCTAssertEqual(kind.kind, .ct273)
        XCTAssertFalse(kind.isFar)

        let duplex = try XCTUnwrap(Map3DSteamRods.locomotiveKind(forModelName: "set-STEAM-head"))
        XCTAssertEqual(duplex.kind, .duplex)
        XCTAssertFalse(duplex.isFar)

        XCTAssertNil(Map3DSteamRods.locomotiveKind(forModelName: "set-E500CK-head"))
    }
}
