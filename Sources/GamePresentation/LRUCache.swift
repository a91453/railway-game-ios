/// Decision 1195: bounded Least-Recently-Used (LRU) cache used by audio
/// synthesis playback to hold dynamic player melodies and 1-bar cabin chimes
/// without flushing every entry when capacity is reached.
public struct LRUCache<Key: Hashable, Value> {
    public let capacity: Int
    private var entries: [Key: Value] = [:]
    /// Ordered from least recently used (`first`) to most recently used (`last`).
    private var order: [Key] = []

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }

    /// All cached keys from most recently used to least recently used.
    public var keysMostRecentFirst: [Key] { Array(order.reversed()) }

    /// All cached values, unordered.
    public var allValues: Dictionary<Key, Value>.Values { entries.values }

    /// Returns the cached value for `key` and marks it most recently used.
    public mutating func value(for key: Key) -> Value? {
        guard let value = entries[key] else { return nil }
        promote(key)
        return value
    }

    /// Returns the cached value for `key` without changing recency order.
    public func peekValue(for key: Key) -> Value? {
        entries[key]
    }

    /// Inserts or updates `value` for `key` as most recently used, returning
    /// the evicted least-recently-used `(key, value)` pair if capacity was full.
    @discardableResult
    public mutating func insert(_ value: Value, for key: Key) -> (key: Key, value: Value)? {
        if entries[key] != nil {
            entries[key] = value
            promote(key)
            return nil
        }
        var evicted: (key: Key, value: Value)?
        if entries.count >= capacity, let oldest = order.first {
            order.removeFirst()
            if let oldValue = entries.removeValue(forKey: oldest) {
                evicted = (oldest, oldValue)
            }
        }
        entries[key] = value
        order.append(key)
        return evicted
    }

    /// Removes `key` if present, returning its value.
    @discardableResult
    public mutating func removeValue(for key: Key) -> Value? {
        guard let removed = entries.removeValue(forKey: key) else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        return removed
    }

    /// Decision 1690: removes the entries whose value `shouldRemove`
    /// picks, keeping the others in their order; how many went.
    @discardableResult
    public mutating func removeAll(where shouldRemove: (Value) throws -> Bool) rethrows -> Int {
        var gone: Set<Key> = []
        for (key, value) in entries where try shouldRemove(value) {
            gone.insert(key)
        }
        guard !gone.isEmpty else { return 0 }
        for key in gone {
            entries.removeValue(forKey: key)
        }
        order.removeAll(where: gone.contains)
        return gone.count
    }

    /// Removes all entries.
    public mutating func removeAll() {
        entries.removeAll()
        order.removeAll()
    }

    private mutating func promote(_ key: Key) {
        if let index = order.firstIndex(of: key), index != order.count - 1 {
            order.remove(at: index)
            order.append(key)
        }
    }
}

extension LRUCache: Sendable where Key: Sendable, Value: Sendable {}
