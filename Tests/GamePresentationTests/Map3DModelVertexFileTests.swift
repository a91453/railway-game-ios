@testable import GamePresentation
import Foundation
import XCTest

/// Decision 750: the pack's vertices written to a mapped file read back
/// as they were, model by model, so a model put on the GPU from it the
/// first time it is drawn looks the same as one put there from the pack.
final class Map3DModelVertexFileTests: XCTestCase {
    func testEveryModelReadsBackAsItWas() throws {
        let pack = Map3DModelPack.standard
        let directory = FileManager.default.temporaryDirectory
        let file = try XCTUnwrap(Map3DModelVertexFile.write(pack, in: directory))
        XCTAssertEqual(file.count, pack.models.count)
        XCTAssertEqual(file.byteCount, pack.models.reduce(0) { $0 + $1.vertices.count * MemoryLayout<Map3DVertex>.stride })
        for index in pack.models.indices {
            let model = pack.models[index]
            file.withBytes(of: index) { bytes in
                XCTAssertEqual(bytes.count, model.vertexCount * MemoryLayout<Map3DVertex>.stride, model.name)
            }
            XCTAssertEqual(file.vertices(of: index), model.vertices, model.name)
        }
    }

    func testTheFileIsGoneOnceMapped() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-vertex-file-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(3)))
        let file = try XCTUnwrap(Map3DModelVertexFile.write(pack, in: directory))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        // The mapping still holds the bytes.
        XCTAssertEqual(file.vertices(of: 2), pack.models[2].vertices)
    }

    func testNoFileWhereItCannotBeWritten() {
        let nowhere = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        XCTAssertNil(Map3DModelVertexFile.write(Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(1))), in: nowhere))
    }

    /// Decision 1063: the kept file is written once; the next launch maps
    /// the one that is there, and a pack that differs gets its own file
    /// while the old one goes.
    func testTheKeptFileIsWrittenOnceAndReadBackAsItWas() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-vertex-kept-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(3)))
        let first = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names, [Map3DModelVertexFile.keptName(of: pack)])
        let url = directory.appendingPathComponent(names[0])
        let written = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        for index in pack.models.indices { XCTAssertEqual(first.vertices(of: index), pack.models[index].vertices) }

        // The next launch: the same file, not written again.
        try FileManager.default.setAttributes([.modificationDate: written.addingTimeInterval(-1000)], ofItemAtPath: url.path)
        let stamped = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        let second = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date, stamped)
        for index in pack.models.indices { XCTAssertEqual(second.vertices(of: index), pack.models[index].vertices) }

        // Another pack (a new version's): its own file, and the old one is gone.
        let other = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(4).dropFirst()))
        XCTAssertNotEqual(Map3DModelVertexFile.keptName(of: other), Map3DModelVertexFile.keptName(of: pack))
        let third = try XCTUnwrap(Map3DModelVertexFile.kept(other, in: directory))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [Map3DModelVertexFile.keptName(of: other)])
        XCTAssertEqual(third.vertices(of: 2), other.models[2].vertices)
    }

    /// A file cut short (a crash while it was written) is not used: it is
    /// written again whole.
    func testAKeptFileCutShortIsWrittenAgain() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-vertex-kept-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(2)))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(Map3DModelVertexFile.keptName(of: pack))
        try Data([1, 2, 3]).write(to: url)
        let file = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        XCTAssertEqual(file.vertices(of: 1), pack.models[1].vertices)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testNoKeptFileWhereItCannotBeWritten() {
        // Under a file, where no directory can be made.
        let nowhere = URL(fileURLWithPath: "/dev/null/map3d-\(UUID().uuidString)")
        XCTAssertNil(Map3DModelVertexFile.kept(Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(1))), in: nowhere))
    }
}
