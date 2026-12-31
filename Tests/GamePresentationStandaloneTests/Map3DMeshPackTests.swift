import Foundation
@testable import Map3DMeshData
import XCTest

/// The reader of `M3MP` v1 mesh packs (decision 2367), on the file
/// `tools/meshpack/test_meshpack.py` holds the Python writer to, on packs built
/// here field by field, and on real meshes the writer packed.
final class Map3DMeshPackTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let fixture = root.appendingPathComponent("tools/meshpack/fixtures/interop-v1.m3mp")

    /// Two names FNV-1a 64 gives the same hash, 0.
    private static let colliding = ["!0IC=VloaY", "QvXtM>@Fp%"]
    /// What the fixture holds, as in `test_meshpack.py`.
    private static let interop: [String: Data] = [
        "bicycle": Data(0...255), "bicycle-far": Data(0...255),
        colliding[0]: Data("first of two".utf8), colliding[1]: Data("second".utf8),
        "車站": Data("臺北".utf8), "empty": Data(),
    ]

    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("meshpack-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Map3DMeshPack.evictCache()
    }

    override func tearDownWithError() throws {
        unsetenv(Map3DMeshPack.directoryVariable)
        Map3DMeshPack.evictCache()
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: - Python writes, Swift reads

    func testReadsTheFileThePythonWriterIsHeldTo() throws {
        let pack = try Map3DMeshPack(url: Self.fixture, verifyPayload: true)
        try pack.verifyAllPayloads()
        XCTAssertEqual(pack.count, Self.interop.count)
        XCTAssertEqual(Set(pack.names), Set(Self.interop.keys))
        for (name, contents) in Self.interop {
            XCTAssertEqual(pack.bytes(name, verifyFNV: true), contents, name)
        }
        XCTAssertNil(pack.bytes("no such mesh"))
        XCTAssertNil(pack.bytes(""))
    }

    /// Five real enums, packed by the tool from their Swift files, against
    /// what the game decodes from the same files.
    func testRealMeshesPackedByPythonAreTheGamesOwn() throws {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        guard let python = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw XCTSkip("python3 is not installed")
        }
        let meshes: [(name: String, encoded: [String: String])] = [
            ("Map3DBicycleMesh", Map3DBicycleMesh.encoded),
            ("Map3DBanyanTreeMesh", Map3DBanyanTreeMesh.encoded),
            ("Map3DAsoStationMesh", Map3DAsoStationMesh.encoded),
            ("Map3DHongKongLandmarkMeshes", Map3DHongKongLandmarkMeshes.encodedMeshes),
            ("Map3DOceanParkWheelRotorMesh", Map3DOceanParkWheelRotorMesh.encoded),
        ]
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", "-B", Self.root.appendingPathComponent("tools/meshpack/meshpack.py").path,
                             "pack", "--out", folder.path] + meshes.map(\.name)
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        for (name, encoded) in meshes {
            let pack = try XCTUnwrap(Map3DMeshPack.named(name, directory: folder), name)
            try pack.verifyAllPayloads()
            XCTAssertEqual(Set(pack.names), Set(encoded.keys))
            for (mesh, text) in encoded {
                let expected = try XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters))
                XCTAssertEqual(pack.bytes(mesh), expected, "\(name) \(mesh)")
            }
        }
        #else
        throw XCTSkip("no subprocess on this platform")
        #endif
    }

    // MARK: - Finding a pack

    func testTheGameCarriesItsPacksFolder() throws {
        let bundled = try XCTUnwrap(Map3DMeshPack.bundledDirectory)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundled.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)

        // A pack put in the built bundle is found with no folder named.
        let name = "TestOnly_\(UUID().uuidString.replacingOccurrences(of: "-", with: "_"))"
        XCTAssertNil(Map3DMeshPack.named(name))
        let file = bundled.appendingPathComponent(name + ".m3mp")
        try FileManager.default.copyItem(at: Self.fixture, to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(Map3DMeshPack.named(name)?.count, Self.interop.count)
    }

    func testFoldersAreAskedInOrder() throws {
        let first = folder.appendingPathComponent("first"), second = folder.appendingPathComponent("second")
        for directory in [first, second] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Self.pack(["a": [1]]).write(to: first.appendingPathComponent("Both.m3mp"))
        try Self.pack(["a": [2]]).write(to: second.appendingPathComponent("Both.m3mp"))
        try Self.pack(["a": [3]]).write(to: second.appendingPathComponent("Second.m3mp"))
        XCTAssertNil(Map3DMeshPack.named("Both"))
        setenv(Map3DMeshPack.directoryVariable, second.path, 1)
        XCTAssertEqual(Map3DMeshPack.named("Both")?.bytes("a"), Data([2]))
        XCTAssertEqual(Map3DMeshPack.named("Both", directory: first)?.bytes("a"), Data([1]))
        XCTAssertEqual(Map3DMeshPack.named("Second", directory: first)?.bytes("a"), Data([3]))

        // A damaged pack is not passed over for the next folder's.
        try Data("M3MP".utf8).write(to: first.appendingPathComponent("Second.m3mp"))
        Map3DMeshPack.evictCache()
        XCTAssertNil(Map3DMeshPack.named("Second", directory: first))
        for name in ["", "../second/Both", "Both.m3mp", "Bo th"] {
            XCTAssertNil(Map3DMeshPack.named(name, directory: first), name)
        }
    }

    func testAPackStaysOpenUntilEvicted() throws {
        let file = folder.appendingPathComponent("Kept.m3mp")
        XCTAssertNil(Map3DMeshPack.named("Kept", directory: folder), "a miss is not remembered")
        try Self.pack(["a": [1]]).write(to: file)
        let bytes = try XCTUnwrap(Map3DMeshPack.named("Kept", directory: folder)?.bytes("a"))
        try FileManager.default.removeItem(at: file)
        XCTAssertNotNil(Map3DMeshPack.named("Kept", directory: folder))
        Map3DMeshPack.evictCache()
        XCTAssertNil(Map3DMeshPack.named("Kept", directory: folder))
        XCTAssertEqual(bytes, Data([1]), "bytes handed out keep their file")
    }

    func testManyThreadsReadAtOnce() throws {
        try FileManager.default.copyItem(at: Self.fixture, to: folder.appendingPathComponent("Shared.m3mp"))
        let folder = folder, expected = Self.interop
        let wrong = Counter()
        DispatchQueue.concurrentPerform(iterations: 400) { i in
            if i % 50 == 0 { Map3DMeshPack.evictCache() }
            let pack = Map3DMeshPack.named("Shared", directory: folder)
            for (name, contents) in expected where pack?.bytes(name, verifyFNV: true) != contents { wrong.add() }
        }
        XCTAssertEqual(wrong.value, 0)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    // MARK: - Bytes

    /// The same address every time, 8-byte aligned, and one for equal
    /// contents: nothing is copied out of the mapping.
    func testBytesAreSlicesOfTheMapping() throws {
        let pack = try Map3DMeshPack(url: Self.fixture)
        func address(_ name: String) throws -> Int {
            try XCTUnwrap(pack.bytes(name)).withUnsafeBytes { Int(bitPattern: $0.baseAddress) }
        }
        XCTAssertEqual(try address("bicycle"), try address("bicycle"))
        XCTAssertEqual(try address("bicycle"), try address("bicycle-far"))
        XCTAssertNotEqual(try address("bicycle"), try address("車站"))
        XCTAssertEqual(try address("bicycle") % 8, 0)
        let slice = try XCTUnwrap(pack.bytes("bicycle"))
        XCTAssertGreaterThanOrEqual(slice.startIndex, 80, "a slice keeps the file's indices")
        XCTAssertEqual(slice[slice.startIndex + 5], 5)
        XCTAssertEqual([UInt8](slice), [UInt8](0...255))
    }

    func testNamesThatShareAHash() throws {
        let names = Self.colliding
        XCTAssertEqual(names.map { Self.fnv($0) }, [0, 0])
        let both = try open(Self.pack([names[1]: [2], names[0]: [1], "other": [3]]))
        XCTAssertEqual(both.bytes(names[0]), Data([1]))
        XCTAssertEqual(both.bytes(names[1]), Data([2]))
        XCTAssertNil(try open(Self.pack([names[0]: [1]])).bytes(names[1]), "the same hash is not the same name")
    }

    /// Swift calls the two spellings of "é" equal; the pack goes by bytes.
    func testNamesAreComparedByTheirBytes() throws {
        let pack = try open(Self.pack(["caf\u{E9}": [1]]))
        XCTAssertEqual(pack.bytes("caf\u{E9}"), Data([1]))
        XCTAssertNil(pack.bytes("cafe\u{301}"))
    }

    func testEmptyPackAndLongestName() throws {
        let empty = try open(Self.pack([:]))
        XCTAssertEqual(empty.count, 0)
        XCTAssertEqual(empty.names, [])
        XCTAssertNil(empty.bytes("a"))
        try empty.verifyAllPayloads()
        let longest = String(repeating: "n", count: 65_535)
        let pack = try open(Self.pack([longest: [7]]))
        XCTAssertEqual(pack.names, [longest])
        XCTAssertEqual(pack.bytes(longest), Data([7]))
        XCTAssertNil(pack.bytes(longest + "n"))
    }

    // MARK: - Damage

    func testEveryTruncationIsRefused() throws {
        let data = try Data(contentsOf: Self.fixture)
        for length in 0..<data.count {
            XCTAssertThrowsError(try open(data.prefix(length)), "\(length) bytes") {
                XCTAssertEqual($0 as? Map3DMeshPackError, .truncated)
            }
        }
        XCTAssertThrowsError(try open(data + Data(count: 8)))
    }

    func testEveryChangedByteIsRefused() throws {
        let data = try Data(contentsOf: Self.fixture)
        let payload = Int(Self.read(data, 32))
        for position in data.indices {
            var damaged = data
            damaged[position] ^= 0x41
            if position < 56 || (72..<payload).contains(position) {
                XCTAssertThrowsError(try open(damaged), "byte \(position)")
            } else {
                // The payload and its SHA-256 are only read when asked.
                let pack = try open(damaged)
                XCTAssertThrowsError(try pack.verifyAllPayloads(), "byte \(position)")
            }
        }
    }

    func testDamagedContentsAreNotHandedOutWhenChecked() throws {
        var data = Self.pack(["a": [1, 2, 3]])
        data[Int(Self.read(data, 32))] = 9
        XCTAssertEqual(try open(data).bytes("a"), Data([9, 2, 3]))
        XCTAssertNil(try open(data).bytes("a", verifyFNV: true))
        let file = folder.appendingPathComponent("damaged.m3mp")
        try data.write(to: file)
        XCTAssertThrowsError(try Map3DMeshPack(url: file, verifyPayload: true)) {
            XCTAssertEqual($0 as? Map3DMeshPackError, .damagedPayload)
        }
        // The SHA-256 made right again: the entry's own checksum still tells.
        let payload = Int(Self.read(data, 32))
        data.replaceSubrange(56..<72, with: data[payload...].withUnsafeBytes { Map3DMeshPack.sha256($0) }.prefix(16))
        XCTAssertThrowsError(try open(data).verifyAllPayloads()) {
            XCTAssertEqual($0 as? Map3DMeshPackError, .damagedContents("a"))
        }
    }

    func testHeaderFields() throws {
        let good = Self.pack(["a": [1]])
        func expect(_ error: Map3DMeshPackError, _ change: (inout Data) -> Void, line: UInt = #line) {
            var data = good
            change(&data)
            XCTAssertThrowsError(try open(data), line: line) { XCTAssertEqual($0 as? Map3DMeshPackError, error, line: line) }
        }
        expect(.notAPack) { $0[0] = 0x6D }
        expect(.unsupportedVersion(2)) { $0[4] = 2 }
        expect(.malformedHeader) { $0[6] = 88 }
        expect(.malformedHeader) { Self.write(&$0, 8, UInt32.max) }
        expect(.malformedHeader) { $0[12] = 1 }
        expect(.malformedHeader) { Self.write(&$0, 24, UInt64.max) }
        expect(.malformedHeader) { Self.write(&$0, 32, UInt64.max) }
        expect(.malformedHeader) { Self.write(&$0, 32, UInt64.max - 7) }
        expect(.truncated) { Self.write(&$0, 40, UInt64.max) }
        expect(.damagedIndex) { $0[48] ^= 1 }
    }

    /// An index whose checksum is right but whose fields are not: offsets
    /// and lengths at the ends of their types, orders and names.
    func testIndexFields() throws {
        let good = Self.pack(["a": [1], "b": [2]])
        func expect(_ error: Map3DMeshPackError, _ change: (inout Data) -> Void, line: UInt = #line) {
            var data = good
            change(&data)
            Self.seal(&data)
            XCTAssertThrowsError(try open(data), line: line) { XCTAssertEqual($0 as? Map3DMeshPackError, error, line: line) }
        }
        let first = 80, second = 120
        expect(.malformedEntry(0)) { Self.write(&$0, first, UInt64(1)) }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 8, UInt32.max) }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 12, UInt16.max) }
        expect(.malformedEntry(1)) { Self.write(&$0, second + 12, UInt16(0)) }
        expect(.unsupportedCodec(1, entry: 0)) { $0[first + 14] = 1 }
        expect(.malformedEntry(0)) { $0[first + 15] = 1 }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 16, UInt64(0)) }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 16, UInt64.max) }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 16, UInt64.max - 7) }
        expect(.malformedEntry(0)) { Self.write(&$0, first + 16, Self.read($0, first + 16) + 4) }
        expect(.malformedEntry(1)) {
            Self.write(&$0, second + 24, UInt32.max)
            Self.write(&$0, second + 28, UInt32.max)
        }
        expect(.malformedEntry(1)) { Self.write(&$0, second + 28, UInt32(2)) }
        expect(.malformedEntry(1)) { data in
            let entries = (Data(data[first..<second]), Data(data[second..<(second + 40)]))
            data.replaceSubrange(first..<(second + 40), with: entries.1 + entries.0)
        }
        expect(.malformedEntry(1)) { $0.replaceSubrange(second..<(second + 40), with: Data($0[first..<second])) }
        // A name that is not UTF-8, with its own right hash.
        let invalid = [UInt8(0xFF)].withUnsafeBytes { Map3DMeshPack.fnv1a64($0) }
        var data = Self.pack(["a": [1]])
        data[Int(Self.read(data, 24))] = 0xFF
        Self.write(&data, first, invalid)
        Self.seal(&data)
        XCTAssertThrowsError(try open(data)) { XCTAssertEqual($0 as? Map3DMeshPackError, .malformedEntry(0)) }
    }

    // MARK: - Checksums

    func testKnownChecksums() {
        XCTAssertEqual(Self.fnv(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Self.fnv("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Self.fnv("foobar"), 0x8594_4171_f739_67e8)
        func sha(_ bytes: [UInt8]) -> String {
            bytes.withUnsafeBytes { Map3DMeshPack.sha256($0) }.map { String(format: "%02x", Int($0)) }.joined()
        }
        // FIPS 180-4's examples, and the lengths at which the padding takes one more block.
        XCTAssertEqual(sha([]), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(sha([UInt8]("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(sha([UInt8]("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        for (length, digest) in Self.repeatedA { XCTAssertEqual(sha([UInt8](repeating: 0x61, count: length)), digest, "\(length)") }
    }

    /// SHA-256 of so many "a", from Python's hashlib.
    private static let repeatedA = [
        (55, "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"),
        (56, "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a"),
        (63, "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34"),
        (64, "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"),
        (65, "635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0"),
        (1000, "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"),
    ]

    // MARK: - Building packs here

    private func open(_ data: Data) throws -> Map3DMeshPack {
        let file = folder.appendingPathComponent("\(UUID().uuidString).m3mp")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        return try Map3DMeshPack(url: file)
    }

    private static func fnv(_ text: String) -> UInt64 {
        [UInt8](text.utf8).withUnsafeBytes { Map3DMeshPack.fnv1a64($0) }
    }

    private static func write<T: FixedWidthInteger>(_ data: inout Data, _ offset: Int, _ value: T) {
        withUnsafeBytes(of: value.littleEndian) { data.replaceSubrange(offset..<(offset + $0.count), with: $0) }
    }

    private static func read(_ data: Data, _ offset: Int) -> UInt64 {
        data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
    }

    /// Makes the index's and names' checksum right again.
    private static func seal(_ data: inout Data) {
        let end = Int(read(data, 32))
        write(&data, 48, data[80..<end].withUnsafeBytes { Map3DMeshPack.fnv1a64($0) })
    }

    private static func pack(_ meshes: [String: [UInt8]]) -> Data {
        func pad(_ data: inout Data) { data.append(Data(count: (8 - data.count % 8) % 8)) }
        let sorted = meshes.map { (hash: fnv($0.key), name: [UInt8]($0.key.utf8), bytes: $0.value) }
            .sorted { $0.hash == $1.hash ? $0.name.lexicographicallyPrecedes($1.name) : $0.hash < $1.hash }
        var names = Data(sorted.flatMap(\.name))
        pad(&names)
        let namesOffset = 80 + 40 * sorted.count, dataOffset = namesOffset + names.count
        var index = Data(count: 40 * sorted.count), payload = Data(), nameOffset = 0
        for (i, mesh) in sorted.enumerated() {
            write(&index, i * 40, mesh.hash)
            write(&index, i * 40 + 8, UInt32(nameOffset))
            write(&index, i * 40 + 12, UInt16(mesh.name.count))
            write(&index, i * 40 + 16, UInt64(dataOffset + payload.count))
            write(&index, i * 40 + 24, UInt32(mesh.bytes.count))
            write(&index, i * 40 + 28, UInt32(mesh.bytes.count))
            write(&index, i * 40 + 32, mesh.bytes.withUnsafeBytes { Map3DMeshPack.fnv1a64($0) })
            nameOffset += mesh.name.count
            payload.append(contentsOf: mesh.bytes)
            pad(&payload)
        }
        var data = Data("M3MP".utf8) + Data(count: 76)
        write(&data, 4, UInt16(1))
        write(&data, 6, UInt16(80))
        write(&data, 8, UInt32(sorted.count))
        write(&data, 16, UInt64(80))
        write(&data, 24, UInt64(namesOffset))
        write(&data, 32, UInt64(dataOffset))
        write(&data, 40, UInt64(dataOffset + payload.count))
        data.replaceSubrange(56..<72, with: payload.withUnsafeBytes { Map3DMeshPack.sha256($0) }.prefix(16))
        data += index + names + payload
        seal(&data)
        return data
    }
}
