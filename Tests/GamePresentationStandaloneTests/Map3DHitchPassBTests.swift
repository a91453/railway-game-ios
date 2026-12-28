import Foundation
import XCTest
@testable import GamePresentation

/// Decision 2364: the landmarks batched across chunks, the uniforms' one
/// array, and the road's pools looked for in four squares and not nine.
final class Map3DHitchPassBTests: XCTestCase {
    typealias Entry = Map3DLandmarkBatch.Entry

    // MARK: The landmarks

    /// Three chunks of a bridge: two near, one afar, the prototypes in each.
    func testOneDrawAMeshAcrossChunks() {
        let plan = Map3DLandmarkBatch([
            Entry(source: 0, prototype: 0, near: true, first: 0, count: 3), Entry(source: 0, prototype: 2, near: true, first: 3, count: 1),
            Entry(source: 1, prototype: 0, near: true, first: 0, count: 2),
            Entry(source: 2, prototype: 0, near: false, first: 0, count: 4),
        ])
        XCTAssertEqual(plan.draws, [
            .init(prototype: 0, near: true, seen: false, first: 0, count: 5),
            .init(prototype: 2, near: true, seen: false, first: 5, count: 1),
            .init(prototype: 0, near: false, seen: false, first: 6, count: 4),
        ])
        XCTAssertEqual(plan.batch.pieces.map(\.source), [0, 1, 0, 2])
        XCTAssertTrue(plan.revealing.isEmpty)
        XCTAssertTrue(Map3DLandmarkBatch([]).draws.isEmpty)
    }

    /// Every instance is drawn once, with the mesh and the look its own chunk
    /// asks for, as a draw a chunk gave it; the solid ones come first.
    func testEveryLandmarkIsDrawnOnceAsItsChunkIs() {
        struct Drawn: Hashable { let source, instance, prototype: Int; let near, seen: Bool; let reveal: Float }
        for (seesThrough, reveals) in [(true, true), (true, false), (false, true), (false, false)] {
            var entries: [Entry] = [], expected: [Drawn] = []
            for source in 0..<24 {
                let near = source % 3 != 0, seen = source % 5 == 0, reveal: Float = source % 4 == 0 ? 0.4 : 1
                var first = 0
                for prototype in 0..<6 {
                    let count = (source * 7 + prototype * 5) % 4
                    entries.append(Entry(source: source, prototype: prototype, near: near, first: first, count: count, seen: seen, reveal: reveal))
                    // What the draw a chunk chose: seen through before revealed.
                    let through = seen && seesThrough, revealed = !seen && reveal < 0.999 && reveals
                    expected += (first..<first + count).map {
                        Drawn(source: source, instance: $0, prototype: prototype, near: near, seen: through, reveal: revealed ? reveal : 1)
                    }
                    first += count
                }
            }
            let plan = Map3DLandmarkBatch(entries, seesThrough: seesThrough, reveals: reveals)
            let merged = plan.batch.pieces.flatMap { piece in (piece.first..<piece.first + piece.count).map { (piece.source, $0) } }
            XCTAssertEqual(merged.count, plan.batch.instanceCount)
            var drawn = plan.draws.flatMap { draw in
                merged[draw.first..<draw.first + draw.count].map {
                    Drawn(source: $0.0, instance: $0.1, prototype: draw.prototype, near: draw.near, seen: draw.seen, reveal: 1)
                }
            }
            drawn += plan.revealing.flatMap { entry in
                (entry.first..<entry.first + entry.count).map {
                    Drawn(source: entry.source, instance: $0, prototype: entry.prototype, near: entry.near, seen: false, reveal: entry.reveal)
                }
            }
            XCTAssertEqual(drawn.count, expected.count)
            XCTAssertEqual(Set(drawn), Set(expected))
            XCTAssertEqual(plan.draws.map(\.seen), plan.draws.map(\.seen).sorted { !$0 && $1 }, "one change of pipeline")
            XCTAssertLessThanOrEqual(plan.draws.count, 6 * 2 * 2)
        }
    }

    // MARK: The uniforms

    /// The rows in order, to the bit, in the array the last frame filled.
    func testTheUniformsAreTheRowsInOneArray() {
        let rows: [[Float]] = [[1, -0.0, .infinity], [], [4], (0..<176).map { Float($0) * 0.37 }, [9, 8, 7, 6]]
        var store: [Float] = []
        var place: UnsafeRawPointer?
        for frame in 0..<4 {
            let made = rows[0].asUniforms(reusing: &store) + rows[1] + rows[2] + rows[3] + rows[4]
            XCTAssertTrue(store.isEmpty)
            store = made.floats
            XCTAssertEqual(store.map(\.bitPattern), (rows[0] + rows[1] + rows[2] + rows[3] + rows[4]).map(\.bitPattern))
            _ = frame
        }
        // Uniquely held again, it is filled where it lies.
        place = store.withUnsafeBytes { $0.baseAddress }
        store = (rows[0].asUniforms(reusing: &store) + rows[3]).floats
        XCTAssertEqual(store.withUnsafeBytes { $0.baseAddress }, place)
    }

    // MARK: The road's pools

    /// The shader's `hash12`.
    private func hash12(_ x: Float, _ y: Float) -> Float {
        func fract(_ v: Float) -> Float { v - v.rounded(.down) }
        var a = fract(x * 0.1031), b = fract(y * 0.1031), c = fract(x * 0.1031)
        let d = a * (b + 33.33) + b * (c + 33.33) + c * (a + 33.33)
        a += d; b += d; c += d
        return fract((a + b) * c)
    }

    /// The squared metres from (x, z) to the nearest lamp of the squares
    /// `cells` counts from the first.
    private func nearest(_ x: Float, _ z: Float, from shift: Float, _ cells: ClosedRange<Int>) -> Float {
        let cell = Map3DNight.roadPoolCell, gx = x / cell, gz = z / cell
        let cx = (gx - shift).rounded(.down), cz = (gz - shift).rounded(.down)
        var least = Float.infinity
        for i in cells {
            for j in cells {
                let column = cx + Float(i), row = cz + Float(j)
                let dx = gx - column - hash12(column + 3.1, row + 3.1), dz = gz - row - hash12(column + 7.7, row + 7.7)
                least = min(least, dx * dx + dz * dz)
            }
        }
        return least * cell * cell
    }

    private func light(_ squared: Float, cut: Float = Map3DNight.roadPoolCut) -> Float {
        Map3DNight.roadPool.between + Map3DNight.roadPool.middle * max(exp(-squared / Map3DNight.roadPool.spread) - cut, 0)
    }

    /// Four squares give the light nine do, everywhere, and that is what the
    /// road had before less a hundredth of the light at most.
    func testFourSquaresGiveTheLightOfNine() {
        var missed = 0, apart: Float = 0, most: Float = 0
        for i in 0..<180 {
            for j in 0..<180 {
                let x = Float(i) * 2.731 + 11.3, z = Float(j) * 2.683 + 407.9
                let four = nearest(x, z, from: 0.5, 0...1), nine = nearest(x, z, from: 0, -1...1)
                if four != nine { missed += 1 }
                apart = max(apart, abs(light(four) - light(nine)))
                most = max(most, abs(light(four) - light(nine, cut: 0)))
            }
        }
        XCTAssertLessThan(apart, 1e-6)
        XCTAssertGreaterThan(missed, 0, "a nearer lamp is passed over, only where its pool has ended")
        XCTAssertLessThan(most, 0.01)
        XCTAssertGreaterThanOrEqual(Map3DNight.roadPoolCut, exp(-144 / Map3DNight.roadPool.spread), "ended half a square off")
    }

    // MARK: The renderer

    func testTheRendererHoldsThem() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let metal = try String(contentsOf: views.appendingPathComponent("Map3DShaders.metal"), encoding: .utf8)
        XCTAssertTrue(metal.contains("constant float roadPoolCut = \(Map3DNight.roadPoolCut);"))
        XCTAssertEqual(metal.components(separatedBy: "/ roadPool.z) - roadPoolCut, 0.0)").count - 1, 2, "a dry road and a wet one")
        let pool = try XCTUnwrap(metal.range(of: "float map3dRoadPool(float2 at) {"))
        let body = metal[pool.upperBound...].components(separatedBy: "\n}\n")[0]
        XCTAssertTrue(body.contains("cell = floor(g - 0.5);"))
        XCTAssertTrue(body.contains("for (int i = 0; i <= 1; i++) {") && body.contains("for (int j = 0; j <= 1; j++) {"))

        let view = try String(contentsOf: views.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        func function(_ head: String) throws -> Substring {
            let start = try XCTUnwrap(view.range(of: head), head).upperBound
            return view[start..<(try XCTUnwrap(view.range(of: "\n    }\n", range: start..<view.endIndex)).lowerBound)]
        }
        // No frame copies a chunk: its lists hold places and plain numbers.
        let draw = try function("override func draw(_ rect: CGRect) {"), sun = try function("private func drawSunMap(")
        for body in [draw, sun, try function("private func skylineDrawn(")] {
            for copy in ["[Chunk]", "in chunks {", "append(chunks[at])", "append(chunks[index])", "= chunks[at]\n", "= chunks[index]\n", "chunks.filter"] {
                XCTAssertFalse(body.contains(copy), copy)
            }
        }
        XCTAssertTrue(draw.contains("defer { scratch.letGo() }"))
        // Every list kept is emptied, or it would hold buffers between frames.
        let lists = try function("private struct FrameScratch {")
        let names = lists.components(separatedBy: "\n        var ").dropFirst().map { $0.prefix { $0.isLetter || $0.isNumber } }
        XCTAssertGreaterThan(names.count, 25)
        for name in names {
            XCTAssertTrue(lists.contains("\n            \(name).removeAll(keepingCapacity: true)\n") || lists.contains("\n            \(name).letGo()\n"), String(name))
        }
        let short = try function("private func relieveMemory() {")
        for line in ["cityKitPrototypes = [:]", "landmarkPrototypes = [:]", "waveB1VehiclePrototypes = [:]", "cabDrawing?.release(keeping: ", "scratch = FrameScratch()"] {
            XCTAssertTrue(short.contains(line), line)
        }
    }
}
