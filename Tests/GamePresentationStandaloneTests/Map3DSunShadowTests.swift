import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 357: the sun's shadow map, worked out without a GPU: which
/// quality draws it, the square it covers, how the sun sees it, when it is
/// drawn again, and the numbers the shaders and the Metal view keep.
final class Map3DSunShadowTests: XCTestCase {
    private static let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    /// Saving draws none, and Automatic none when it saves; a GPU over its
    /// budget (or High on a phone about to slow down) draws a smaller map
    /// less often.
    func testWhichQualityDrawsTheSunsShadows() {
        let full = Map3DSunShadow.Plan(size: 2_048, interval: 0.25), lowered = Map3DSunShadow.Plan(size: 1_024, interval: 1)
        // Map3D phone performance, step 5: Automatic's lowered plan also
        // takes one compare; High Quality's keeps four.
        let automaticLowered = Map3DSunShadow.Plan(size: 1_024, interval: 1, taps: 1)
        for heat in [Map3DQuality.Heat.nominal, .critical] {
            XCTAssertNil(Map3DSunShadow.plan(.saving, lowPower: false, heat: heat, overBudget: false))
        }
        XCTAssertEqual(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .fair, overBudget: false), full)
        XCTAssertEqual(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: true), automaticLowered)
        XCTAssertNil(Map3DSunShadow.plan(.automatic, lowPower: true, heat: .nominal, overBudget: false))
        XCTAssertNil(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .serious, overBudget: false))
        XCTAssertEqual(Map3DSunShadow.plan(.high, lowPower: true, heat: .serious, overBudget: true), full)
        XCTAssertEqual(Map3DSunShadow.plan(.high, lowPower: false, heat: .critical, overBudget: false), lowered)
    }

    /// The square grows with the camera's distance in steps of 1.3, from
    /// 220 m half a side; out past 4 km there are none.
    func testTheSquareGrowsInSteps() {
        XCTAssertEqual(Map3DSunShadow.extent(distance: 60), 220)
        XCTAssertEqual(Map3DSunShadow.extent(distance: 200), 220)
        XCTAssertEqual(Map3DSunShadow.extent(distance: 210), 220 * 1.3, accuracy: 0.01)
        // The map's usual 800 m view: 880 m wanted, 1,062 m given.
        XCTAssertEqual(Map3DSunShadow.extent(distance: 800), 220 * powf(1.3, 6), accuracy: 0.1)
        var last: Float = 0
        for distance in stride(from: Float(60), through: 4_000, by: 10) {
            let extent = Map3DSunShadow.extent(distance: distance)
            XCTAssertGreaterThanOrEqual(extent, last)
            XCTAssertGreaterThanOrEqual(extent, min(distance * 1.1, 1_800) - 0.01, "covers what the camera sees round its target")
            last = extent
        }
        XCTAssertLessThan(last, 1_800 * 1.3)
        XCTAssertNotNil(Map3DSunShadow.region(target: .zero, distance: 4_000, sun: .up, size: 2_048))
        XCTAssertNil(Map3DSunShadow.region(target: .zero, distance: 4_001, sun: .up, size: 2_048))
        // A metre a texel or so at the usual view.
        let region = try? XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: .up, size: 2_048))
        XCTAssertEqual(region?.texel ?? 0, 1.04, accuracy: 0.01)
    }

    /// The sun at the horizon is lifted, so a shadow stays finite.
    func testTheSunNeverGrazes() {
        let low = Map3DSunShadow.sunWay(Map3DPoint(1, 0.01, 0.2))
        XCTAssertEqual(low.y, Map3DSunShadow.lowestSun, accuracy: 1e-5)
        XCTAssertEqual(low.length, 1, accuracy: 1e-5)
        XCTAssertGreaterThan(low.x, 0)
        let noon = Map3DLighting(minute: 12 * 60).sunDirection
        XCTAssertEqual(Map3DSunShadow.sunWay(noon), noon.normalized)
        // Every hour of daylight keeps the game's own sun.
        for hour in 7...17 {
            let sun = Map3DLighting(minute: Double(hour * 60)).sunDirection
            XCTAssertGreaterThan(sun.y, Map3DSunShadow.lowestSun, "\(hour)")
        }
    }

    /// The sun sees the target in the middle of the square, a building's
    /// top where its shadow falls on the ground, and what is nearer the
    /// sun nearer in depth.
    func testTheSunSeesTheSquare() throws {
        let sun = Map3DLighting(minute: 15 * 60).sunDirection
        let target = Map3DPoint(1_234, 8, -567)
        let region = try XCTUnwrap(Map3DSunShadow.region(target: target, distance: 800, sun: sun, size: 2_048))
        let matrix = region.matrix
        let middle = try XCTUnwrap(matrix.project(region.centre))
        XCTAssertEqual(middle.x, 0, accuracy: region.texel / region.extent)
        XCTAssertEqual(middle.y, 0, accuracy: region.texel / region.extent)
        XCTAssertEqual(middle.z, 0.5, accuracy: 1e-4)
        // The target is within a quarter of the square of its middle.
        let seen = try XCTUnwrap(matrix.project(target))
        XCTAssertLessThan(max(abs(seen.x), abs(seen.y)), 0.2)
        // A 40 m roof's corner and its shadow's corner on the ground.
        let top = target + Map3DPoint(30, 40, 20)
        let way = Map3DSunShadow.sunWay(sun)
        let shadow = top - way * ((top.y - target.y) / way.y)
        let a = try XCTUnwrap(matrix.project(top)), b = try XCTUnwrap(matrix.project(shadow))
        XCTAssertEqual(a.x, b.x, accuracy: 1e-4)
        XCTAssertEqual(a.y, b.y, accuracy: 1e-4)
        XCTAssertLessThan(a.z, b.z, "the roof is nearer the sun")
        XCTAssertEqual(b.z - a.z, (top - shadow).length / (2 * Map3DSunShadow.depthReach), accuracy: 1e-4)
        // The square's side is twice the extent across the sun's way.
        let (right, _, _) = region.axes
        let edge = try XCTUnwrap(matrix.project(region.centre + right * region.extent))
        XCTAssertEqual(edge.x - middle.x, 1, accuracy: 1e-4)
        // The chunks the sun sees round it are found as the camera's are.
        XCTAssertTrue(Map3DCamera.sees(minimum: target - Map3DPoint(10, 10, 10), maximum: target + Map3DPoint(10, 50, 10), through: matrix))
        XCTAssertFalse(Map3DCamera.sees(minimum: target + Map3DPoint(5_000, 0, 5_000), maximum: target + Map3DPoint(5_100, 30, 5_100), through: matrix))
    }

    /// Moving the square moves it by whole texels, so a shadow's edge
    /// falls on the same texels after the map is drawn again.
    func testTheSquareMovesByWholeTexels() throws {
        let sun = Map3DLighting(minute: 10 * 60).sunDirection
        let a = try XCTUnwrap(Map3DSunShadow.region(target: Map3DPoint(0, 0, 0), distance: 800, sun: sun, size: 2_048))
        let b = try XCTUnwrap(Map3DSunShadow.region(target: Map3DPoint(700, 0, -300), distance: 800, sun: sun, size: 2_048))
        XCTAssertNotEqual(a.centre, b.centre)
        let point = Map3DPoint(321.7, 12.3, -98.1)
        let p = try XCTUnwrap(a.matrix.project(point)), q = try XCTUnwrap(b.matrix.project(point))
        let texels = Float(a.size) / 2
        for shift in [(p.x - q.x) * texels, (p.y - q.y) * texels] {
            XCTAssertEqual(shift, shift.rounded(), accuracy: 0.02)
        }
    }

    /// Drawn again when the sun turns half a degree, the target moves a
    /// quarter of the square or the camera pulls out a step; not for less.
    func testWhenTheMapIsDrawnAgain() throws {
        func region(_ target: Map3DPoint, _ distance: Float = 800, minute: Double = 12 * 60) throws -> Map3DSunShadow.Region {
            try XCTUnwrap(Map3DSunShadow.region(target: target, distance: distance, sun: Map3DLighting(minute: minute).sunDirection, size: 2_048))
        }
        let drawn = try region(.zero)
        XCTAssertFalse(drawn.isStale(for: try region(.zero)))
        XCTAssertFalse(drawn.isStale(for: try region(Map3DPoint(80, 3, -60))), "within an eighth of the square")
        XCTAssertTrue(drawn.isStale(for: try region(Map3DPoint(300, 0, 0))), "moved on")
        XCTAssertFalse(drawn.isStale(for: try region(.zero, 820)), "the same step")
        XCTAssertTrue(drawn.isStale(for: try region(.zero, 1_200)), "a step out")
        XCTAssertFalse(drawn.isStale(for: try region(.zero, minute: 12 * 60 + 1)), "a game minute: the sun turns a quarter of a degree")
        XCTAssertTrue(drawn.isStale(for: try region(.zero, minute: 12 * 60 + 5)), "five game minutes")
        let small = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: Map3DLighting(minute: 12 * 60).sunDirection, size: 1_024))
        XCTAssertTrue(drawn.isStale(for: small), "a smaller map")
    }

    /// By day the sun's shadows show; as it sets they go, and at night
    /// there are none. Decision 232's soft ones stay, fainter beside them.
    func testTheShadowsFollowTheDay() {
        let noon = Map3DLighting(minute: 12 * 60), midnight = Map3DLighting(minute: 0)
        XCTAssertEqual(Map3DSunShadow.strength(noon), 1, accuracy: 1e-5)
        XCTAssertEqual(Map3DSunShadow.strength(midnight), 0, accuracy: 1e-5)
        XCTAssertEqual(Map3DSunShadow.strength(Map3DLighting(minute: 20 * 60)), 0, accuracy: 1e-5)
        var last: Float = 2
        for minute in stride(from: 17 * 60, through: 20 * 60, by: 10) {
            let strength = Map3DSunShadow.strength(Map3DLighting(minute: Double(minute)))
            XCTAssertLessThanOrEqual(strength, last + 1e-5, "fades as the sun sets")
            last = strength
        }
        XCTAssertEqual(Map3DSunShadow.blobStrength(noon, drawn: true), Map3DShadow.strength(noon) * Map3DSunShadow.blobShare, accuracy: 1e-5)
        XCTAssertEqual(Map3DSunShadow.blobStrength(noon, drawn: false), Map3DShadow.strength(noon))
        XCTAssertEqual(Map3DSunShadow.blobStrength(midnight, drawn: true), Map3DShadow.strength(midnight), accuracy: 1e-5)
    }

    /// The rows: the matrix, then the strength, a texel, the normal's
    /// offset and the bias; none drawn, strength 0.
    func testTheRows() throws {
        let noon = Map3DLighting(minute: 12 * 60)
        let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: noon.sunDirection, size: 2_048))
        let rows = Map3DSunShadow.rows(region, lighting: noon)
        XCTAssertEqual(rows.count, 20)
        XCTAssertEqual(Array(rows.prefix(16)), region.matrix.columns)
        XCTAssertEqual(rows[16], 1, accuracy: 1e-5)
        XCTAssertEqual(rows[17], 1 / 2_048)
        XCTAssertEqual(rows[18], region.texel, accuracy: 1e-5)
        XCTAssertEqual(rows[19], 0.3 / 8_000, accuracy: 1e-9)
        let none = Map3DSunShadow.rows(nil, lighting: noon)
        XCTAssertEqual(none.count, 20)
        XCTAssertEqual(none[16], 0)
    }

    /// The shader reads the rows where the uniforms end, fades the shadows
    /// at the square's edge and looks them up as here; the Metal view
    /// biases the depth it draws by these numbers.
    func testTheShaderAndTheViewKeepTheSameNumbers() throws {
        let shaders = try String(contentsOf: Self.app.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        let layout = try XCTUnwrap(shaders.range(of: "float4 glint;\n    float4x4 sunMatrix;\n    float4 sunShadow;\n"))
        XCTAssertFalse(layout.isEmpty)
        XCTAssertTrue(shaders.contains("smoothstep(\(Map3DSunShadow.fadeFrom), 1.0, edge)"))
        XCTAssertTrue(shaders.contains("compare_func::less_equal"))
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("Map3DSunShadow.rows("))
        XCTAssertTrue(view.contains("slopeScale: Map3DSunShadow.slopeScale, clamp: Map3DSunShadow.slopeClampDepth"))
        XCTAssertTrue(view.contains("Map3DSunShadow.blobStrength("))
    }

    /// Decision 357 (continued): the map is 16-bit depth, in its texture and
    /// in the pipeline that draws it, and a step of it is finer than the
    /// depth bias, so the bias still clears the rounding at the far reach.
    func testTheMapIsSixteenBitDepthFinerThanTheBias() throws {
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("pixelFormat: .depth16Unorm, width: side"))
        XCTAssertTrue(view.contains("sun.depthAttachmentPixelFormat = .depth16Unorm"))
        let step = 2 * Map3DSunShadow.depthReach / 65_535
        XCTAssertLessThan(step, 0.13)
        XCTAssertGreaterThan(Map3DSunShadow.depthBias, 2 * step)
        XCTAssertLessThan(Map3DSunShadow.slopeClamp, Map3DSunShadow.depthReach)
    }

    /// The shader's four taps are weighted to a tent (weights 16 in all),
    /// not averaged.
    func testTheShaderFiltersWithATent() throws {
        let shaders = try String(contentsOf: Self.app.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        XCTAssertTrue(shaders.contains("float2 w0 = 3.0 - 2.0 * f, w1 = 1.0 + 2.0 * f;"))
        XCTAssertTrue(shaders.contains("seen *= 1.0 / 16.0;"))
        // Four for the tent, one for Automatic over its budget (step 5).
        XCTAssertEqual(shaders.components(separatedBy: "sunShadow.sample_compare(").count - 1, 5)
        XCTAssertTrue(shaders.contains("Copyright (c) 2025-2026"))
    }

    /// Map3D phone performance, step 5: Automatic over its budget takes
    /// one compare, which the rows give as a negative texel; everything
    /// else keeps the tent of four.
    func testAutomaticOverBudgetTakesOneCompare() throws {
        XCTAssertEqual(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: true)?.taps, 1)
        XCTAssertEqual(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: false)?.taps, 4)
        XCTAssertEqual(Map3DSunShadow.plan(.high, lowPower: false, heat: .critical, overBudget: true)?.taps, 4)
        let noon = Map3DLighting(minute: 12 * 60)
        let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 800, sun: noon.sunDirection, size: 1_024))
        XCTAssertEqual(Map3DSunShadow.rows(region, lighting: noon, taps: 1)[17], -1 / 1_024)
        XCTAssertEqual(Map3DSunShadow.rows(region, lighting: noon, taps: 4)[17], 1 / 1_024)
        XCTAssertEqual(Map3DSunShadow.rows(region, lighting: noon), Map3DSunShadow.rows(region, lighting: noon, taps: 4))
        let shaders = try String(contentsOf: Self.app.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        XCTAssertTrue(shaders.contains("float texel = abs(uniforms.sunShadow.y)"))
        XCTAssertTrue(shaders.contains("if (shadowSingleTap || uniforms.sunShadow.y < 0.0) { return mix(1.0, sunShadow.sample_compare(s, uv, depth), fade); }"))
        XCTAssertTrue(shaders.contains("if (!enableSunShadow) { return 1.0; }"))
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("Map3DSunShadow.rows(sun, lighting: shown, taps: sunPlan?.taps ?? Map3DSunShadow.taps)"))
    }

    /// Map3D phone performance, step 5: the benches, bins and vending
    /// machines cast no sun shadow; the trees, street lights, poles and
    /// signals still do.
    func testSmallStreetFurnitureCastsNone() throws {
        let pack = Map3DModelPack.standard
        let none = Map3DSunShadow.propsCastingNone(in: pack)
        XCTAssertFalse(none.isEmpty)
        for index in none {
            let model = pack.models[index]
            XCTAssertLessThanOrEqual(model.maximum.z - model.minimum.z, Map3DSunShadow.smallHeight, model.name)
        }
        for prop in [Map3DProp.tree, .lamp, .pole, .signalGo, .signalStop, .signalAmber] {
            let index = try XCTUnwrap(pack.index(of: prop.modelName), prop.rawValue)
            XCTAssertFalse(none.contains(index), prop.rawValue)
        }
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("(fine || !sunCastingNone.contains(run.model))"))
    }

    /// Map3D phone performance, step 5: afar, the sun's map casts the
    /// simplified city from 16 m up, or from the camera's level when that
    /// leaves out more.
    func testAfarOnlyTheLargerCityCasts() {
        XCTAssertEqual(Map3DSunShadow.farFromRank, Map3DFarDetail.rank(size: 16))
        XCTAssertEqual(Map3DSunShadow.farLevel(0), Map3DSunShadow.farFromRank)
        XCTAssertEqual(Map3DSunShadow.farLevel(Map3DFarDetail.always), Map3DFarDetail.always)
    }

    /// Map3D phone performance, step 5 (the author, 2026-12-04): only the
    /// M4 and later and the A19 Pro and later keep the finest shadows (the
    /// small street furniture, and the camera's own far level), and only
    /// while the plan is not stepped down.
    func testTheNewestGPUsKeepTheFinestShadows() throws {
        for name in ["Apple M4 GPU", "Apple M4 Pro GPU", "Apple M5 GPU", "Apple A19 Pro GPU", "Apple A20 GPU", "Apple A20 Pro GPU"] {
            XCTAssertTrue(Map3DSunShadow.keepsFinest(gpuName: name), name)
        }
        for name in ["Apple M3 GPU", "Apple M3 Max GPU", "Apple M1", "Apple A19 GPU", "Apple A18 Pro GPU", "Apple A17 Pro GPU", "Apple A15 GPU",
                     "Apple paravirtual device", ""] {
            XCTAssertFalse(Map3DSunShadow.keepsFinest(gpuName: name), name)
        }
        for quality in [Map3DQuality.automatic, .high] {
            XCTAssertEqual(Map3DSunShadow.plan(quality, lowPower: false, heat: .nominal, overBudget: false, finest: true)?.fine, true)
            XCTAssertEqual(Map3DSunShadow.plan(quality, lowPower: false, heat: .nominal, overBudget: false)?.fine, false)
        }
        XCTAssertEqual(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: true, finest: true)?.fine, false)
        XCTAssertEqual(Map3DSunShadow.plan(.high, lowPower: false, heat: .critical, overBudget: false, finest: true)?.fine, false)
        XCTAssertEqual(Map3DSunShadow.farLevel(0, fine: true), 0)
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("finest: keepsFinestShadows)"))
        XCTAssertTrue(view.contains("Map3DSunShadow.keepsFinest(gpuName: device.name)"))
        XCTAssertTrue(view.contains("Map3DSunShadow.farLevel(level, fine: fine)"))
    }

    /// Decision 1212: dynamic train ground shadows floating above a farther surface
    /// in the sun shadow map fade smoothly over `1.0–2.5 m` vertical drop, while
    /// ground/deck contact shadows stay at full opacity across sun angles and map sizes.
    func testElevatedShadowHeightGuardThresholds() throws {
        for minute in [8 * 60, 12 * 60, 16 * 60] {
            let sun = Map3DLighting(minute: Double(minute)).sunDirection
            let sunWay = Map3DSunShadow.sunWay(sun)
            for size in [1_024, 2_048] {
                let region = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 400, sun: sun, size: size))
                let groundWorld = Map3DPoint(12, 0.55, -8)
                let groundProj = try XCTUnwrap(region.matrix.project(groundWorld))

                // Level terrain directly beneath track bed (with worst-case hardware slopeScale bias).
                let horizontal = max(0, 1 - sunWay.y * sunWay.y).squareRoot()
                let rayBias = min(Map3DSunShadow.slopeScale * region.texel * horizontal / sunWay.y, Map3DSunShadow.slopeClamp)
                let groundDepthWithBias = groundProj.z + (0.55 / sunWay.y + rayBias) / (2 * Map3DSunShadow.depthReach)
                XCTAssertEqual(
                    Map3DSunShadow.heightGuardAlphaScale(
                        world: groundWorld,
                        blockerDepth: groundDepthWithBias,
                        matrix: region.matrix,
                        sunDirectionY: sun.y,
                        texelMetres: region.texel
                    ),
                    1.0,
                    accuracy: 1e-5,
                    "ground shadow must stay opaque at minute=\(minute) size=\(size)"
                )

                // Under an overpass (blocker closer to sun than train shadow).
                XCTAssertEqual(
                    Map3DSunShadow.heightGuardAlphaScale(
                        world: groundWorld,
                        blockerDepth: max(0.01, groundProj.z - 0.01),
                        matrix: region.matrix,
                        sunDirectionY: sun.y,
                        texelMetres: region.texel
                    ),
                    1.0,
                    accuracy: 1e-5
                )

                // Floating above open terrain from a viaduct or truss bridge (>= 4.5 m drop).
                let viaductWorld = Map3DPoint(12, 5.0, -8)
                let viaductProj = try XCTUnwrap(region.matrix.project(viaductWorld))
                let dropAtGround = viaductProj.z + (5.0 / sunWay.y) / (2 * Map3DSunShadow.depthReach)
                XCTAssertEqual(
                    Map3DSunShadow.heightGuardAlphaScale(
                        world: viaductWorld,
                        blockerDepth: dropAtGround,
                        matrix: region.matrix,
                        sunDirectionY: sun.y,
                        texelMetres: region.texel
                    ),
                    0.0,
                    accuracy: 1e-5,
                    "floating shadow over 5m viaduct drop must fade out completely"
                )
            }
        }

        // Mid-transition at 1.75 m drop (with zero slope bias at zenith sun) hits 0.5 smoothstep.
        let noonRegion = try XCTUnwrap(Map3DSunShadow.region(target: .zero, distance: 400, sun: .up, size: 2_048))
        let midWorld = Map3DPoint(0, 1.75, 0)
        let midProj = try XCTUnwrap(noonRegion.matrix.project(midWorld))
        let midGroundDepth = midProj.z + 1.75 / (2 * Map3DSunShadow.depthReach)
        XCTAssertEqual(
            Map3DSunShadow.heightGuardAlphaScale(
                world: midWorld,
                blockerDepth: midGroundDepth,
                matrix: noonRegion.matrix,
                sunDirectionY: 1,
                texelMetres: noonRegion.texel
            ),
            0.5,
            accuracy: 1e-3
        )
    }

    func testMetalViewDrawSunMapBatchesPropsWithLODAndFarBoxes() throws {
        let view = try String(contentsOf: Self.app.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        let sunStart = try XCTUnwrap(view.range(of: "private func drawSunMap("))
        let sunBody = view[sunStart.lowerBound...]
        XCTAssertTrue(sunBody.contains("Map3DFarBoxBatch.shadowGroup("))
        XCTAssertTrue(sunBody.contains("frameBuffers.buffer(.farBoxShadow"))
        XCTAssertTrue(sunBody.contains("propLOD.drawn(model: run.model, chunkDistance: chunkDistance, tier: ride.tier)"))
        XCTAssertTrue(sunBody.contains("Map3DPropBatch(shadowRuns)"))
        XCTAssertTrue(sunBody.contains("frameBuffers.buffer(.propShadowBatch"))
    }
}
