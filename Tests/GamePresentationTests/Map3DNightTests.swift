import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 721: after dark the city is dim and what is lit shows: the
/// windows, the street lights' pools, and the player's track and trains.
final class Map3DNightTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The numbers written after `name` in `text`, up to the next `;`.
    private func numbers(after name: String, in text: String) -> [Float] {
        guard let start = text.range(of: name) else { return [] }
        let rest = text[start.upperBound...].prefix { $0 != ";" }
        return rest.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Float(String($0)) }
    }

    /// The shader and the preview page work with ``Map3DNight``'s numbers.
    func testTheShaderAndThePreviewHoldTheSameNumbers() throws {
        let metal = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal"), encoding: .utf8)
        let page = try String(contentsOf: Self.root.appendingPathComponent("tools/map3d-preview/index.html"), encoding: .utf8)
        let pool = Map3DNight.roadPool
        let held: [(String, String, [Float])] = [
            ("constant float nightDim =", "const float NIGHT_DIM =", [Map3DNight.dim]),
            ("constant float nightDimSnow =", "const float NIGHT_DIM_SNOW =", [Map3DNight.snowDim]),
            ("constant float trackLit =", "const float TRACK_LIT =", [Map3DNight.trackLit]),
            ("constant float stockLit =", "const float STOCK_LIT =", [Map3DNight.stockLit]),
            ("constant float3 roadPool =", "const vec3 ROAD_POOL = vec", [pool.between, pool.middle, pool.spread]),
            ("constant float roadPoolCell =", "const float ROAD_POOL_CELL =", [Map3DNight.roadPoolCell]),
            ("constant float2 nightWindowsMore =", "const vec2 NIGHT_WINDOWS_MORE = vec", [Map3DNight.windowsShare, Map3DNight.windowsLight]),
            ("constant float nightBays =", "const float NIGHT_BAYS =", [Map3DNight.bays]),
            ("constant float2 nightFall =", "const vec2 NIGHT_FALL = vec", [Map3DNight.fall.from, Map3DNight.fall.to]),
        ]
        for (inMetal, inPage, values) in held {
            XCTAssertEqual(numbers(after: inMetal, in: metal), values, "Map3DShaders.metal: \(inMetal)")
            XCTAssertEqual(numbers(after: inPage, in: page).suffix(values.count), values[...], "index.html: \(inPage)")
        }
        // The track bed is told by its ballast's layer.
        XCTAssertEqual(Map3DNight.trackSurface.rawValue, 2)
        XCTAssertTrue(metal.contains("if (packed == 2u) { kept = 1.0;"))
        XCTAssertTrue(page.contains("if (packed == 2) { kept = 1.0;"))
    }

    /// Lit as the shader lights them at full night (a colour times the
    /// night's light, dimmed; or kept, plus its own colour's share), the
    /// ballast is lighter than the ground and a white train lighter than
    /// the ballast, whatever the night's light between a twentieth and
    /// three tenths of the day's.
    func testTheTrackAndItsTrainsAreLighterThanTheGroundAfterDark() {
        func value(_ colour: UInt32) -> Float { Float((colour & 0xFF) + ((colour >> 8) & 0xFF) + ((colour >> 16) & 0xFF)) / 765 }
        for light in stride(from: Float(0.05), through: 0.3, by: 0.05) {
            let ground = max(value(Map3DPalette.ground), value(Map3DPalette.paved), value(Map3DPalette.yard)) * Map3DNight.dim * light
            let track = value(Map3DPalette.ballast) * (light + Map3DNight.trackLit)
            let train = value(Map3DColor.rgb(0xF2F2F2)) * (light + Map3DNight.stockLit)
            XCTAssertGreaterThan(track, ground * 1.8, "the night's light \(light)")
            XCTAssertGreaterThan(train, track * 1.5, "the night's light \(light)")
        }
    }

    /// Decision 2419: on Rovaniemi's map the snow is lighter by night than
    /// bare ground is anywhere, brightened no farther than the track still
    /// stands off it as it does elsewhere, and only what faces the sky.
    func testSnowIsLighterThanBareGroundAndTheTrackLighterStill() throws {
        func value(_ colour: UInt32) -> Float { Float((colour & 0xFF) + ((colour >> 8) & 0xFF) + ((colour >> 16) & 0xFF)) / 765 }
        XCTAssertTrue((0.50...0.55).contains(Map3DNight.snowDim))
        for light in stride(from: Float(0.05), through: 0.3, by: 0.05) {
            let snow = value(Map3DSnowGround.field) * Map3DNight.dim(up: 1, onSnow: true) * light
            let bare = value(Map3DPalette.ground) * Map3DNight.dim(up: 1, onSnow: false) * light
            XCTAssertGreaterThan(snow, bare * 1.2, "the night's light \(light)")
            XCTAssertGreaterThan(value(Map3DPalette.ballast) * (light + Map3DNight.trackLit), snow * 1.8, "the night's light \(light)")
        }
        for up: Float in [-1, 0, 0.35] { XCTAssertEqual(Map3DNight.dim(up: up, onSnow: true), Map3DNight.dim, "a wall as everywhere") }
        XCTAssertEqual(Map3DNight.dim(up: 0.9, onSnow: true), Map3DNight.snowDim)
        // The shader's sum, and the row that turns it on, on Finland's map alone.
        let views = Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D")
        let metal = try String(contentsOf: views.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        let view = try String(contentsOf: views.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(metal.contains("mix(nightDim, nightDimSnow, uniforms.surface.w * smoothstep(0.35, 0.8, normal.y))"))
        XCTAssertTrue(view.contains("surfaceWeather.liesUnderSnow = signalClock.map { Map3DSnowGround.hasSnow(region: $0.region, gameSecond: $0.second) } ?? false"))
        var weather = Map3DSurfaceWeather()
        XCTAssertEqual(weather.rows(mapDrawn: true)[3], 0)
        weather.liesUnderSnow = true
        XCTAssertEqual(weather.rows(mapDrawn: true)[3], 1)
    }

    /// Night falls on the map within ten minutes of dusk, and has fallen
    /// before the lights are fully on.
    func testNightFallsFast() {
        func fall(_ minute: Double) -> Float {
            let lights = Map3DLighting(minute: minute).lights
            let t = min(max((lights - Map3DNight.fall.from) / (Map3DNight.fall.to - Map3DNight.fall.from), 0), 1)
            return t * t * (3 - 2 * t)
        }
        let minutes = stride(from: 17.0 * 60, through: 19 * 60, by: 1).filter { fall($0) > 0.02 && fall($0) < 0.98 }
        XCTAssertFalse(minutes.isEmpty)
        XCTAssertLessThanOrEqual(minutes.count, 10)
        XCTAssertEqual(fall(14 * 60), 0)
        XCTAssertEqual(fall(21 * 60), 1)
    }

    /// Only a train's cars are marked: the shader reads the mark as the
    /// instance's last float less 1.
    func testOnlyATrainIsMarkedLit() throws {
        let pack = Map3DModelPack.standard
        let model = try XCTUnwrap(pack.modelIndex(forType: "", carIndex: 0, count: 3))
        let car = Map3DTrains.instance(of: pack.models[model], index: model, from: Map3DPoint(0, 0, 0), to: Map3DPoint(20, 0, 0), stripe: Map3DColor.rgb(0x2F6DB5))
        XCTAssertEqual(car.lit, 1)
        XCTAssertEqual(car.floats.count, 20)
        XCTAssertEqual(car.floats[19], 2)
        let other = Map3DInstance(model: 0, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (0, 0, 0))
        XCTAssertEqual(other.floats[19], 1)
    }

    /// A station on the ground: its platform's edge line is lit after dark
    /// (``Map3DVertex/nightLit``) and its lamps' light lies on it.
    func testAPlatformIsLitAfterDark() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let scene = Map3DScene(world: try newGameLine(through: [towns[0], towns[1]]))
        let lit = scene.chunks.flatMap { $0.mesh.vertices }.filter { $0.layer == Map3DVertex.nightLit }
        XCTAssertTrue(lit.contains { $0.color == Map3DPalette.platformEdge }, "no platform edge lit")
        // Its lamps carry their strength in the alpha of the light under them.
        let strength = UInt32((Map3DNight.platformPool.strength * 255).rounded())
        let lamps = scene.chunks.flatMap { $0.shadows.vertices }.filter { $0.color == (Map3DProp.lampLight & 0x00FF_FFFF) | strength << 24 }
        XCTAssertGreaterThanOrEqual(lamps.count, 2, "no lamps' light on the platforms")
        // The shader tells the layer.
        let metal = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal"), encoding: .utf8)
        XCTAssertEqual(Map3DVertex.nightLit, -20)
        XCTAssertTrue(metal.contains("if (in.layer < -19.5 && in.layer > -20.5) { kept = 1.0;"))
    }

    /// Decision 2419: a viaduct's platforms are lit on their own tops, 10 m
    /// over the street, from edge to edge and no wider; none of it lies on
    /// the ground under them.
    func testAViaductsPlatformLightLiesOnThePlatform() throws {
        let u = WorldCoordinate.unitsPerMetre, side = GroundBlock.side
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        try world.setGround([XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let station = try world.buildStation(named: "高架", at: PlanPoint(x: 500 * u, y: 512 * u)).id
        for y in [Int64(510), 514] {
            let nodes = try [Int64(150), 850].map { try world.buildTrackNode(at: WorldCoordinate(x: $0 * u, y: y * u, z: 30 * u)) }
            try world.addTrackPlatform(station, on: try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .elevated), from: 270 * u, to: 430 * u)
        }
        let scene = Map3DScene(world: world)
        let edges = scene.chunks.flatMap { $0.mesh.vertices }.filter { $0.layer == Map3DVertex.nightLit }.filter { $0.color == Map3DPalette.platformEdge }
        let top = try XCTUnwrap(edges.map(\.y).max())
        XCTAssertGreaterThan(top, 30)
        // The platform's lights, and not the station's one wide pool on the ground (decision 721).
        let shadows = scene.chunks.flatMap { $0.shadows.vertices }, lamp = Map3DProp.lampLight & 0x00FF_FFFF
        let light = shadows.filter { $0.y > 25 }.filter { $0.color & 0x00FF_FFFF == lamp }
        XCTAssertGreaterThan(light.count, 20)
        let level: Float = top + Map3DScene.Builder.platformLightLift - 0.01
        for vertex in light { XCTAssertEqual(vertex.y, level, accuracy: 0.02) }
        let strongest = UInt32((Map3DNight.platformPool.strength * 255).rounded())
        XCTAssertEqual(light.map { $0.color >> 24 }.max(), strongest)
        // Under a lamp's light on the ground it was 16 m to each side.
        let low = shadows.filter { $0.y < 25 }.filter { $0.color == lamp | strongest << 24 }
        XCTAssertTrue(low.isEmpty, "\(low.count) lamps still light the street")
    }

    /// The band itself: from the platform's one end to its other, as wide
    /// as its slab at every row, bright under each lamp, dimmer between.
    func testThePlatformsLightIsAsWideAsItsSlab() throws {
        let line = (0...8).map { Map3DPoint(Float($0) * 20, 30, 0) }
        let shifts = line.indices.map { Float($0) * 0.1 + 3 }, halves = line.indices.map { $0 < 4 ? Float(1.6) : 1.2 }
        let rows = Map3DScene.Builder.platformLightRows(line, shifts: shifts, halves: halves, lift: 1.13)
        XCTAssertEqual(rows.first?.left.x, 0)
        XCTAssertEqual(rows.last?.left.x ?? 0, 160, accuracy: 0.01)
        for row in rows {
            XCTAssertEqual(row.left.y, 31.13, accuracy: 0.001)
            XCTAssertEqual(row.right.y, 31.13, accuracy: 0.001)
            let width = (row.right - row.left).length
            XCTAssertTrue((2.39...3.21).contains(width), "\(width)")
        }
        let pool = Map3DNight.platformPool, lamps = rows.filter { $0.strength == pool.strength }
        XCTAssertEqual(lamps.count, Int((160 / pool.every).rounded()))
        XCTAssertTrue(rows.allSatisfy { $0.strength > 0 && $0.strength <= pool.strength })
        XCTAssertTrue(zip(rows, rows.dropFirst()).allSatisfy { $0.left.x < $1.left.x })
        // Nothing to light: no line, or one of no length.
        XCTAssertTrue(Map3DScene.Builder.platformLightRows([line[0]], shifts: [3], halves: [1], lift: 1).isEmpty)
        XCTAssertTrue(Map3DScene.Builder.platformLightRows([line[0], line[0]], shifts: [3, 3], halves: [1, 1], lift: 1).isEmpty)
    }

    /// Decision 2419: a chunk a cone crosses draws its shopfronts seen
    /// through with its buildings, under the one change of pipeline; any
    /// other draws them solid; the overhead line's detail stays solid.
    func testShopfrontsAreSeenThroughWithTheirBuildings() throws {
        let view = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertEqual(view.components(separatedBy: "drawFacade(chunk)").count - 1, 2)
        XCTAssertTrue(view.contains("if !seen { drawFacade(chunk) }"))
        let start = try XCTUnwrap(view.range(of: "encoder.setRenderPipelineState(seeThroughPipeline)"))
        let pass = view[start.upperBound...].components(separatedBy: "encoder.setRenderPipelineState(activeChunkPipeline)")[0]
        XCTAssertTrue(pass.contains("drawFacade(chunk)"))
        XCTAssertFalse(pass.contains(".close"))
    }

    /// A road between two pools keeps a little light and a pool's middle
    /// has the most, as the shader's `map3dRoadPool` gives them.
    func testARoadIsLitInPools() {
        let pool = Map3DNight.roadPool
        XCTAssertLessThan(pool.between, 0.2)
        XCTAssertGreaterThan(pool.between + pool.middle, 1)
        // Six metres from a pool's middle about a quarter of its light is left.
        XCTAssertEqual(exp(-36 / pool.spread), 0.276, accuracy: 0.01)
    }

    /// Map3D phone performance, step 5: the shader takes the nearest of
    /// the nine pools' squared distances and one exp, which is the
    /// brightest of the nine exps it took before.
    func testTheRoadPoolTakesOneExp() throws {
        let spread = Map3DNight.roadPool.spread
        for seed in 0..<200 {
            let squares = (0..<9).map { Float(($0 * 37 + seed * 11) % 97) * 3.1 }
            let nine = squares.map { exp(-$0 / spread) }.max() ?? 0
            XCTAssertEqual(exp(-(squares.min() ?? 0) / spread), nine, accuracy: 1e-7)
        }
        let metal = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DShaders.metal"), encoding: .utf8)
        let body = try XCTUnwrap(metal.range(of: "float map3dRoadPool(float2 at) {").map { String(metal[$0.upperBound...].components(separatedBy: "\n}\n")[0]) })
        XCTAssertEqual(body.components(separatedBy: "exp(").count - 1, 1)
    }
}
