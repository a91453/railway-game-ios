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
    /// Decision 1678: the kept file's name; `nil` for one removed as soon
    /// as it was mapped (``write(_:in:)``).
    private let name: String?

    /// How many models it holds, in the pack's order.
    public var count: Int { ranges.count }
    /// Bytes of every model's vertices.
    public var byteCount: Int { data.count }

    private init(data: Data, ranges: [Range<Int>], name: String? = nil) {
        self.data = data
        self.ranges = ranges
        self.name = name
    }

    /// Decision 1678: where a kept file is and where each model's vertices
    /// are in it, which is all it takes to map it again
    /// (``kept(layout:in:)``) without the pack it was written from.
    public struct Layout: Codable, Equatable, Sendable {
        /// The file's name in its directory.
        public let name: String
        /// Each model's first byte, then the file's length: one more than
        /// there are models, starting at 0 and never falling.
        public let offsets: [Int]

        public init(name: String, offsets: [Int]) {
            self.name = name
            self.offsets = offsets
        }

        /// How many models it tells of.
        public var count: Int { max(0, offsets.count - 1) }
        /// The file's length in bytes.
        public var byteCount: Int { offsets.last ?? 0 }

        /// Each model's bytes; `nil` when the offsets are not a file's
        /// (they do not start at 0, fall, or cut a vertex in two) or the
        /// name is not one this writes (so nothing outside its directory
        /// is ever opened).
        var ranges: [Range<Int>]? {
            let stride = MemoryLayout<Map3DPackedVertex>.stride
            guard name.hasPrefix(Map3DModelVertexFile.prefix), name.hasSuffix(".bin"), !name.contains("/"), !name.contains(".."),
                  offsets.first == 0 else { return nil }
            var ranges: [Range<Int>] = []
            ranges.reserveCapacity(offsets.count - 1)
            for index in 1..<offsets.count {
                let lower = offsets[index - 1], upper = offsets[index]
                guard upper >= lower, (upper - lower) % stride == 0 else { return nil }
                ranges.append(lower..<upper)
            }
            return ranges
        }
    }

    /// Decision 1678: this file's layout, when it is kept.
    public var layout: Layout? {
        name.map { Layout(name: $0, offsets: ranges.map(\.lowerBound) + [ranges.last?.upperBound ?? 0]) }
    }

    /// Decision 1678: the file `layout` tells of, in `directory`, mapped
    /// without the pack it was written from; `nil` when it is not there,
    /// is not as long as `layout` says, or `layout` is not a file's.
    /// Nothing is written and nothing removed.
    public static func kept(layout: Layout, in directory: URL) -> Map3DModelVertexFile? {
        guard let ranges = layout.ranges else { return nil }
        return mapped(directory.appendingPathComponent(layout.name), ranges: ranges, name: layout.name)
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
        if let file = mapped(url, ranges: ranges, name: name) {
            removeLegacyAndOtherFiles(in: directory, keeping: name, using: manager)
            return file
        }
        // Not there, or not whole: whatever else of ours is here goes
        // (another version's pack, legacy 40 B pack, a file a crash left half written).
        removeLegacyAndOtherFiles(in: directory, keeping: nil, using: manager)
        let writing = directory.appendingPathComponent("\(prefix)\(UUID().uuidString).writing")
        defer { try? manager.removeItem(at: writing) }
        guard store(pack, at: writing) != nil, (try? manager.moveItem(at: writing, to: url)) != nil else { return nil }
        return mapped(url, ranges: ranges, name: name)
    }

    /// The kept file's name: every byte of every model in it, and how many
    /// vertices each has, so a pack that differs anywhere has another name.
    static func keptName(of pack: Map3DModelPack) -> String {
        var name = KeptName()
        for model in pack.models { name.add(model.vertices) }
        return name.name
    }

    /// Decision 1766: ``keptName(of:)`` worked out a model at a time, in
    /// the pack's order, so the name is known without every model's
    /// vertices being held at once (``Writer``).
    struct KeptName {
        private var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        private var total = 0

        /// The next model's vertices: how many bytes they are, then the
        /// bytes eight at a time (and any left over one at a time).
        ///
        /// Decision 2544: plain steps through the bytes, with no nested
        /// function and no range to walk. Optimized it is as fast either
        /// way; unoptimized (the tests' build) those two were most of the
        /// time it took to write a pack.
        mutating func add(_ vertices: [Map3DVertex]) {
            vertices.withUnsafeBytes { bytes in
                var hash = Self.mixed(self.hash, UInt64(bytes.count))
                if let base = bytes.baseAddress {
                    let words = bytes.count & ~7, prime = Self.prime
                    var at = 0
                    while at < words {
                        // ``mixed(_:_:)``, written out: a call a word is
                        // what made it slow.
                        hash ^= base.loadUnaligned(fromByteOffset: at, as: UInt64.self)
                        hash = (hash &<< 23 | hash &>> 41) &* prime
                        at &+= 8
                    }
                    while at < bytes.count {
                        hash = Self.mixed(hash, UInt64(bytes[at]))
                        at &+= 1
                    }
                }
                self.hash = hash
            }
            total += vertices.count * MemoryLayout<Map3DPackedVertex>.stride
        }

        private static let prime: UInt64 = 0x0000_0100_0000_01b3

        private static func mixed(_ hash: UInt64, _ word: UInt64) -> UInt64 {
            let hash = hash ^ word
            return (hash &<< 23 | hash &>> 41) &* prime
        }

        /// The name of the file of the models added so far.
        var name: String {
            var hash = self.hash
            hash ^= hash >> 33
            hash = hash &* 0xff51_afd7_ed55_8ccd
            hash ^= hash >> 33
            return "\(Map3DModelVertexFile.prefix)\(String(hash, radix: 16))-\(total).bin"
        }
    }

    /// Decision 2361: packs vertices and writes them a piece at a time, so
    /// a model's packed bytes are never all in memory, let alone twice
    /// (packed, then copied to be written). The bytes are the same.
    struct PackedPieces {
        /// The most vertices packed at once: 128 KB.
        static let most = 4_096
        /// Used again for every piece: always ``most`` long, each piece
        /// written over the last (decision 2544: appending a vertex at a
        /// time took twice as long in the tests' unoptimized build).
        private var piece = [Map3DPackedVertex](repeating: Map3DPackedVertex(Map3DVertex(.zero, normal: .up, color: 0)), count: most)

        /// Gives `vertices`' packed bytes to `write`, in order; how many
        /// there were. The bytes are only there while `write` runs.
        mutating func write(_ vertices: [Map3DVertex], to write: (UnsafeRawBufferPointer) throws -> Void) rethrows -> Int {
            let stride = MemoryLayout<Map3DPackedVertex>.stride
            try piece.withUnsafeMutableBufferPointer { piece in
                try vertices.withUnsafeBufferPointer { vertices in
                    // No vertices, nothing to write.
                    guard let to = piece.baseAddress, let from = vertices.baseAddress else { return }
                    var first = 0
                    while first < vertices.count {
                        let count = min(Self.most, vertices.count - first)
                        var index = 0
                        while index < count {
                            to[index] = Map3DPackedVertex(from[first &+ index])
                            index &+= 1
                        }
                        try write(UnsafeRawBufferPointer(start: to, count: count * stride))
                        first += count
                    }
                }
            }
            return vertices.count * stride
        }
    }

    fileprivate static let prefix = "map3d-models-p32-"
    private static let legacyPrefix = "map3d-models-"

    private static func removeLegacyAndOtherFiles(in directory: URL, keeping keptName: String?, using manager: FileManager) {
        for other in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
            where other != keptName && other.hasPrefix(legacyPrefix) {
            try? manager.removeItem(at: directory.appendingPathComponent(other))
        }
    }

    /// Decision 1766: the kept file (``kept(_:in:)``) written a model at a
    /// time, so a pack made in batches (``Map3DModelPack/batched(styles:in:groupsABatch:)``)
    /// never holds all its vertices at once: each model's are packed and
    /// written as they are handed over, in the pack's order, and the name
    /// (every byte's hash, ``KeptName``) is worked out as they go by. The
    /// file ``finish()`` gives is the one ``kept(_:in:)`` writes of the
    /// same models, byte for byte, under the same name.
    ///
    /// Whatever else of this type's is in the directory (another version's
    /// pack, a file a crash left half written) goes before the first byte
    /// is written, as ``kept(_:in:)`` does before it writes, so the old
    /// file and the new are never both on the disk. What is being written
    /// is under a name no layout opens until it is whole, and is removed
    /// if this is let go of unfinished.
    public final class Writer {
        private let directory: URL
        private let writing: URL
        private var handle: FileHandle?
        private var ranges: [Range<Int>] = []
        private var offset = 0
        private var name = KeptName()
        private var pieces = PackedPieces()

        /// How many models have been written.
        public var count: Int { ranges.count }

        /// `nil` when nothing can be written in `directory`.
        public init?(in directory: URL) {
            let manager = FileManager.default
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
            Map3DModelVertexFile.removeLegacyAndOtherFiles(in: directory, keeping: nil, using: manager)
            self.directory = directory
            writing = directory.appendingPathComponent("\(Map3DModelVertexFile.prefix)\(UUID().uuidString).writing")
            guard manager.createFile(atPath: writing.path, contents: nil), let handle = try? FileHandle(forWritingTo: writing) else {
                try? manager.removeItem(at: writing)
                return nil
            }
            self.handle = handle
        }

        deinit {
            guard let handle else { return }
            try? handle.close()
            try? FileManager.default.removeItem(at: writing)
        }

        /// The next model's vertices, packed and written; `false` when
        /// they cannot be (the disk is full, say), and then nothing more
        /// is written and ``finish()`` gives no file.
        @discardableResult
        public func append(_ vertices: [Map3DVertex]) -> Bool {
            guard let handle else { return false }
            let count: Int
            do {
                count = try pieces.write(vertices) { try handle.write(contentsOf: $0) }
            } catch {
                abandon()
                return false
            }
            name.add(vertices)
            ranges.append(offset ..< offset + count)
            offset += count
            return true
        }

        /// The file of the models written, on the disk under its name and
        /// mapped; `nil` when a write failed or it cannot be kept, and
        /// nothing half written is left behind.
        public func finish() -> Map3DModelVertexFile? {
            guard let handle else { return nil }
            do {
                try handle.synchronize()
                try handle.close()
            } catch {
                abandon()
                return nil
            }
            self.handle = nil
            let manager = FileManager.default
            defer { try? manager.removeItem(at: writing) }
            let name = name.name
            let url = directory.appendingPathComponent(name)
            try? manager.removeItem(at: url)
            guard (try? manager.moveItem(at: writing, to: url)) != nil else { return nil }
            return Map3DModelVertexFile.mapped(url, ranges: ranges, name: name)
        }

        private func abandon() {
            try? handle?.close()
            handle = nil
            try? FileManager.default.removeItem(at: writing)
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
        var pieces = PackedPieces()
        do {
            for model in pack.models {
                let count = try pieces.write(model.vertices) { try handle.write(contentsOf: $0) }
                ranges.append(offset ..< offset + count)
                offset += count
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
    private static func mapped(_ url: URL, ranges: [Range<Int>], name: String? = nil) -> Map3DModelVertexFile? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.count == ranges.last?.upperBound ?? 0 else {
            return nil
        }
        return Map3DModelVertexFile(data: data, ranges: ranges, name: name)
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

/// Decision 1678: what a launch keeps beside the mapped vertex files so
/// the next launch of the same build draws its models from them without
/// making the pack again. Before it, every launch made every model's
/// vertices (some 290 MB, on every core) only to work out the name of the
/// file an earlier launch had already written
/// (``Map3DModelVertexFile/keptName(of:)`` reads every byte).
///
/// It holds what the app keeps once the vertices are in the files: the
/// pack without them (``Map3DModelPack/Slim``: names, vertex counts,
/// bounds, lamps, door rigs), where each model's vertices are in
/// the models' file and each door mesh's in the doors' file, the glass
/// the transparent pass sorts, the glow spots and the closed models.
///
/// Trusted only when all of these hold (``restore(build:in:)``), else the
/// launch makes the pack as before and writes a new one:
/// - its ``version`` is ``currentVersion`` (raised whenever what is kept,
///   or how the vertices are packed, changes);
/// - its ``build`` is the running app's: another build may make other
///   models, and the name the file was kept under (its content's hash)
///   cannot be checked without making them;
/// - each file is there and exactly as long as its layout says, and each
///   model's bytes are its vertex count's.
public struct Map3DModelManifest: Codable, Sendable {
    /// What this build writes and reads. 2: the pack is kept without the
    /// cab cars' signs (decision 2352).
    public static let currentVersion = 2
    /// The manifest's name in the models' directory. Not one
    /// ``Map3DModelVertexFile`` removes as another pack's file.
    public static let fileName = "map3d-manifest.plist"
    /// The models' and the doors' directories in the app's caches.
    public static let modelsDirectory = "Map3DModels"
    public static let doorsDirectory = "Map3DDoors"

    public var version: Int
    public var build: String
    public var models: Map3DModelVertexFile.Layout
    /// The doors' file, when the pack has door rigs.
    public var doors: Map3DModelVertexFile.Layout?
    /// Each model with a door rig's place in the doors' file.
    public var doorSlots: [Int: Int]
    public var pack: Map3DModelPack.Slim
    public var glass: Map3DTransparentGlass.Cache
    public var glows: Map3DGlow.Table
    public var closedCCW: [Int]

    /// What a manifest gives back: all the app draws its models with.
    public struct Restored: Sendable {
        public let pack: Map3DModelPack
        public let file: Map3DModelVertexFile
        public let doors: Map3DModelPack.DoorFile?
        public let glass: Map3DTransparentGlass.Cache
        public let glows: Map3DGlow.Table
        public let closedCCW: Set<Int>
    }

    static func location(in caches: URL) -> URL {
        caches.appendingPathComponent(modelsDirectory, isDirectory: true).appendingPathComponent(fileName)
    }

    /// Keeps the manifest of `pack` (already without its vertices), whose
    /// vertices are in `file` and whose door meshes are in `doors`, for
    /// `build`. `false` when it cannot be (a file that is not kept, door
    /// rigs with no file, a full disk): the next launch then makes the
    /// pack as before. Whatever manifest was there is gone either way.
    @discardableResult
    public static func save(build: String, pack: Map3DModelPack, file: Map3DModelVertexFile, doors: Map3DModelPack.DoorFile?,
                            glass: Map3DTransparentGlass.Cache, glows: Map3DGlow.Table, closedCCW: Set<Int>, in caches: URL) -> Bool {
        let url = location(in: caches)
        try? FileManager.default.removeItem(at: url)
        let slim = pack.slim
        guard let models = file.layout, models.count == slim.models.count else { return false }
        let doorLayout = doors?.file.layout
        guard doors == nil ? slim.doorRigs.isEmpty : doorLayout != nil else { return false }
        let manifest = Map3DModelManifest(version: currentVersion, build: build, models: models, doors: doorLayout,
                                          doorSlots: doors?.slots ?? [:], pack: slim, glass: glass, glows: glows,
                                          closedCCW: closedCCW.sorted())
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(manifest) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// The models an earlier launch of `build` kept in `caches`, mapped
    /// from its files without making the pack; `nil` when there is no
    /// manifest or it cannot be trusted (see the type's own words), and
    /// then the manifest is removed.
    public static func restore(build: String, in caches: URL) -> Restored? {
        let url = location(in: caches)
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let manifest = try? PropertyListDecoder().decode(Map3DModelManifest.self, from: data),
              let restored = manifest.restored(build: build, in: caches) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return restored
    }

    func restored(build: String, in caches: URL) -> Restored? {
        guard version == Self.currentVersion, self.build == build else { return nil }
        let stride = MemoryLayout<Map3DPackedVertex>.stride
        // Each model's bytes are its vertex count's.
        guard let ranges = models.ranges, ranges.count == pack.models.count,
              zip(ranges, pack.models).allSatisfy({ $0.count == $1.vertexCount * stride }),
              glows.first.count == pack.models.count, glows.count.count == pack.models.count,
              closedCCW.allSatisfy({ pack.models.indices.contains($0) }),
              let file = Map3DModelVertexFile.kept(layout: models, in: caches.appendingPathComponent(Self.modelsDirectory, isDirectory: true))
        else { return nil }
        var doorFile: Map3DModelPack.DoorFile?
        if let doors {
            guard let ranges = doors.ranges, Set(doorSlots.keys) == Set(pack.doorRigs.keys),
                  doorSlots.allSatisfy({ model, slot in
                      ranges.indices.contains(slot) && ranges[slot].count == (pack.doorRigs[model]?.mesh.vertexCount ?? -1) * stride
                  }),
                  let mapped = Map3DModelVertexFile.kept(layout: doors, in: caches.appendingPathComponent(Self.doorsDirectory, isDirectory: true))
            else { return nil }
            doorFile = Map3DModelPack.DoorFile(file: mapped, slots: doorSlots)
        } else if !pack.doorRigs.isEmpty || !doorSlots.isEmpty {
            return nil
        }
        return Restored(pack: Map3DModelPack(slim: pack), file: file, doors: doorFile, glass: glass, glows: glows, closedCCW: Set(closedCCW))
    }
}
