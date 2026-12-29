import Foundation
import GameCore
@testable import GamePresentation
import XCTest
#if canImport(Metal)
import Metal
#endif

/// Decision 2326: each region's street lights on its roads by night, dry,
/// wet and under snow (`Map3DStreetLight`), the numbers the shader holds
/// beside them, and, where there is a Metal device (macOS), the shader
/// itself: built from its source, its uniforms' layout read back and a
/// road and a lamp's pool drawn.
final class Map3DStreetLightTests: XCTestCase {
    private typealias Light = Map3DStreetLight
    private typealias Surface = Map3DWeather.Surface
    private static let regions: [Map3DStreetRegion] = [.taiwan, .hongKong, .japan, .finland]
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")
    private static let dry = Surface.dry, wet = Surface(wetness: 1, snowCover: 0), snow = Surface(wetness: 0, snowCover: 1)

    private func shader() throws -> String {
        try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
    }

    private func constant(_ name: String, in source: String) throws -> [Float] {
        let start = try XCTUnwrap(source.range(of: " \(name) = "), name)
        return source[start.upperBound...].prefix { $0 != ";" }.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Float($0) }
    }

    private func assertClose(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ accuracy: Float, _ message: String = "", line: UInt = #line) {
        for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: accuracy, "\(message) channel \(i): \(a) \(b)", line: line) }
    }

    // MARK: The rules

    /// Dry or wet, dusk or midnight, Japan's roads are lit cool, in exactly
    /// its 4500 K lamps' colour; the others warm.
    func testEachRegionsRoadsAreLitInItsLampsColour() {
        for surface in [Self.dry, Self.wet, Surface(wetness: 0.4, snowCover: 0)] {
            for glow: Float in [0, 0.35, 0.7, 1] {
                for region in Self.regions {
                    let light = Light.onRoads(region, surface: surface, warmGlow: glow).light
                    if region == .japan {
                        XCTAssertGreaterThan(light.z, light.x, "cool at \(glow)")
                        assertClose(light / light.z, Light.channels(Map3DPalette.lampCoolWhite), 1e-5, "not turned amber at \(glow)")
                    } else {
                        XCTAssertGreaterThan(light.x, light.z * 1.3, "\(region) warm at \(glow)")
                    }
                }
            }
            // Early in the night, before anything turns amber: the lamps' own.
            let warm = Light.onRoads(.taiwan, surface: surface, warmGlow: 0).light
            assertClose(warm / warm.x, Light.channels(Map3DProp.lampLight), 1e-5)
        }
        XCTAssertEqual(Light.onRoads(.taiwan, surface: Self.wet, warmGlow: 1).light, Light.onRoads(.hongKong, surface: Self.wet, warmGlow: 1).light)
    }

    /// The real midnight's grade, not a made-up one.
    func testJapanStaysCoolAtMidnight() {
        let grade = Map3DNightGlow.grade(for: Map3DLighting(minute: 0))
        XCTAssertEqual(grade.warmGlow, 1, accuracy: 1e-5)
        let row = Light.row(.japan, surface: Self.wet, warmGlow: grade.warmGlow)
        XCTAssertEqual(row.count, 4)
        XCTAssertGreaterThan(row[2], row[0])
        let pool = Light.pool(Map3DLampLight.coolLED.colour, opacity: 0.55, warmGlow: grade.warmGlow, surface: Self.wet, mirror: row[3], cosine: 0.5)
        assertClose(pool.colour, Light.channels(Map3DLampLight.coolLED.colour), 1e-6, "its pools too")
        // An old stretch there is orange all the same, and so are a train's headlights.
        for warm in [Map3DLampLight.sodium.colour, Map3DLampLight.warmLED.colour, Map3DNightGlow.headlightPoolColour] {
            let lit = Light.pool(warm, opacity: 0.55, warmGlow: 1, surface: Self.wet, mirror: row[3], cosine: 0.5).colour
            XCTAssertGreaterThan(lit.x, lit.z * 1.5)
        }
        // Sodium stays more orange than the warm white beside it.
        func blue(_ light: Map3DLampLight) -> Float { Light.pool(light.colour, opacity: 0.5, warmGlow: 1, surface: Self.wet, mirror: 0.5, cosine: 0.5).colour.z }
        XCTAssertLessThan(blue(.sodium), blue(.warmLED) - 0.15)
    }

    /// Wet: the mirror is the reflection's, and grows toward the edge of
    /// sight; dry: none.
    func testAWetRoadMirrorsItsLamps() {
        for region in Self.regions {
            XCTAssertEqual(Light.onRoads(region, surface: Self.dry, warmGlow: 1).mirror, 0)
            XCTAssertEqual(Light.onRoads(region, surface: Self.wet, warmGlow: 1).mirror, Map3DWetSurface.lampReflection(region.mainLampLight, wet: 1).mirror)
            let dry = Light.onRoads(region, surface: Self.dry, warmGlow: 1).light, wet = Light.onRoads(region, surface: Self.wet, warmGlow: 1).light
            XCTAssertLessThan(wet.y, dry.y, "a wet road scatters less")
            XCTAssertGreaterThan(wet.y, dry.y * 0.85)
        }
        var last: Float = 0
        for step in 0...10 {
            let share = Light.glintShare(mirror: 0.55, cosine: 1 - Float(step) / 10)
            XCTAssertGreaterThan(share, last)
            last = share
        }
        XCTAssertEqual(last, 0.55, accuracy: 1e-6)
        let lamp = Map3DLampLight.sodium.colour
        let dry = Light.pool(lamp, opacity: 0.55, warmGlow: 1, surface: Self.dry, mirror: 0, cosine: 0.4)
        let wet = Light.pool(lamp, opacity: 0.55, warmGlow: 1, surface: Self.wet, mirror: 0.55, cosine: 0.4)
        XCTAssertEqual(dry.opacity, 0.55 * (1 + Map3DNightGlow.poolAlphaBoost), accuracy: 1e-6, "a dry pool as it was")
        XCTAssertGreaterThan(wet.opacity, dry.opacity + 0.05)
        XCTAssertLessThanOrEqual(wet.opacity, 0.92)
    }

    /// Finland under snow: no reflection at all, much more scattered, in a
    /// soft cool white.
    func testUnderSnowNothingIsMirroredAndTheLightIsSoft() {
        let reflection = Map3DWetSurface.lampReflection(Map3DStreetRegion.finland.mainLampLight, wet: 0, snow: 1)
        XCTAssertEqual(reflection.mirror, 0)
        XCTAssertEqual(reflection.scatter, 0.80)
        for wetness: Float in [0, 1] {
            XCTAssertEqual(Light.row(.finland, surface: Surface(wetness: wetness, snowCover: 1), warmGlow: 1)[3], 0, "wet \(wetness)")
        }
        let dry = Light.onRoads(.finland, surface: Self.dry, warmGlow: 1).light, snow = Light.onRoads(.finland, surface: Self.snow, warmGlow: 1).light
        XCTAssertGreaterThan(dry.x, dry.z, "3000 K on the bare road")
        XCTAssertGreaterThan(snow.z, snow.x, "the snow's own white")
        XCTAssertLessThan(snow.z - snow.x, snow.z * 0.1, "soft, not blue")
        XCTAssertGreaterThan(snow.y, dry.y * 1.5)
        // Its lamps' pools keep a trace of the lamp, nearly white.
        let pool = Light.pool(Map3DProp.lampLight, opacity: 0.55, warmGlow: 1, surface: Self.snow, mirror: 0, cosine: 0.5).colour
        XCTAssertLessThan(pool.x - pool.z, 0.12)
        // Nothing jumps as the snow settles.
        var last = dry
        for step in 1...50 {
            let now = Light.onRoads(.finland, surface: Surface(wetness: 0, snowCover: Float(step) / 50), warmGlow: 1).light
            for i in 0..<3 { XCTAssertLessThan(abs(now[i] - last[i]), 0.06) }
            last = now
        }
        // As much light in all, spread: the mean is the pools'.
        let pools = Map3DNight.roadPool, cell = Map3DNight.roadPoolCell
        XCTAssertEqual(Light.poolMean, pools.between + pools.middle * .pi * pools.spread / (cell * cell), accuracy: 0.01)
    }

    /// Decision 2419: the light lies on the road as the snow leaves it: a
    /// main road is as bright under snow as before, in the snow's own
    /// colour; and under a bridge, where none lies, nearer a dry one.
    func testUnderSnowTheLightLiesOnTheSnow() {
        func bright(_ colour: SIMD3<Float>) -> Float { 0.2126 * colour.x + 0.7152 * colour.y + 0.0722 * colour.z }
        let bare = Light.channels(Map3DPalette.road(.primary))
        for region in Self.regions {
            for cover: Float in [0, 0.25, 0.5, 1] {
                let surface = Surface(wetness: 0, snowCover: cover)
                let row = Light.row(region, surface: surface, warmGlow: 1), light = SIMD3(row[0], row[1], row[2])
                let whole = Light.onRoads(region, surface: surface, warmGlow: 1).light
                let snowed = bare + (Map3DWetSurface.snowTint - bare) * cover * Map3DWetSurface.snowOnRoad
                XCTAssertEqual(bright(light) * bright(snowed), bright(whole) * bright(bare), accuracy: 0.002, "\(region) \(cover)")
                if cover == 0 { XCTAssertEqual(light, whole) }
            }
            let snow = Light.row(region, surface: Self.snow, warmGlow: 1)[1], before = Light.onRoads(region, surface: Self.snow, warmGlow: 1).light.y
            let dry = Light.row(region, surface: Self.dry, warmGlow: 1)[1]
            XCTAssertLessThan(snow - dry, (before - dry) * 2 / 3, "nearer a dry road where no snow lies")
        }
        XCTAssertEqual(Light.snowBrightens(0), 1)
        XCTAssertGreaterThan(Light.snowBrightens(1), 1)
    }

    // MARK: The shader's text and the view

    func testTheShaderHoldsTheSameNumbers() throws {
        let source = try shader()
        XCTAssertEqual(try constant("glintLamp", in: source), [Light.glintLamp.height, Light.glintLamp.farthest, Light.glintLamp.long])
        XCTAssertEqual(try constant("lampGlint", in: source), [Light.glint.spread, Light.glint.strength, Light.glint.headOn])
        XCTAssertEqual(try constant("poolGlint", in: source), [Light.poolGlint])
        XCTAssertEqual(try constant("snowPool", in: source), [Light.snowSpread, Light.poolMean])
        XCTAssertEqual(try constant("snowLampScatter", in: source), [Map3DWetSurface.snowScatter])
        assertClose(Map3DWetSurface.snowTint, SIMD3(Float(Map3DWetSurface.snowColour >> 16), Float(Map3DWetSurface.snowColour >> 8 & 0xFF),
                                                    Float(Map3DWetSurface.snowColour & 0xFF)) / 255, 1e-6)
        XCTAssertFalse(source.contains("float3(1.0, 0.84, 0.60)"), "no colour of its own left")
        // The wet road's pictures cost no more hashes than a dry one's
        // pools, no texture, and nothing at all on a dry night.
        let start = try XCTUnwrap(source.range(of: "static float2 map3dWetRoadPool("))
        let body = source[start.lowerBound...].components(separatedBy: "\n}\n")[0]
        XCTAssertEqual(body.components(separatedBy: "hash12(").count - 1, 2)
        XCTAssertFalse(body.contains("sample("))
        XCTAssertTrue(source.contains("if (mirrors && uniforms.streetLamp.w > 0.0 && uniforms.shade.y > 0.0) {"))
        XCTAssertEqual(source.components(separatedBy: "glow += map3dRoadLight(").count - 1, 2, "the roads and their paint")
        // The first is before `normal` is declared, and takes the face's own.
        for normal in ["normalize(in.normal)", "normal"] {
            XCTAssertEqual(source.components(separatedBy: "map3dRoadSnow(in.world, \(normal), uniforms, sunShadow, enableSunShadow), uniforms);").count - 1, 1, "on the snow that lies there")
        }
    }

    func testTheViewWritesTheRowInItsPlace() throws {
        let view = try String(contentsOf: Self.map3DDirectory.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("+ Map3DStreetLight.row(signalClock?.region ?? .taiwan, surface: surfaceWeather.surface.shown, warmGlow: Map3DNightGlow.grade(for: shown).warmGlow)"))
        XCTAssertEqual(Light.uniformOffset, Map3DSpeedSense.uniformOffset + 4)
        let camera = Map3DCamera(target: .zero, distance: 60)
        XCTAssertEqual(uniforms(.taiwan, Self.dry, camera: camera).count, 192, "the rows the view writes, in its order")
    }

    /// The frame's uniforms as `Map3DMetalView.uniformValues` writes them,
    /// with no depth map.
    private func uniforms(_ region: Map3DStreetRegion, _ surface: Surface, minute: Double = 0, camera: Map3DCamera) -> [Float] {
        let lighting = Map3DLighting(minute: minute), eye = camera.eye
        let relative = camera.relative(depthScale: nil)
        let grade = Map3DNightGlow.grade(for: lighting)
        func padded(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z, 0] }
        var made = relative.viewProjection.columns
        made += [lighting.sunDirection.x, lighting.sunDirection.y, lighting.sunDirection.z, 0]
        made += padded(lighting.sunLight) + padded(lighting.skyLight) + padded(lighting.groundLight) + padded(lighting.fogColour)
        made += [eye.x, eye.y, eye.z, 1, 5_000, 10_000, 0, 100, 0, lighting.lights, 0, 0]
        made += Map3DLighting.nightWindowRows
        made += Map3DReflection.rows(sky: Map3DSky(lighting), sunLight: lighting.sunLight, quality: .automatic, seconds: 0, reduceMotion: false)
        made += Map3DSunShadow.rows(nil, lighting: lighting)
        made += [surface.wetness, surface.snowCover, 0, 0] + [Float](repeating: 0, count: Map3DFoliage.uniformFloats)
        made += grade.floats
        made += [relative.origin.x, relative.origin.y, relative.origin.z, 0, relative.wrapped.x, relative.wrapped.z, 0, 0]
        made += [Float](repeating: 0, count: 16)
        made += Light.row(region, surface: surface, warmGlow: grade.warmGlow)
        made += Map3DCamera.nearTreeRow(height: nil)
        return made
    }

    // MARK: The shader itself

    #if canImport(Metal)
    /// The shader built from its source, and a square picture of flat
    /// geometry drawn with it.
    private struct Renderer {
        let device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary, surfaces: MTLTexture, noSun: MTLTexture
        let side: Int

        init(source: String, side: Int = 96) throws {
            self.side = side
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
                throw XCTSkip("no Metal device here")
            }
            self.device = device
            self.queue = queue
            library = try device.makeLibrary(source: source, options: nil)
            let layers = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
            layers.textureType = .type2DArray
            layers.arrayLength = 24
            layers.usage = .shaderRead
            surfaces = try XCTUnwrap(device.makeTexture(descriptor: layers))
            let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 1, height: 1, mipmapped: false)
            depth.usage = .shaderRead
            depth.storageMode = .private
            noSun = try XCTUnwrap(device.makeTexture(descriptor: depth))
        }

        func pipeline(_ vertex: String, _ fragment: String) throws -> (state: MTLRenderPipelineState, reflection: MTLRenderPipelineReflection) {
            let layout = MTLVertexDescriptor()
            for (index, format, offset) in [(0, MTLVertexFormat.float3, 0), (1, .float3, 12), (2, .uchar4Normalized, 24), (3, .float3, 28)] {
                layout.attributes[index].format = format
                layout.attributes[index].offset = offset
                layout.attributes[index].bufferIndex = 0
            }
            layout.layouts[0].stride = MemoryLayout<Map3DVertex>.stride
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexDescriptor = layout
            descriptor.vertexFunction = try library.makeFunction(name: vertex, constantValues: MTLFunctionConstantValues())
            descriptor.fragmentFunction = try library.makeFunction(name: fragment, constantValues: MTLFunctionConstantValues())
            descriptor.colorAttachments[0].pixelFormat = .rgba32Float
            var reflection: MTLRenderPipelineReflection?
            let state = try device.makeRenderPipelineState(descriptor: descriptor, options: [.bindingInfo, .bufferTypeInfo], reflection: &reflection)
            return (state, try XCTUnwrap(reflection))
        }

        /// Every pixel's red, green, blue and alpha, row by row from the top.
        func draw(_ vertices: [Map3DVertex], _ uniforms: [Float], vertex: String = "map3dVertex", fragment: String = "map3dOpaqueFragment") throws -> [SIMD4<Float>] {
            let target = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: side, height: side, mipmapped: false)
            target.usage = .renderTarget
            target.storageMode = .shared
            let picture = try XCTUnwrap(device.makeTexture(descriptor: target))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = picture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            let commands = try XCTUnwrap(queue.makeCommandBuffer()), encoder = try XCTUnwrap(commands.makeRenderCommandEncoder(descriptor: pass))
            encoder.setRenderPipelineState(try pipeline(vertex, fragment).state)
            encoder.setCullMode(.none)
            vertices.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
            uniforms.withUnsafeBytes {
                encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
                encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1)
            }
            encoder.setFragmentTexture(surfaces, index: 0)
            encoder.setFragmentTexture(noSun, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            if let error = commands.error { throw error }
            var pixels = [SIMD4<Float>](repeating: .zero, count: side * side)
            pixels.withUnsafeMutableBytes {
                picture.getBytes($0.baseAddress!, bytesPerRow: side * 16, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            return pixels
        }
    }

    /// Flat ground 160 m across, all `layer` and `colour`.
    private func ground(_ colour: UInt32, layer: Float) -> [Map3DVertex] {
        [(-80, -80), (80, -80), (80, 80), (-80, -80), (80, 80), (-80, 80)].map { (x: Float, z: Float) in
            var vertex = Map3DVertex(Map3DPoint(x, 0, z), normal: .up, color: colour)
            vertex.layer = layer
            return vertex
        }
    }

    private let camera: Map3DCamera = {
        var camera = Map3DCamera(target: .zero, distance: 60, viewport: (96, 96))
        camera.pitch = 50 * .pi / 180
        return camera
    }()

    private func mean(_ pixels: [SIMD4<Float>]) -> SIMD3<Float> {
        let sum = pixels.reduce(SIMD4<Float>.zero, +) / Float(pixels.count)
        return SIMD3(sum.x, sum.y, sum.z)
    }

    /// The uniforms' layout as the Metal compiler has it: each row where
    /// the view writes it, and the whole as long as what it writes.
    func testTheCompiledShaderReadsTheRowsWhereTheyAreWritten() throws {
        let renderer = try Renderer(source: try shader())
        XCTAssertEqual(MemoryLayout<Map3DVertex>.stride, 40)
        for (vertex, fragment) in [("map3dVertex", "map3dOpaqueFragment"), ("map3dShadowVertex", "map3dShadowFragment")] {
            let bindings = try renderer.pipeline(vertex, fragment).reflection.fragmentBindings
            let buffer = try XCTUnwrap(bindings.first { $0.name == "uniforms" } as? MTLBufferBinding, fragment)
            XCTAssertEqual(buffer.index, 1)
            XCTAssertEqual(buffer.bufferDataSize, uniforms(.japan, Self.wet, camera: camera).count * 4)
            let fields = try XCTUnwrap(buffer.bufferStructType)
            for (name, offset) in [("surface", Map3DSurfaceWeather.uniformOffset), ("colourGrade", 156), ("clayOverview", Map3DClayOverviewConfig.uniformOffset),
                                   ("trackSpeed", Map3DSpeedSense.uniformOffset), ("streetLamp", Light.uniformOffset), ("nearTree", 188)] {
                XCTAssertEqual(fields.memberByName(name)?.offset, offset * 4, "\(fragment) \(name)")
            }
        }
    }

    /// What the street lights add to a road at midnight, drawn: the
    /// picture less the same one with the lamps out.
    private func lamplight(_ renderer: Renderer, _ region: Map3DStreetRegion, _ surface: Surface) throws -> [SIMD3<Float>] {
        let road = ground(Map3DPalette.road(.primary), layer: Map3DVertex.road)
        var row = uniforms(region, surface, camera: camera)
        let lit = try renderer.draw(road, row)
        row.replaceSubrange(Light.uniformOffset..<Light.uniformOffset + 4, with: [0, 0, 0, 0])
        let out = try renderer.draw(road, row)
        return zip(lit, out).map { SIMD3($0.x - $1.x, $0.y - $1.y, $0.z - $1.z) }
    }

    func testTheDrawnRoadsAtMidnight() throws {
        let renderer = try Renderer(source: try shader())
        func average(_ light: [SIMD3<Float>]) -> SIMD3<Float> { light.reduce(.zero, +) / Float(light.count) }
        func spread(_ light: [SIMD3<Float>]) -> Float { light.map(\.y).max()! / max(average(light).y, 1e-4) }
        var dry: [String: SIMD3<Float>] = [:]
        for region in Self.regions {
            for surface in [Self.dry, Self.wet] {
                let light = average(try lamplight(renderer, region, surface)), name = "\(region) wet \(surface.wetness)"
                XCTAssertGreaterThan(light.y, 0.02, name)
                if region == .japan { XCTAssertGreaterThan(light.z, light.x, name) } else { XCTAssertGreaterThan(light.x, light.z * 1.3, name) }
                if surface == Self.dry { dry["\(region)"] = light }
            }
        }
        XCTAssertEqual(dry["taiwan"], dry["hongKong"])
        // Wet, the lamps' pictures: the brightest of the road brighter than dry.
        let dryRoad = try lamplight(renderer, .japan, Self.dry), wetRoad = try lamplight(renderer, .japan, Self.wet)
        XCTAssertGreaterThan(zip(wetRoad, dryRoad).map { $0.y - $1.y }.max()!, 0.08, "a lamp's picture where the dry road had none")
        // Snow: cool white, and much more even.
        let bare = try lamplight(renderer, .finland, Self.dry), snowed = try lamplight(renderer, .finland, Self.snow)
        XCTAssertGreaterThan(average(snowed).z, average(snowed).x)
        XCTAssertGreaterThan(average(snowed).y, average(bare).y * 1.3, "it scatters more")
        XCTAssertLessThan(spread(snowed), spread(bare) * 0.65, "and softly")
    }

    /// A lamp's pool, drawn, is what the rules say.
    func testTheDrawnPoolsAreTheRules() throws {
        let renderer = try Renderer(source: try shader())
        let eye = camera.eye, cosine = eye.y / eye.length
        for lamp in Map3DLampLight.allCases {
            for (region, surface) in [(Map3DStreetRegion.taiwan, Self.dry), (.japan, Self.wet), (.finland, Self.snow)] {
                let opacity: Float = 140.0 / 255
                let pool = ground((lamp.colour & 0x00FF_FFFF) | 140 << 24, layer: Map3DVertex.plain)
                let pixels = try renderer.draw(pool, uniforms(region, surface, camera: camera), vertex: "map3dShadowVertex", fragment: "map3dShadowFragment")
                let middle = pixels[renderer.side / 2 * renderer.side + renderer.side / 2]
                let mirror = Light.onRoads(region, surface: surface, warmGlow: 1).mirror
                let expected = Light.pool(lamp.colour, opacity: opacity, warmGlow: 1, surface: surface, mirror: mirror, cosine: cosine)
                assertClose(SIMD3(middle.x, middle.y, middle.z), expected.colour, 0.004, "\(lamp) \(region)")
                XCTAssertEqual(middle.w, expected.opacity, accuracy: 0.006, "\(lamp) \(region)")
            }
        }
    }
    #endif
}
