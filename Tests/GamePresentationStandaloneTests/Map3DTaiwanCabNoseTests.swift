import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2352: a Taiwan Railway train is drawn as its models alone. The
/// lit blue or red strip decision 436 hung in front of the cab is gone.
final class Map3DTaiwanCabNoseTests: XCTestCase {
    /// The colours the strips had: the local trains' and the Tze-Chiang's.
    private static let stripColours: Set<UInt32> = [Map3DColor.rgb(0x2E6FB0), Map3DColor.rgb(0xC0392B)]

    func testNothingIsDrawnInFrontOfATaiwanCab() throws {
        var world = try makeWorld(width: 128_000, height: 65_536, balance: 1_000_000_000)
        // Bought in this order their numbers draw the local trains as the
        // EMU900, the EMU800 and, fourth, the EMU500
        // (``Map3DTrainSets/localTrain(number:)``); TAROKO is the TEMU1000
        // and PUYUMA the TEMU2000.
        let types: [TrainType] = [.emu800, .emu800, .emu3000, .emu800, .taroko, .puyuma]
        for (row, type) in types.enumerated() {
            let y = Int64(8_192 + row * 8_192)
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 118_784, y: y))
            let edge = try world.buildTrackEdge(from: from, to: to)
            let train = try world.purchaseTrain(named: "Train \(row)", as: type).id
            try world.setTrainCars(train, to: type == .emu3000 ? 12 : 8)
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 64_000))
        }
        let pack = Map3DModelPack.standard
        let scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let plain = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        XCTAssertEqual(plain.heads.count, types.count)
        var seen: Set<String> = []
        for head in plain.heads {
            // Close enough for the near models, where the strips were drawn.
            let eye = head.point + Map3DPoint(0, 30, 0)
            var frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye)
            seen.formUnion(frame.instances.map { pack.models[$0.model].name })
            XCTAssertTrue(frame.boxes.isEmpty, "by day a train is its models alone")
            Map3DTrainLights.add(to: &frame, pack: pack, lights: 1)
            XCTAssertFalse(frame.boxes.isEmpty, "at night its lamps are lit")
            XCTAssertFalse(frame.boxes.vertices.contains { Self.stripColours.contains($0.color) }, "and nothing in the strips' colours")
        }
        for set in ["emu900", "emu800", "emu500", "emu3000", "taroko", "puyuma"] {
            XCTAssertTrue(seen.contains("set-\(set)-head"), "\(set)'s cab close up")
            XCTAssertTrue(seen.contains("set-\(set)-tail"), "\(set)'s other cab close up")
        }
    }

    /// The strips were added by the app, after the frame the test above
    /// reads, so the app's own step is read as text.
    func testTheAppsTrainFeedHangsNoSign() throws {
        let feed = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DTrainFeed.swift")
        let source = try String(contentsOf: feed, encoding: .utf8)
        XCTAssertTrue(source.contains("Map3DTrains.frame("), "the feed still makes the trains' frame here")
        XCTAssertFalse(source.lowercased().contains("headsign"))
    }
}
