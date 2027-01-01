import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2544: the models' file is packed and hashed by faster loops,
/// and nothing that reaches the disk moved: the bytes, each model's place
/// and the file's name are those of the loops it had before, which are
/// kept below as they were.
final class Map3DModelVertexFilePerfTests: XCTestCase {
    // MARK: - The loops before decision 2544

    private func nameBefore(_ models: [[Map3DVertex]]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var total = 0
        func mix(_ word: UInt64) {
            hash ^= word
            hash = (hash << 23 | hash >> 41) &* 0x0000_0100_0000_01b3
        }
        for vertices in models {
            vertices.withUnsafeBytes { bytes in
                mix(UInt64(bytes.count))
                let words = bytes.count / 8
                for word in 0 ..< words { mix(bytes.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)) }
                for index in words * 8 ..< bytes.count { mix(UInt64(bytes[index])) }
            }
            total += vertices.count * MemoryLayout<Map3DPackedVertex>.stride
        }
        hash ^= hash >> 33
        hash = hash &* 0xff51_afd7_ed55_8ccd
        hash ^= hash >> 33
        return "map3d-models-p32-\(String(hash, radix: 16))-\(total).bin"
    }

    private func bytesBefore(_ vertices: [Map3DVertex]) -> Data {
        var packed: [Map3DPackedVertex] = []
        for vertex in vertices { packed.append(Map3DPackedVertex(vertex)) }
        return packed.withUnsafeBytes { Data($0) }
    }

    // MARK: - Vertices

    /// `count` vertices of whole numbers and halves alone, so they are the
    /// same bits on every platform.
    private func vertices(_ count: Int, seed: Int) -> [Map3DVertex] {
        (0 ..< count).map { index in
            let at = index + seed
            return Map3DVertex(Map3DPoint(Float(at % 977) * 0.5, Float(at % 31) - 15, Float(at % 4_099) * -0.25),
                               normal: Map3DPoint(Float(at % 3) - 1, Float(at % 5) - 2, Float(at % 7) - 3),
                               color: UInt32(truncatingIfNeeded: at &* 2_654_435_761), u: Float(at % 17) * 0.125, v: -Float(at % 2),
                               layer: Float(at % 300 - 21))
        }
    }

    /// Every kind of number a vertex could carry in every field.
    private var oddVertices: [Map3DVertex] {
        let odd: [Float] = [0, -0.0, 1, -1, 0.5, -0.5, 1.5, .nan, -.nan, .infinity, -.infinity, .leastNonzeroMagnitude,
                            .greatestFiniteMagnitude, 1e-7, 32_767, 32_768, -32_768, -32_769]
        var out: [Map3DVertex] = []
        for (i, a) in odd.enumerated() {
            for (j, b) in odd.enumerated() {
                out.append(Map3DVertex(Map3DPoint(a, b, a), normal: Map3DPoint(a, b, odd[(i + j) % odd.count]),
                                       color: UInt32(i * 1_000 + j), u: b, v: a, layer: b))
            }
        }
        return out
    }

    private var models: [[Map3DVertex]] {
        let most = Map3DModelVertexFile.PackedPieces.most
        let sizes = [0, 1, 2, 3, most - 1, most, most + 1, 0, 2 * most, 3 * most + 7, 5]
        return sizes.enumerated().map { vertices($1, seed: $0 * 101) } + [oddVertices, []]
    }

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-2544-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func pack(_ models: [[Map3DVertex]]) -> Map3DModelPack {
        Map3DModelPack(models: models.map { Map3DModelPack.Model(name: "m", vertices: $0, minimum: .zero, maximum: .zero) })
    }

    // MARK: - The same file

    /// The names of files already on players' disks: written out, so that
    /// neither the code nor the copy above can move them.
    func testTheNamesAreTheOnesAlreadyOnDisk() {
        let cases: [([[Map3DVertex]], String)] = [
            ([], "map3d-models-p32-ecba3df2c3383c52-0.bin"),
            ([[]], "map3d-models-p32-90fbf2fc14c36d-0.bin"),
            ([vertices(1, seed: 0)], "map3d-models-p32-4556910360ed3739-32.bin"),
            ([vertices(5_000, seed: 3), [], vertices(17, seed: 9)], "map3d-models-p32-840d785ea3b146f-160544.bin"),
        ]
        for (models, name) in cases {
            XCTAssertEqual(Map3DModelVertexFile.keptName(of: pack(models)), name)
            XCTAssertEqual(nameBefore(models), name)
        }
    }

    /// The same vertices split or ordered otherwise are another pack.
    func testTheNameTellsModelsApart() {
        let a = vertices(6, seed: 1), b = vertices(4, seed: 2)
        let names = [[a, b], [b, a], [a + b], [a, b, []], [[], a, b]].map { Map3DModelVertexFile.keptName(of: pack($0)) }
        XCTAssertEqual(Set(names).count, names.count)
    }

    /// All three ways to a file give the bytes, places and name of before:
    /// empty models, ones about a piece long, and numbers no model has.
    func testEveryWayToTheFileIsTheSameToTheByte() throws {
        let models = models, pack = pack(models), name = nameBefore(models)
        var whole = Data(), offsets = [0]
        for model in models {
            whole += bytesBefore(model)
            offsets.append(whole.count)
        }
        let layout = Map3DModelVertexFile.Layout(name: name, offsets: offsets)

        let batches = try directory()
        let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: batches))
        for model in models { XCTAssertTrue(writer.append(model)) }
        let written = try XCTUnwrap(writer.finish())
        XCTAssertEqual(written.layout, layout)
        XCTAssertTrue(try Data(contentsOf: batches.appendingPathComponent(name)) == whole)

        let once = try directory()
        XCTAssertEqual(try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: once)).layout, layout)
        XCTAssertTrue(try Data(contentsOf: once.appendingPathComponent(name)) == whole)

        let passing = try XCTUnwrap(Map3DModelVertexFile.write(pack, in: try directory()))
        XCTAssertEqual(passing.count, models.count)
        for (index, model) in models.enumerated() {
            XCTAssertTrue(passing.withBytes(of: index) { Data($0) } == bytesBefore(model), "model \(index)")
        }
    }

    /// Real models, a train's cars and the next groups' as they come.
    func testRealModelsAreTheSameToTheByte() throws {
        let models = Map3DModelPack.recipeGroups(styles: Array(Map3DTrainStyle.all.prefix(2))).prefix(3).flatMap { $0() }.map(\.vertices)
        XCTAssertGreaterThan(models.reduce(0) { $0 + $1.count }, 10_000)
        let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: try directory()))
        for model in models { XCTAssertTrue(writer.append(model)) }
        let file = try XCTUnwrap(writer.finish())
        XCTAssertEqual(file.layout?.name, nameBefore(models))
        for (index, model) in models.enumerated() {
            XCTAssertTrue(file.withBytes(of: index) { Data($0) } == bytesBefore(model), "model \(index)")
        }
    }

    // MARK: - A piece at a time

    /// Never more than a piece is packed at once, the same memory is used
    /// for every one, and a failed write stops there.
    func testThePiecesShareOneBufferAndStopAtAFailure() {
        struct Full: Error {}
        let most = Map3DModelVertexFile.PackedPieces.most, stride = MemoryLayout<Map3DPackedVertex>.stride
        var pieces = Map3DModelVertexFile.PackedPieces(), places: Set<UnsafeRawPointer?> = [], sizes: [Int] = []
        for count in [2 * most + 5, 0, 1, most] {
            XCTAssertEqual(pieces.write(vertices(count, seed: 0)) {
                places.insert($0.baseAddress)
                sizes.append($0.count)
            }, count * stride)
        }
        XCTAssertEqual(sizes, [most, most, 5, 1, most].map { $0 * stride })
        XCTAssertEqual(places.count, 1)

        var tries = 0
        XCTAssertThrowsError(try pieces.write(vertices(3 * most, seed: 0)) { _ in
            tries += 1
            if tries == 2 { throw Full() }
        })
        XCTAssertEqual(tries, 2)
        // And it still packs what comes next.
        var next = Data()
        _ = pieces.write(vertices(9, seed: 4)) { next += Data($0) }
        XCTAssertEqual(next, bytesBefore(vertices(9, seed: 4)))
    }

    // MARK: - A disk that fills

    /// Runs `body` with no file of this process allowed past `limit` bytes:
    /// a write past it fails as on a full disk.
    private func withFilesLimited(to limit: Int, _ body: () throws -> Void) throws {
        #if canImport(Darwin)
        let resource = RLIMIT_FSIZE
        #else
        let resource = __rlimit_resource_t(RLIMIT_FSIZE.rawValue)
        #endif
        var before = rlimit()
        XCTAssertEqual(getrlimit(resource, &before), 0)
        let handler = signal(SIGXFSZ, SIG_IGN)
        var limited = before
        limited.rlim_cur = rlim_t(limit)
        XCTAssertEqual(setrlimit(resource, &limited), 0)
        defer {
            setrlimit(resource, &before)
            signal(SIGXFSZ, handler)
        }
        try body()
    }

    /// A write that fails part way through a model: that model is refused
    /// and every later one, there is no file, and nothing is left behind.
    func testAWriteThatFailsPartWayLeavesNothing() throws {
        let most = Map3DModelVertexFile.PackedPieces.most, stride = MemoryLayout<Map3DPackedVertex>.stride
        let small = vertices(10, seed: 0), large = vertices(4 * most, seed: 0)
        let batches = try directory(), once = try directory(), passing = try directory()
        let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: batches))
        var appended: [Bool] = [], counted = 0, finished = false, left: [String] = ["?"], kept = true, written = true
        // Nothing is asserted in here: a failure's own message could not be
        // written to a log already past the limit.
        try withFilesLimited(to: 2 * most * stride) {
            appended = [small, large, small].map { writer.append($0) }
            counted = writer.count
            left = try FileManager.default.contentsOfDirectory(atPath: batches.path)
            finished = writer.finish() != nil
            kept = Map3DModelVertexFile.kept(pack([small, large]), in: once) != nil
            written = Map3DModelVertexFile.write(pack([small, large]), in: passing) != nil
        }
        XCTAssertEqual(appended, [true, false, false])
        XCTAssertEqual(counted, 1)
        XCTAssertEqual(left, [])
        XCTAssertFalse(finished)
        XCTAssertFalse(kept)
        XCTAssertFalse(written)
        for folder in [batches, once, passing] {
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
        }
        // With room again the same directory takes the file.
        XCTAssertNotNil(Map3DModelVertexFile.kept(pack([small, large]), in: once))
    }
}
