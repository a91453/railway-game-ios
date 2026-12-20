import Foundation
import XCTest

/// Decision 1690: the app's side of the 4–6 GB memory budget, read from
/// its source, which only Xcode builds: the memory limit read anew each
/// time, every streaming pressure read with it, the frame's depth kept in
/// tile memory only, and the grids mapped rather than read.
final class FrameTimeMemoryLimitSourceTests: XCTestCase {
    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheMemoryLimitIsNotReadOnceAndKept() throws {
        let recorder = try Self.source("RailwayGameApp/App/FrameTimeRecorder.swift")
        XCTAssertFalse(recorder.contains("static let memoryLimit"))
        XCTAssertFalse(recorder.contains("static let memoryTier"))
        XCTAssertTrue(recorder.contains("nonisolated static var memoryLimit: UInt64? {"))
        XCTAssertTrue(recorder.contains("nonisolated static var memoryTier: DeviceMemoryTier {"))
    }

    func testEveryStreamingPressureIsReadWithTheLimit() throws {
        let streaming = try Self.source("RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift")
        let reads = streaming.components(separatedBy: "Map3DStreaming.MemoryPressure(available:").dropFirst()
        XCTAssertFalse(reads.isEmpty)
        for read in reads {
            // The call's arguments, to its closing parenthesis.
            var depth = 1
            let call = read.prefix { character in
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 }
                return depth > 0
            }
            XCTAssertTrue(call.contains("limit:"), "a pressure read without the limit: \(call)")
        }
    }

    func testTheFramesDepthLivesOnlyInTileMemory() throws {
        let view = try Self.source("RailwayGameApp/Views/Map3D/Map3DMetalView.swift")
        XCTAssertTrue(view.contains("depthStencilStorageMode = .memoryless"))
        XCTAssertTrue(view.contains("#if !targetEnvironment(simulator)"))
        // Memoryless holds only while nothing reads the depth back or
        // loads it in a later pass: the frame's depth is never asked for,
        // and the frame's pass is begun once.
        XCTAssertFalse(view.contains("depthStencilTexture"))
        XCTAssertFalse(view.contains("currentRenderPassDescriptor?.depthAttachment"))
        XCTAssertEqual(view.components(separatedBy: "currentRenderPassDescriptor").count - 1, 1)
        XCTAssertEqual(view.components(separatedBy: "makeRenderCommandEncoder(descriptor: pass)").count - 1, 3,
                       "the frame's pass, and the sun map's two, each with its own depth texture")
        XCTAssertFalse(view.contains("pass.depthAttachment.loadAction = .load"))
    }

    func testTheGridsAreMappedNotRead() throws {
        let app = try Self.source("RailwayGameApp/App/RailwayGameApp.swift")
        XCTAssertTrue(app.contains("try Data(contentsOf: url, options: ext == \"dat\" ? .alwaysMapped : [])"))
    }
}
