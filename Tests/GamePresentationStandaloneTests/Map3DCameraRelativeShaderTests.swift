import Foundation
import GamePresentation
import XCTest

/// Decision 1233: what `Map3DShaders.metal` and `Map3DMetalView.swift`
/// must keep for the view counted from the eye (`Map3DCamera.Relative`),
/// the ground's wrapped patterns and the trees cleared from right by the
/// eye (`Map3DCamera.nearTreeClearance`), read as text: Metal is not
/// built on Linux, so these say the wiring is whole, not that it draws.
final class Map3DCameraRelativeShaderTests: XCTestCase {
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

    /// The functions of `kind` ("vertex", "fragment"): name, signature and body.
    private func functions(_ kind: String, in source: String) -> [(name: String, signature: String, body: String)] {
        var found: [(String, String, String)] = []
        var search = source.startIndex
        while let start = source.range(of: "\n\(kind) ", range: search..<source.endIndex) {
            guard let open = source.range(of: "{", range: start.upperBound..<source.endIndex) else { break }
            let signature = String(source[start.upperBound..<open.lowerBound])
            var depth = 0
            var index = open.lowerBound
            var end = source.endIndex
            while index < source.endIndex {
                if source[index] == "{" { depth += 1 } else if source[index] == "}" {
                    depth -= 1
                    if depth == 0 { end = source.index(after: index); break }
                }
                index = source.index(after: index)
            }
            let head = signature.split(separator: "(").first ?? ""
            let name = head.split(separator: " ").last.map(String.init) ?? ""
            found.append((name, signature, String(source[open.lowerBound..<end])))
            search = end
        }
        return found
    }

    /// The ten compile-time switches stay ten, numbered 0 to 9, each once.
    func testTheTenFunctionConstantsStay() throws {
        let source = try shader()
        for index in 0...9 {
            XCTAssertEqual(source.components(separatedBy: "[[function_constant(\(index))]]").count - 1, 1, "function_constant(\(index))")
        }
        XCTAssertEqual(source.components(separatedBy: "[[function_constant(").count - 1, 10, "no eleventh: every one multiplies the pipelines")
    }

    /// Nothing new is discarded pixel by pixel: only the same five fragment
    /// functions (glass, the reveal's dither), each behind its switch — ten
    /// `discard_fragment()` calls (Decision 1678 splits each into early-out
    /// when ink outlines are off and post-shading when `dfdx`/`dfdy` ink
    /// outlines are on) plus three comment mentions (13 total); the opaque
    /// passes and every vertex function have none, so early depth stays.
    func testNoFragmentDiscardIsAdded() throws {
        let source = try shader()
        XCTAssertEqual(source.components(separatedBy: "discard_fragment()").count - 1, 13)
        let discarding = functions("fragment", in: source).filter { $0.body.contains("discard_fragment") }.map(\.name).sorted()
        XCTAssertEqual(discarding, ["map3dAlphaFragment", "map3dFarRevealFragment", "map3dFragment", "map3dRevealFragment",
                                    "map3dTransparentGlassFragment"])
        for vertex in functions("vertex", in: source) {
            XCTAssertFalse(vertex.body.contains("discard_fragment"), vertex.name)
        }
        let alpha = try XCTUnwrap(functions("fragment", in: source).first { $0.name == "map3dAlphaFragment" })
        XCTAssertTrue(alpha.body.contains("kEnableAlphaDiscard"), "behind its switch")
    }

    /// Every pass that draws a place of the scene draws it counted from
    /// the eye: the one helper takes the eye's place off first, and no
    /// vertex function goes to the matrix past it.
    func testEveryWorldPassIsCountedFromTheEye() throws {
        let source = try shader()
        XCTAssertTrue(source.contains("""
        static inline float4 map3dClip(constant Map3DUniforms &uniforms, float3 world) {
            return uniforms.viewProjection * float4(world - uniforms.cameraOrigin.xyz, 1.0);
        }
        """))
        XCTAssertEqual(source.components(separatedBy: "uniforms.viewProjection").count - 1, 1, "only in the helper")
        let world = functions("vertex", in: source).filter { $0.signature.contains("constant Map3DUniforms &uniforms") }
        XCTAssertEqual(world.map(\.name).sorted(), [
            "map3dBoxVertex", "map3dCompactShadowVertex", "map3dCompactVertex", "map3dFireworkVertex", "map3dFlowPostVertex", "map3dGlowVertex", "map3dInstancedVertex",
            "map3dRainVertex", "map3dShadowVertex", "map3dSignGlowVertex", "map3dSignVertex", "map3dSteamPuffVertex", "map3dTrainBoardVertex", "map3dVertex",
            "map3dXRayVertex",
        ])
        for vertex in world where vertex.name != "map3dRainVertex" {
            XCTAssertEqual(vertex.body.components(separatedBy: "out.position = map3dClip(uniforms, ").count - 1, 1, vertex.name)
        }
        // Decision 1285: the rain is a curtain over the screen, not a place
        // of the scene, but each streak's depth is that of a place a few
        // metres from the eye, through the same helper.
        let rain = try XCTUnwrap(world.first { $0.name == "map3dRainVertex" })
        XCTAssertEqual(rain.body.components(separatedBy: "map3dClip(uniforms, ").count - 1, 1)
        XCTAssertTrue(rain.body.contains("float4 clip = map3dClip(uniforms, place);"))
        // The sun's map is drawn and read with the scene's own places, as
        // before, so the two agree: its functions take no eye.
        for name in ["map3dSunDepthVertex", "map3dCompactSunDepthVertex", "map3dSunDepthInstancedVertex", "map3dSunDepthBoxVertex"] {
            let sun = try XCTUnwrap(functions("vertex", in: source).first { $0.name == name }, name)
            XCTAssertFalse(sun.body.contains("cameraOrigin"), name)
            XCTAssertTrue(sun.signature.contains("constant float4x4 &sun"), name)
        }
        XCTAssertTrue(source.contains("world + normal * (uniforms.sunShadow.z * slope)"), "the shadow is looked up where it was")
        XCTAssertTrue(source.contains("    float far = distance(world, uniforms.eye.xyz);"), "the fog from the eye, as it was")
    }

    /// The uniforms end with the three rows the Metal view writes last,
    /// in that order, and the view fills them from the camera.
    func testTheUniformsEndWithTheEyesRows() throws {
        let source = try shader()
        let start = try XCTUnwrap(source.range(of: "struct Map3DUniforms {"))
        let end = try XCTUnwrap(source.range(of: "};", range: start.upperBound..<source.endIndex))
        let fields = source[start.upperBound..<end.lowerBound].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("float4") }
        XCTAssertEqual(Array(fields.suffix(9)), [
            "float4 colourGrade;", "float4 cameraOrigin;", "float4 patternOrigin;",
            "float4 inkOutline;", "float4 inkColour;", "float4 clayOverview;", "float4 trackSpeed;", "float4 streetLamp;", "float4 nearTree;",
        ])
        XCTAssertEqual(fields.first, "float4x4 viewProjection;")
        // 2 matrices, the night windows' 16 rows and 23 rows more (decision
        // 1285 added the surfaces' and the trees' two; decision 1605 added the
        // isometric ink filter's two; decision 1651 added clayOverview; decision 1966 trackSpeed; decision 2326 streetLamp): 192
        // floats.
        let floats = fields.reduce(0) { $0 + ($1.hasPrefix("float4x4") ? 16 : $1.contains("[16]") ? 64 : 4) }
        XCTAssertEqual(floats, 192)
        let view = try metalView()
        XCTAssertTrue(view.contains("var reaching = skylineCamera ?? camera\n"))
        XCTAssertTrue(view.contains("let relative = reaching.relative(depthScale: cabVariant != nil ? Map3DCabViewMode.worldDepthScale : nil)"))
        XCTAssertTrue(view.contains("let uniforms = uniformValues(relative, seconds: start, sun: sunRegion.drawn, skyline: below ? 0 : skylineVisibility)"))
        XCTAssertTrue(view.contains("return relative.viewProjection.columns"))
        XCTAssertTrue(view.contains("""
                    + Map3DNightGlow.grade(for: shown).floats
                    + [relative.origin.x, relative.origin.y, relative.origin.z, edge.reach]
                    + [relative.wrapped.x, relative.wrapped.z, edge.toTarget.x, edge.toTarget.y]
                    + inkUniformValues()
                    + clayUniformValues()
                    + trackUniformValues()
                    + Map3DStreetLight.row(signalClock?.region ?? .taiwan, surface: surfaceWeather.surface.shown, warmGlow: Map3DNightGlow.grade(for: shown).warmGlow)
                    + Map3DCamera.nearTreeRow(height: nil)
        """))
        XCTAssertEqual(Map3DCamera.nearTreeRow(height: nil), [0, 0, 0, 0], "no draw clears trees unless it says so")
    }

    /// The Metal probes under `tools/` fill the uniforms by hand: as long
    /// as the shader's, or it would read the eye's rows past their end.
    func testTheProbesFillTheWholeUniforms() throws {
        let source = try shader()
        let start = try XCTUnwrap(source.range(of: "struct Map3DUniforms {"))
        let end = try XCTUnwrap(source.range(of: "};", range: start.upperBound..<source.endIndex))
        let floats = source[start.upperBound..<end.lowerBound].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("float4") }
            .reduce(0) { $0 + ($1.hasPrefix("float4x4") ? 16 : $1.contains("[16]") ? 64 : 4) }
        let tools = Self.map3DDirectory.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tools")
        for probe in ["native-glass/verify-metal.swift.txt", "wulai-cabin-studies/verify-metal.swift.txt"] {
            let text = try String(contentsOf: tools.appendingPathComponent(probe), encoding: .utf8)
            XCTAssertTrue(text.contains("var u=[Float](repeating:0,count:\(floats));"), "\(probe) fills \(floats) floats")
        }
    }

    /// The ground's patterns are worked out from the wrapped place, which
    /// every vertex function that feeds them sets, and repeat as often as
    /// the camera says.
    func testTheGroundsPatternsUseTheWrappedPlace() throws {
        let source = try shader()
        XCTAssertTrue(source.contains("constant float patternWrap = \(Int(Map3DCamera.patternWrap)).0;"), "the shader's wrap is the camera's")
        XCTAssertTrue(source.contains("    float3 world;\n    float2 surfaceAt;\n"), "the varying is added after these, which other tests pin")
        XCTAssertTrue(source.contains("    float2 wrapped;\n    float layer [[flat]];"))
        XCTAssertEqual(source.components(separatedBy: "out.wrapped = map3dWrapped(uniforms, ").count - 1, 5)
        for vertex in functions("vertex", in: source) where vertex.signature.hasPrefix("Map3DVertexOut ") {
            XCTAssertTrue(vertex.body.contains("out.wrapped = map3dWrapped(uniforms, "), vertex.name)
        }
        XCTAssertFalse(source.contains("in.world.xz"), "no pattern from where a float holds it to 3 cm")
        XCTAssertEqual(source.components(separatedBy: "map3dRoadLight(base, streetLight, in.wrapped, toEye, ").count - 1, 2)
        XCTAssertTrue(source.contains("map3dRipple(in.wrapped, uniforms.mirror.y, length(fwidth(in.wrapped)))"))
        XCTAssertTrue(source.contains("float2 at = abs(facing.y) > 0.7 ? in.wrapped"))
        XCTAssertTrue(source.contains("map3dWrappedCell(c, patternWrap / roadPoolCell)"), "a pool's square keeps its number in every repeat")
        XCTAssertTrue(source.contains("map3dWrappedCell(floor(g), patternWrap / 26.0)"))
        XCTAssertTrue(source.contains("float2 runs = round(w.xy * w.z / rippleStep) * rippleStep;"), "whole waves in a repeat")
    }

    /// The trees right by the eye are drawn in in the vertex stage, before
    /// the corner is placed in the view, only for a draw that says it is
    /// of trees; the view says so for the vegetation models, not from the
    /// cab or a window, and puts the frame's uniforms back after.
    func testNearTreesAreClearedInTheVertexStage() throws {
        let source = try shader()
        let instanced = try XCTUnwrap(functions("vertex", in: source).first { $0.name == "map3dInstancedVertex" })
        let guardAt = try XCTUnwrap(instanced.body.range(of: "if (uniforms.nearTree.y > 0.0) {"))
        let placedAt = try XCTUnwrap(instanced.body.range(of: "out.position = map3dClip(uniforms, world);"))
        XCTAssertLessThan(guardAt.lowerBound, placedAt.lowerBound)
        XCTAssertTrue(instanced.body.contains("float kept = smoothstep(uniforms.nearTree.x, uniforms.nearTree.y, length(toEye));"))
        XCTAssertTrue(instanced.body.contains("world = foot + (world - foot) * kept;"))
        XCTAssertTrue(instanced.body.contains("toEye.y -= clamp(toEye.y, 0.0, tall);"), "from the trunk, foot to top")
        let view = try metalView()
        XCTAssertTrue(view.contains("let clearsTrees = Map3DFollow.clearsNearTrees(from: following?.view)"))
        XCTAssertTrue(view.contains("let tall = clearsTrees ? Map3DTrackClearance.vegetationModelHeights[draw.model] : nil"))
        XCTAssertTrue(view.contains("if treesTall != nil { bindVertexUniforms(uniforms) }"), "the next draws are not trees")
        XCTAssertTrue(view.contains("encoder.setVertexBytes(base, length: bytes.count, index: 1)"))
    }

    /// The Metal view draws the follow camera through the tunnel guard,
    /// turning on from the open camera, and a flight lands on the guarded one.
    func testTheViewFollowsThroughTheTunnelGuard() throws {
        let view = try metalView()
        XCTAssertTrue(view.contains("let wanted = following.guardsTunnels ? Map3DFollow.enclosure(head: pose, openings: openings) : 0"))
        XCTAssertTrue(view.contains("let share = Map3DFollow.enclosure(followEnclosure, toward: wanted, elapsed: elapsed)"))
        // Decision 2583: turned to a landmark looked at after the guard, so
        // the eye stays where it put it.
        XCTAssertTrue(view.contains("let seen = turnedToSight(following.guarded(open, head: pose, enclosure: share), from: following.view)"))
        XCTAssertTrue(view.contains("camera = following.sensed(seen, motion: sense)"))
        XCTAssertTrue(view.contains("let seen = turnedToSight(following.guarded(open, head: pose, enclosure: wanted), from: following.view)"))
        XCTAssertTrue(view.contains("camera = flight.camera(toward: following.sensed(seen, motion: sense), at: now)"))
        XCTAssertTrue(view.contains("from = followOpen"))
    }
}
