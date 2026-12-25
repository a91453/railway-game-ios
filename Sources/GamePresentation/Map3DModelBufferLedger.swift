// Decision 1759: which of the 3D map's model buffers are on the GPU, how
// many bytes they take and when each was last drawn, so the renderer can
// let go of the ones no longer drawn. Every buffer it tracks can be made
// again at once: a model's and its doors' from the mapped model file, a
// liveried one from the model's own. So letting one go loses nothing; the
// next frame that draws it makes it again. Plain values, no Metal: the
// renderer keeps the buffers and asks this which to drop.

/// Decision 1759: one model buffer the renderer can make again.
public enum Map3DModelBufferKey: Hashable, Comparable, Sendable {
    /// Model `index`'s own vertices.
    case base(Int)
    /// Model `index` in the seasonal livery.
    case liveried(Int)
    /// Model `index`'s opening doors.
    case door(Int)
    /// Decision 2173: model `index` in the opening livery.
    case opening(Int)

    private var order: (kind: Int, index: Int) {
        switch self {
        case .base(let index): (0, index)
        case .liveried(let index): (1, index)
        case .door(let index): (2, index)
        case .opening(let index): (3, index)
        }
    }

    public static func < (a: Map3DModelBufferKey, b: Map3DModelBufferKey) -> Bool {
        a.order < b.order
    }
}

/// Decision 1759: the most bytes of model buffers the 3D map keeps on the
/// GPU, by how much memory the device gives the app. A busy real city
/// draws some 60–120 MB of models in one view, so each budget holds a
/// whole view with room for the next.
public enum Map3DModelBufferBudget {
    public static let mebibyte = 1 << 20

    public static func byteLimit(for tier: DeviceMemoryTier) -> Int {
        switch tier {
        case .tight: 160 * mebibyte
        case .roomy: 256 * mebibyte
        case .ample: 384 * mebibyte
        }
    }
}

/// Decision 1759: the model buffers made, their bytes and the frame each
/// was last drawn in; least recently drawn first when some must go.
/// Frames are counted by ``finishFrame()``. Ties (the same frame) go by
/// the key, so the same uses always drop the same buffers.
public struct Map3DModelBufferLedger: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var bytes: Int
        public var lastUsed: UInt64
    }

    public private(set) var entries: [Map3DModelBufferKey: Entry] = [:]
    /// Bytes of every buffer tracked.
    public private(set) var bytes = 0
    /// The frame being drawn now.
    public private(set) var frame: UInt64 = 0

    public init() {}

    public var count: Int { entries.count }

    public func contains(_ key: Map3DModelBufferKey) -> Bool { entries[key] != nil }

    /// A buffer of `bytes` made for `key` in this frame; one made before
    /// for it is replaced.
    public mutating func recordUpload(_ key: Map3DModelBufferKey, bytes size: Int) {
        let size = max(0, size)
        if let old = entries[key] { bytes -= old.bytes }
        entries[key] = Entry(bytes: size, lastUsed: frame)
        bytes += size
    }

    /// `key` drawn in this frame; `false` when it is not tracked (never
    /// made, or let go), and the caller makes it.
    @discardableResult
    public mutating func touch(_ key: Map3DModelBufferKey) -> Bool {
        guard entries[key] != nil else { return false }
        entries[key]?.lastUsed = frame
        return true
    }

    /// Forgets `key`; its bytes, or `nil` when it was not tracked.
    @discardableResult
    public mutating func remove(_ key: Map3DModelBufferKey) -> Int? {
        guard let old = entries.removeValue(forKey: key) else { return nil }
        bytes -= old.bytes
        return old.bytes
    }

    /// The frame is drawn; the next one starts.
    public mutating func finishFrame() {
        frame &+= 1
    }

    /// Lets go of every buffer but `keeping`, in key order.
    public mutating func evictUnused(keeping: Set<Map3DModelBufferKey>) -> [Map3DModelBufferKey] {
        let gone = entries.keys.filter { !keeping.contains($0) }.sorted()
        for key in gone { remove(key) }
        return gone
    }

    /// Lets go of every buffer not drawn since frame `since` (those drawn
    /// in it or later stay), in key order.
    public mutating func evictUnused(usedBefore since: UInt64) -> [Map3DModelBufferKey] {
        let gone = entries.filter { $0.value.lastUsed < since }.map(\.key).sorted()
        for key in gone { remove(key) }
        return gone
    }

    /// Lets go of every buffer, in key order.
    public mutating func evictAll() -> [Map3DModelBufferKey] {
        evictUnused(keeping: [])
    }

    /// Lets go of the least recently drawn buffers, never those in
    /// `preserving`, until ``bytes`` is at most `limit` or only preserved
    /// ones are left; those let go, in the order they went.
    public mutating func trim(toByteLimit limit: Int, preserving: Set<Map3DModelBufferKey>) -> [Map3DModelBufferKey] {
        trim(toByteLimit: limit) { key, _ in preserving.contains(key) }
    }

    /// As ``trim(toByteLimit:preserving:)``, never letting go of a buffer
    /// drawn in frame `since` or later.
    public mutating func trim(toByteLimit limit: Int, preservingUsedSince since: UInt64) -> [Map3DModelBufferKey] {
        trim(toByteLimit: limit) { _, entry in entry.lastUsed >= since }
    }

    private mutating func trim(toByteLimit limit: Int,
                               preserved: (Map3DModelBufferKey, Entry) -> Bool) -> [Map3DModelBufferKey] {
        guard bytes > limit else { return [] }
        let coldest = entries.filter { !preserved($0.key, $0.value) }
            .sorted { a, b in a.value.lastUsed != b.value.lastUsed ? a.value.lastUsed < b.value.lastUsed : a.key < b.key }
        var gone: [Map3DModelBufferKey] = []
        for (key, _) in coldest {
            guard bytes > limit else { break }
            remove(key)
            gone.append(key)
        }
        return gone
    }
}
