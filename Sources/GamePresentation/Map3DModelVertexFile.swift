import Foundation

/// Decision 750: the model pack's vertices (``Map3DModelPack``, some 287 MB
/// on the heaviest save's iPhone) written once to a file the system maps,
/// so the app can put on the GPU only the models a game draws, each the
/// first time it is drawn (a train bought later too), and hold the rest
/// nowhere in its own memory: a mapped file's pages are the file's, read
/// in as they are touched and let go of by the system, not the app's.
///
/// ``write(_:in:)`` removes the file as soon as it is mapped: the mapping
/// keeps its bytes for as long as this lives. Decision 1063: the app
/// keeps it instead (``kept(_:in:)``), so it is written once, not at
/// every launch.
/// Each model's vertices are its bytes as the GPU reads them
/// (``Map3DPackedVertex``, 32 bytes each), one model after another.
public final class Map3DModelVertexFile: @unchecked Sendable {
    private let data: Data
    private let ranges: [Range<Int>]

    /// How many models it holds, in the pack's order.
    public var count: Int { ranges.count }
    /// Bytes of every model's vertices.
    public var byteCount: Int { data.count }

    private init(data: Data, ranges: [Range<Int>]) {
        self.data = data
        self.ranges = ranges
    }

    /// Writes `pack`'s vertices to a new file in `directory`, maps it and
    /// removes it; `nil` when it cannot be written or mapped (the disk is
    /// full, say), and nothing is left behind.
    public static func write(_ pack: Map3DModelPack, in directory: URL) -> Map3DModelVertexFile? {
        let url = directory.appendingPathComponent("\(prefix)\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let ranges = store(pack, at: url) else { return nil }
        return mapped(url, ranges: ranges)
    }

    /// Decision 1063: the same file, kept in `directory` (the app's
    /// caches) under a name made from what is in it, so the next launch
    /// maps the file this one wrote and writes nothing: writing the whole
    /// pack at every launch was some 290 MB a time, and the system counts
    /// what an app writes in a day. A file of another pack (an older
    /// version's) is removed. `nil` when it cannot be written or mapped,
    /// and nothing half written is left behind.
    public static func kept(_ pack: Map3DModelPack, in directory: URL) -> Map3DModelVertexFile? {
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(pack.models.count)
        var offset = 0
        for model in pack.models {
            let count = model.vertices.count * MemoryLayout<Map3DPackedVertex>.stride
            ranges.append(offset ..< offset + count)
            offset += count
        }
        let name = keptName(of: pack)
        let url = directory.appendingPathComponent(name)
        if let file = mapped(url, ranges: ranges) {
            removeLegacyAndOtherFiles(in: directory, keeping: name, using: manager)
            return file
        }
        // Not there, or not whole: whatever else of ours is here goes
        // (another version's pack, legacy 40 B pack, a file a crash left half written).
        removeLegacyAndOtherFiles(in: directory, keeping: nil, using: manager)
        let writing = directory.appendingPathComponent("\(prefix)\(UUID().uuidString).writing")
        defer { try? manager.removeItem(at: writing) }
        guard store(pack, at: writing) != nil, (try? manager.moveItem(at: writing, to: url)) != nil else { return nil }
        return mapped(url, ranges: ranges)
    }

    /// The kept file's name: every byte of every model in it, and how many
    /// vertices each has, so a pack that differs anywhere has another name.
    static func keptName(of pack: Map3DModelPack) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ word: UInt64) {
            hash ^= word
            hash = (hash << 23 | hash >> 41) &* 0x0000_0100_0000_01b3
        }
        var total = 0
        for model in pack.models {
            model.vertices.withUnsafeBytes { bytes in
                mix(UInt64(bytes.count))
                let words = bytes.count / 8
                for word in 0 ..< words { mix(bytes.loadUnaligned(fromByteOffset: word * 8, as: UInt64.self)) }
                for index in words * 8 ..< bytes.count { mix(UInt64(bytes[index])) }
                total += model.vertices.count * MemoryLayout<Map3DPackedVertex>.stride
            }
        }
        hash ^= hash >> 33
        hash = hash &* 0xff51_afd7_ed55_8ccd
        hash ^= hash >> 33
        return "\(prefix)\(String(hash, radix: 16))-\(total).bin"
    }

    private static let prefix = "map3d-models-p32-"
    private static let legacyPrefix = "map3d-models-"

    private static func removeLegacyAndOtherFiles(in directory: URL, keeping keptName: String?, using manager: FileManager) {
        for other in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
            where other != keptName && other.hasPrefix(legacyPrefix) {
            try? manager.removeItem(at: directory.appendingPathComponent(other))
        }
    }

    /// `pack`'s packed 32-byte vertices written to `url`, one model after another,
    /// and on the disk before this returns; where each model's are, or `nil`.
    private static func store(_ pack: Map3DModelPack, at url: URL) -> [Range<Int>]? {
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else { return nil }
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(pack.models.count)
        var offset = 0
        do {
            for model in pack.models {
                let packed = Map3DPackedVertex.pack(model.vertices)
                let bytes = packed.withUnsafeBytes { Data($0) }
                try handle.write(contentsOf: bytes)
                ranges.append(offset ..< offset + bytes.count)
                offset += bytes.count
            }
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            return nil
        }
        return ranges
    }

    /// The file at `url` mapped, when it is as long as `ranges` say.
    private static func mapped(_ url: URL, ranges: [Range<Int>]) -> Map3DModelVertexFile? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.count == ranges.last?.upperBound ?? 0 else {
            return nil
        }
        return Map3DModelVertexFile(data: data, ranges: ranges)
    }

    /// The bytes of model `index`'s vertices, for as long as `body` runs.
    public func withBytes<Result>(of index: Int, _ body: (UnsafeRawBufferPointer) throws -> Result) rethrows -> Result {
        let range = ranges[index]
        return try data.withUnsafeBytes { all in
            try body(UnsafeRawBufferPointer(rebasing: all[range]))
        }
    }

    /// Model `index`'s unpacked vertices, read back (the tests compare them).
    public func vertices(of index: Int) -> [Map3DVertex] {
        withBytes(of: index) { bytes in
            let stride = MemoryLayout<Map3DPackedVertex>.stride
            let count = bytes.count / stride
            return (0 ..< count).map {
                bytes.loadUnaligned(fromByteOffset: $0 * stride, as: Map3DPackedVertex.self).unpacked
            }
        }
    }
}
