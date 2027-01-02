import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1299: 3D road presentation (Phase A) — tightened road/marking
/// physical lifts paired with Reversed-Z clip-space depth bias, distant
/// anti-shimmer marking fade (0.15–0.45 m/px), and night road-pool bridge
/// clearance occlusion (16–26 m) reusing `Map3DShelter`.
final class Map3DRoadPresentationTests: XCTestCase {
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func shader() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
    }

    private func metalView() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
    }

    private func constant(_ name: String, in source: String) throws -> [Float] {
        let pattern = try NSRegularExpression(pattern: "constant float[234]? \(name) = ([^;]+);")
        let match = try XCTUnwrap(pattern.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)), name)
        let text = String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))])
        return text.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
    }

    func testTightenedRoadAndMarkingLiftsKeepLayerOrdering() {
        typealias B = Map3DScene.Builder
        XCTAssertLessThan(B.lift(of: .water), B.sidewalkLift)
        XCTAssertLessThan(B.sidewalkLift, B.lift(of: .service))
        XCTAssertLessThan(B.lift(of: .service), B.lift(of: .primary))
        XCTAssertLessThan(B.lift(of: .primary), B.lift(of: .motorway))
        XCTAssertLessThan(B.lift(of: .motorway), B.centreLineLift)
        XCTAssertLessThan(B.centreLineLift, Map3DShadow.lift)
        // Markings sit at most 1.5 cm above minor roads and 1.0 cm above main roads.
        XCTAssertLessThanOrEqual(B.centreLineLift - B.lift(of: .minor), 0.016)
        XCTAssertLessThanOrEqual(B.centreLineLift - B.lift(of: .primary), 0.011)
        XCTAssertLessThan(2 * Map3DRoadBed.tolerance, B.sidewalkLift - Map3DRoadBed.slack)
    }

    func testReversedZDepthBiasOrdersMarkingsAheadOfRoadsWithSafeCap() {
        typealias R = Map3DRoadPresentation
        for distance: Float in [15, 60, 200, 1_500] {
            let roadPush = R.depthPushMetres(layer: Map3DVertex.road, eyeDistance: distance)
            let markPush = R.depthPushMetres(layer: Map3DVertex.roadMarking, eyeDistance: distance)
            let crosswalkPush = R.depthPushMetres(layer: Float(Map3DSurface.crosswalk.rawValue), eyeDistance: distance)
            let arrowPush = R.depthPushMetres(layer: Float(Map3DSurface.laneArrows.rawValue), eyeDistance: distance)
            let groundPush = R.depthPushMetres(layer: Map3DVertex.plain, eyeDistance: distance)
            XCTAssertEqual(groundPush, 0)
            XCTAssertGreaterThan(roadPush, 0)
            XCTAssertGreaterThan(markPush, roadPush)
            XCTAssertEqual(markPush, crosswalkPush)
            XCTAssertEqual(markPush, arrowPush)
            XCTAssertLessThanOrEqual(roadPush, R.roadDepthMaxMetres)
            XCTAssertLessThanOrEqual(markPush, R.markingDepthMaxMetres)
        }
        // Close up, tyres and kerbs are never eaten.
        XCTAssertLessThan(R.depthPushMetres(layer: Map3DVertex.roadMarking, eyeDistance: 10), 0.02)
    }

    // MARK: Decision 2570, a long road quad across the near plane

    /// Clip z at `d` metres ahead of the eye, as `Map3DCamera` projects it.
    private func clipZ(_ d: Float, near: Float, far: Float) -> Float {
        near * (far - d) / (far - near)
    }

    /// As the GPU interpolates clip space along an edge. Written so that in
    /// Float, too, a greater end never gives a smaller result.
    private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a * (1 - t) + b * t
    }

    /// The bias before decision 2570, without the `z < w` guard.
    private func unguardedClipZ(z: Float, w: Float, layer: Float) -> Float {
        let push = Map3DRoadPresentation.depthPushMetres(layer: layer, eyeDistance: w)
        guard push > 0, w > 0, z > 0 else { return z }
        return min(w, z + z * (push / max(w, 1)))
    }

    private static let nearPlanes: [Float] = [1, 3, 10, 50]
    private static let farPlane: Float = 20_000

    /// Near ends behind the eye, between it and the near plane, on the plane
    /// and past it.
    private func nearEnds(_ near: Float) -> [Float] {
        [-60, -5, -0.5, 0, 0.5, 1.5, 2.9, near * 0.5, near * 0.97, near, near * 1.0005, near * 1.01, near + 4, near + 30]
    }

    func testDepthBiasNeverPullsAVertexBack() {
        typealias R = Map3DRoadPresentation
        let layers = [Map3DVertex.road, Map3DVertex.roadMarking, Float(Map3DSurface.crosswalk.rawValue), Float(Map3DSurface.laneArrows.rawValue)]
        for near in Self.nearPlanes {
            for w in nearEnds(near) + [136, 1_500, Self.farPlane, Self.farPlane + 500] {
                let z = clipZ(w, near: near, far: Self.farPlane)
                for layer in layers {
                    let biased = R.biasedClipZ(z: z, w: w, layer: layer)
                    XCTAssertGreaterThanOrEqual(biased, z, "near \(near), w \(w), layer \(layer)")
                    if z >= w || z <= 0 {
                        XCTAssertEqual(biased, z, "outside the frustum's depth, untouched: near \(near), w \(w)")
                    } else {
                        XCTAssertGreaterThan(biased, z, "near \(near), w \(w), layer \(layer)")
                        XCTAssertLessThanOrEqual(biased, w, "never cut by the near plane")
                    }
                }
                XCTAssertEqual(R.biasedClipZ(z: z, w: w, layer: Map3DVertex.plain), z)
            }
        }
    }

    func testLongRoadAcrossTheNearPlaneStaysAheadOfTheSidewalk() {
        typealias R = Map3DRoadPresentation
        let steps = 2_000
        for near in Self.nearPlanes {
            for dA: Float in [136, 250] {
                for dB in nearEnds(near) {
                    let zA = clipZ(dA, near: near, far: Self.farPlane), zB = clipZ(dB, near: near, far: Self.farPlane)
                    let roadA = R.biasedClipZ(z: zA, w: dA, layer: Map3DVertex.road)
                    let roadB = R.biasedClipZ(z: zB, w: dB, layer: Map3DVertex.road)
                    let markA = R.biasedClipZ(z: zA, w: dA, layer: Map3DVertex.roadMarking)
                    let markB = R.biasedClipZ(z: zB, w: dB, layer: Map3DVertex.roadMarking)
                    var seen = 0, sunk = 0, reversed = 0, level = 0
                    for step in 0...steps {
                        let t = Float(step) / Float(steps)
                        let w = mix(dB, dA, t)
                        guard w >= near else { continue }
                        seen += 1
                        let sidewalk = mix(zB, zA, t), road = mix(roadB, roadA, t), mark = mix(markB, markA, t)
                        if road < sidewalk || road / w < sidewalk / w { sunk += 1 }
                        if mark < road || mark / w < road / w { reversed += 1 }
                        // Past the quad's middle the push is there to see, not only not negative.
                        if t >= 0.5, road / w <= sidewalk / w || mark / w <= road / w { level += 1 }
                    }
                    let place = "near \(near), from \(dB) to \(dA)"
                    XCTAssertGreaterThan(seen, 0, place)
                    XCTAssertEqual(sunk, 0, "road under the sidewalk: \(place)")
                    XCTAssertEqual(reversed, 0, "marking under the road: \(place)")
                    XCTAssertEqual(level, 0, "no push left: \(place)")
                }
            }
        }
    }

    /// The scan above must be able to see the fault: with the old sum, a
    /// quad with an end between the eye and the near plane sinks by metres.
    func testWithoutTheGuardALongRoadSinksUnderTheSidewalk() {
        for near in Self.nearPlanes {
            let dA: Float = 136, dB = near * 0.5
            let zA = clipZ(dA, near: near, far: Self.farPlane), zB = clipZ(dB, near: near, far: Self.farPlane)
            let roadA = unguardedClipZ(z: zA, w: dA, layer: Map3DVertex.road)
            let roadB = unguardedClipZ(z: zB, w: dB, layer: Map3DVertex.road)
            XCTAssertLessThan(roadB, zB)
            // Where the quad is 40 m nearer than its far end.
            let t = (dA - 40 - dB) / (dA - dB), w = mix(dB, dA, t)
            let road = mix(roadB, roadA, t), sidewalk = mix(zB, zA, t)
            XCTAssertLessThan(road, sidewalk, "near \(near)")
            // The distance whose unbiased depth is the road's.
            let drawn = near * Self.farPlane / (road / w * (Self.farPlane - near) + near)
            XCTAssertGreaterThan(drawn - w, 1, "near \(near): sunk by \(drawn - w) m")
        }
    }

    func testShaderGuardsTheDepthBiasAtTheNearPlane() throws {
        let source = try shader()
        XCTAssertTrue(source.contains("""
        static inline float4 map3dApplyRoadDepthBias(float4 clip, float layer) {
            float push = map3dRoadDepthPushMetres(layer, clip.w);
            if (push > 0.0 && clip.w > 0.0 && clip.z > 0.0 && clip.z < clip.w) {
                clip.z = min(clip.w, clip.z + clip.z * (push / max(clip.w, 1.0)));
            }
            return clip;
        }
        """))
        // The one place that holds a clip z down to w.
        XCTAssertEqual(source.components(separatedBy: "= min(clip.w,").count - 1, 1)
        XCTAssertFalse(source.contains("= min(out.position.w"))
    }

    func testMarkingFadeAndNightRoadPoolOverheadMath() {
        typealias R = Map3DRoadPresentation
        XCTAssertEqual(R.markingFade(pixelMetres: 0.10), 0)
        XCTAssertEqual(R.markingFade(pixelMetres: 0.15), 0)
        XCTAssertEqual(R.markingFade(pixelMetres: 0.30), 0.5, accuracy: 1e-6)
        XCTAssertEqual(R.markingFade(pixelMetres: 0.45), 1)
        XCTAssertEqual(R.markingFade(pixelMetres: 1.00), 1)

        // Open street (within 1.5 m of top depth) stays fully lit.
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 0.2, trusted: 1), 1)
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 1.5, trusted: 1), 1)
        // Low flyover / viaduct (7 m, 16 m) extinguishes road pools cleanly.
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 7.0, trusted: 1), 0)
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 16.0, trusted: 1), 0)
        // Mid-height bridge (21 m) transitions smoothly; tall bridge (>= 26 m) stays lit.
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 21.0, trusted: 1), 0.5, accuracy: 1e-6)
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 26.0, trusted: 1), 1)
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 40.0, trusted: 1), 1)
        // Untrusted shelter map leaves street lights untouched.
        XCTAssertEqual(R.roadPoolOverheadFactor(overheadMetres: 7.0, trusted: 0), 1)
    }

    func testClearNightLendsOverheadShelterWithoutWettingSurfaces() {
        var weather = Map3DSurfaceWeather()
        XCTAssertTrue(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0))
        XCTAssertFalse(Map3DRoadPresentation.wantsNightOverhead(lights: 0.8, sunStrength: 0.2))
        XCTAssertFalse(Map3DRoadPresentation.wantsNightOverhead(lights: 0, sunStrength: 0))

        // First frame on a clear night: asks the depth map to look straight down while keeping dry surfaces.
        weather.advance(to: 0, rain: .none, gameSecond: 0, paused: false, reduceMotion: false, drawnLooksDown: nil, nightOverhead: true)
        XCTAssertTrue(weather.shelter.looksDown)
        XCTAssertTrue(weather.surface.isDry)
        weather.advance(to: 1, rain: .none, gameSecond: 1, paused: false, reduceMotion: false, drawnLooksDown: true, nightOverhead: true)
        XCTAssertEqual(weather.shelter.shelterShare, 1)
        XCTAssertEqual(weather.rows(mapDrawn: true)[0], 0, "still dry")
        XCTAssertEqual(weather.rows(mapDrawn: true)[2], 1, "overhead shelter trusted")

        // Dawn: sun returns, shelter hands back cleanly.
        weather.advance(to: 2, rain: .none, gameSecond: 2, paused: false, reduceMotion: false, drawnLooksDown: true, nightOverhead: false)
        XCTAssertFalse(weather.shelter.looksDown)
        XCTAssertEqual(weather.shelter.shelterShare, 0)
    }

    func testPlainRoadPaintUsesRoadMarkingLayer() {
        var mesh = Map3DMesh()
        mesh.addFlat([Map3DPoint(0, 0, 0), Map3DPoint(1, 0, 0), Map3DPoint(0, 0, 1)], triangles: [0, 1, 2], color: Map3DScene.Builder.paint, paint: nil)
        mesh.makeRoadMarking(from: 0)
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.layer == Map3DVertex.roadMarking })
        Map3DLook.restyle(&mesh)
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.layer == Map3DVertex.roadMarking }, "Map3DLook preserves roadMarking layer")
        XCTAssertEqual(Map3DPackedVertex(mesh.vertices[0]).layer, Int16(Map3DVertex.roadMarking))
    }

    func testShaderAndMetalViewMatchRoadPresentationConstants() throws {
        typealias R = Map3DRoadPresentation
        let source = try shader()
        XCTAssertEqual(try constant("roadDepthBias", in: source), [R.roadDepthSlope, R.roadDepthMaxMetres])
        XCTAssertEqual(try constant("markingDepthBias", in: source), [R.markingDepthSlope, R.markingDepthMaxMetres])
        XCTAssertEqual(try constant("roadMarkFadeRange", in: source), [R.markingFadeStartMetresPerPixel, R.markingFadeEndMetresPerPixel])
        XCTAssertEqual(try constant("roadPoolBridgeHeight", in: source), [R.roadPoolBridgeMinMetres, R.roadPoolBridgeFadeStartMetres, R.roadPoolBridgeFadeEndMetres])
        XCTAssertEqual(try constant("shelterDepthSpan", in: source), [R.shelterDepthSpanMetres])

        let expectedAsphalt = [
            Float((R.fadeAsphalt >> 16) & 0xFF) / 255,
            Float((R.fadeAsphalt >> 8) & 0xFF) / 255,
            Float(R.fadeAsphalt & 0xFF) / 255,
        ]
        let heldAsphalt = try constant("roadMarkFadeAsphalt", in: source)
        XCTAssertEqual(heldAsphalt.count, 3)
        for (one, other) in zip(heldAsphalt, expectedAsphalt) {
            XCTAssertEqual(one, other, accuracy: 1e-5)
        }
        XCTAssertEqual(Map3DPalette.road(.primary), Map3DColor.rgb(R.fadeAsphalt))

        XCTAssertTrue(source.contains("out.position = map3dApplyRoadDepthBias(out.position, in.texture.z);"))
        XCTAssertTrue(source.contains("float layer = map3dUnpackCompactLayer(in.packed);"))
        XCTAssertTrue(source.contains("out.position = map3dApplyRoadDepthBias(out.position, layer);"))
        XCTAssertTrue(source.contains("float roadPixelMetres = max(length(dfdx(in.wrapped)), length(dfdy(in.wrapped)));"))
        XCTAssertTrue(source.contains("map3dRoadPoolOverhead(in.world, uniforms, sunShadow, enableSunShadow)"))

        let view = try metalView()
        XCTAssertTrue(view.contains("let nightOverhead = Map3DRoadPresentation.wantsNightOverhead(lights: shown.lights, sunStrength: Map3DSunShadow.strength(shown))"))
        XCTAssertTrue(view.contains("nightOverhead: nightOverhead"))
    }
}
