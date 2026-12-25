import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1909 (YEO-1): the edge of the ground built round the camera's
/// target dissolves into the hour's fog wherever a leaning view shows it,
/// and nothing nearer changes. The numbers are the shader's
/// (`map3dEdgeFade`), which the last tests hold to ``Map3DGrade``'s.
final class Map3DHorizonEdgeFadeTests: XCTestCase {
    private static let map3D = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.map3D.appendingPathComponent(file), encoding: .utf8)
    }

    /// The text of the shader's function that starts with `signature`.
    private func body(of signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), signature)
        let end = try XCTUnwrap(source.range(of: "\n}\n", range: start.upperBound..<source.endIndex), signature)
        return String(source[start.lowerBound..<end.upperBound])
    }

    private func camera(tilt degrees: Float, distance: Float, lens: Float? = nil, heading: Float = 0.7,
                        viewport: (width: Float, height: Float) = (390, 844)) -> Map3DCamera {
        var camera = Map3DCamera(target: Map3DPoint(52_000, 0, -31_000), distance: distance, heading: heading, viewport: viewport)
        camera.pitch = degrees * .pi / 180
        camera.lens = lens
        return camera
    }

    /// The fog on a point of the ground as `map3dLit` works it out, with
    /// and without this decision's part.
    private func fog(_ point: Map3DPoint, from camera: Map3DCamera, lighting: Map3DLighting) -> (whole: Float, before: Float) {
        let off = point - camera.eye, far = off.length
        let uniforms = Map3DGrade.edgeUniforms(of: camera)
        let fromTarget = (SIMD2(off.x, off.z) - uniforms.toTarget)
        let edge = Map3DGrade.edgeFade(fromTarget: (fromTarget * fromTarget).sum().squareRoot(), reach: uniforms.reach,
                                       distance: far, rayY: off.y / far)
        func combined(_ edge: Float) -> Float {
            Map3DGrade.combinedFog(distance: far, fogNear: camera.distance * 1.6 * lighting.fogScale.near,
                                   fogFar: camera.depthRange.far * 0.9 * lighting.fogScale.far, eyeHeight: camera.eye.y,
                                   way: off * (1 / far), edge: edge)
        }
        return (combined(edge), combined(0))
    }

    private func isOnScreen(_ point: Map3DPoint, _ camera: Map3DCamera) -> Bool {
        let clip = camera.relative().clip(point)
        return clip.w > 0 && abs(clip.x) <= clip.w && abs(clip.y) <= clip.w
    }

    /// Points of the ground `share` of the reach from the target, all round.
    private func ring(_ share: Float, of camera: Map3DCamera) -> [Map3DPoint] {
        let reach = Map3DGrade.edgeReach(of: camera) * share
        return (0..<360).map { step in
            let angle = Float(step) * .pi / 180
            return Map3DPoint(camera.target.x + cosf(angle) * reach, 0, camera.target.z + sinf(angle) * reach)
        }
    }

    private static let hours: [Double] = [5.6, 12, 17.8, 22]

    // MARK: - The edge

    func testTheReachIsWhatTheMapBuildsRoundTheTarget() {
        XCTAssertEqual(Map3DGrade.edgeReach(of: camera(tilt: 60, distance: 600)), Map3DStreaming.around)
        XCTAssertEqual(Map3DGrade.edgeReach(of: camera(tilt: 60, distance: 6_000)), 6_600, accuracy: 0.01)
    }

    /// Everywhere on the screen, at every hour, the last of the ground is
    /// the fog's own colour, which is the sky's at the horizon.
    func testTheEdgeOfTheGroundIsTheSkysColourWhereverItShows() {
        var shown = 0
        for hour in Self.hours {
            let lighting = Map3DLighting(minute: hour * 60)
            let grade = Map3DNightGlow.grade(for: lighting).rgb
            for tilt: Float in [60, 66, 72, 80] {
                for distance: Float in [300, 1_200, 2_160, 4_000, 6_000, 12_000] {
                    for viewport: (width: Float, height: Float) in [(390, 844), (844, 390)] {
                        let camera = camera(tilt: tilt, distance: distance, viewport: viewport)
                        for point in ring(1, of: camera) where isOnScreen(point, camera) {
                            shown += 1
                            let fog = fog(point, from: camera, lighting: lighting).whole
                            XCTAssertGreaterThan(fog, 0.999, "\(tilt)° \(distance) m at \(hour)")
                            let tint = Map3DGrade.horizonFogTint(fogColor: lighting.fogColour, colourGrade: grade, fog: fog)
                            let sky = Map3DSky(lighting).horizon
                            for c in 0..<3 { XCTAssertEqual(tint[c], sky[c], accuracy: 1e-3) }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(shown, 1_000, "the edge is on the screen in these views")
    }

    /// What was wrong: two fingers' most lean from 2.7 km up showed the
    /// edge with most of its own colour left.
    func testTheLeaningViewFromHighUpNoLongerCutsOff() {
        let camera = camera(tilt: 60, distance: 2_700), lighting = Map3DLighting(minute: 12 * 60)
        let edge = ring(1, of: camera).filter { isOnScreen($0, camera) }.map { fog($0, from: camera, lighting: lighting) }
        XCTAssertFalse(edge.isEmpty)
        XCTAssertLessThan(edge.map(\.before).min() ?? 1, 0.3)
        XCTAssertGreaterThan(edge.map(\.whole).min() ?? 0, 0.999)
    }

    func testAWideLensShowsNoEdgeEither() {
        let lens = Map3DCamera.fieldOfView(for: .mm24), lighting = Map3DLighting(minute: 12 * 60)
        for tilt: Float in [42, 50, 60, 80] {
            let camera = camera(tilt: tilt, distance: 6_000, lens: lens)
            for point in ring(1, of: camera) where isOnScreen(point, camera) {
                XCTAssertGreaterThan(fog(point, from: camera, lighting: lighting).whole, 0.98, "\(tilt)°")
            }
        }
    }

    func testTheFadeGrowsEvenlyTowardTheEdge() {
        var last: Float = 0
        for share in stride(from: Float(0.8), through: 1, by: 0.01) {
            let fade = Map3DGrade.edgeFade(fromTarget: 6_600 * share, reach: 6_600, distance: 10_000, rayY: -0.24)
            XCTAssertGreaterThanOrEqual(fade, last)
            XCTAssertLessThan(fade - last, 0.08, "no step at \(share)")
            last = fade
        }
        XCTAssertEqual(last, 1, accuracy: 1e-5)
    }

    // MARK: - What does not change

    /// The ground to four fifths of the reach, the subject in its middle,
    /// is drawn bit for bit as before; so is all a view from above shows.
    func testNearAndMiddleGroundAndTheViewFromAboveAreAsBefore() {
        let lighting = Map3DLighting(minute: 17.8 * 60)
        for distance: Float in [60, 300, 1_200, 6_000, 12_000] {
            for tilt: Float in [0, 42, 60, 80] {
                let camera = camera(tilt: tilt, distance: distance)
                for share: Float in [0, 0.2, 0.5, 0.79] {
                    for point in ring(share, of: camera) {
                        let fog = fog(point, from: camera, lighting: lighting)
                        XCTAssertEqual(fog.whole, fog.before, "\(tilt)° \(distance) m, \(share)")
                    }
                }
            }
            let above = camera(tilt: 0, distance: distance, viewport: (844, 390))
            for share: Float in [0.8, 0.9, 1] {
                for point in ring(share, of: above) where isOnScreen(point, above) {
                    let fog = fog(point, from: above, lighting: lighting)
                    XCTAssertEqual(fog.whole, fog.before, "from above, \(distance) m")
                }
            }
        }
    }

    func testNothingNearTheEyeFadesAndBadNumbersAreNoFade() {
        XCTAssertEqual(Map3DGrade.edgeFade(fromTarget: 9_000, reach: 6_600, distance: 800, rayY: 0), 0)
        XCTAssertEqual(Map3DGrade.edgeFade(fromTarget: 9_000, reach: 0, distance: 9_000, rayY: 0), 0, "a probe's empty uniforms")
        XCTAssertEqual(Map3DGrade.edgeFade(fromTarget: .nan, reach: 6_600, distance: 9_000, rayY: 0), 0)
        XCTAssertEqual(Map3DGrade.edgeFade(fromTarget: 9_000, reach: 6_600, distance: .infinity, rayY: 0), 0)
        XCTAssertEqual(Map3DGrade.edgeFade(fromTarget: 9_000, reach: 6_600, distance: 9_000, rayY: .nan), 0)
    }

    // MARK: - The shader

    func testTheShadersNumbersAndSumsAreTheSame() throws {
        let shader = try source("Map3DShaders.metal")
        let line = try XCTUnwrap(shader.split(separator: "\n").first { $0.hasPrefix("constant float3 horizonEdgeFade = ") })
        let numbers = line.split(whereSeparator: { "{}, ;".contains($0) }).compactMap { Float($0) }
        XCTAssertEqual(numbers, [Map3DGrade.edgeStartShare, Map3DGrade.edgeSlopeRange.lowerBound, Map3DGrade.edgeSlopeRange.upperBound])
        let fade = try body(of: "static inline float map3dEdgeFade(", in: shader)
        for sum in ["float reach = uniforms.cameraOrigin.w;", "if (reach <= 0.0) { return 0.0; }",
                    "distance(world.xz - uniforms.eye.xz, uniforms.patternOrigin.zw)",
                    "smoothstep(reach * horizonEdgeFade.x, reach, out)",
                    "smoothstep(horizonFadeDistances.x, horizonFadeDistances.x + horizonFadeDistances.z, far)",
                    "(1.0 - smoothstep(horizonEdgeFade.y, horizonEdgeFade.z, abs(rayY)))"] {
            XCTAssertTrue(fade.contains(sum), sum)
        }
    }

    /// The city and the shadows on it fade together, in the passes there
    /// were: no texture, pass or discard of its own.
    func testTheCityAndItsShadowsFadeInThePassesThereWere() throws {
        let shader = try source("Map3DShaders.metal")
        let lit = try body(of: "half4 map3dLit(", in: shader)
        XCTAssertTrue(lit.contains("fog = 1.0 - (1.0 - fog) * (1.0 - map3dEdgeFade(world, far, way.y, uniforms));"))
        let fades = try XCTUnwrap(lit.range(of: "map3dEdgeFade(")), tint = try XCTUnwrap(lit.range(of: "float horizonMatch"))
        XCTAssertLessThan(fades.lowerBound, tint.lowerBound, "before the fog turns the sky's own colour")
        let shadow = try body(of: "fragment half4 map3dShadowFragment(", in: shader)
        XCTAssertTrue(shadow.contains("fog = 1.0 - (1.0 - fog) * (1.0 - map3dEdgeFade(in.world, far, rayY, uniforms));"))
        XCTAssertEqual(shader.components(separatedBy: "map3dEdgeFade(").count - 1, 3, "its definition, the city and the shadows")
        let fade = try body(of: "static inline float map3dEdgeFade(", in: shader)
        XCTAssertFalse(fade.contains("sample(") || fade.contains("discard_fragment"))
        XCTAssertTrue(try source("Map3DMetalView.swift").contains("let edge = Map3DGrade.edgeUniforms(of: camera)"))
    }
}
