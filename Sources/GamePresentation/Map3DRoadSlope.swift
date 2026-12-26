// Decision 2255: how steep a real road may be drawn. `Map3DRoadBed` smooths the ground under
// each road, which keeps a hill's own slope and what is left of a spike in the elevation
// data. This holds the roads' heights, joined at their junctions, to a grade: each height
// moves only where the road is steeper than its class's grade, by cutting and by filling,
// and up a hill steeper than those can take, the road climbs as evenly as they let it.

/// Heights along joined roads, and how much may be climbed between each two that are joined.
struct Map3DRoadSlope: Sendable {
    /// One height along a road.
    struct Node: Sendable {
        /// Where it is, metres east and south in the world.
        let x: Double, z: Double
        /// The road's height there, metres, and how low and high it may be drawn.
        var height: Float, low: Float, high: Float
        /// Its road's class: the higher settle first.
        let rank: Int
    }

    /// Two heights of one class joined: at most `climb` metres apart.
    struct Link: Sendable {
        let from: Int, to: Int
        let climb: Float
    }

    /// A height that meets a road of a higher class, `share` of the way from its node
    /// `first` to its node `second`: it moves as that road does.
    struct Meeting: Sendable {
        let node: Int
        let first: Int, second: Int
        let share: Float
    }

    /// The roads are levelled in squares `block` metres across, each overlapping half the
    /// next, and the squares' heights blended: a chunk built apart, which sees
    /// ``Map3DRoadBed/reach`` metres around it, has whole every square that bears on it.
    static let block: Double = 192
    /// How far past a square its roads are read, metres: a road's other carriageway.
    static let blockMargin: Double = 12
    /// How far a road is cut below the drawn ground and filled above it for its grade, metres.
    static let deepestCut: Float = 4.5
    static let tallestFill: Float = 2.6
    /// How far a road that a survey already puts below the drawn ground may still be cut, metres.
    static let surveyedCut: Float = 2.5
    /// Where cutting and filling do not bring a stretch to its grade, how much steeper it is
    /// tried each time, and how many times.
    static let steepening: Float = 1.12
    static let steepenings = 24
    /// Peaks and pits of the elevation data narrower than `spikeWidth` metres along a road
    /// are levelled to `spikeKept` metres.
    static let spikeWidth: Double = 20
    static let spikeKept: Float = 0.4
    /// Before a junction, `cornerReach` metres from its level middle, a road takes up only
    /// `cornerShare` of its grade: people and signals stand at its corners.
    static let cornerReach: Double = 12
    static let cornerShare: Double = 0.3
    /// A road is level for `tunnelLevel` metres outside a tunnel's mouth, and takes up its
    /// grade over the next `tunnelEase` metres.
    static let tunnelLevel: Double = 20
    static let tunnelEase: Double = 10

    var nodes: [Node] = []
    var links: [Link] = []
    var meetings: [Meeting] = []

    /// Every node's height, its road held to its links' climbs.
    func levelled() -> [Float] {
        let steep = links.contains { abs(nodes[$0.from].height - nodes[$0.to].height) > $0.climb + 0.005 }
        guard steep else { return nodes.map(\.height) }
        // The squares each node lies in, and how much each has to say there.
        let half = Self.block / 2
        var members: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, node) in nodes.enumerated() {
            for row in Self.squares(node.z) {
                for column in Self.squares(node.x) { members[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index) }
            }
        }
        var linked = [[Int]](repeating: [], count: nodes.count), met = linked
        for (index, link) in links.enumerated() { linked[link.from].append(index) }
        for (index, meeting) in meetings.enumerated() { met[meeting.node].append(index) }
        var moved = [Double](repeating: 0, count: nodes.count)
        var local = [Int](repeating: -1, count: nodes.count)
        for (key, square) in members.sorted(by: { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }) {
            for (place, index) in square.enumerated() { local[index] = place }
            let heights = levelled(square, local: local, links: square.flatMap { linked[$0] }.filter { local[links[$0].to] >= 0 }, met: met)
            for (place, index) in square.enumerated() {
                local[index] = -1
                let x = 1 - abs(nodes[index].x / half - Double(key.column + 1)), z = 1 - abs(nodes[index].z / half - Double(key.row + 1))
                guard x > 0, z > 0 else { continue }
                moved[index] += Double(heights[place] - nodes[index].height) * x * z
            }
        }
        return nodes.indices.map { nodes[$0].height + Float(moved[$0]) }
    }

    /// The squares (by their first half's number) that read `metres` along one axis.
    private static func squares(_ metres: Double) -> ClosedRange<Int> {
        let half = block / 2
        return Int(((metres - blockMargin) / half).rounded(.down)) - 1...Int(((metres + blockMargin) / half).rounded(.down))
    }

    /// The heights of one square's nodes, class by class.
    private func levelled(_ square: [Int], local: [Int], links inside: [Int], met: [[Int]]) -> [Float] {
        var heights = square.map { nodes[$0].height }
        for rank in Set(square.map { nodes[$0].rank }).sorted(by: >) {
            let own = square.filter { nodes[$0].rank == rank }
            var place = [Int](repeating: -1, count: square.count)
            for (index, node) in own.enumerated() { place[local[node]] = index }
            var wanted = own.map { nodes[$0].height }, low = own.map { nodes[$0].low }, high = own.map { nodes[$0].high }
            for (index, node) in own.enumerated() where low[index] < high[index] {
                for meeting in met[node] {
                    let one = meetings[meeting]
                    guard local[one.first] >= 0, local[one.second] >= 0 else { continue }
                    let first = heights[local[one.first]] - nodes[one.first].height, second = heights[local[one.second]] - nodes[one.second].height
                    wanted[index] += first + (second - first) * one.share
                    low[index] = wanted[index]
                    high[index] = wanted[index]
                    break
                }
            }
            let web = Web(count: own.count, links: inside.compactMap { number in
                let link = links[number]
                guard nodes[link.from].rank == rank else { return nil }
                return (place[local[link.from]], place[local[link.to]], link.climb)
            })
            for (index, height) in web.levelled(wanted, low: low, high: high).enumerated() { heights[local[own[index]]] = height }
        }
        return heights
    }

    /// `levels` (each `along` metres along a road) without the peaks and pits narrower than
    /// ``spikeWidth``: a steady slope, however steep, keeps its heights.
    static func withoutSpikes(_ levels: [Float], along: [Double]) -> [Float] {
        /// The highest that each height's surroundings hold up for ``spikeWidth`` metres.
        func opened(_ levels: [Float]) -> [Float] {
            var out = [Float](repeating: -.infinity, count: levels.count)
            for start in levels.indices {
                // From `start` on, and back from it: each stretch's lowest, for all in it.
                for step in [1, -1] {
                    var end = start, lowest = levels[start]
                    while levels.indices.contains(end + step), abs(along[end + step] - along[start]) <= spikeWidth {
                        end += step
                        lowest = min(lowest, levels[end])
                    }
                    for index in min(start, end)...max(start, end) { out[index] = max(out[index], lowest) }
                }
            }
            return out
        }
        let flat = zip(levels, opened(levels)).map { min($0, $1 + spikeKept) }
        return zip(flat, opened(flat.map { -$0 })).map { max($0, -$1 - spikeKept) }
    }

    /// One class's nodes in a square, each with the nodes it is joined to.
    private struct Web {
        private var starts: [Int]
        private var ends: [(to: Int, climb: Float)]

        init(count: Int, links: [(from: Int, to: Int, climb: Float)]) {
            starts = [Int](repeating: 0, count: count + 1)
            for link in links { starts[link.from + 1] += 1; starts[link.to + 1] += 1 }
            for index in 0..<count { starts[index + 1] += starts[index] }
            var next = starts
            ends = [(to: Int, climb: Float)](repeating: (0, 0), count: links.count * 2)
            for link in links {
                ends[next[link.from]] = (link.to, link.climb); next[link.from] += 1
                ends[next[link.to]] = (link.from, link.climb); next[link.to] += 1
            }
        }

        /// The highest heights at or under `heights` that climb no more than the links allow,
        /// each `steeper` times over.
        private func under(_ heights: [Float], steeper: Float = 1) -> [Float] {
            var lowest = heights
            var heap = Heap()
            func spread(_ node: Int) {
                for index in starts[node]..<starts[node + 1] {
                    let (to, climb) = ends[index]
                    let height = lowest[node] + climb * steeper
                    if height < lowest[to] - 1e-4 {
                        lowest[to] = height
                        heap.push(.init(height: height, node: to))
                    }
                }
            }
            for node in heights.indices { spread(node) }
            while let next = heap.pop() {
                if next.height == lowest[next.node] { spread(next.node) }
            }
            return lowest
        }

        /// The lowest heights at or over `heights` that climb no more than the links allow.
        private func over(_ heights: [Float], steeper: Float = 1) -> [Float] {
            under(heights.map { -$0 }, steeper: steeper).map { -$0 }
        }

        /// `heights` held to the links' climbs between `low` and `high`: halfway between the
        /// highest road under them and the lowest over them. Between a place that may be no
        /// lower and one that may be no higher, too close for the climb, the links between
        /// climb as much more as it takes, evenly.
        func levelled(_ heights: [Float], low: [Float], high: [Float]) -> [Float] {
            let steep = heights.indices.contains { node in
                (starts[node]..<starts[node + 1]).contains { abs(heights[node] - heights[ends[$0].to]) > ends[$0].climb + 0.005 }
            }
            guard steep else { return heights }
            var web = self
            var steeper: Float = 1, ceiling = under(high), floor = over(low)
            var needed = [Float](repeating: 1, count: heights.count)
            for _ in 0..<Map3DRoadSlope.steepenings {
                let stuck = heights.indices.filter { floor[$0] > ceiling[$0] + 0.01 }
                guard !stuck.isEmpty else { break }
                steeper *= Map3DRoadSlope.steepening
                for node in stuck { needed[node] = steeper }
                ceiling = under(high, steeper: steeper); floor = over(low, steeper: steeper)
            }
            if steeper > 1 {
                for node in heights.indices {
                    for index in starts[node]..<starts[node + 1] {
                        let more = max(needed[node], needed[ends[index].to])
                        web.ends[index].climb = ends[index].climb * more + 0.02 * (more - 1)
                    }
                }
                ceiling = web.under(high); floor = web.over(low)
            }
            let down = web.under(heights), up = web.over(heights)
            return heights.indices.map { node in
                let road = floor[node] <= ceiling[node] ? max(floor[node], min(ceiling[node], (up[node] + down[node]) * 0.5))
                    : (floor[node] + ceiling[node]) * 0.5
                return max(low[node], min(high[node], road))
            }
        }
    }

    /// The least height first.
    private struct Heap {
        struct Item { let height: Float, node: Int }
        private var items: [Item] = []

        private static func before(_ a: Item, _ b: Item) -> Bool {
            a.height != b.height ? a.height < b.height : a.node < b.node
        }

        mutating func push(_ item: Item) {
            items.append(item)
            var child = items.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard Self.before(items[child], items[parent]) else { return }
                items.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> Item? {
            guard let first = items.first else { return nil }
            let last = items.removeLast()
            guard !items.isEmpty else { return first }
            items[0] = last
            var parent = 0
            while true {
                var least = parent
                for child in [parent * 2 + 1, parent * 2 + 2] where child < items.count && Self.before(items[child], items[least]) { least = child }
                guard least != parent else { return first }
                items.swapAt(parent, least)
                parent = least
            }
        }
    }
}
