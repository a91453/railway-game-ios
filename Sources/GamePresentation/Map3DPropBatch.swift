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
