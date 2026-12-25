import Foundation
import XCTest

/// Verifies that opaque 3D map pipelines (chunks, props, opaque model packs and
/// far city boxes) bind `discard_fragment()`-free fragment shaders so Apple GPU
/// Early-Z stays active, that `Map3DShaders.metal` declares Decision 1211
/// compile-time function constants, wall-only slope normal offset, and quantized
/// 2-bay office night windows, and that `Map3DMetalView.swift` wires the
/// bounded specialized PSO matrix (`streetLifeLite`, `propOpaque`, `trainHero`,
/// `chunkFull`/`chunkFull1Tap`/`chunkNoShadow`, `farBox*`) with `MTLBinaryArchive`.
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

        let opaqueBody = try body(of: "fragment half4 map3dOpaqueFragment(", in: metal)
        XCTAssertFalse(opaqueBody.contains("discard_fragment"), "map3dOpaqueFragment must not discard to preserve Early-Z")

        let shadeCoreBody = try body(of: "static inline half4 map3dShadeCore(", in: metal)
        XCTAssertFalse(shadeCoreBody.contains("discard_fragment"), "map3dShadeCore must never discard to preserve opaque Early-Z")

        let farBody = try body(of: "fragment half4 map3dFarFragment(", in: metal)
        XCTAssertFalse(farBody.contains("discard_fragment"), "map3dFarFragment must not discard to preserve Early-Z")

        let farSeeThroughBody = try body(of: "fragment half4 map3dFarSeeThroughFragment(", in: metal)
        XCTAssertFalse(farSeeThroughBody.contains("discard_fragment"))

        let farShadeBody = try body(of: "half4 map3dFarShade(", in: metal)
        XCTAssertFalse(farShadeBody.contains("discard_fragment"))
        XCTAssertFalse(farShadeBody.contains("map3dRipple"), "Far city boxes never draw water ripples")
        XCTAssertFalse(farShadeBody.contains("map3dRoadPool"), "Far city boxes never draw 9-tap road light pools")
        XCTAssertFalse(farShadeBody.contains("trainMaterial"), "Far city boxes never draw train steel/glass materials")
        XCTAssertFalse(farShadeBody.contains("steelSheen"), "Far city boxes never draw train steel sheen")
        XCTAssertTrue(farShadeBody.contains("nightWindowsFar"), "Far city boxes keep D6 distant night windows")
    }

    func testShaderFunctionConstantsAndDeadCodeElimination() throws {
        let metal = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)

        let expectedConstants: [(slot: Int, raw: String, resolved: String, fallback: String)] = [
            (0, "kEnableSunShadowRaw", "kEnableSunShadow", "true"),
            (1, "kShadowSingleTapRaw", "kShadowSingleTap", "false"),
            (2, "kEnableReflectionsRaw", "kEnableReflections", "true"),
            (3, "kEnableDetailTexRaw", "kEnableDetailTex", "true"),
            (4, "kEnableSurfaceArrayRaw", "kEnableSurfaceArray", "true"),
            (5, "kEnableAlphaDiscardRaw", "kEnableAlphaDiscard", "false"),
            (6, "kEnableRevealDitherRaw", "kEnableRevealDither", "false"),
            (7, "kEnableSeeThroughRaw", "kEnableSeeThrough", "false"),
            (9, "kBackfaceTintRaw", "kBackfaceTint", "false"),
        ]
        for entry in expectedConstants {
            XCTAssertTrue(metal.contains("constant bool \(entry.raw) [[function_constant(\(entry.slot))]];"),
                          "Missing function_constant(\(entry.slot)) for \(entry.raw)")
            XCTAssertTrue(metal.contains("constant bool \(entry.resolved) = is_function_constant_defined(\(entry.raw)) ? \(entry.raw) : \(entry.fallback);"),
                          "Missing default fallback for \(entry.resolved)")
        }

        let shadeCoreBody = try body(of: "static inline half4 map3dShadeCore(", in: metal)
        XCTAssertTrue(shadeCoreBody.contains("if (enableSurfaceArray)"))
        XCTAssertTrue(shadeCoreBody.contains("if (enableSurfaceArray && mirrors && in.layer < -2.5"))
        let surfaceBlock = try body(of: "    }\n    if (enableSurfaceArray)", in: shadeCoreBody)
        XCTAssertTrue(surfaceBlock.contains("if (in.layer >= 0.0)"))
        XCTAssertTrue(surfaceBlock.contains("surfaces.sample"))
        XCTAssertTrue(shadeCoreBody.contains("if (enableDetailTex)"))
        XCTAssertTrue(shadeCoreBody.contains("if (enableReflections && trains > 0.0"))
        XCTAssertTrue(shadeCoreBody.contains("if (enableReflections && mirrorGlass > 0.0)"))

        let farShadeBody = try body(of: "half4 map3dFarShade(", in: metal)
        XCTAssertTrue(farShadeBody.contains("if (kEnableSurfaceArray && in.layer >= 0.0)"))
        XCTAssertTrue(farShadeBody.contains("if (kEnableReflections && mirrorGlass > 0.0)"))
    }

    func testWallOnlySlopeNormalOffset() throws {
        let metal = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        let sunBody = try body(of: "static inline float map3dSunSeenImpl(", in: metal)
        XCTAssertTrue(sunBody.contains("if (!enableSunShadow) { return 1.0; }"))
        XCTAssertTrue(sunBody.contains("float ndl = max(dot(normal, uniforms.sunDirection.xyz), 0.0);"))
        XCTAssertTrue(sunBody.contains("float slope = sqrt(saturate(1.0 - ndl * ndl)) * saturate(1.0 - normal.y * normal.y);"))
        XCTAssertTrue(sunBody.contains("world + normal * (uniforms.sunShadow.z * slope)"))
        XCTAssertFalse(sunBody.contains("world + normal * uniforms.sunShadow.z"))
    }

    func testNightWindowQuantizationAndOfficeTwoBaySegmentation() throws {
        let metal = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        let winBody = try body(of: "static inline Map3DNightWindowSample map3dNightWindow(", in: metal)
        XCTAssertTrue(winBody.contains("floor(float2(floor(plane / 4.0), dot(floor(normal * 4.0 + 0.5)"))
        XCTAssertTrue(winBody.contains("float2 faceSeed = floor(fract(face * float2(0.1373, 0.2719)) * 512.0 + 0.5);"))
        XCTAssertTrue(winBody.contains("float floorSeed = floor(floorIndex + faceSeed.y + 0.5);"))
        XCTAssertTrue(winBody.contains("bool isOffice = (surface == 11u);"))
        XCTAssertTrue(winBody.contains("floor(surfaceAt.x * 0.5)"))
        XCTAssertTrue(winBody.contains("slabBand"))
        XCTAssertTrue(winBody.contains("ceilingBand"))
        XCTAssertTrue(winBody.contains("curtainShade"))

        let shadeCoreBody = try body(of: "static inline half4 map3dShadeCore(", in: metal)
        XCTAssertTrue(shadeCoreBody.contains("map3dNightWindow("))
        let farShadeBody = try body(of: "half4 map3dFarShade(", in: metal)
        XCTAssertTrue(farShadeBody.contains("map3dNightWindow("))
    }

    func testMetalViewWiresOpaqueAndFarPipelines() throws {
        let swift = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)

        XCTAssertTrue(swift.contains("fragmentName: \"map3dOpaqueFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dFarFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dFarSeeThroughFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dSeeThroughFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dRevealFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dFarRevealFragment\""))
        XCTAssertTrue(swift.contains("fragmentName: \"map3dAlphaFragment\""))
        XCTAssertTrue(swift.contains("makeFunction(name: fragmentName, constantValues: constants.makeValues())"))
        XCTAssertTrue(swift.contains("let lifePipeline = transparentGlass.isEmpty ? specialized.streetLifeLite : instancedPipeline"))
    }

    private func callBlock(startingWith signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), "Missing \(signature)")
        let openParen = try XCTUnwrap(source.range(of: "(", range: start.lowerBound..<source.endIndex))
        var depth = 0
        var index = openParen.lowerBound
        while index < source.endIndex {
            let char = source[index]
            if char == "(" { depth += 1 } else if char == ")" {
                depth -= 1
                if depth == 0 { return String(source[start.lowerBound...index]) }
            }
            index = source.index(after: index)
        }
        XCTFail("Unclosed parenthesis for \(signature)")
        return ""
    }

    func testMetalViewSpecializedPSOMatrixAndBinaryArchive() throws {
        let swift = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)

        let specializedBody = try body(of: "struct SpecializedPipelines", in: swift)
        let psoFields = specializedBody
            .components(separatedBy: "\n")
            .filter { $0.contains(": MTLRenderPipelineState") }
        XCTAssertEqual(psoFields.count, 10, "Specialized PSO matrix must stay bounded at <= 10 PSOs")
        for expected in ["chunkFull", "chunkFull1Tap", "chunkNoShadow", "chunkNoShadowLite",
                         "farBoxShadow", "farBoxNoShadow", "trainHero", "trainHeroNoShadow",
                         "propOpaque", "streetLifeLite"] {
            XCTAssertTrue(specializedBody.contains("let \(expected): MTLRenderPipelineState"), "Missing PSO \(expected)")
        }

        let streetLifeDef = try callBlock(startingWith: "let streetLifeLite = makeSpecializedPipeline(", in: swift)
        XCTAssertTrue(streetLifeDef.contains("fragmentName: \"map3dOpaqueFragment\""))
        XCTAssertTrue(streetLifeDef.contains("enableSunShadow: false"))
        XCTAssertTrue(streetLifeDef.contains("shadowSingleTap: false"))
        XCTAssertTrue(streetLifeDef.contains("enableReflections: false"))
        XCTAssertTrue(streetLifeDef.contains("enableDetailTex: false"))
        XCTAssertTrue(streetLifeDef.contains("enableSurfaceArray: false"))
        XCTAssertTrue(streetLifeDef.contains("enableAlphaDiscard: false"))

        XCTAssertTrue(swift.contains("let propPipeline = sunRegion.drawn != nil ? specialized.propOpaque : specialized.streetLifeLite"))
        for packedCall in ["let trainHero = makeSpecializedPipeline(",
                           "let trainHeroNoShadow = makeSpecializedPipeline(",
                           "let propOpaque = makeSpecializedPipeline(",
                           "let streetLifeLite = makeSpecializedPipeline(",
                           "guard let instancedPipeline = makeSpecializedPipeline("] {
            let block = try callBlock(startingWith: packedCall, in: swift)
            XCTAssertTrue(block.contains("vertexLayout: packedVertexDescriptor"), "Expected packedVertexDescriptor for \(packedCall)")
        }
        XCTAssertTrue(swift.contains("--backface-tint"))
        XCTAssertTrue(swift.contains("-p32-"))
        XCTAssertTrue(swift.contains("closedCCWModels"))
        XCTAssertTrue(swift.contains("MTLBinaryArchiveDescriptor"))
        XCTAssertTrue(swift.contains("appendingPathComponent(\"Map3DShaders\", isDirectory: true)"))
        XCTAssertTrue(swift.contains(".metallibcache"))
        XCTAssertTrue(swift.contains("#if !targetEnvironment(simulator)"))
        XCTAssertFalse(swift.contains("DispatchQueue.global(qos: .utility).async"))
        XCTAssertTrue(swift.contains("Map3DShaderArchiveBox.queue.async"))
        XCTAssertTrue(swift.contains("static let queue = DispatchQueue(label: \"com.railwaygame.map3d.shaderArchive\", qos: .utility)"))
        XCTAssertTrue(swift.contains("replaceItemAt(destinationURL, withItemAt:"))
    }

    func testShadowHeightGuardSpecializationAndSplitShadowPipelines() throws {
        let metal = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        XCTAssertTrue(metal.contains("constant bool kEnableShadowHeightGuardRaw [[function_constant(8)]];"))
        XCTAssertTrue(metal.contains("constant bool kEnableShadowHeightGuard = is_function_constant_defined(kEnableShadowHeightGuardRaw) ? kEnableShadowHeightGuardRaw : false;"))

        let shadowFragBody = try body(of: "fragment half4 map3dShadowFragment(", in: metal)
        XCTAssertFalse(shadowFragBody.contains("discard_fragment"))
        XCTAssertTrue(shadowFragBody.contains("kEnableShadowHeightGuard && uniforms.sunShadow.x > 0.0"))
        XCTAssertTrue(shadowFragBody.contains("if (any(in.light > 0.0h))"))

        let guardBody = try body(of: "static inline float map3dShadowHeightGuard(", in: metal)
        XCTAssertTrue(guardBody.contains("sunShadow.sample(s, uv)"))
        XCTAssertTrue(guardBody.contains("smoothstep(1.0, 2.5, verticalDrop)"))
        XCTAssertTrue(guardBody.contains("uniforms.sunMatrix[0].z"))
        XCTAssertTrue(guardBody.contains("uniforms.sunDirection.y"))

        let swift = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(swift.contains("chunkShadowPipeline = makeShadowPipeline("))
        XCTAssertTrue(swift.contains("dynamicShadowPipeline = makeShadowPipeline("))
        XCTAssertTrue(swift.contains("enableHeightGuard: false"))
        XCTAssertTrue(swift.contains("enableHeightGuard: true"))
        XCTAssertTrue(swift.contains("shadowsHasDarkShadow"))
        XCTAssertTrue(swift.contains("shadowsHasLightPool"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.propBatch"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.propShadowBatch"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.farBoxSolid"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.farBoxSeeThrough"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.farBoxShadow"))
        XCTAssertTrue(swift.contains("frameBuffers.buffer(.signBatch"))
        XCTAssertTrue(swift.contains("encoder.setRenderPipelineState(chunkShadowPipeline)"))
        XCTAssertTrue(swift.contains("encoder.setRenderPipelineState(dynamicShadowPipeline)"))
        XCTAssertTrue(swift.contains("encoder.setFragmentTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)"))
    }
}
