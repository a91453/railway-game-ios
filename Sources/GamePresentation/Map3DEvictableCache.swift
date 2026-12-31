// Decision 2361: meshes read out of the app's own data one at a time, as
// each is first asked for, and let go of when memory runs short: the next
// to ask makes that one again, the same to the byte.

import Foundation

/// A fixed number of values, each made the first time it is asked for and
/// kept until ``evict()``. `Facts` are what is worth knowing of a value
/// without holding it (its triangles, say): made with it, and kept.
///
/// Each value has a lock of its own, held while it is made: two threads
/// that ask for one value make it once, and nobody waits for another's.
/// `make` must not ask for the value it is making.
final class Map3DEvictableCache<Value: Sendable, Facts: Sendable>: @unchecked Sendable {
    private final class Slot {
        let lock = NSLock()
        // Both only under `lock`.
        var value: Value?
        var facts: Facts?
    }

    private let slots: [Slot]
    private let make: @Sendable (Int) -> Value
    private let describe: @Sendable (Value) -> Facts

    init(count: Int, make: @escaping @Sendable (Int) -> Value, facts: @escaping @Sendable (Value) -> Facts) {
        slots = (0 ..< count).map { _ in Slot() }
        self.make = make
        describe = facts
    }

    var count: Int { slots.count }

    /// Value `index`, made if it is not held.
    func value(_ index: Int) -> Value {
        let slot = slots[index]
        return slot.lock.withLock { held(in: slot, index) }
    }

    /// What is known of value `index`, which is made only the first time.
    func facts(_ index: Int) -> Facts {
        let slot = slots[index]
        return slot.lock.withLock {
            if let facts = slot.facts { return facts }
            let value = held(in: slot, index)
            return slot.facts ?? describe(value)
        }
    }

    /// Under `slot`'s lock.
    private func held(in slot: Slot, _ index: Int) -> Value {
        if let value = slot.value { return value }
        let value = make(index)
        slot.value = value
        if slot.facts == nil { slot.facts = describe(value) }
        return value
    }

    /// Lets go of every value; what is known of them stays.
    func evict() {
        for slot in slots { slot.lock.withLock { slot.value = nil } }
    }

    /// The values held now (for the tests).
    var held: [Int] {
        slots.indices.filter { index in slots[index].lock.withLock { slots[index].value != nil } }
    }
}

/// A cache's values as a collection, each made as it is read: `list[3]`
/// makes the fourth alone, going through all of it makes all.
public struct Map3DPrototypeList<Element: Sendable>: RandomAccessCollection, Sendable {
    private let read: @Sendable (Int) -> Element
    public let endIndex: Int

    init<Facts>(_ cache: Map3DEvictableCache<Element, Facts>) {
        read = { cache.value($0) }
        endIndex = cache.count
    }

    public var startIndex: Int { 0 }
    public subscript(index: Int) -> Element { read(index) }
}
