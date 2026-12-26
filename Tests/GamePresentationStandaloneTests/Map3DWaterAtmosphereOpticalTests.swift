import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2259: the shallows and the foam along a shore and the air toward
/// a low sun, as numbers; and `Map3DShaders.metal` holding the same ones.
final class Map3DWaterAtmosphereOpticalTests: XCTestCase {
    private typealias Optics = Map3DWaterAtmosphereOptical

    // MARK: - How near the shore

    func testTheProximityFallsFromTheShoreToNothingAtSea() {
        XCTAssertEqual(Optics.shoreProximity(distance: 0), 1)
        XCTAssertEqual(Optics.shoreProximity(distance: 64), 0.45, accuracy: 0.005)
        XCTAssertLessThan(Optics.shoreProximity(distance: 128), 0.12)
        XCTAssertEqual(Optics.shoreProximity(distance: 192), 0)
        XCTAssertEqual(Optics.shoreProximity(distance: 5_000), 0)
        XCTAssertEqual(Optics.shoreProximity(distance: .infinity), 0)
        XCTAssertEqual(Optics.shoreProximity(distance: .nan), 0)
        var last: Float = 2
        for metres in stride(from: Float(0), through: 192, by: 1) {
            let now = Optics.shoreProximity(distance: metres)
            XCTAssertLessThan(now, last, "\(metres) m")
            last = now
        }
    }

    /// A stream is shallow all over with no foam; from 112 m across a
    /// river's banks are a shore.
    func testANarrowChannelIsShallowAllOverWithNoFoam() {
        for distance in stride(from: Float(0), through: 20, by: 2) {
            let proximity = Optics.shoreProximity(distance: distance, width: 40)
            XCTAssertEqual(proximity, Optics.channelProximity)
            XCTAssertLessThan(proximity, Optics.foamFrom)
            XCTAssertGreaterThan(Optics.shallowShare(proximity: proximity), 0.2)
        }
        XCTAssertEqual(Optics.shoreProximity(distance: 0, width: 112), 1)
        XCTAssertEqual(Optics.shoreProximity(distance: 100, width: 40), Optics.shoreProximity(distance: 100))
    }

    // MARK: - Depth

    func testTheLightIsLostWithDepthExponentially() {
        XCTAssertEqual(Optics.transmittance(depth: 0), 1)
        XCTAssertEqual(Optics.transmittance(depth: 6) * Optics.transmittance(depth: 6), Optics.transmittance(depth: 12), accuracy: 1e-6)
        var last: Float = 2
        for depth in stride(from: Float(0), through: 30, by: 0.5) {
            let now = Optics.transmittance(depth: depth)
            XCTAssertLessThan(now, last)
            last = now
        }
        var share: Float = -1
        for step in 1...100 {
            let now = Optics.shallowShare(proximity: Float(step) / 100)
            XCTAssertGreaterThan(now, share)
            share = now
        }
        XCTAssertEqual(Optics.shallowShare(proximity: 1), 1, accuracy: 1e-6)
    }

    /// Water nobody marked, and the open sea, is to the bit what it was, and
    /// nothing steps where the shallows begin.
    func testUnmarkedWaterIsUntouched() {
        let water = SIMD3<Float>(0x86, 0xD3, 0xE3) / 255
        for proximity: Float in [0, 0.0005, Optics.unmarked] {
            XCTAssertEqual(Optics.waterColour(water, proximity: proximity), water)
            XCTAssertEqual(Optics.foam(proximity: proximity, seconds: 1, distance: 50), 0)
        }
        let first = Optics.waterColour(water, proximity: 0.002) - water
        for channel in 0..<3 { XCTAssertLessThan(abs(first[channel]), 0.5 / 255) }
    }

    /// The shallows are greener and lighter than the sea, as soft a colour
    /// as the rest of the map's.
    func testTheShallowsStayInThePalette() {
        let water = SIMD3<Float>(0x86, 0xD3, 0xE3) / 255, shore = Optics.waterColour(water, proximity: 1)
        XCTAssertGreaterThan(shore.y - shore.z, water.y - water.z)
        XCTAssertGreaterThan(Map3DGrade.luminance(shore), Map3DGrade.luminance(water))
        func saturation(_ c: SIMD3<Float>) -> Float { 1 - c.min() / c.max() }
        XCTAssertLessThan(saturation(shore), saturation(water))
        XCTAssertLessThan(shore.max(), 0.94)
        // In the ink look no brighter, so no band's edge follows the shore.
        for proximity: Float in [0, 0.3, 0.7, 1] {
            XCTAssertEqual(Map3DGrade.luminance(Optics.waterColour(water, proximity: proximity, inked: true)), Map3DGrade.luminance(water), accuracy: 1e-5)
        }
    }

    // MARK: - Foam

    private func strongest(proximity: Float, seconds: Float = 0, distance: Float = 50, night: Float = 0, clay: Float = 0) -> Float {
        var most: Float = 0
        for x in stride(from: Float(0), to: 300, by: 7) {
            most = max(most, Optics.foam(proximity: proximity, x: x, z: x * 0.6, seconds: seconds, distance: distance, night: night, clay: clay))
        }
        return most
    }

    func testTheFoamBreathesEveryFiveSeconds() {
        let proximity = Optics.shoreProximity(distance: 6)
        var least = Float.infinity, most: Float = 0
        for step in 0..<50 {
            let seconds = Float(step) / 10
            let now = Optics.foam(proximity: proximity, x: 40, z: 12, seconds: seconds, distance: 50)
            XCTAssertEqual(now, Optics.foam(proximity: proximity, x: 40, z: 12, seconds: seconds + 5, distance: 50), accuracy: 1e-4)
            least = min(least, now)
            most = max(most, now)
        }
        XCTAssertGreaterThan(most, 0.25)
        XCTAssertLessThan(least, most / 2)
        XCTAssertLessThanOrEqual(most, Optics.foamStrength)
        // Whole breaths in the hour the clock wraps at.
        XCTAssertEqual(Float(3_600).truncatingRemainder(dividingBy: Optics.foamPeriod), 0)
    }

    /// A line in the water off the shore: none on the shoreline itself (a
    /// triangle whose corners are all on the shore does not flash white),
    /// none from 48 m out.
    func testTheFoamIsALineOffTheShore() {
        for tenth in 0..<50 {
            XCTAssertLessThan(strongest(proximity: 1, seconds: Float(tenth) / 10), 0.05)
            XCTAssertEqual(strongest(proximity: Optics.foamFrom, seconds: Float(tenth) / 10), 0)
            XCTAssertLessThan(strongest(proximity: Optics.shoreProximity(distance: 25), seconds: Float(tenth) / 10), 0.01)
        }
    }

    func testTheFoamFadesFarOffAtNightAndInClay() {
        let proximity = Optics.shoreProximity(distance: 6)
        let whole = strongest(proximity: proximity)
        XCTAssertGreaterThan(whole, 0.25)
        XCTAssertEqual(strongest(proximity: proximity, distance: 180), whole)
        XCTAssertEqual(strongest(proximity: proximity, distance: 415), whole / 2, accuracy: 1e-3)
        XCTAssertEqual(strongest(proximity: proximity, distance: 650), 0)
        XCTAssertEqual(strongest(proximity: proximity, distance: 4_000), 0)
        XCTAssertEqual(strongest(proximity: proximity, night: 1), whole * 0.3, accuracy: 1e-4)
        XCTAssertEqual(strongest(proximity: proximity, clay: 1), 0)
        XCTAssertLessThan(strongest(proximity: proximity, clay: Map3DClayOverviewConfig.defaultStrength), 0.06)
    }

    // MARK: - The air toward a low sun

    private func way(at hour: Double, weather: Map3DWeather? = nil) -> SIMD2<Float> {
        var lighting = Map3DLighting(minute: hour * 60)
        if let weather { lighting.weather = weather }
        let sky = Map3DSky(lighting)
        return Optics.scatterWay(sun: sky.sun, shown: sky.sunShown)
    }

    private func strength(_ way: SIMD2<Float>) -> Float { (way * way).sum().squareRoot() }

    func testTheAirGlowsOnlyRoundSunriseAndSunset() {
        XCTAssertGreaterThan(strength(way(at: 6.3)), 0.7)
        XCTAssertGreaterThan(strength(way(at: 17.7)), 0.7)
        for hour in [0, 3, 5, 8, 10, 12, 14, 16, 19, 21.5] { XCTAssertEqual(way(at: hour), .zero, "\(hour)") }
        // Under rain the sun is hidden.
        XCTAssertEqual(way(at: 17.7, weather: .rain), .zero)
        // The sun by its height: whole to 7°, gone from 20°.
        func at(_ degrees: Double, shown: Float = 1) -> Float {
            strength(Optics.scatterWay(sun: Map3DLighting.direction(elevation: degrees, azimuth: 270), shown: shown))
        }
        XCTAssertGreaterThan(at(5), 0.9)
        XCTAssertGreaterThan(at(10), 0.2)
        XCTAssertEqual(at(20), 0)
        XCTAssertEqual(at(65), 0)
        XCTAssertEqual(at(90), 0)
        XCTAssertEqual(at(3, shown: 0), 0)
        XCTAssertEqual(at(3, shown: 0.5), at(3) / 2, accuracy: 1e-5)
    }

    func testTheAirGlowsTowardTheSunAndNowhereElse() {
        let toward = way(at: 17.7)
        XCTAssertLessThan(toward.x, 0, "the sun sets in the west")
        let level = toward / strength(toward)
        func light(_ degrees: Float) -> Float {
            let a = degrees * .pi / 180
            let way = Map3DPoint(level.x * cosf(a) - level.y * sinf(a), 0, level.x * sinf(a) + level.y * cosf(a))
            return Optics.scatter(along: way, toward: toward).x
        }
        XCTAssertGreaterThan(light(0), 0.12)
        XCTAssertGreaterThan(light(0), light(15))
        XCTAssertGreaterThan(light(15), light(30))
        XCTAssertLessThan(light(60), 1e-3)
        for degrees: Float in [90, 135, 180] { XCTAssertEqual(light(degrees), 0, accuracy: 1e-6) }
        XCTAssertEqual(Optics.scatter(along: Map3DPoint(1, 0, 0), toward: .zero), .zero)
        // Never white, and warm: at most the sky's own glow.
        for hour in stride(from: 0.0, to: 24, by: 0.1) {
            let toward = way(at: hour), most = strength(toward)
            guard most > 0 else { continue }
            let light = Optics.scatter(along: Map3DPoint(toward.x / most, 0, toward.y / most), toward: toward)
            XCTAssertLessThanOrEqual(light.x, Optics.scatterStrength)
            XCTAssertGreaterThan(light.x, light.z)
        }
        XCTAssertEqual(Optics.scatterColour, Map3DSky.sunGlow)
    }

    /// It reaches the shader in the two spare places of the reflections'
    /// rows; what was there before stays.
    func testTheRowsCarryTheWay() {
        for (hour, glows) in [(17.7, true), (12, false), (0, false)] {
            let lighting = Map3DLighting(minute: hour * 60), sky = Map3DSky(lighting)
            for quality: Map3DQuality in [.saving, .high] {
                let rows = Map3DReflection.rows(sky: sky, sunLight: lighting.sunLight, quality: quality, seconds: 0, reduceMotion: false)
                XCTAssertEqual(rows.count, 12)
                let way = Optics.scatterWay(sun: sky.sun, shown: sky.sunShown)
                XCTAssertEqual([rows[7], rows[11]], [way.x, way.y])
                XCTAssertEqual(rows[7] != 0, glows, "\(hour)")
            }
        }
    }

    // MARK: - The shader

    private static let metal: Result<String, Error> = Result {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal"), encoding: .utf8)
    }

    /// The numbers of the shader's constant declared as `name`.
    private func constant(_ name: String) throws -> [Float] {
        let metal = try Self.metal.get()
        let start = try XCTUnwrap(metal.range(of: "constant \(name) = "), name)
        let end = try XCTUnwrap(metal.range(of: ";", range: start.upperBound..<metal.endIndex))
        return metal[start.upperBound..<end.lowerBound].split { !"-0123456789.".contains($0) }.compactMap { Float($0) }
    }

    func testTheShaderHoldsTheSameNumbers() throws {
        XCTAssertEqual(try constant("float waterUnmarked"), [Optics.unmarked])
        XCTAssertEqual(try constant("float2 waterDepth"), [Optics.deepest, Optics.extinction])
        XCTAssertEqual(try constant("float3 waterShallow"), (0..<3).map { Optics.shallowColour[$0] })
        XCTAssertEqual(try constant("float3 waterShallowShares"), [Optics.shallowTint, Optics.shallowCalm, Optics.shallowClear])
        XCTAssertEqual(try constant("float4 foamShore"), [Optics.foamFrom, Optics.shoreFalloff, Optics.foamNearest, Optics.foamRun])
        XCTAssertEqual(try constant("float4 foamLine"), [Optics.foamHalfWidth, Optics.foamStrength, Optics.foamPeriod, Optics.foamDrawnBack])
        XCTAssertEqual(try constant("float2 foamFar"), [Optics.foamDistance.lowerBound, Optics.foamDistance.upperBound])
        XCTAssertEqual(try constant("float foamNight"), [Optics.foamNight])
        XCTAssertEqual(try constant("float3 foamColour"), (0..<3).map { Optics.foamColour[$0] })
        XCTAssertEqual(try constant("float4 foamWaves[2]"), Optics.foamWaves.flatMap { [$0.x, $0.z, $0.number, $0.phase] })
        XCTAssertEqual(try constant("float2 foamWander"), [Optics.foamOutOfStep, Optics.foamOutOfTrue])
        XCTAssertEqual(try constant("float2 sunScatterHeights"), [Optics.scatterHeights.lowerBound, Optics.scatterHeights.upperBound])
        XCTAssertEqual(try constant("float2 sunScatterLobe"), [Optics.scatterPower, Optics.scatterStrength])
        XCTAssertEqual(try constant("float3 sunScatterColour"), (0..<3).map { Optics.scatterColour[$0] })
    }

    /// The shallows and the foam are for marked water alone; the ground's
    /// fog and the sky's haze take the same glow, the sky's own round its
    /// sun (its power and strength).
    func testTheShaderUsesThemWhereTheyBelong() throws {
        let metal = try Self.metal.get()
        XCTAssertTrue(metal.contains("if (enableSurfaceArray && in.layer < -2.5 && in.layer > -3.5 && in.surfaceAt.x > waterUnmarked) {"))
        XCTAssertTrue(metal.contains("if (mirrors) { foam = map3dShoreFoam(in.surfaceAt.x, in.wrapped, uniforms.mirror.y,"))
        XCTAssertEqual(metal.components(separatedBy: "map3dShoreFoam(").count - 1, 2)
        XCTAssertTrue(metal.contains("map3dSunScatter(way, float2(uniforms.zenith.w, uniforms.glint.w))"))
        XCTAssertTrue(metal.contains("map3dSunScatter(d, map3dSunScatterWay(sky.sun.xyz, sky.sun.w))"))
        XCTAssertTrue(metal.contains("pow(towardSun, 12.0) * 0.18"))
    }
}
