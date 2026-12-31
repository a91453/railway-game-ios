// Decision 1785 / 1787: the Taiwan extra-layers pack (`mappack-taiwan-plus`) at
// run time. A pack is a folder: `pack.json` (its id, format version, and
// each file's size and SHA-256), the detached Ed25519 signature of that
// `pack.json` (`pack.sig`), and up to five `TWX1` containers of decisions
// 1573 and 1787, one a layer (with L5 `roads-lod.twx` optional for backward
// compatibility with four-layer packs). ``PrivateMapPack/load(from:signature:trustedKeys:expectedFormatVersion:)``
// takes it whole or not at all: any check that fails leaves every layer
// empty with a short clue, and nothing throws. ``TaiwanOverlayPackStore``
// keeps what was loaded and whether the player turned it on (off by
// default); every reader answers empty while it is off, so the map is
// drawn bit for bit as without a pack.

import Foundation

/// Decision 1785: an optional pack of extra layers for a map, apart from
/// ``OverseasMap`` (no save, map picker or flight reads it).
public enum ExtraMapPack: String, CaseIterable, Hashable, Sendable {
    case taiwanPlus = "taiwan-plus"

    /// Its asset pack ID on App Store Connect (`mappack-<folder>`).
    public var assetPackID: String { "mappack-" + folder }

    /// The folder its files are downloaded to.
    public var folder: String { rawValue }

    /// Decision 2074: its folder in the downloaded assets, laid out as a
    /// city's (``OverseasMap/assetPackFolderPath``).
    public var assetPackFolderPath: String { "MapPacks/" + folder }

    /// The map it adds to (``Map3DLandmarkRegistration/map``).
    public var map: String { "taiwan" }
}

/// Decision 1785: an extra pack's `pack.json`.
public struct PrivateMapPackManifest: Codable, Equatable, Sendable {
    /// ``ExtraMapPack``'s raw value.
    public var id: String
    public var formatVersion: Int
    /// When it was built (shown in a clue only).
    public var built: String
    /// Each file's size in bytes, by name.
    public var bytes: [String: Int64]
    /// Each file's SHA-256, 64 lowercase hexadecimal digits, by name.
    public var sha256: [String: String]
    /// How many records each layer holds, by file name (for a clue only).
    public var records: [String: Int]
    /// Decision 1787: optional L5 road LOD layer filename (must be
    /// ``PrivateMapPack/roadLODFile`` when present; omitted in legacy 4-layer packs).
    public var roadLOD: String?

    public init(id: String, formatVersion: Int, built: String, bytes: [String: Int64], sha256: [String: String],
                records: [String: Int] = [:], roadLOD: String? = nil) {
        self.id = id
        self.formatVersion = formatVersion
        self.built = built
        self.bytes = bytes
        self.sha256 = sha256
        self.records = records
        self.roadLOD = roadLOD
    }
}

/// Decision 1785: an extra pack read from its folder and checked.
public struct PrivateMapPack: Equatable, Sendable {
    /// Decision 1787: whitelisted filename for the optional L5 road LOD container.
    public static let roadLODFile = "roads-lod.twx"

    /// The file of each layer in the pack's folder.
    public static let layerFiles: [(name: String, layer: TaiwanOverlayLayer)] = [
        ("heights.twx", .heights),
        ("meshes-rail-corridor.twx", .railCorridor),
        ("meshes-city.twx", .cityLandmarks),
        ("names.twx", .placeNames),
        (roadLODFile, .roadLOD),
    ]
    public static let manifestFile = "pack.json"
    public static let signatureFile = "pack.sig"
    /// A `pack.json` larger than this is refused unread.
    public static let maximumManifestBytes = 1024 * 1024
    /// A `pack.sig` larger than this is refused unread (Ed25519 is 64 B),
    /// and so is a layer's own `<name>.sig`.
    public static let maximumSignatureBytes = 1024
    /// Decision 1851: the most bytes a `pack.json` may list in all: every
    /// layer at ``TaiwanOverlaySpec/maximumBytes`` and room to spare.
    public static let maximumPackBytes = 64 * 1024 * 1024

    /// The checked `pack.json`, `nil` when refused.
    public let manifest: PrivateMapPackManifest?
    /// The layers read; all empty, with a clue, when refused.
    public let overlay: TaiwanOverlayPackStore.LoadedOverlay

    /// Why it was refused, or `nil` when it loaded.
    public var clue: String? { overlay.clue }

    static func refused(_ clue: String) -> PrivateMapPack {
        PrivateMapPack(manifest: nil, overlay: TaiwanOverlayPackStore.LoadedOverlay(clue: clue))
    }

    /// Reads the pack at `root`: `pack.json` signed by one of
    /// `trustedKeys` (with `signature`, or `pack.sig` beside it when
    /// `nil`), of ``ExtraMapPack/taiwanPlus`` and `expectedFormatVersion`;
    /// every file it lists at exactly its size and SHA-256; then each
    /// layer's container (one with a `<name>.sig` of its own checked
    /// against `trustedKeys` too). A layer the pack does not have is empty.
    /// Any failure gives the empty pack and its clue.
    public static func load(from root: URL, signature: Data? = nil,
                            trustedKeys: [[UInt8]] = TaiwanOverlayReader.trustedKeys,
                            expectedFormatVersion: Int = 1) -> PrivateMapPack {
        let manifestBytes: [UInt8]
        switch bytes(of: root.appendingPathComponent(manifestFile), limit: maximumManifestBytes) {
        case .success(let bytes): manifestBytes = bytes
        case .failure(let problem): return refused("pack.json: \(problem.clue)")
        }
        let signatureBytes: [UInt8]
        if let signature {
            guard signature.count <= maximumSignatureBytes else { return refused("pack.json: bad signature") }
            signatureBytes = [UInt8](signature)
        } else {
            switch bytes(of: root.appendingPathComponent(signatureFile), limit: maximumSignatureBytes) {
            case .success(let bytes): signatureBytes = bytes
            case .failure(.tooLarge): return refused("pack.json: bad signature")
            case .failure(let problem): return refused("pack.sig: \(problem.clue)")
            }
        }
        guard !trustedKeys.isEmpty else { return refused("pack.json: no trusted key") }
        guard trustedKeys.contains(where: { key in
            TaiwanOverlayCrypto.ed25519Verify(signature: signatureBytes, message: manifestBytes, publicKey: key)
        }) else { return refused("pack.json: bad signature") }
        return load(signedManifest: manifestBytes, from: root, trustedKeys: trustedKeys,
                    expectedFormatVersion: expectedFormatVersion)
    }

    /// The rest of ``load(from:signature:trustedKeys:expectedFormatVersion:)``,
    /// once the signature of `signedManifest` holds. Internal for the same
    /// reason as the reader's unsigned entry (decision 1596): the app
    /// reaches it only through the signed one, tests with `@testable import`.
    ///
    /// Decision 1851: one file's bytes are in memory at a time. A layer is
    /// read as soon as its file is checked and its bytes let go; what the
    /// reading found wrong is told only after every listed file has passed,
    /// so the clue is the one a whole check first would give.
    static func load(signedManifest manifestBytes: [UInt8], from root: URL, trustedKeys: [[UInt8]],
                     expectedFormatVersion: Int = 1) -> PrivateMapPack {
        guard let manifest = try? JSONDecoder().decode(PrivateMapPackManifest.self, from: Data(manifestBytes)) else {
            return refused("pack.json: not a pack manifest")
        }
        guard manifest.id == ExtraMapPack.taiwanPlus.rawValue else { return refused("pack.json: id \(manifest.id)") }
        guard manifest.formatVersion == expectedFormatVersion else {
            return refused("pack.json: format \(manifest.formatVersion), not \(expectedFormatVersion)")
        }
        guard Set(manifest.bytes.keys) == Set(manifest.sha256.keys) else {
            return refused("pack.json: sizes and hashes list different files")
        }
        // A size out of range is refused by name below.
        let sizes = manifest.bytes.values.filter { size in (0...Int64(TaiwanOverlaySpec.maximumBytes)).contains(size) }
        guard sizes.reduce(0, +) <= Int64(maximumPackBytes) else { return refused("pack.json: files too large in all") }

        var listedSignatures: [String: Result<[UInt8], Refusal>] = [:]
        /// A layer's own signature: the listed one once checked, else the
        /// one beside its file; `nil` when it has none. One too large or
        /// unreadable is empty, which no key signs, not a missing one.
        func ownSignature(of name: String) throws(Refusal) -> [UInt8]? {
            let signatureName = name + ".sig"
            if manifest.bytes[signatureName] != nil {
                let found = listedSignatures[signatureName] ?? listed(signatureName, in: manifest, root: root)
                    .map { bytes in bytes.count <= maximumSignatureBytes ? bytes : [] }
                listedSignatures[signatureName] = found
                return try found.get()
            }
            switch bytes(of: root.appendingPathComponent(signatureName), limit: maximumSignatureBytes) {
            case .success(let bytes): return bytes
            case .failure(.missing): return nil
            case .failure: return []
            }
        }

        let layers = Dictionary(uniqueKeysWithValues: layerFiles.map { file in (file.name, file.layer) })
        var read: [String: Result<TaiwanOverlayPack, Refusal>] = [:]
        for name in manifest.bytes.keys.sorted() {
            // A signature is read with its layer, whose name sorts first.
            if let signature = listedSignatures[name] {
                if case .failure(let refusal) = signature { return refused(refusal.clue) }
                continue
            }
            do throws(Refusal) {
                let bytes = try listed(name, in: manifest, root: root).get()
                guard let layer = layers[name] else { continue }
                read[name] = Result { () throws(Refusal) in
                    try container(bytes, name: name, layer: layer, signature: try ownSignature(of: name), trustedKeys: trustedKeys)
                }
            } catch {
                return refused(error.clue)
            }
        }

        do throws(Refusal) {
            if let declaredRoadLOD = manifest.roadLOD {
                guard isPlainName(declaredRoadLOD), declaredRoadLOD == Self.roadLODFile else {
                    throw Refusal(clue: "\(declaredRoadLOD): not a pack file name")
                }
                let hasSignature = try ownSignature(of: declaredRoadLOD) != nil
                guard read[declaredRoadLOD] != nil || hasSignature else { throw Refusal(clue: "\(declaredRoadLOD): missing") }
            }

            var overlay = TaiwanOverlayPackStore.LoadedOverlay()
            for (name, layer) in layerFiles {
                let pack: TaiwanOverlayPack
                if let listed = read.removeValue(forKey: name) {
                    pack = try listed.get()
                } else if let signature = try ownSignature(of: name) {
                    // Signed on its own: its signature decides.
                    switch bytes(of: root.appendingPathComponent(name), limit: TaiwanOverlaySpec.maximumBytes) {
                    case .success(let bytes):
                        pack = try container(bytes, name: name, layer: layer, signature: signature, trustedKeys: trustedKeys)
                    case .failure(let problem):
                        throw Refusal(clue: "\(name): \(problem.clue)")
                    }
                } else {
                    // Not in the pack: the layer is empty. A file pack.json
                    // does not list and no signature covers is not read.
                    continue
                }
                switch pack {
                case .heights(let heights): overlay.heights = heights
                case .railCorridor(let meshes): overlay.railCorridor = meshes
                case .cityLandmarks(let meshes): overlay.cityLandmarks = meshes
                case .placeNames(let places): overlay.placeNames = places
                case .roadLOD(let segments): overlay.roadLOD = segments
                }
            }
            return PrivateMapPack(manifest: manifest, overlay: overlay)
        } catch {
            return refused(error.clue)
        }
    }

    /// Why a pack is refused.
    private struct Refusal: Error {
        let clue: String
    }

    /// The bytes of a file `manifest` lists, at exactly its size and hash.
    private static func listed(_ name: String, in manifest: PrivateMapPackManifest, root: URL) -> Result<[UInt8], Refusal> {
        func refusal(_ why: String) -> Result<[UInt8], Refusal> { .failure(Refusal(clue: "\(name): \(why)")) }
        guard isPlainName(name), name != manifestFile, name != signatureFile else { return refusal("not a pack file name") }
        let size = manifest.bytes[name] ?? -1
        guard let hash = manifest.sha256[name], isHash(hash) else { return refusal("bad hash in pack.json") }
        guard (0...Int64(TaiwanOverlaySpec.maximumBytes)).contains(size) else { return refusal("too large") }
        let url = root.appendingPathComponent(name)
        guard let found = Self.size(of: url) else { return refusal("missing") }
        guard found == size else { return refusal("\(found) bytes, not \(size)") }
        guard case .success(let bytes) = bytes(of: url, limit: Int(size)), bytes.count == Int(size) else { return refusal("unreadable") }
        guard hex(TaiwanOverlayCrypto.sha256(bytes)) == hash else { return refusal("bad sha256") }
        return .success(bytes)
    }

    /// One layer's container: by its own signature when it has one, else
    /// vouched for by the signed `pack.json`'s hash, checked before this
    /// (internal reader per decision 1596, reached only post-verify).
    private static func container(_ bytes: [UInt8], name: String, layer: TaiwanOverlayLayer, signature: [UInt8]?,
                                  trustedKeys: [[UInt8]]) throws(Refusal) -> TaiwanOverlayPack {
        do {
            if let signature {
                return try TaiwanOverlayReader.read(bytes, signature: signature, trustedKeys: trustedKeys, expecting: layer)
            }
            return try TaiwanOverlayReader.read(bytes, expecting: layer)
        } catch let error as TaiwanOverlayError {
            throw Refusal(clue: "\(name): \(error)")
        } catch {
            throw Refusal(clue: "\(name): unreadable")
        }
    }

    private static func size(of url: URL) -> Int64? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.size] as? NSNumber)?.int64Value
    }

    /// Why a file's bytes were not read.
    enum FileProblem: Error, Equatable {
        case missing, tooLarge, unreadable

        var clue: String {
            switch self {
            case .missing: "missing"
            case .tooLarge: "too large"
            case .unreadable: "unreadable"
            }
        }
    }

    /// Decision 1851: a file's bytes, at most `limit`. A larger one is
    /// refused unread; one that grows while it is read is let go at
    /// `limit`. Read piece by piece into one buffer rather than mapped, so
    /// there is no second copy and a file cut short meanwhile cannot trap.
    static func bytes(of url: URL, limit: Int) -> Result<[UInt8], FileProblem> {
        guard let found = size(of: url) else { return .failure(.missing) }
        guard found <= Int64(limit) else { return .failure(.tooLarge) }
        guard let stream = InputStream(url: url) else { return .failure(.unreadable) }
        stream.open()
        defer { stream.close() }
        var out: [UInt8] = []
        out.reserveCapacity(Int(found))
        var piece = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&piece, maxLength: piece.count)
            guard count >= 0 else { return .failure(.unreadable) }
            guard count > 0 else { return .success(out) }
            guard count <= limit - out.count else { return .failure(.tooLarge) }
            out.append(contentsOf: piece[0..<count])
        }
    }

    /// A name in the pack's own folder: no folder, no parent, nothing hidden.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && !name.unicodeScalars.contains { scalar in scalar.value < 0x20 || scalar.value == 0x7F }
    }

    static func isHash(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { byte in (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte) }
    }

    static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0xF)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// Decision 1785: the loaded Taiwan pack and the player's switch for it,
/// shared by the scene builder and the place names. Off by default, and
/// every reader answers empty while off.
public enum TaiwanOverlayPackStore {
    /// The five layers of a loaded pack (L5 `roadLOD` is optional).
    public struct LoadedOverlay: Equatable, Sendable {
        public var heights: TaiwanOverlayHeights?
        public var railCorridor: [TaiwanOverlayMesh]
        public var cityLandmarks: [TaiwanOverlayMesh]
        public var placeNames: [TaiwanOverlayPlace]
        public var roadLOD: [TaiwanOverlayRoadSegment]
        /// Why the pack was refused, `nil` when it loaded.
        public var clue: String?

        public init(heights: TaiwanOverlayHeights? = nil, railCorridor: [TaiwanOverlayMesh] = [],
                    cityLandmarks: [TaiwanOverlayMesh] = [], placeNames: [TaiwanOverlayPlace] = [],
                    roadLOD: [TaiwanOverlayRoadSegment] = [], clue: String? = nil) {
            self.heights = heights
            self.railCorridor = railCorridor
            self.cityLandmarks = cityLandmarks
            self.placeNames = placeNames
            self.roadLOD = roadLOD
            self.clue = clue
        }

        public var isEmpty: Bool {
            (heights?.keys.isEmpty ?? true) && railCorridor.isEmpty && cityLandmarks.isEmpty
                && placeNames.isEmpty && roadLOD.isEmpty
        }
    }

    /// The most pack landmarks a map takes, and the most near triangles
    /// all of them and any one of them hold: meshes past these are left
    /// out, in record order (L2 before L3), so a pack never takes the
    /// scene past the landmarks' budget (decision 1018's continuation).
    public static let maximumLandmarks = 2_048
    public static let maximumTrianglesPerLandmark = 12_000
    public static let maximumNearTriangles = 400_000
    /// Decision 1787: upper bound on triangles emitted by L5 road LOD overlay
    /// per 3D scene so dense urban road layers never blow the GPU triangle budget.
    public static let maximumRoadLODTrianglesPerScene = 60_000

    /// Decision 1787: lightweight per-tier spatial index prebuilt outside the lock.
    struct RoadLODIndex: Sendable {
        struct Entry: Sendable {
            let segment: TaiwanOverlayRoadSegment
            let minLatE6: Int32
            let maxLatE6: Int32
            let minLonE6: Int32
            let maxLonE6: Int32
            let minimumTriangles: Int
        }

        struct TierBucket: Sendable {
            let entries: [Entry]
            let cells: [Int64: [Int]]
            let overflow: [Int]
            let minRow: Int
            let maxRow: Int
            let minCol: Int
            let maxCol: Int

            var isEmpty: Bool { entries.isEmpty }
        }

        /// Spatial grid cell size in 1e-6 degrees (0.05° ≈ 5.5 km).
        private static let cellStepE6: Int32 = 50_000
        /// Segments spanning more cells than this are placed in `overflow` to cap index build time.
        private static let maximumCellsPerSegment = 256
        /// Decision 1851: the most cell entries of a whole index (8 B each).
        /// A 12 MiB file of long segments could ask for 128 million; past
        /// this the rest go to `overflow`, where a query finds the same.
        static let maximumCellReferences = 2_000_000

        let buckets: [TaiwanOverlayRoadLODTier: TierBucket]
        let isEmpty: Bool

        /// How many cell entries it holds.
        var cellReferences: Int {
            buckets.values.reduce(0) { sum, bucket in sum + bucket.cells.values.reduce(0) { $0 + $1.count } }
        }

        static let empty = RoadLODIndex(buckets: [:], isEmpty: true)

        private static func cellCoord(_ valueE6: Int32) -> Int {
            Int(floor(Double(valueE6) / Double(cellStepE6)))
        }

        private static func cellKey(row: Int, col: Int) -> Int64 {
            Int64(row) << 32 | Int64(UInt32(truncatingIfNeeded: col))
        }

        static func minimumTriangles(for segment: TaiwanOverlayRoadSegment) -> Int {
            let legs = max(1, segment.points.count - 1)
            let trianglesPerLeg = segment.roadClass.rawValue <= TaiwanOverlayRoadClass.provincialHighway.rawValue ? 4 : 2
            return legs * trianglesPerLeg
        }

        init(buckets: [TaiwanOverlayRoadLODTier: TierBucket], isEmpty: Bool) {
            self.buckets = buckets
            self.isEmpty = isEmpty
        }

        init(_ segments: [TaiwanOverlayRoadSegment], maximumCellReferences: Int = Self.maximumCellReferences) {
            guard !segments.isEmpty else {
                self = .empty
                return
            }
            var grouped: [TaiwanOverlayRoadLODTier: [Entry]] = [:]
            for segment in segments {
                guard segment.points.count >= TaiwanOverlaySpec.minimumRoadVertices,
                      let box = segment.boundsE6 else { continue }
                let entry = Entry(
                    segment: segment,
                    minLatE6: box.minLatitudeE6, maxLatE6: box.maxLatitudeE6,
                    minLonE6: box.minLongitudeE6, maxLonE6: box.maxLongitudeE6,
                    minimumTriangles: Self.minimumTriangles(for: segment)
                )
                grouped[segment.lodTier, default: []].append(entry)
            }
            var built: [TaiwanOverlayRoadLODTier: TierBucket] = [:]
            var references = 0
            // The coarsest first, so what is indexed does not vary by run.
            for (tier, unsorted) in grouped.sorted(by: { $0.key > $1.key }) where !unsorted.isEmpty {
                let entries = unsorted.sorted { lhs, rhs in
                    if lhs.segment.roadClass != rhs.segment.roadClass {
                        return lhs.segment.roadClass < rhs.segment.roadClass
                    }
                    return lhs.segment.recordID < rhs.segment.recordID
                }
                var cells: [Int64: [Int]] = [:]
                var overflow: [Int] = []
                var globalMinRow = Int.max, globalMaxRow = Int.min
                var globalMinCol = Int.max, globalMaxCol = Int.min
                for (index, entry) in entries.enumerated() {
                    let r0 = Self.cellCoord(entry.minLatE6), r1 = Self.cellCoord(entry.maxLatE6)
                    let c0 = Self.cellCoord(entry.minLonE6), c1 = Self.cellCoord(entry.maxLonE6)
                    if r0 < globalMinRow { globalMinRow = r0 }
                    if r1 > globalMaxRow { globalMaxRow = r1 }
                    if c0 < globalMinCol { globalMinCol = c0 }
                    if c1 > globalMaxCol { globalMaxCol = c1 }
                    let span = (r1 - r0 + 1) * (c1 - c0 + 1)
                    if span > Self.maximumCellsPerSegment || references + span > maximumCellReferences {
                        overflow.append(index)
                    } else {
                        references += span
                        for row in r0...r1 {
                            for col in c0...c1 {
                                cells[Self.cellKey(row: row, col: col), default: []].append(index)
                            }
                        }
                    }
                }
                built[tier] = TierBucket(
                    entries: entries, cells: cells, overflow: overflow,
                    minRow: globalMinRow, maxRow: globalMaxRow,
                    minCol: globalMinCol, maxCol: globalMaxCol
                )
            }
            self.buckets = built
            self.isEmpty = built.isEmpty
        }

        func query(in bounds: TaiwanOverlayGeoBounds, tiers: Set<TaiwanOverlayRoadLODTier>,
                   triangleBudget: Int) -> [TaiwanOverlayRoadSegment] {
            guard !isEmpty, !tiers.isEmpty, triangleBudget > 0 else { return [] }
            let qMinLat = bounds.minLatitudeE6, qMaxLat = bounds.maxLatitudeE6
            let qMinLon = bounds.minLongitudeE6, qMaxLon = bounds.maxLongitudeE6
            let qR0 = Self.cellCoord(qMinLat), qR1 = Self.cellCoord(qMaxLat)
            let qC0 = Self.cellCoord(qMinLon), qC1 = Self.cellCoord(qMaxLon)

            // Coarsest / highest-priority backbone tiers first (L4 -> L3 -> L2 -> L1).
            let orderedTiers: [TaiwanOverlayRoadLODTier] = [.island, .regional, .urban, .detail].filter { tiers.contains($0) }
            var result: [TaiwanOverlayRoadSegment] = []
            var spentTriangles = 0

            for tier in orderedTiers {
                guard let bucket = buckets[tier], !bucket.isEmpty else { continue }
                let r0 = max(qR0, bucket.minRow), r1 = min(qR1, bucket.maxRow)
                let c0 = max(qC0, bucket.minCol), c1 = min(qC1, bucket.maxCol)
                guard r0 <= r1, c0 <= c1 else { continue }

                let cellSpan = (r1 - r0 + 1) * (c1 - c0 + 1)
                if cellSpan >= bucket.entries.count {
                    for entry in bucket.entries {
                        guard entry.maxLatE6 >= qMinLat, entry.minLatE6 <= qMaxLat,
                              entry.maxLonE6 >= qMinLon, entry.minLonE6 <= qMaxLon else { continue }
                        guard spentTriangles + entry.minimumTriangles <= triangleBudget else { continue }
                        spentTriangles += entry.minimumTriangles
                        result.append(entry.segment)
                        if spentTriangles + 2 > triangleBudget { return result }
                    }
                } else {
                    var matched: Set<Int> = []
                    for row in r0...r1 {
                        for col in c0...c1 {
                            guard let list = bucket.cells[Self.cellKey(row: row, col: col)] else { continue }
                            for index in list { matched.insert(index) }
                        }
                    }
                    for index in bucket.overflow { matched.insert(index) }
                    guard !matched.isEmpty else { continue }
                    for index in matched.sorted() {
                        let entry = bucket.entries[index]
                        guard entry.maxLatE6 >= qMinLat, entry.minLatE6 <= qMaxLat,
                              entry.maxLonE6 >= qMinLon, entry.minLonE6 <= qMaxLon else { continue }
                        guard spentTriangles + entry.minimumTriangles <= triangleBudget else { continue }
                        spentTriangles += entry.minimumTriangles
                        result.append(entry.segment)
                        if spentTriangles + 2 > triangleBudget { return result }
                    }
                }
            }
            return result
        }
    }

    private struct Snapshot {
        var isEnabled = false
        var pack: LoadedOverlay?
        var registrations: [Map3DLandmarkRegistration] = []
        var roadLODIndex = RoadLODIndex.empty
        var changes = 0
    }

    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var snapshot = Snapshot()
    }

    private static let box = Box()

    private static func read<T>(_ body: (Snapshot) -> T) -> T {
        box.lock.lock()
        defer { box.lock.unlock() }
        return body(box.snapshot)
    }

    /// Whether the player turned the pack on (``LauncherPreferences/isTaiwanPlusEnabled``).
    public static var isEnabled: Bool { read { snapshot in snapshot.isEnabled } }

    /// The pack loaded, on or off.
    public static var loadedPack: LoadedOverlay? { read { snapshot in snapshot.pack } }

    /// Counts each change of what the readers answer, for a scene's key.
    public static var changes: Int { read { snapshot in snapshot.changes } }

    /// Decision 2074: posted, on the caller's thread, when ``changes`` moved
    /// or a pack was loaded or let go, so an open screen looks again.
    public static let changed = Notification.Name("TaiwanOverlayPackStore.changed")

    /// Sets the switch and the pack (`nil` for none). The landmarks and road
    /// LOD spatial index are built here, once, outside the lock.
    public static func configure(enabled: Bool, pack: LoadedOverlay?) {
        let registrations = enabled ? pack.map(Self.registrations) ?? [] : []
        let roadLODIndex = enabled ? pack.map { RoadLODIndex($0.roadLOD) } ?? .empty : .empty
        box.lock.lock()
        let hadPack = box.snapshot.pack != nil
        let wasActive = box.snapshot.isEnabled && hadPack
        let isActive = enabled && pack != nil
        let redraws = wasActive != isActive || (isActive && box.snapshot.pack != pack)
        if redraws { box.snapshot.changes += 1 }
        box.snapshot.isEnabled = enabled
        box.snapshot.pack = pack
        box.snapshot.registrations = registrations
        box.snapshot.roadLODIndex = roadLODIndex
        box.lock.unlock()
        // Outside the lock: whoever hears it reads the store.
        if redraws || hadPack != (pack != nil) { NotificationCenter.default.post(name: changed, object: nil) }
    }

    /// Decision 2074: the switch's name in the settings, which show it only
    /// while ``loadedPack`` is there.
    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Taiwan Detailed Building Heights", "台灣進階建物高度圖層")
    }

    /// Decision 2074: what the switch does, under its name.
    public static func settingNote(in language: DisplayLanguage) -> String {
        language.text("On the map of Taiwan, buildings in 3D stand closer to their real heights.", "台灣地圖上的 3D 建物，高度更接近真實。")
    }

    /// L1 while on, else `nil`.
    public static var activeHeights: TaiwanOverlayHeights? {
        read { snapshot in snapshot.isEnabled ? snapshot.pack?.heights : nil }
    }

    /// L4 while on, else empty.
    public static var activePlaces: [TaiwanOverlayPlace] {
        read { snapshot in snapshot.isEnabled ? snapshot.pack?.placeNames ?? [] : [] }
    }

    /// L2's drawable buildings and L3 while on, else empty.
    public static var activeLandmarks: [TaiwanOverlayMesh] {
        read { snapshot in
            guard snapshot.isEnabled, let pack = snapshot.pack else { return [] }
            return TaiwanOverlayRailCorridor.drawable(pack.railCorridor, studioStations: builtStationKeys)
                + pack.cityLandmarks
        }
    }

    /// The pack's landmarks as the scene places them, while on; else
    /// empty, at no cost.
    public static func activeLandmarkRegistrations() -> [Map3DLandmarkRegistration] {
        read { snapshot in snapshot.isEnabled ? snapshot.registrations : [] }
    }

    /// Decision 1787: `true` only when the switch is on and the loaded pack
    /// holds at least one valid L5 road LOD segment. O(1), zero allocations.
    public static var hasActiveRoadLOD: Bool {
        read { snapshot in snapshot.isEnabled && !snapshot.roadLODIndex.isEmpty }
    }

    /// Decision 1787: all L5 road LOD segments while on, else empty.
    public static var activeRoadLOD: [TaiwanOverlayRoadSegment] {
        read { snapshot in snapshot.isEnabled ? snapshot.pack?.roadLOD ?? [] : [] }
    }

    /// Decision 1787: queries active L5 road LOD segments overlapping `bounds`
    /// for a camera at `cameraHeightMetres`, ordered highest-tier and
    /// highest-class first, capped by `triangleBudget`. Returns `[]` with zero
    /// allocations when disabled or when no road LOD data is loaded.
    public static func activeRoadLODSegments(
        in bounds: TaiwanOverlayGeoBounds,
        cameraHeightMetres: Double,
        includeHigherBackbone: Bool = true,
        triangleBudget: Int = maximumRoadLODTrianglesPerScene
    ) -> [TaiwanOverlayRoadSegment] {
        let tiers = TaiwanOverlayRoadLODTier.activeTiers(
            forCameraHeightMetres: cameraHeightMetres,
            includeHigherBackbone: includeHigherBackbone
        )
        return activeRoadLODSegments(in: bounds, tiers: tiers, triangleBudget: triangleBudget)
    }

    /// Decision 1787: queries active L5 road LOD segments overlapping `bounds`
    /// belonging to `tiers`, ordered highest-tier (`L4`..`L1`) and
    /// highest-class (`0`..`11`) first, capped by `triangleBudget`.
    public static func activeRoadLODSegments(
        in bounds: TaiwanOverlayGeoBounds,
        tiers: Set<TaiwanOverlayRoadLODTier>,
        triangleBudget: Int = maximumRoadLODTrianglesPerScene
    ) -> [TaiwanOverlayRoadSegment] {
        guard !tiers.isEmpty, triangleBudget > 0 else { return [] }
        return read { snapshot in
            guard snapshot.isEnabled, !snapshot.roadLODIndex.isEmpty else { return [] }
            return snapshot.roadLODIndex.query(in: bounds, tiers: tiers, triangleBudget: triangleBudget)
        }
    }

    /// The stations with a building of their own: the studio's, and Fengyuan's,
    /// a station landmark since decision 2498.
    static let builtStationKeys = TaiwanOverlayRailCorridor.studioStationKeys
        .union([TaiwanOverlaySpec.stationKey("station-tra_sched-388c1855")])

    /// L2 (less the stations the studio has built) and L3 as landmarks of
    /// Taiwan's map, within the budget.
    static func registrations(_ pack: LoadedOverlay) -> [Map3DLandmarkRegistration] {
        let rail = TaiwanOverlayRailCorridor.drawable(pack.railCorridor, studioStations: builtStationKeys)
        let sources = rail.map { mesh in (prefix: "taiwan-plus-rail-", mesh: mesh) }
            + pack.cityLandmarks.map { mesh in (prefix: "taiwan-plus-city-", mesh: mesh) }
        var out: [Map3DLandmarkRegistration] = []
        var triangles = 0
        for source in sources {
            guard out.count < maximumLandmarks else { break }
            guard let registration = registration(source.mesh, id: source.prefix + String(source.mesh.recordID)) else { continue }
            let near = Self.shape(source.mesh.near)?.triangles ?? 0
            guard near <= maximumTrianglesPerLandmark, triangles + near <= maximumNearTriangles else { continue }
            triangles += near
            out.append(registration)
        }
        return out
    }

    /// One mesh as a landmark: its own palette (building colours only),
    /// glass and models, read straight from its bytes.
    static func registration(_ mesh: TaiwanOverlayMesh, id: String) -> Map3DLandmarkRegistration? {
        guard (1...TaiwanOverlaySpec.maximumMaterials).contains(mesh.palette.count),
              mesh.palette.allSatisfy({ colour in TaiwanOverlaySpec.allowedColours.contains(colour) }),
              mesh.glass.allSatisfy({ index in mesh.palette.indices.contains(index) }),
              let shape = shape(mesh.near), shape.triangles > 0 else { return nil }
        return Map3DLandmarkRegistration(
            id: id, map: ExtraMapPack.taiwanPlus.map,
            latitude: Double(mesh.latitudeE6) / 1e6, longitude: Double(mesh.longitudeE6) / 1e6,
            palette: mesh.palette, glass: mesh.glass,
            source: .bytes(near: Data(mesh.near), far: mesh.far.map { far in Data(far) }),
            size: shape.size)
    }

    /// A mesh's triangle count and size (metres east, north, up) from its
    /// landmark encoding, or `nil` when it is cut short.
    static func shape(_ bytes: [UInt8]) -> (triangles: Int, size: (x: Float, y: Float, z: Float))? {
        func u16(_ at: Int) -> Int? {
            guard at >= 0, at + 2 <= bytes.count else { return nil }
            return Int(UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8)
        }
        guard let vertices = u16(0), vertices > 0 else { return nil }
        var low: (x: Float, y: Float, z: Float) = (.infinity, .infinity, .infinity)
        var high: (x: Float, y: Float, z: Float) = (-.infinity, -.infinity, -.infinity)
        for vertex in 0..<vertices {
            let at = 2 + vertex * 6
            guard let x = u16(at), let y = u16(at + 2), let z = u16(at + 4) else { return nil }
            let point = (x: Float(Int16(truncatingIfNeeded: x)) / 100, y: Float(Int16(truncatingIfNeeded: y)) / 100, z: Float(z) / 100)
            low = (min(low.x, point.x), min(low.y, point.y), min(low.z, point.z))
            high = (max(high.x, point.x), max(high.y, point.y), max(high.z, point.z))
        }
        guard let triangles = u16(2 + vertices * 6) else { return nil }
        return (triangles, (high.x - low.x, high.y - low.y, high.z))
    }
}
