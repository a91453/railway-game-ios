import Foundation

/// Why a file is not an `M3MP` v1 pack this build can read.
public enum Map3DMeshPackError: Error, Equatable, Sendable {
    /// Shorter than its header, or not as long as it says it was written.
    case truncated
    case notAPack
    case unsupportedVersion(UInt16)
    /// A header field holds what v1 does not allow.
    case malformedHeader
    /// The index or the names do not match their checksum.
    case damagedIndex
    /// An entry's name, hash, order or payload range is not valid.
    case malformedEntry(Int)
    case unsupportedCodec(UInt8, entry: Int)
    /// The payload does not match its SHA-256.
    case damagedPayload
    /// An entry's bytes do not match their FNV-1a.
    case damagedContents(String)
}

/// A read-only, memory-mapped pack of encoded 3D meshes (`M3MP` v1, decision
/// 2367): what a `Map3D…Mesh.swift` file holds as Base64 text, as bytes. The
/// tables of the format are in `docs/decisions/2367.md`; the writer is
/// `tools/meshpack/meshpack.py`.
///
/// Opening one checks the header, the index and the names, never the
/// payload: a mesh's pages are read from the file when its bytes are used,
/// and the system may drop them again. All integers are little-endian and
/// read unaligned.
public struct Map3DMeshPack: Sendable {
    /// The whole file, mapped. Its indices start at 0.
    private let file: Data
    private let payloadOffset: Int
    private let payloadSHA256: [UInt8]
    private let entries: [Entry]

    private struct Entry: Sendable {
        let hash: UInt64
        let name: Range<Int>
        let payload: Range<Int>
        let payloadHash: UInt64
    }

    static let headerSize = 80
    static let entrySize = 40

    /// Maps the pack at `url`; `verifyPayload` also reads all of it and
    /// checks its SHA-256.
    public init(url: URL, verifyPayload: Bool = false) throws {
        let file = try Data(contentsOf: url, options: .alwaysMapped)
        let (entries, payloadOffset, digest) = try file.withUnsafeBytes { try Self.parse($0) }
        self.file = file
        self.entries = entries
        self.payloadOffset = payloadOffset
        self.payloadSHA256 = digest
        if verifyPayload { try checkPayload() }
    }

    /// How many meshes the pack holds.
    public var count: Int { entries.count }

    /// The meshes' names, in the index's order (by hash, not by alphabet).
    public var names: [String] {
        file.withUnsafeBytes { bytes in
            entries.map { String(decoding: UnsafeRawBufferPointer(rebasing: bytes[$0.name]), as: UTF8.self) }
        }
    }

    /// The bytes of the mesh called `name`, or `nil` when there is none (or,
    /// with `verifyFNV`, when they do not match their checksum).
    ///
    /// A slice of the mapped file, not a copy, that keeps the file mapped. As
    /// with any slice, its indices do not start at 0: use `startIndex`,
    /// `withUnsafeBytes` or `[UInt8](…)`.
    public func bytes(_ name: String, verifyFNV: Bool = false) -> Data? {
        var name = name
        return name.withUTF8 { wanted -> Data? in
            let wanted = UnsafeRawBufferPointer(wanted)
            guard let entry = file.withUnsafeBytes({ find(wanted, in: $0) }) else { return nil }
            if verifyFNV, !matchesHash(entry) { return nil }
            return file[entry.payload]
        }
    }

    /// Reads the whole payload and checks its SHA-256 and each mesh's FNV-1a.
    public func verifyAllPayloads() throws {
        try checkPayload()
        for (entry, name) in zip(entries, names) where !matchesHash(entry) {
            throw Map3DMeshPackError.damagedContents(name)
        }
    }

    // MARK: - Lookup

    /// The entry of `wanted`, compared as UTF-8: two names may share a hash,
    /// and Swift's `==` would also take a differently composed "é".
    private func find(_ wanted: UnsafeRawBufferPointer, in bytes: UnsafeRawBufferPointer) -> Entry? {
        let hash = Self.fnv1a64(wanted)
        var low = 0
        var high = entries.count
        while low < high {
            let middle = low + (high - low) / 2
            if entries[middle].hash < hash { low = middle + 1 } else { high = middle }
        }
        while low < entries.count, entries[low].hash == hash {
            if bytes[entries[low].name].elementsEqual(wanted) { return entries[low] }
            low += 1
        }
        return nil
    }

    private func matchesHash(_ entry: Entry) -> Bool {
        file.withUnsafeBytes { Self.fnv1a64(UnsafeRawBufferPointer(rebasing: $0[entry.payload])) } == entry.payloadHash
    }

    private func checkPayload() throws {
        let digest = file.withUnsafeBytes { Self.sha256(UnsafeRawBufferPointer(rebasing: $0[payloadOffset...])) }
        guard digest.prefix(16).elementsEqual(payloadSHA256) else { throw Map3DMeshPackError.damagedPayload }
    }

    // MARK: - Parsing

    /// Checks everything but the payload. Offsets are compared as `UInt64`
    /// and only become `Int` once they are known to lie inside the file, so
    /// no value in a damaged file overflows, on 32-bit systems either.
    private static func parse(_ bytes: UnsafeRawBufferPointer) throws -> ([Entry], Int, [UInt8]) {
        typealias Failure = Map3DMeshPackError
        func read<T: FixedWidthInteger>(_ offset: Int, as: T.Type = T.self) -> T {
            T(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: T.self))
        }
        guard bytes.count >= headerSize else { throw Failure.truncated }
        guard bytes[0..<4].elementsEqual("M3MP".utf8) else { throw Failure.notAPack }
        let version: UInt16 = read(4)
        guard version == 1 else { throw Failure.unsupportedVersion(version) }
        let length = UInt64(bytes.count)
        let count: UInt32 = read(8)
        let indexOffset: UInt64 = read(16)
        let namesOffset: UInt64 = read(24)
        let dataOffset: UInt64 = read(32)
        guard read(6, as: UInt16.self) == UInt16(headerSize), read(12, as: UInt32.self) == 0,
              indexOffset == UInt64(headerSize), read(72, as: UInt64.self) == 0
        else { throw Failure.malformedHeader }
        guard read(40, as: UInt64.self) == length else { throw Failure.truncated }
        guard namesOffset == indexOffset + UInt64(count) * UInt64(entrySize),
              namesOffset <= dataOffset, dataOffset <= length, dataOffset % 8 == 0
        else { throw Failure.malformedHeader }
        let names = Int(namesOffset)..<Int(dataOffset)
        guard fnv1a64(UnsafeRawBufferPointer(rebasing: bytes[headerSize..<names.upperBound])) == read(48, as: UInt64.self)
        else { throw Failure.damagedIndex }

        var entries: [Entry] = []
        entries.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let at = headerSize + i * entrySize
            let hash: UInt64 = read(at)
            let nameOffset = UInt64(read(at + 8, as: UInt32.self))
            let nameLength = UInt64(read(at + 12, as: UInt16.self))
            let codec: UInt8 = read(at + 14)
            let offset: UInt64 = read(at + 16)
            let stored: UInt32 = read(at + 24)
            guard nameLength > 0, nameOffset + nameLength <= UInt64(names.count) else { throw Failure.malformedEntry(i) }
            let start = names.lowerBound + Int(nameOffset)
            let name = start..<(start + Int(nameLength))
            guard codec == 0 else { throw Failure.unsupportedCodec(codec, entry: i) }
            guard read(at + 15, as: UInt8.self) == 0, read(at + 28, as: UInt32.self) == stored,
                  offset % 8 == 0, offset >= dataOffset, offset <= length, UInt64(stored) <= length - offset,
                  fnv1a64(UnsafeRawBufferPointer(rebasing: bytes[name])) == hash,
                  String(bytes: bytes[name], encoding: .utf8) != nil
            else { throw Failure.malformedEntry(i) }
            if let last = entries.last {
                guard last.hash < hash || (last.hash == hash && bytes[last.name].lexicographicallyPrecedes(bytes[name]))
                else { throw Failure.malformedEntry(i) }
            }
            let payload = Int(offset)..<(Int(offset) + Int(stored))
            entries.append(Entry(hash: hash, name: name, payload: payload, payloadHash: read(at + 32)))
        }
        return (entries, Int(dataOffset), [UInt8](bytes[56..<72]))
    }
}

// MARK: - Finding a pack

extension Map3DMeshPack {
    /// The environment variable naming a folder of packs, for tools built
    /// with `swiftc` alone, which have no `Bundle.module`.
    public static let directoryVariable = "MAP3D_MESHPACK_DIR"

    /// The folder of packs built into the game; `nil` outside a package build.
    public static var bundledDirectory: URL? {
        #if SWIFT_PACKAGE
        return Bundle.module.resourceURL?.appendingPathComponent("Packs", isDirectory: true)
        #else
        return nil
        #endif
    }

    /// The pack of the mesh enum `enumName` (`<enumName>.m3mp`), from the
    /// first of these that has the file: `directory`, the folder
    /// ``directoryVariable`` names, the game's own packs. `nil` when none has
    /// it or the one found cannot be read; a damaged pack is not passed over
    /// for the next folder's.
    ///
    /// A pack stays mapped, and is found again without looking at the disk,
    /// until ``evictCache()``. May be called from any thread.
    public static func named(_ enumName: String, directory: URL? = nil) -> Map3DMeshPack? {
        guard !enumName.isEmpty, enumName.utf8.allSatisfy({ byte in
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"): true
            default: false
            }
        }) else { return nil }
        let override = getenv(directoryVariable).map { String(cString: $0) }.flatMap { $0.isEmpty ? nil : $0 }
        return cache.pack(PackCache.Key(name: enumName, directory: directory?.path, override: override)) {
            let folders = [directory, override.map { URL(fileURLWithPath: $0, isDirectory: true) }]
            // The bundle is asked for last and only when it is needed.
            let file = folders.lazy.compactMap { $0.flatMap { existing(enumName, in: $0) } }.first
                ?? bundledDirectory.flatMap { existing(enumName, in: $0) }
            return file.flatMap { try? Map3DMeshPack(url: $0) }
        }
    }

    /// Lets go of every pack ``named(_:directory:)`` keeps. Bytes already
    /// handed out stay valid: each keeps its own file mapped.
    public static func evictCache() { cache.removeAll() }

    private static func existing(_ enumName: String, in directory: URL) -> URL? {
        let file = directory.appendingPathComponent(enumName + ".m3mp", isDirectory: false)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private static let cache = PackCache()

    /// `@unchecked`: `packs` is only touched while `lock` is held.
    private final class PackCache: @unchecked Sendable {
        struct Key: Hashable {
            let name: String
            let directory: String?
            let override: String?
        }

        private let lock = NSLock()
        private var packs: [Key: Map3DMeshPack] = [:]

        /// Opens under the lock, so two threads never map one pack twice. A
        /// pack that was not found is looked for again the next time.
        func pack(_ key: Key, open: () -> Map3DMeshPack?) -> Map3DMeshPack? {
            lock.withLock {
                if let pack = packs[key] { return pack }
                let pack = open()
                packs[key] = pack
                return pack
            }
        }

        func removeAll() {
            lock.withLock { packs.removeAll() }
        }
    }
}

// MARK: - An enum whose meshes are in a pack

/// A mesh enum of this module whose meshes are in the pack of its own name,
/// `Packs/<its name>.m3mp`, and no longer in its Swift file (decision 2372).
public protocol Map3DPackedMeshes: Sendable {}

extension Map3DPackedMeshes {
    /// The bytes of the mesh called `name`, a slice of the mapped pack whose
    /// indices do not start at 0 (``Map3DMeshPack/bytes(_:verifyFNV:)``).
    public static func bytes(_ name: String) -> Data? {
        Map3DMeshPack.named(String(describing: Self.self))?.bytes(name)
    }

    /// Every mesh by its name as Base64 text, as the Swift file held them.
    /// Written anew at each call, for tests and tools; the game reads
    /// ``bytes(_:)``.
    public static var encoded: [String: String] {
        guard let pack = Map3DMeshPack.named(String(describing: Self.self)) else { return [:] }
        var meshes: [String: String] = [:]
        for name in pack.names { meshes[name] = pack.bytes(name)?.base64EncodedString() }
        return meshes
    }
}

// MARK: - Checksums

extension Map3DMeshPack {
    /// FNV-1a, 64 bits.
    static func fnv1a64(_ bytes: UnsafeRawBufferPointer) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// SHA-256 (FIPS 180-4), written out because Linux has no CryptoKit and
    /// the package takes no dependency for it.
    static func sha256(_ bytes: UnsafeRawBufferPointer) -> [UInt8] {
        var state: [UInt32] = [
            0x6a09_e667, 0xbb67_ae85, 0x3c6e_f372, 0xa54f_f53a, 0x510e_527f, 0x9b05_688c, 0x1f83_d9ab, 0x5be0_cd19,
        ]
        var schedule = [UInt32](repeating: 0, count: 64)
        let whole = bytes.count / 64 * 64
        for block in stride(from: 0, to: whole, by: 64) {
            compress(bytes, at: block, into: &state, schedule: &schedule)
        }
        // The rest, a 1 bit, zeros, and the length in bits.
        var tail = [UInt8](bytes[whole...])
        tail.append(0x80)
        while tail.count % 64 != 56 { tail.append(0) }
        withUnsafeBytes(of: (UInt64(bytes.count) * 8).bigEndian) { tail.append(contentsOf: $0) }
        tail.withUnsafeBytes { tail in
            for block in stride(from: 0, to: tail.count, by: 64) {
                compress(tail, at: block, into: &state, schedule: &schedule)
            }
        }
        return state.flatMap { word in withUnsafeBytes(of: word.bigEndian) { [UInt8]($0) } }
    }

    private static func compress(
        _ bytes: UnsafeRawBufferPointer, at block: Int, into state: inout [UInt32], schedule w: inout [UInt32]
    ) {
        func rotated(_ value: UInt32, _ count: UInt32) -> UInt32 { value >> count | value << (32 - count) }
        for i in 0..<16 {
            w[i] = UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: block + i * 4, as: UInt32.self))
        }
        for i in 16..<64 {
            let s0 = rotated(w[i - 15], 7) ^ rotated(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = rotated(w[i - 2], 17) ^ rotated(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }
        var (a, b, c, d) = (state[0], state[1], state[2], state[3])
        var (e, f, g, h) = (state[4], state[5], state[6], state[7])
        for i in 0..<64 {
            let s1 = rotated(e, 6) ^ rotated(e, 11) ^ rotated(e, 25)
            let choice = (e & f) ^ (~e & g)
            let first = h &+ s1 &+ choice &+ roundConstants[i] &+ w[i]
            let s0 = rotated(a, 2) ^ rotated(a, 13) ^ rotated(a, 22)
            let majority = (a & b) ^ (a & c) ^ (b & c)
            (h, g, f, e) = (g, f, e, d &+ first)
            (d, c, b, a) = (c, b, a, first &+ s0 &+ majority)
        }
        for (i, value) in [a, b, c, d, e, f, g, h].enumerated() { state[i] &+= value }
    }

    private static let roundConstants: [UInt32] = [
        0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1, 0x923f_82a4, 0xab1c_5ed5,
        0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3, 0x72be_5d74, 0x80de_b1fe, 0x9bdc_06a7, 0xc19b_f174,
        0xe49b_69c1, 0xefbe_4786, 0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f, 0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da,
        0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7, 0xc6e0_0bf3, 0xd5a7_9147, 0x06ca_6351, 0x1429_2967,
        0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc, 0x5338_0d13, 0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85,
        0xa2bf_e8a1, 0xa81a_664b, 0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070,
        0x19a4_c116, 0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a, 0x5b9c_ca4f, 0x682e_6ff3,
        0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208, 0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7, 0xc671_78f2,
    ]
}
