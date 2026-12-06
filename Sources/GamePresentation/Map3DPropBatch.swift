/// Map3D phone performance, step 3 (2026-12-03): the street furniture of
/// every chunk drawn in full in one draw a model, not one a model and
/// chunk (decision 244 drew a run a chunk). The renderer lists the runs it
/// would have drawn, each with the model it draws this frame (a signal's
/// or a pedestrian signal's as the clock shows); the batch gathers each
/// model's runs into one stretch of a merged instance buffer, in the order
/// the models were first met, and says which pieces of which chunk's
/// buffer to copy where.
///
/// The street furniture is opaque and tested against the depth, so the
/// order it is drawn in does not change the picture.
public struct Map3DPropBatch: Equatable, Sendable {
    /// A run as the chunks' loop finds it: which chunk's instance buffer
    /// (its place in the frame's list), the model drawn, and where the run
    /// starts in that buffer and how many instances it has.
    public struct Run: Equatable, Sendable {
        public let source: Int
        public let model: Int
        public let first: Int
        public let count: Int

        public init(source: Int, model: Int, first: Int, count: Int) {
            self.source = source
            self.model = model
            self.first = first
            self.count = count
        }
    }

    /// Instances to copy from a chunk's buffer, in the merged buffer's
    /// order: `count` of them from `first` of `source`'s.
    public struct Piece: Equatable, Sendable {
        public let source: Int
        public let first: Int
        public var count: Int
    }

    /// One draw: the model, and where its instances start in the merged
    /// buffer and how many.
    public struct Draw: Equatable, Sendable {
        public let model: Int
        public let first: Int
        public let count: Int
    }

    public let pieces: [Piece]
    public let draws: [Draw]
    /// The merged buffer's instances.
    public let instanceCount: Int

    public init(_ runs: [Run]) {
        var order: [Int] = []
        var byModel: [Int: [Run]] = [:]
        for run in runs where run.count > 0 {
            if byModel[run.model] == nil { order.append(run.model) }
            byModel[run.model, default: []].append(run)
        }
        var pieces: [Piece] = []
        var draws: [Draw] = []
        var next = 0
        for model in order {
            let start = next
            for run in byModel[model] ?? [] {
                // A run that follows the last one in the same buffer (one
                // model, two signal groups) is copied with it.
                if let last = pieces.last, last.source == run.source, last.first + last.count == run.first {
                    pieces[pieces.count - 1].count += run.count
                } else {
                    pieces.append(Piece(source: run.source, first: run.first, count: run.count))
                }
                next += run.count
            }
            draws.append(Draw(model: model, first: start, count: next - start))
        }
        self.pieces = pieces
        self.draws = draws
        instanceCount = next
    }
}

extension Map3DPropBatch {
    /// Decision 1212: three-slot ring signature cache paired with
    /// ``Map3DFrameBuffers``. Each ring slot remembers `(runs, sourceIDs, batch,
    /// generation)` so steady frames skip both batch layout and `copyMemory`, while
    /// a signal light change copies only into the current slot's reusable buffer
    /// without disturbing frames still in flight on the GPU.
    public struct RingCache<SourceID: Equatable & Sendable>: Sendable {
        public struct Slot: Equatable, Sendable {
            public let runs: [Run]
            public let sourceIDs: [SourceID]
            public let batch: Map3DPropBatch
            public let generation: Int
        }

        private var slots: [Slot?]

        public init(sets: Int = Map3DFrameBuffers<Int>.sets) {
            slots = Array(repeating: nil, count: max(1, sets))
        }

        /// The cached slot entry at `slot`, if any.
        public func entry(at slot: Int) -> Slot? {
            guard slots.indices.contains(slot) else { return nil }
            return slots[slot]
        }

        /// Resolves the batch for `(runs, sourceIDs)` at ring `slot`, reusing
        /// any matching slot's batch before rebuilding. Clears `slot` and returns
        /// `nil` when `runs` produces zero instances.
        public mutating func batch(for runs: [Run], sourceIDs: [SourceID], slot: Int) -> Map3DPropBatch? {
            guard slots.indices.contains(slot) else { return nil }
            guard !runs.isEmpty else {
                slots[slot] = nil
                return nil
            }
            if let cached = slots[slot], cached.runs == runs, cached.sourceIDs == sourceIDs {
                return cached.batch
            }
            if let shared = slots.compactMap({ $0 }).first(where: { $0.runs == runs && $0.sourceIDs == sourceIDs }) {
                return shared.batch
            }
            let built = Map3DPropBatch(runs)
            guard built.instanceCount > 0 else {
                slots[slot] = nil
                return nil
            }
            return built
        }

        /// Whether `slot` needs its buffer populated for `(runs, sourceIDs)` at
        /// `generation`.
        public func needsCopy(slot: Int, runs: [Run], sourceIDs: [SourceID], generation: Int) -> Bool {
            guard generation > 0, slots.indices.contains(slot), let cached = slots[slot] else { return true }
            return cached.generation != generation || cached.runs != runs || cached.sourceIDs != sourceIDs
        }

        /// Records that `(runs, sourceIDs, batch)` was copied into `slot`'s buffer
        /// at `generation`.
        public mutating func record(slot: Int, runs: [Run], sourceIDs: [SourceID], batch: Map3DPropBatch, generation: Int) {
            guard slots.indices.contains(slot) else { return }
            slots[slot] = Slot(runs: runs, sourceIDs: sourceIDs, batch: batch, generation: generation)
        }

        public mutating func clear(slot: Int) {
            guard slots.indices.contains(slot) else { return }
            slots[slot] = nil
        }

        public mutating func release() {
            for index in slots.indices { slots[index] = nil }
        }
    }
}
