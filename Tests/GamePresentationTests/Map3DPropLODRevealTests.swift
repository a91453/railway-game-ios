import XCTest
@testable import GamePresentation

final class Map3DPropLODRevealTests: XCTestCase {
    func testPropLODClassifiesSmallMediumAndTallModels() {
        let pack = Map3DModelPack.standard
        let lod = Map3DPropLOD.Table(pack: pack)

        if let vending = pack.index(of: Map3DProp.vending.modelName) {
            XCTAssertEqual(lod.tier(of: vending), .small)
            XCTAssertTrue(lod.draws(model: vending, chunkDistance: 300))
            XCTAssertFalse(lod.draws(model: vending, chunkDistance: 500))
        }
        if let busStop = pack.index(of: Map3DProp.busStop.modelName) {
            XCTAssertEqual(lod.tier(of: busStop), .small)
            XCTAssertFalse(lod.draws(model: busStop, chunkDistance: 500))
        }
        if let pole = pack.index(of: Map3DProp.pole.modelName) {
            XCTAssertEqual(lod.tier(of: pole), .medium)
            XCTAssertTrue(lod.draws(model: pole, chunkDistance: 800))
            XCTAssertFalse(lod.draws(model: pole, chunkDistance: 1_100))
        }
        if let signal = pack.index(of: Map3DProp.signalGo.modelName) {
            XCTAssertEqual(lod.tier(of: signal), .medium)
            XCTAssertTrue(lod.draws(model: signal, chunkDistance: 900))
            XCTAssertFalse(lod.draws(model: signal, chunkDistance: 1_000))
        }
        if let tree = pack.index(of: Map3DProp.tree.modelName) {
            XCTAssertEqual(lod.tier(of: tree), .tall)
            XCTAssertTrue(lod.draws(model: tree, chunkDistance: 2_500))
        }
        if let lamp = pack.index(of: Map3DProp.lamp.modelName) {
            XCTAssertEqual(lod.tier(of: lamp), .tall)
            XCTAssertTrue(lod.draws(model: lamp, chunkDistance: 2_500))
        }
    }

    func testChunkRevealSmoothstepAndReduceMotion() {
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: -0.1, reduceMotion: false), 0, accuracy: 1e-5)
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: 0, reduceMotion: false), 0, accuracy: 1e-5)
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: Map3DChunkReveal.duration * 0.5, reduceMotion: false), 0.5, accuracy: 1e-5)
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: Map3DChunkReveal.duration, reduceMotion: false), 1.0, accuracy: 1e-5)
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: 2.0, reduceMotion: false), 1.0, accuracy: 1e-5)

        // Smoothstep S-curve: slower than linear near 0, faster near 0.5, slower near 1.
        let quarter = Map3DChunkReveal.factor(elapsed: Map3DChunkReveal.duration * 0.25, reduceMotion: false)
        XCTAssertEqual(quarter, 0.15625, accuracy: 1e-5)

        // Reduce Motion disables fade-in immediately.
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: 0.0, reduceMotion: true), 1.0)
        XCTAssertEqual(Map3DChunkReveal.factor(elapsed: 0.05, reduceMotion: true), 1.0)
    }
}
