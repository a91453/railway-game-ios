import Foundation
import XCTest

/// Verifies that opaque 3D map pipelines (chunks, props, opaque model packs and
/// far city boxes) bind `discard_fragment()`-free fragment shaders so Apple GPU
/// Early-Z stays active, and that far city boxes use the lean `map3dFarShade`
/// path instead of the full uber fragment shader.
final class Map3DOpaqueFarShaderTests: XCTestCase {
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private func body(of functionSignature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: functionSignature), "Missing \(functionSignature)")
        let openBrace = try XCTUnwrap(source.range(of: "{", range: start.upperBound..<source.endIndex))
        var depth = 0
        var index = openBrace.lowerBound
        while index < source.endIndex {
            let char = source[index]
            if char == "{" { depth += 1 } else if char == "}" {
                depth -= 1
                if depth == 0 { return String(source[openBrace.lowerBound...index]) }
            }
            index = source.index(after: index)
        }
        XCTFail("Unclosed brace for \(functionSignature)")
        return ""
    }

    func testOpaqueAndFarFragmentsNeverDiscard() throws {
        let metal = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)

        let opaqueBody = try body(of: "fragment float4 map3dOpaqueFragment(", in: metal)
        XCTAssertFalse(opaqueBody.contains("discard_fragment"), "map3dOpaqueFragment must not discard to preserve Early-Z")

        let farBody = try body(of: "fragment float4 map3dFarFragment(", in: metal)
        XCTAssertFalse(farBody.contains("discard_fragment"), "map3dFarFragment must not discard to preserve Early-Z")

        let farSeeThroughBody = try body(of: "fragment float4 map3dFarSeeThroughFragment(", in: metal)
        XCTAssertFalse(farSeeThroughBody.contains("discard_fragment"))

        let farShadeBody = try body(of: "float4 map3dFarShade(", in: metal)
        XCTAssertFalse(farShadeBody.contains("discard_fragment"))
        XCTAssertFalse(farShadeBody.contains("map3dRipple"), "Far city boxes never draw water ripples")
        XCTAssertFalse(farShadeBody.contains("map3dRoadPool"), "Far city boxes never draw 9-tap road light pools")
        XCTAssertFalse(farShadeBody.contains("trainMaterial"), "Far city boxes never draw train steel/glass materials")
        XCTAssertFalse(farShadeBody.contains("steelSheen"), "Far city boxes never draw train steel sheen")
        XCTAssertTrue(farShadeBody.contains("nightWindowsFar"), "Far city boxes keep D6 distant night windows")
    }

    func testMetalViewWiresOpaqueAndFarPipelines() throws {
        let swift = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)

        XCTAssertTrue(swift.contains("makeFunction(name: \"map3dOpaqueFragment\")"))
        XCTAssertTrue(swift.contains("makeFunction(name: \"map3dFarFragment\")"))
        XCTAssertTrue(swift.contains("makeFunction(name: \"map3dFarSeeThroughFragment\")"))
        XCTAssertTrue(swift.contains("descriptor.fragmentFunction = opaqueFragmentFunction"))
        XCTAssertTrue(swift.contains("descriptor.fragmentFunction = farFragmentFunction"))
        XCTAssertTrue(swift.contains("descriptor.fragmentFunction = farSeeThroughFragment"))
        XCTAssertTrue(swift.contains("transparentGlass.isEmpty ? instancedOpaquePipeline : instancedPipeline"))
    }
}
