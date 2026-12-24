@testable import GamePresentation
import Foundation
import XCTest

/// Decision 750: the pack's vertices written to a mapped file read back
/// as they were, model by model, so a model put on the GPU from it the
/// first time it is drawn looks the same as one put there from the pack.
final class Map3DModelVertexFileTests: XCTestCase {
    private func assertVerticesMatch(
        _ actual: [Map3DVertex],
        _ expected: [Map3DVertex],
        file: StaticString = #filePath,
        line: UInt = #line,
        label: String = ""
    ) {
        XCTAssertEqual(actual.count, expected.count, label, file: file, line: line)
        for (a, e) in zip(actual, expected) {
            XCTAssertEqual(a.x, e.x, label, file: file, line: line)
            XCTAssertEqual(a.y, e.y, label, file: file, line: line)
            XCTAssertEqual(a.z, e.z, label, file: file, line: line)
            XCTAssertEqual(a.color, e.color, label, file: file, line: line)
            XCTAssertEqual(a.u, e.u, label, file: file, line: line)
            XCTAssertEqual(a.v, e.v, label, file: file, line: line)
            XCTAssertEqual(a.layer, e.layer, label, file: file, line: line)

            let len = (e.nx * e.nx + e.ny * e.ny + e.nz * e.nz).squareRoot()
            guard len > 1e-6 else { continue }
            XCTAssertEqual(a.nx, e.nx / len, accuracy: 1e-4, label, file: file, line: line)
            XCTAssertEqual(a.ny, e.ny / len, accuracy: 1e-4, label, file: file, line: line)
            XCTAssertEqual(a.nz, e.nz / len, accuracy: 1e-4, label, file: file, line: line)
        }
    }

    func testEveryModelReadsBackAsPacked32B() throws {
        let pack = Map3DModelPack.standard
        let directory = FileManager.default.temporaryDirectory
        let file = try XCTUnwrap(Map3DModelVertexFile.write(pack, in: directory))
        XCTAssertEqual(file.count, pack.models.count)
        let packedStride = MemoryLayout<Map3DPackedVertex>.stride
        XCTAssertEqual(packedStride, 32)
        XCTAssertEqual(file.byteCount, pack.models.reduce(0) { $0 + $1.vertices.count * packedStride })
        for index in pack.models.indices {
            let model = pack.models[index]
            file.withBytes(of: index) { bytes in
                XCTAssertEqual(bytes.count, model.vertexCount * packedStride, model.name)
            }
            assertVerticesMatch(file.vertices(of: index), model.vertices, label: model.name)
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
        assertVerticesMatch(file.vertices(of: 2), pack.models[2].vertices)
    }

    func testNoFileWhereItCannotBeWritten() {
        let nowhere = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        XCTAssertNil(Map3DModelVertexFile.write(Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(1))), in: nowhere))
    }

    /// Decision 1063 + Decision 1217: the kept 32 B file is written once under
    /// `map3d-models-p32-`; legacy `map3d-models-` files are removed on upgrade
    /// and on subsequent cache hits.
    func testTheKeptFileIsWrittenOnceAndLegacyFilesAreRemoved() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-vertex-kept-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacyURL = directory.appendingPathComponent("map3d-models-deadbeef-123.bin")
        try Data([1, 2, 3, 4]).write(to: legacyURL)

        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(3)))
        let first = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let keptName = Map3DModelVertexFile.keptName(of: pack)
        XCTAssertTrue(keptName.hasPrefix("map3d-models-p32-"))
        XCTAssertEqual(names, [keptName])
        let url = directory.appendingPathComponent(names[0])
        let written = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        for index in pack.models.indices { assertVerticesMatch(first.vertices(of: index), pack.models[index].vertices) }

        // Even if a stale legacy file is present when p32 hits cache, p32 stays intact and legacy is cleaned up.
        try Data([5, 6]).write(to: legacyURL)
        try FileManager.default.setAttributes([.modificationDate: written.addingTimeInterval(-1000)], ofItemAtPath: url.path)
        let stamped = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        let second = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date, stamped)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [keptName])
        for index in pack.models.indices { assertVerticesMatch(second.vertices(of: index), pack.models[index].vertices) }

        // Another pack (a new version's): its own file, and the old one is gone.
        let other = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(4).dropFirst()))
        XCTAssertNotEqual(Map3DModelVertexFile.keptName(of: other), Map3DModelVertexFile.keptName(of: pack))
        let third = try XCTUnwrap(Map3DModelVertexFile.kept(other, in: directory))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [Map3DModelVertexFile.keptName(of: other)])
        assertVerticesMatch(third.vertices(of: 2), other.models[2].vertices)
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
        assertVerticesMatch(file.vertices(of: 1), pack.models[1].vertices)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testNoKeptFileWhereItCannotBeWritten() {
        // Under a file, where no directory can be made.
        let nowhere = URL(fileURLWithPath: "/dev/null/map3d-\(UUID().uuidString)")
        XCTAssertNil(Map3DModelVertexFile.kept(Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(1))), in: nowhere))
    }
}
