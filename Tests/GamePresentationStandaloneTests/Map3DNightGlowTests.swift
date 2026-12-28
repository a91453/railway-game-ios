import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1083 (`SMALLSF-NIGHT-GLOW`): smooth sun-elevation colour
/// temperature grading (day neutral -> dusk warm amber-orange -> deep night
/// cool blue) and warm amber ground pools for streetlights & train headlights.
final class Map3DNightGlowTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func numbers(after name: String, in text: String) -> [Float] {
        guard let start = text.range(of: name) else { return [] }
        let rest = text[start.upperBound...].prefix { $0 != ";" }
        return rest.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Float(String($0)) }
    }

    func testDayIsNeutralDuskIsWarmOrangeAndDeepNightIsCoolBlue() {
        let noon = Map3DNightGlow.grade(for: Map3DLighting(minute: 12 * 60))
        XCTAssertEqual(noon, .neutral)

        // Around 17:50 (sun ~2-3° above horizon): golden-hour warm orange.
        let dusk = Map3DNightGlow.grade(for: Map3DLighting(minute: 17 * 60 + 50))
        XCTAssertGreaterThan(dusk.red, 1.04)
        XCTAssertLessThan(dusk.blue, 0.92)
        XCTAssertGreaterThan(dusk.red - dusk.blue, 0.14, "dusk shifts warm orange")

        // Deep night (22:00, 00:00, 03:00): cool blue with full warm ground glow.
        for minute: Double in [22 * 60, 0, 3 * 60] {
            let night = Map3DNightGlow.grade(for: Map3DLighting(minute: minute))
            XCTAssertLessThan(night.red, 0.88, "cool blue red at \(minute / 60) h")
            XCTAssertGreaterThan(night.blue, 1.10, "cool blue blue at \(minute / 60) h")
            XCTAssertGreaterThan(night.blue - night.red, 0.25, "distinct cool blue at \(minute / 60) h")
            XCTAssertEqual(night.warmGlow, 1, accuracy: 1e-5, "full warm glow at \(minute / 60) h")
        }
    }

    func testColourTemperatureAndWarmGlowAreContinuousAcrossFullDay() {
        var previous = Map3DNightGlow.grade(for: Map3DLighting(minute: 0))
        for minute in stride(from: 5.0, through: 1_440.0, by: 5.0) {
            let current = Map3DNightGlow.grade(for: Map3DLighting(minute: minute))
            XCTAssertLessThanOrEqual(abs(current.red - previous.red), 0.06, "red jump at \(minute) m")
            XCTAssertLessThanOrEqual(abs(current.green - previous.green), 0.04, "green jump at \(minute) m")
            XCTAssertLessThanOrEqual(abs(current.blue - previous.blue), 0.08, "blue jump at \(minute) m")
            XCTAssertLessThanOrEqual(abs(current.warmGlow - previous.warmGlow), 0.14, "warmGlow jump at \(minute) m")
            XCTAssertGreaterThanOrEqual(current.warmGlow, 0)
            XCTAssertLessThanOrEqual(current.warmGlow, 1)
            previous = current
        }
    }

    func testSunPathPlaceGradingHandlesTaipeiAndPolarWinterSmoothly() {
        let taipei = Map3DSunPlace(latitude: 25.0478, longitude: 121.5170, standardOffset: 8 * 60)
        let noon = Map3DLighting(at: GameTime(seconds: 90 * GameTime.secondsPerDay + 12 * 3_600), place: taipei)
        let midnight = Map3DLighting(at: GameTime(seconds: 90 * GameTime.secondsPerDay), place: taipei)
        XCTAssertEqual(Map3DNightGlow.grade(for: noon), .neutral)
        XCTAssertGreaterThan(Map3DNightGlow.grade(for: midnight).blue, Map3DNightGlow.grade(for: midnight).red)

        // Rovaniemi in December: sun grazes the horizon at noon (warm twilight)
        // and drops deep below by evening (cool blue night), all finite and bounded.
        let rovaniemi = Map3DSunPlace(latitude: 66.5, longitude: 25.73, standardOffset: 2 * 60)
        let polarNoon = Map3DLighting(at: GameTime(seconds: 350 * GameTime.secondsPerDay + 12 * 3_600), place: rovaniemi)
        let polarGrade = Map3DNightGlow.grade(for: polarNoon)
        XCTAssertFalse(polarGrade.red.isNaN || polarGrade.green.isNaN || polarGrade.blue.isNaN || polarGrade.warmGlow.isNaN)
        XCTAssertGreaterThan(polarGrade.red, 1.0, "low winter solstice horizon sun stays warm")
        let polarEvening = Map3DLighting(at: GameTime(seconds: 350 * GameTime.secondsPerDay + 18 * 3_600), place: rovaniemi)
        let polarNightGrade = Map3DNightGlow.grade(for: polarEvening)
        XCTAssertGreaterThan(polarNightGrade.blue, polarNightGrade.red, "polar evening is cool blue")
    }

    func testBoundaryValuesStayBoundedAndNonDegenerate() {
        for elevation in stride(from: Float(-90), through: 90, by: 5) {
            let tint = Map3DNightGlow.tint(elevation: elevation)
            XCTAssertGreaterThan(tint.x, 0.7)
            XCTAssertGreaterThan(tint.y, 0.8)
            XCTAssertGreaterThan(tint.z, 0.7)
            XCTAssertLessThan(tint.x, 1.2)
            XCTAssertLessThan(tint.y, 1.2)
            XCTAssertLessThan(tint.z, 1.25)
        }
        XCTAssertEqual(Map3DNightGlow.warmGlow(elevation: -30, lights: 0), 0)
        XCTAssertEqual(Map3DNightGlow.warmGlow(elevation: -30, lights: -1), 0)
        XCTAssertEqual(Map3DNightGlow.warmGlow(elevation: -30, lights: 2), 1)
    }

    func testTracksAndTrainsRemainClearlyReadableAtDeepNight() {
        func luminance(_ c: SIMD3<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
        func rgb(_ hex: UInt32) -> SIMD3<Float> {
            SIMD3(Float(hex & 0xFF), Float((hex >> 8) & 0xFF), Float((hex >> 16) & 0xFF)) / 255
        }
        let night = Map3DNightGlow.grade(for: Map3DLighting(minute: 23 * 60))
        let ground = Map3DNightGlow.applyGrade(to: rgb(Map3DPalette.ground) * (Map3DNight.dim * 0.25), grade: night, kept: 0)
        let track = Map3DNightGlow.applyGrade(to: rgb(Map3DPalette.ballast) * 0.25, grade: night, kept: 1)
            + rgb(Map3DPalette.ballast) * Map3DNight.trackLit
        let train = Map3DNightGlow.applyGrade(to: rgb(Map3DColor.rgb(0xF2F2F2)) * 0.25, grade: night, kept: 1)
            + rgb(Map3DColor.rgb(0xF2F2F2)) * Map3DNight.stockLit
        XCTAssertGreaterThan(luminance(track), luminance(ground) * 2.5, "ballast track clearly readable over cool-blue night ground")
        XCTAssertGreaterThan(luminance(train), luminance(track) * 1.4, "train clearly readable over track at midnight")
    }

    func testTrainHeadlightPoolsAddedAtNightAheadOfNoseAndSkippedByDayOrInTunnel() {
        var frame = Map3DTrains.Frame()
        let surfaceHead = Map3DTrains.Head(
            train: TrainID(rawValue: 1),
            point: Map3DPoint(0, 5, 0),
            forward: Map3DPoint(1, 0, 0),
            nose: Map3DPoint(10, 1.0, 20),
            ground: 0,
            inTunnel: false
        )
        let tunnelHead = Map3DTrains.Head(
            train: TrainID(rawValue: 2),
            point: Map3DPoint(50, -5, 0),
            forward: Map3DPoint(0, 0, 1),
            nose: Map3DPoint(50, -8, 0),
            ground: 0,
            inTunnel: true
        )
        frame.heads = [surfaceHead, tunnelHead]

        // Daytime: nothing added.
        Map3DNightGlow.addTrainHeadlightPools(to: &frame, lights: 0)
        XCTAssertTrue(frame.shadows.vertices.isEmpty)

        // Nighttime: one 9-vertex / 8-triangle warm amber pool for the surface train only.
        Map3DNightGlow.addTrainHeadlightPools(to: &frame, lights: 1)
        XCTAssertEqual(frame.shadows.vertices.count, 9)
        XCTAssertEqual(frame.shadows.triangleCount, 8)

        let centre = frame.shadows.vertices[0]
        XCTAssertEqual(centre.x, surfaceHead.nose.x + Map3DNightGlow.headlightPoolAhead, accuracy: 1e-4)
        XCTAssertEqual(centre.z, surfaceHead.nose.z, accuracy: 1e-4)
        XCTAssertEqual(centre.color & 0x00FF_FFFF, Map3DNightGlow.headlightPoolColour & 0x00FF_FFFF)
        XCTAssertGreaterThan(centre.color >> 24, 100, "pool centre has warm amber alpha")
        // Outer ring fades cleanly to alpha 0.
        for ringVertex in frame.shadows.vertices.dropFirst() {
            XCTAssertEqual(ringVertex.color >> 24, 0, "outer ring fades to transparent")
            XCTAssertGreaterThan(ringVertex.x, surfaceHead.nose.x, "beam lies ahead of nose")
        }
    }

    func testMetalShaderAndPreviewHoldTheSameNightGlowConstants() throws {
        let metal = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal"), encoding: .utf8)
        let page = try String(contentsOf: Self.root.appendingPathComponent("tools/map3d-preview/index.html"), encoding: .utf8)
        let amber = Map3DNightGlow.amberPoolTint
        let held: [(String, String, [Float])] = [
            ("constant float keptGradeMix =", "const float KEPT_GRADE_MIX =", [Map3DNightGlow.keptGradeMix]),
            ("constant float fogGradeMix =", "const float FOG_GRADE_MIX =", [Map3DNightGlow.fogGradeMix]),
            ("constant float3 amberPoolTint =", "const vec3 AMBER_POOL_TINT = vec", [amber.x, amber.y, amber.z]),
            ("constant float poolAmberMix =", "const float POOL_AMBER_MIX =", [Map3DNightGlow.poolAmberMix]),
            ("constant float poolAlphaBoost =", "const float POOL_ALPHA_BOOST =", [Map3DNightGlow.poolAlphaBoost]),
        ]
        for (inMetal, inPage, values) in held {
            XCTAssertEqual(numbers(after: inMetal, in: metal), values, "Map3DShaders.metal: \(inMetal)")
            XCTAssertEqual(numbers(after: inPage, in: page).suffix(values.count), values[...], "index.html: \(inPage)")
        }
        // Decision 2326: the App works its roads' light out in
        // Map3DStreetLight; the page draws the warm LED's.
        XCTAssertFalse(metal.contains("streetAmberMix"))
        XCTAssertEqual(numbers(after: "const float STREET_AMBER_MIX =", in: page), [Map3DNightGlow.streetAmberMix])
        XCTAssertTrue(page.contains("vec3 lampColour = mix(vec3(255.0, 227.0, 176.0) / 255.0, AMBER_POOL_TINT, colourGrade.w * STREET_AMBER_MIX);"))
        XCTAssertEqual(Map3DStreetRegion.taiwan.mainLampLight.colour, Map3DColor.rgb(0xFFE3B0))
        XCTAssertTrue(metal.contains("float4 colourGrade;"))
        XCTAssertTrue(page.contains("uniform vec4 colourGrade;"))
    }
}
