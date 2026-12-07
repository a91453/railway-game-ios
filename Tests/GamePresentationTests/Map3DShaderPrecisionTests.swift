import Foundation
import XCTest
@testable import GamePresentation

/// Map3D phone performance, step 2 (2026-12-03): the 3D map's shader works
/// its colours in half precision, keeps its positions, distances and sharp
/// glints in float, samples with four taps of anisotropy, and skips the
/// finish's two powers below the shoulder, where they cancel.
final class Map3DShaderPrecisionTests: XCTestCase {
    private static let shaders = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal")

    private func numbers(after name: String, in text: String) throws -> [Float] {
        let start = try XCTUnwrap(text.range(of: name), name)
        let end = try XCTUnwrap(text.range(of: ";", range: start.upperBound..<text.endIndex))
        return text[start.upperBound..<end.lowerBound].split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Float(String($0)) }
    }

    /// Below the shoulder the long way (2.2, tint, 1 / 2.2) and the
    /// shortcut give the same colour, to well under one step of 255.
    func testTheShortcutIsTheLongWayBelowTheShoulder() {
        let steps: [Float] = stride(from: 0, through: 1, by: 0.05).map { $0 }
        var checked = 0
        for r in steps {
            for g in steps {
                for b in steps {
                    let colour = SIMD3<Float>(r, g, b)
                    guard max(r, max(g, b)) < Map3DGrade.finishBelow else { continue }
                    let linear = SIMD3(powf(r, 2.2), powf(g, 2.2), powf(b, 2.2))
                    XCTAssertLessThan(max(linear.x, max(linear.y, linear.z)), Map3DGrade.shoulderStart)
                    let rolled = Map3DGrade.tinted(Map3DGrade.shoulder(linear))
                    let longWay = SIMD3(powf(rolled.x, 1 / 2.2), powf(rolled.y, 1 / 2.2), powf(rolled.z, 1 / 2.2))
                    let shortcut = colour * Map3DGrade.finishGain
                    for i in 0..<3 { XCTAssertEqual(shortcut[i], longWay[i], accuracy: 1e-5, "\(colour)") }
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 4000)
        // At the threshold itself the shoulder has not begun, so the two
        // branches meet without a step.
        let edge = SIMD3<Float>(repeating: Map3DGrade.finishBelow)
        let rolled = Map3DGrade.shoulder(SIMD3(repeating: Map3DGrade.shoulderStart))
        XCTAssertEqual(rolled.x, Map3DGrade.shoulderStart, accuracy: 1e-6)
        XCTAssertEqual(edge.x, powf(Map3DGrade.shoulderStart, 1 / 2.2), accuracy: 1e-6)
    }

    /// The shader's constants are Map3DGrade's.
    func testTheShaderHoldsTheSameShortcut() throws {
        let metal = try String(contentsOf: Self.shaders, encoding: .utf8)
        let gain = try numbers(after: "constant float3 finishGain = ", in: metal)
        XCTAssertEqual(gain.count, 3)
        for i in 0..<3 { XCTAssertEqual(gain[i], Map3DGrade.finishGain[i], accuracy: 2e-7) }
        let below = try numbers(after: "constant float finishBelow = ", in: metal)
        XCTAssertEqual(below.count, 1)
        XCTAssertEqual(below[0], Map3DGrade.finishBelow, accuracy: 2e-7)
        // The long way is still there for colours past the shoulder.
        XCTAssertTrue(metal.contains("half3 c = pow(positive, 2.2h);"))
        XCTAssertTrue(metal.contains("const half start = 0.8h - 0.04h;"))
    }

    /// Colours in half; what needs float keeps it.
    func testHalfPrecisionWhereItIsSafe() throws {
        let metal = try String(contentsOf: Self.shaders, encoding: .utf8)
        XCTAssertTrue(metal.contains("    half3 color;\n    float3 normal;\n    float3 world;\n    float2 surfaceAt;"))
        XCTAssertTrue(metal.contains("half3 map3dFinish(half3 colour)"))
        XCTAssertTrue(metal.contains("half4 map3dLit(half3 base, half3 glow, half4 mirrored, float3 normal, float3 world, float sunSeen,"))
        XCTAssertTrue(metal.contains("half4 map3dShade(Map3DVertexOut in,"))
        XCTAssertTrue(metal.contains("half4 map3dFarShade(Map3DVertexOut in,"))
        // The fog's distances and the haze stay float.
        XCTAssertTrue(metal.contains("    float far = distance(world, uniforms.eye.xyz);\n    float fog = smoothstep("))
        // The sharp glints are worked out in float before they become a colour.
        XCTAssertTrue(metal.contains("float glint = pow(s, 1400.0) * 3.0 + pow(s, 90.0) * 0.35 + pow(s, 7.0) * 0.1;"))
        XCTAssertFalse(metal.contains("half s = "))
        // Four taps of anisotropy everywhere.
        XCTAssertFalse(metal.contains("max_anisotropy(8)"))
        XCTAssertEqual(metal.components(separatedBy: "max_anisotropy(4)").count - 1, 3)

        // Decision 1217 (PR 2B): full-pipeline FP16 textures & secondary fragments,
        // plus 32-byte packed vertex inputs for instanced model & sun depth shaders.
        XCTAssertTrue(metal.contains("texture2d_array<half> surfaces"))
        XCTAssertFalse(metal.contains("texture2d_array<float> surfaces"))
        XCTAssertTrue(metal.contains("texture2d<half> atlas"))
        XCTAssertFalse(metal.contains("texture2d<float> atlas"))
        for secondaryFragment in [
            "map3dShadowFragment",
            "map3dXRayFragment",
            "map3dSkyFragment",
            "map3dSignFragment",
            "map3dGlowFragment",
            "map3dSignGlowFragment",
            "map3dRainFragment",
            "map3dCabFragment",
            "map3dWindshieldFragment",
            "map3dSteamPuffFragment",
        ] {
            XCTAssertTrue(metal.contains("fragment half4 \(secondaryFragment)("), "Expected half4 output on \(secondaryFragment)")
            XCTAssertFalse(metal.contains("fragment float4 \(secondaryFragment)("), "Unexpected float4 output on \(secondaryFragment)")
        }
        XCTAssertTrue(metal.contains("vertex Map3DVertexOut map3dInstancedVertex(Map3DPackedVertexIn"))
        XCTAssertTrue(metal.contains("vertex float4 map3dSunDepthInstancedVertex(Map3DPackedVertexIn"))
    }
}
