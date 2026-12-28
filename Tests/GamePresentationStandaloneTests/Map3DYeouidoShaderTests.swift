import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1651: verifies Yeouido `YEO-1` (far-horizon natural atmospheric
/// fade) and `YEO-4` (optional Architectural Clay / Transit Overview shader
/// mode, default off), including pure math, uniform packing, station-range
/// preservation, trilingual copy, and Metal shader/view wiring.
final class Map3DYeouidoShaderTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let map3DDirectory = root.appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func readView(_ file: String) throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent(file), encoding: .utf8)
    }

    private func constantNumbers(named name: String, in source: String) throws -> [Float] {
        let pattern = try NSRegularExpression(pattern: "constant float[234]? \(name) = ([^;]+);")
        let match = try XCTUnwrap(pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)), name)
        let text = String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))])
        return text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
    }

    // MARK: - YEO-1: Far Horizon Atmospheric Fade

    func testHorizonFadePreservesForegroundAndTopDownViews() {
        // Close cab / follow views under 800 m take zero horizon fade even horizontally.
        for distance: Float in [0, 30, 120, 400, 799] {
            XCTAssertEqual(Map3DGrade.horizonFade(distance: distance, fogNear: 48, fogFar: 3_762, rayY: 0), 0, "distance=\(distance)")
        }
        // Steep downward / bird's-eye overview rays stay untouched at all distances.
        for rayY: Float in [-1.0, -0.75, -0.35, -0.30, 0.30, 0.60] {
            XCTAssertEqual(Map3DGrade.horizonFade(distance: 3_500, fogNear: 400, fogFar: 5_000, rayY: rayY), 0, "rayY=\(rayY)")
        }
        // Non-finite / negative inputs degrade safely to 0.
        XCTAssertEqual(Map3DGrade.horizonFade(distance: .nan, fogNear: 400, fogFar: 5_000, rayY: 0), 0)
        XCTAssertEqual(Map3DGrade.horizonFade(distance: -100, fogNear: 400, fogFar: 5_000, rayY: 0), 0)
        XCTAssertEqual(Map3DGrade.horizonFade(distance: 2_500, fogNear: 400, fogFar: 5_000, rayY: .infinity), 0)
    }

    func testHorizonFadeDissolvesLowElevationHorizonMonotonically() {
        var last: Float = -1
        for metres in stride(from: Float(800), through: 3_600, by: 200) {
            let fade = Map3DGrade.horizonFade(distance: metres, fogNear: 400, fogFar: 4_950, rayY: -0.02)
            XCTAssertGreaterThanOrEqual(fade, last - 1e-6, "monotonic at \(metres) m")
            XCTAssertLessThanOrEqual(fade, 1)
            last = fade
        }
        // Gently eases in at mid-far range and reaches 1.0 by the 3.2 km horizon boundary.
        let mid = Map3DGrade.horizonFade(distance: 1_400, fogNear: 400, fogFar: 4_950, rayY: -0.02)
        let edge = Map3DGrade.horizonFade(distance: 3_200, fogNear: 400, fogFar: 4_950, rayY: -0.02)
        XCTAssertGreaterThan(mid, 0.05)
        XCTAssertLessThan(mid, 0.35)
        XCTAssertEqual(edge, 1, accuracy: 1e-5)

        // Under closer rainy fog, the horizon fade closes ahead of fogFar too.
        let rainyEdge = Map3DGrade.horizonFade(distance: 1_900, fogNear: 180, fogFar: 2_227, rayY: 0)
        XCTAssertEqual(rainyEdge, 1, accuracy: 1e-5)

        // Combined fog on a grazing ray smoothly dissolves by 3.2 km while staying clean near eye.
        let nearCombined = Map3DGrade.combinedFog(distance: 250, fogNear: 400, fogFar: 4_950, eyeHeight: 40, way: Map3DPoint(1, 0, 0))
        let farCombined = Map3DGrade.combinedFog(distance: 3_200, fogNear: 400, fogFar: 4_950, eyeHeight: 40, way: Map3DPoint(1, -0.01, 0).normalized!)
        XCTAssertLessThan(nearCombined, 0.04)
        XCTAssertEqual(farCombined, 1, accuracy: 1e-5)
    }

    func testHorizonFogTintMatchesSkyHorizonAcrossDayDuskAndNight() {
        let fogColour = SIMD3<Float>(0.22, 0.30, 0.42)
        for grade in [Map3DNightGlow.Grade.neutral,
                      Map3DNightGlow.grade(for: Map3DLighting(minute: 17.8 * 60)),
                      Map3DNightGlow.grade(for: Map3DLighting(minute: 22 * 60))] {
            // Midground preserves Decision 1083 colour-temperature grading.
            let mid = Map3DGrade.horizonFogTint(fogColor: fogColour, colourGrade: grade.rgb, fog: 0.4)
            let expectedMid = fogColour * (SIMD3<Float>(repeating: 1) + (grade.rgb - SIMD3<Float>(repeating: 1)) * Map3DNightGlow.fogGradeMix)
            for c in 0..<3 { XCTAssertEqual(mid[c], expectedMid[c], accuracy: 1e-5) }
            // At the horizon (fog == 1.0), fog tint converges exactly to sky.horizon (fogColour).
            let horizon = Map3DGrade.horizonFogTint(fogColor: fogColour, colourGrade: grade.rgb, fog: 1.0)
            for c in 0..<3 { XCTAssertEqual(horizon[c], fogColour[c], accuracy: 1e-6) }
        }
        // Emissive glow preserves existing 1 - 0.7 * fog through midground, tapering to 0 at horizon.
        XCTAssertEqual(Map3DGrade.glowVisibility(fog: 0), 1, accuracy: 1e-6)
        XCTAssertEqual(Map3DGrade.glowVisibility(fog: 0.5), 0.65, accuracy: 1e-6)
        XCTAssertEqual(Map3DGrade.glowVisibility(fog: 1.0), 0, accuracy: 1e-6)
    }

    // MARK: - YEO-4: Architectural Clay / Transit Overview Mode

    func testClayOverviewDefaultsOffAndPacksUniformsCleanly() throws {
        XCTAssertFalse(Map3DClayOverviewConfig.defaultEnabled)
        let cfg = Map3DClayOverviewConfig.standard
        XCTAssertEqual(cfg.uniformRow(enabled: false), .zero)
        XCTAssertEqual(cfg.uniformFloats(enabled: false), [0, 0, 0, 0])

        let active = cfg.uniformRow(enabled: true)
        XCTAssertEqual(active.x, Map3DClayOverviewConfig.defaultStrength, accuracy: 1e-6)
        XCTAssertEqual(active.y, Float(0xEF) / 255, accuracy: 1e-5)
        XCTAssertEqual(active.z, Float(0xEA) / 255, accuracy: 1e-5)
        XCTAssertEqual(active.w, Float(0xE2) / 255, accuracy: 1e-5)
        XCTAssertGreaterThan(active.y, active.w, "warm ivory/alabaster clay tint")

        // Clamping & Codable round-trip.
        let clamped = Map3DClayOverviewConfig(strength: .nan, clayTintRGB: 0xFF_123456)
        XCTAssertEqual(clamped.strength, Map3DClayOverviewConfig.defaultStrength, accuracy: 1e-6)
        XCTAssertEqual(clamped.clayTintRGB, 0x123456)
        let over = Map3DClayOverviewConfig(strength: 2.5, clayTintRGB: 0xABCDEF)
        XCTAssertEqual(over.strength, 1)
        let encoded = try JSONEncoder().encode(over)
        let decoded = try JSONDecoder().decode(Map3DClayOverviewConfig.self, from: encoded)
        XCTAssertEqual(decoded, over)
    }

    func testClayOverviewWriteUniformsPatchesOnlyClaySlotInPlace() {
        let base = (0..<192).map { Float($0) + 0.25 }
        var scratch: [Float] = []
        let activeRow = Map3DClayOverviewConfig.standard.uniformRow(enabled: true)
        Map3DClayOverviewConfig.writeUniforms(into: &scratch, base: base, clayOverview: activeRow)
        XCTAssertEqual(scratch.count, 192)
        XCTAssertEqual(Array(scratch[..<176]), Array(base[..<176]))
        XCTAssertEqual(Array(scratch[176..<180]), [activeRow.x, activeRow.y, activeRow.z, activeRow.w])
        XCTAssertEqual(Array(scratch[180..<192]), Array(base[180..<192]), "trackSpeed, streetLamp and nearTree stay untouched")

        let capacity = scratch.capacity
        Map3DClayOverviewConfig.writeUniforms(into: &scratch, base: base, clayOverview: .zero)
        XCTAssertEqual(Array(scratch[176..<180]), [0, 0, 0, 0])
        XCTAssertGreaterThanOrEqual(scratch.capacity, capacity, "reuses storage without reallocating")
    }

    func testClayOverviewPreservesTransitAndWaterWhileSofteningCityAndGround() {
        let cfg = Map3DClayOverviewConfig.standard
        let vividRed = SIMD3<Float>(0.85, 0.16, 0.14)
        let vividBlue = Map3DClayOverviewConfig.paletteRGB(Map3DPalette.water)
        let canopyBlue = Map3DClayOverviewConfig.paletteRGB(Map3DPalette.canopy)
        let platformYellow = Map3DClayOverviewConfig.paletteRGB(Map3DPalette.platformEdge)
        let railSilver = Map3DClayOverviewConfig.paletteRGB(Map3DPalette.railTop)
        let grassGreen = SIMD3<Float>(0.42, 0.68, 0.36)
        let officeFacade = SIMD3<Float>(0.34, 0.56, 0.78)
        let darkRoof = SIMD3<Float>(0.24, 0.28, 0.36)
        let roadAsphalt = SIMD3<Float>(0.58, 0.58, 0.63)

        // When OFF, every fragment stays bit-for-bit unchanged.
        XCTAssertEqual(cfg.apply(to: officeFacade, layer: Float(Map3DSurface.officeGlass.rawValue), lit: 0, vertexColor: officeFacade, normalY: 0, enabled: false), officeFacade)
        XCTAssertEqual(cfg.apply(to: grassGreen, layer: Float(Map3DSurface.grass.rawValue), lit: 0, vertexColor: grassGreen, normalY: 1, enabled: false), grassGreen)

        // Preserved categories remain 100% vivid when ON.
        XCTAssertEqual(cfg.apply(to: vividRed, layer: Map3DVertex.plain, lit: 1, vertexColor: vividRed, normalY: 0, enabled: true), vividRed, "trains")
        XCTAssertEqual(cfg.apply(to: vividRed, layer: Map3DVertex.trainSteel, lit: 0, vertexColor: vividRed, normalY: 0, enabled: true), vividRed, "train steel")
        XCTAssertEqual(cfg.apply(to: vividBlue, layer: Map3DVertex.water, lit: 0, vertexColor: vividBlue, normalY: 1, enabled: true), vividBlue, "water")
        XCTAssertEqual(cfg.apply(to: vividBlue, layer: Map3DVertex.ice, lit: 0, vertexColor: vividBlue, normalY: 1, enabled: true), vividBlue, "frozen water")
        XCTAssertEqual(cfg.apply(to: vividRed, layer: Float(Map3DSurface.ballast.rawValue), lit: 0, vertexColor: vividRed, normalY: 1, enabled: true), vividRed, "ballast track")
        XCTAssertEqual(cfg.apply(to: platformYellow, layer: Map3DVertex.nightLit, lit: 0, vertexColor: platformYellow, normalY: 1, enabled: true), platformYellow, "slab track / nightLit")
        XCTAssertEqual(cfg.apply(to: vividRed, layer: Map3DVertex.glowing, lit: 0, vertexColor: vividRed, normalY: 0, enabled: true), vividRed, "signals / lamps")
        XCTAssertEqual(cfg.apply(to: platformYellow, layer: Float(Map3DSurface.paving.rawValue), lit: 0, vertexColor: platformYellow, normalY: 1, enabled: true), platformYellow, "station platforms")
        XCTAssertEqual(cfg.apply(to: canopyBlue, layer: Map3DVertex.plain, lit: 0, vertexColor: canopyBlue, normalY: 1, enabled: true), canopyBlue, "near station canopy")
        XCTAssertEqual(cfg.apply(to: canopyBlue, layer: Float(Map3DSurface.metalSheet.rawValue), lit: 0, vertexColor: canopyBlue, normalY: 1, enabled: true), canopyBlue, "far station canopy")
        XCTAssertEqual(cfg.apply(to: platformYellow, layer: Map3DVertex.plain, lit: 0, vertexColor: platformYellow, normalY: 1, enabled: true), platformYellow, "platform yellow")
        XCTAssertEqual(cfg.apply(to: railSilver, layer: Map3DVertex.plain, lit: 0, vertexColor: railSilver, normalY: 1, enabled: true), railSilver, "rails")

        // General buildings, ground and roads desaturate into warm alabaster clay while keeping 3D tonal hierarchy.
        func chroma(_ c: SIMD3<Float>) -> Float { max(c.x, max(c.y, c.z)) - min(c.x, min(c.y, c.z)) }
        let clayOffice = cfg.apply(to: officeFacade, layer: Float(Map3DSurface.officeGlass.rawValue), lit: 0, vertexColor: officeFacade, normalY: 0, enabled: true)
        let clayRoof = cfg.apply(to: darkRoof, layer: Float(Map3DSurface.roof.rawValue), lit: 0, vertexColor: darkRoof, normalY: 1, enabled: true)
        let clayGround = cfg.apply(to: grassGreen, layer: Float(Map3DSurface.grass.rawValue), lit: 0, vertexColor: grassGreen, normalY: 1, enabled: true)
        let clayRoad = cfg.apply(to: roadAsphalt, layer: Map3DVertex.road, lit: 0, vertexColor: roadAsphalt, normalY: 1, enabled: true)

        XCTAssertLessThan(chroma(clayOffice), chroma(officeFacade) * 0.25, "office facade desaturated to clay")
        XCTAssertLessThan(chroma(clayGround), chroma(grassGreen) * 0.25, "grass ground desaturated to clay")
        XCTAssertGreaterThan(Map3DGrade.luminance(clayOffice), Map3DGrade.luminance(clayRoof), "wall/roof 3D luminance contrast kept")
        XCTAssertGreaterThan(Map3DGrade.luminance(clayGround), Map3DGrade.luminance(clayRoad), "road grid subtly darker than baseboard")
    }

    func testTrilingualCopyIsCompleteAndDistinct() {
        let titles = DisplayLanguage.allCases.map { Map3DClayOverviewConfig.title(in: $0) }
        let hints = DisplayLanguage.allCases.map { Map3DClayOverviewConfig.hint(in: $0) }
        for text in titles + hints {
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        XCTAssertEqual(Set(titles).count, DisplayLanguage.allCases.count, "EN / ZH-Hant / JA titles each localized")
        XCTAssertEqual(Set(hints).count, DisplayLanguage.allCases.count, "EN / ZH-Hant / JA hints each localized")
        XCTAssertEqual(Map3DClayOverviewConfig.title(in: .english), "Clay Overview")
        XCTAssertEqual(Map3DClayOverviewConfig.title(in: .traditionalChinese), "白模俯瞰")
        XCTAssertEqual(Map3DClayOverviewConfig.title(in: .japanese), "白模型俯瞰")
    }

    // MARK: - Shader Constants & App Wiring Parity

    func testMetalShaderConstantsMatchSwiftRulesAndViewsWireBothFeatures() throws {
        let shader = try readView("Map3DShaders.metal")
        XCTAssertEqual(try constantNumbers(named: "horizonFadeDistances", in: shader), [
            Map3DGrade.horizonStartFloor, Map3DGrade.horizonDefaultEnd,
            Map3DGrade.horizonMinSpan, Map3DGrade.horizonNearReach,
        ])
        XCTAssertEqual(try constantNumbers(named: "horizonFadeParams", in: shader), [
            Map3DGrade.horizonFarShare, Map3DGrade.horizonSlopeRange.lowerBound, Map3DGrade.horizonSlopeRange.upperBound,
        ])
        XCTAssertEqual(try constantNumbers(named: "horizonFadeTail", in: shader), [
            Map3DGrade.horizonColourMatchRange.lowerBound, Map3DGrade.horizonColourMatchRange.upperBound,
            Map3DGrade.horizonGlowFadeRange.lowerBound, Map3DGrade.horizonGlowFadeRange.upperBound,
        ])
        XCTAssertEqual(try constantNumbers(named: "clayBuildingLuma", in: shader), [
            Map3DClayOverviewConfig.buildingLumaRange.lowerBound, Map3DClayOverviewConfig.buildingLumaRange.upperBound,
        ])
        XCTAssertEqual(try constantNumbers(named: "clayGroundLuma", in: shader), [
            Map3DClayOverviewConfig.groundLumaRange.lowerBound, Map3DClayOverviewConfig.groundLumaRange.upperBound,
        ])
        XCTAssertEqual(try constantNumbers(named: "clayRoadLuma", in: shader), [
            Map3DClayOverviewConfig.roadLumaRange.lowerBound, Map3DClayOverviewConfig.roadLumaRange.upperBound,
        ])
        XCTAssertEqual(try constantNumbers(named: "clayDamping", in: shader), [
            Map3DClayOverviewConfig.reflectionDamping, Map3DClayOverviewConfig.glowDamping, Map3DClayOverviewConfig.plainMatchTolerance,
        ])

        // Preserved plain palette table matches Map3DClayOverviewConfig.preservedPlainColours.
        for packed in Map3DClayOverviewConfig.preservedPlainColours {
            let rgb = Map3DClayOverviewConfig.paletteRGB(packed)
            let formatted = String(format: "{%.6f, %.6f, %.6f}", rgb.x, rgb.y, rgb.z)
            XCTAssertTrue(shader.contains(formatted), "Missing preserved plain colour \(formatted)")
        }

        XCTAssertTrue(shader.contains("float4 clayOverview;"))
        XCTAssertTrue(shader.contains("map3dHorizonFade("))
        XCTAssertTrue(shader.contains("map3dApplyClayOverview("))
        XCTAssertEqual(shader.components(separatedBy: "map3dApplyClayOverview(").count - 1, 4, "definition + shadeCore + farShade + signFragment")

        let metalView = try readView("Map3DMetalView.swift")
        XCTAssertTrue(metalView.contains("var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled"))
        XCTAssertTrue(metalView.contains("clayUniformValues()"))
        XCTAssertTrue(metalView.contains("Map3DClayOverviewConfig.writeUniforms(into: &drawUniformScratch"))

        let representable = try readView("Map3DViewRepresentable.swift")
        XCTAssertTrue(representable.contains("var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled"))
        XCTAssertTrue(representable.contains("view.showsClayOverview = showsClayOverview"))

        let screen = try readView("Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("@AppStorage(Map3DClayOverviewConfig.storageKey) private var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled"))
        XCTAssertTrue(screen.contains("Map3DClayOverviewButton("))

        let photoMode = try readView("Map3DPhotoMode.swift")
        XCTAssertTrue(photoMode.contains("\"map3D.clayOverview.toggle\""))
        XCTAssertTrue(photoMode.contains("\"map3D.photoMode.clay\""))
    }

    func testStationIndexRangesStayValidInBuiltScene() {
        let scene = Map3DScene(world: DemoWorld.make(in: .english))
        var foundNearStation = false
        var foundFarStation = false
        for chunk in scene.chunks {
            XCTAssertGreaterThanOrEqual(chunk.stationNearRange.lowerBound, 0)
            XCTAssertLessThanOrEqual(chunk.stationNearRange.upperBound, chunk.mesh.indices.count)
            XCTAssertGreaterThanOrEqual(chunk.stationFarRange.lowerBound, 0)
            XCTAssertLessThanOrEqual(chunk.stationFarRange.upperBound, chunk.far.indices.count)
            if !chunk.stationNearRange.isEmpty {
                foundNearStation = true
                XCTAssertGreaterThanOrEqual(chunk.stationNearRange.lowerBound, chunk.baseIndexCount,
                                            "station near geometry follows base ground/track indices")
                XCTAssertEqual(chunk.stationNearRange.count % 3, 0, "whole triangles")
            }
            if !chunk.stationFarRange.isEmpty {
                foundFarStation = true
                XCTAssertEqual(chunk.stationFarRange.count % 3, 0, "whole triangles")
                for level in chunk.farLevels where level.far > 0 {
                    XCTAssertGreaterThanOrEqual(level.far, chunk.stationFarRange.upperBound,
                                                "far station geometry stays in always-drawn prefix")
                }
            }
        }
        XCTAssertTrue(foundNearStation, "demo scene records at least one detailed station range")
        XCTAssertTrue(foundFarStation, "demo scene records at least one far station range")
    }
}
