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

    /// Two heights of one class joined, `length` metres of road between them: at most `climb`
    /// metres apart. With no road between them (a tile's edge across a road) they stay as they are.
    struct Link: Sendable {
        let from: Int, to: Int
        let climb: Float
        let length: Float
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
    /// tried each time, and how many times; and how much steeper than the least that would do
    /// it is let be, so that a steady hill keeps its ground instead of being moved for little.
    static let steepening: Float = 1.06
    static let steepenings = 48
    static let steepeningEase: Float = 1.15
    /// What such a road may climb besides, a metre along, for each time over its grade that it
    /// climbs; and a stretch that is to be level (a junction's middle).
    static let slopeGive: Float = 0.01
    static let levelGive: Float = 0.002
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
            defer { for index in square { local[index] = -1 } }
            let inside = square.flatMap { linked[$0] }.filter { local[links[$0].to] >= 0 }
            // Decision 2611: nothing in it to hold to a grade or to bring level, so nothing moves.
            guard inside.contains(where: { !keeps(links[$0]) }) else { continue }
            let heights = levelled(square, local: local, links: inside, met: met)
            for (place, index) in square.enumerated() {
                let x = 1 - abs(nodes[index].x / half - Double(key.column + 1)), z = 1 - abs(nodes[index].z / half - Double(key.row + 1))
                guard x > 0, z > 0 else { continue }
                moved[index] += Double(heights[place] - nodes[index].height) * x * z
            }
        }
        return nodes.indices.map { nodes[$0].height + Float(moved[$0]) }
    }

    /// Decision 2611: whether the heights `link` joins are left as they are where neither end is
    /// moved by another: no steeper than it may be, and already level where it is to be level.
    private func keeps(_ link: Link) -> Bool {
        let apart = abs(nodes[link.from].height - nodes[link.to].height)
        return link.climb == 0 ? apart == 0 : apart <= link.climb + 0.005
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
            var joined = [Int](), isMoved = false
            for (index, node) in own.enumerated() where low[index] < high[index] {
                for meeting in met[node] {
                    let one = meetings[meeting]
                    guard local[one.first] >= 0, local[one.second] >= 0 else { continue }
                    let first = heights[local[one.first]] - nodes[one.first].height, second = heights[local[one.second]] - nodes[one.second].height
                    wanted[index] += first + (second - first) * one.share
                    low[index] = wanted[index]
                    high[index] = wanted[index]
                    joined.append(index)
                    if wanted[index] != nodes[node].height { isMoved = true }
                    break
                }
            }
            let owned = inside.filter { nodes[links[$0].from].rank == rank }
            // Decision 2611: a class no higher road moves, with nothing steep in it, stays as it is.
            guard isMoved || owned.contains(where: { !keeps(links[$0]) }) else { continue }
            let web = Web(count: own.count, links: owned.map { number in
                let link = links[number]
                return (place[local[link.from]], place[local[link.to]], link.climb, link.length)
            })
            // A junction's level middle goes with the road met there.
            while let index = joined.popLast() {
                for next in web.level(with: index) where low[next] < high[next] {
                    wanted[next] = wanted[index]
                    low[next] = wanted[index]
                    high[next] = wanted[index]
                    joined.append(next)
                }
            }
            for (index, height) in web.levelled(wanted, low: low, high: high).enumerated() { heights[local[own[index]]] = height }
        }
        return heights
    }

    /// `levels` (each `along` metres along a road) without the peaks and pits narrower than
    /// ``spikeWidth``: a steady slope, however steep, keeps its heights.
    static func withoutSpikes(_ levels: [Float], along: [Double]) -> [Float] {
        // The first and the last sample within ``spikeWidth`` of each.
        var from = [Int](), to = [Int](), first = 0, last = 0
        for index in along.indices {
            while along[index] - along[first] > spikeWidth { first += 1 }
            while last + 1 < along.count, along[last + 1] - along[index] <= spikeWidth { last += 1 }
            from.append(first)
            to.append(last)
        }
        let own = Array(along.indices)
        /// The highest that each height's surroundings hold up for ``spikeWidth`` metres: the
        /// lowest of each stretch that starts or ends somewhere there, the highest such stretch.
        func opened(_ levels: [Float]) -> [Float] {
            let ahead = least(levels, from: own, to: to), behind = least(levels, from: from, to: own)
            return zip(least(ahead.map { -$0 }, from: from, to: own), least(behind.map { -$0 }, from: own, to: to)).map { max(-$0, -$1) }
        }
        let flat = zip(levels, opened(levels)).map { min($0, $1 + spikeKept) }
        return zip(flat, opened(flat.map { -$0 })).map { max($0, -$1 - spikeKept) }
    }

    /// The least of `values` over each window `from[i]...to[i]`; neither end ever goes back, so
    /// each value is looked at once, however wide the windows.
    private static func least(_ values: [Float], from: [Int], to: [Int]) -> [Float] {
        // What may still be the least of a window to come, rising.
        var waiting = [Int](), head = 0, next = 0
        return values.indices.map { index in
            while next <= to[index] {
                while waiting.count > head, values[waiting[waiting.count - 1]] > values[next] { waiting.removeLast() }
                waiting.append(next)
                next += 1
            }
            while waiting[head] < from[index] { head += 1 }
            return values[waiting[head]]
        }
    }

    /// One class's nodes in a square, each with the nodes it is joined to.
    private struct Web {
        private var starts: [Int]
        private var ends: [(to: Int, climb: Float, length: Float)]

        private init(starts: [Int], ends: [(to: Int, climb: Float, length: Float)]) {
            self.starts = starts
            self.ends = ends
        }

        init(count: Int, links: [(from: Int, to: Int, climb: Float, length: Float)]) {
            starts = [Int](repeating: 0, count: count + 1)
            for link in links { starts[link.from + 1] += 1; starts[link.to + 1] += 1 }
            for index in 0..<count { starts[index + 1] += starts[index] }
            var next = starts
            ends = [(to: Int, climb: Float, length: Float)](repeating: (0, 0, 0), count: links.count * 2)
            for link in links {
                ends[next[link.from]] = (link.to, link.climb, link.length); next[link.from] += 1
                ends[next[link.to]] = (link.from, link.climb, link.length); next[link.to] += 1
            }
        }

        /// The nodes joined to `node` that are to be at its height.
        func level(with node: Int) -> [Int] { ends[starts[node]..<starts[node + 1]].filter { $0.climb == 0 }.map(\.to) }

        /// The highest heights at or under `heights` that climb no more than the links allow.
        private func under(_ heights: [Float]) -> [Float] {
            var lowest = heights
            var heap = Heap()
            func spread(_ node: Int) {
                for index in starts[node]..<starts[node + 1] {
                    let (to, climb, _) = ends[index]
                    let height = lowest[node] + climb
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
        private func over(_ heights: [Float]) -> [Float] {
            under(heights.map { -$0 }).map { -$0 }
        }

        /// `heights` held to the links' climbs between `low` and `high`: halfway between the
        /// highest road under them and the lowest over them, neither of a height that `low` and
        /// `high` keep the road from, so that a ridge is not felt further off than it moves the
        /// road. Between a place that may be no lower and one that may be no higher, too close
        /// for the climb, the links between climb as much more as it takes, evenly; there the
        /// road is cut no deeper than it is filled, or a long hill would sink and be as steep.
        func levelled(_ heights: [Float], low: [Float], high: [Float]) -> [Float] {
            let steep = heights.indices.contains { node in
                (starts[node]..<starts[node + 1]).contains { abs(heights[node] - heights[ends[$0].to]) > ends[$0].climb + 0.005 }
            }
            guard steep else { return heights }
            // Decision 2611: roads not joined to each other have no say in each other's heights,
            // so each is tried steeper only as often as it needs, and one that is nowhere near
            // its grade is not worked out at all.
            var levelled = heights
            var place = [Int](repeating: -1, count: heights.count)
            for road in roads() where !isAtRest(road, heights, low: low, high: high) {
                let found = part(road, place: &place).held(road.map { heights[$0] }, low: road.map { low[$0] }, high: road.map { high[$0] })
                for (index, node) in road.enumerated() { levelled[node] = found[index] }
            }
            return levelled
        }

        /// The nodes joined to each other, each such set in ascending order.
        private func roads() -> [[Int]] {
            var seen = [Bool](repeating: false, count: starts.count - 1)
            var roads: [[Int]] = []
            for first in seen.indices where !seen[first] {
                seen[first] = true
                var road = [first], next = 0
                while next < road.count {
                    for index in starts[road[next]]..<starts[road[next] + 1] where !seen[ends[index].to] {
                        seen[ends[index].to] = true
                        road.append(ends[index].to)
                    }
                    next += 1
                }
                road.sort()
                roads.append(road)
            }
            return roads
        }

        /// Whether `road`'s heights are all within what they may be and each link clear of its
        /// climb by more than a height's rounding: held to them, they are what they were.
        private func isAtRest(_ road: [Int], _ heights: [Float], low: [Float], high: [Float]) -> Bool {
            road.allSatisfy { node in
                low[node] <= heights[node] && heights[node] <= high[node] && (starts[node]..<starts[node + 1]).allSatisfy {
                    let apart = abs(heights[node] - heights[ends[$0].to])
                    return apart == 0 || apart + 0.001 <= ends[$0].climb
                }
            }
        }

        /// `road`, all the nodes joined to each other, as a web of its own. `place` is all -1,
        /// and left so.
        private func part(_ road: [Int], place: inout [Int]) -> Web {
            guard road.count < place.count else { return self }
            for (index, node) in road.enumerated() { place[node] = index }
            var starts = [0], ends: [(to: Int, climb: Float, length: Float)] = []
            for node in road {
                for end in self.ends[self.starts[node]..<self.starts[node + 1]] { ends.append((place[end.to], end.climb, end.length)) }
                starts.append(ends.count)
            }
            for node in road { place[node] = -1 }
            return Web(starts: starts, ends: ends)
        }

        /// ``levelled(_:low:high:)`` of nodes all joined to each other.
        private func held(_ heights: [Float], low: [Float], high: [Float]) -> [Float] {
            var web = self
            var low = low
            var needed = [Float](repeating: 1, count: heights.count)
            /// The links as steep as `needed` has them, `eased` with a little to spare.
            func steepen(eased: Bool) {
                for node in heights.indices {
                    for index in starts[node]..<starts[node + 1] {
                        var more = max(needed[node], needed[ends[index].to])
                        guard more > 1 else { continue }
                        if eased { more *= Map3DRoadSlope.steepeningEase }
                        web.ends[index].climb = ends[index].climb * more
                        if eased {
                            let give = ends[index].climb > 0 ? Map3DRoadSlope.slopeGive : Map3DRoadSlope.levelGive
                            web.ends[index].climb += give * ends[index].length * (more - 1)
                        }
                    }
                }
            }
            var ceiling = under(high), floor = over(low), isEased = true
            for _ in 0..<Map3DRoadSlope.steepenings {
                let stuck = heights.indices.filter { floor[$0] > ceiling[$0] + 0.01 }
                guard !stuck.isEmpty else { break }
                for node in stuck {
                    needed[node] *= Map3DRoadSlope.steepening
                    low[node] = max(low[node], heights[node] - Map3DRoadSlope.tallestFill)
                }
                steepen(eased: false)
                ceiling = web.under(high); floor = web.over(low); isEased = false
            }
            if !isEased {
                steepen(eased: true)
                ceiling = web.under(high); floor = web.over(low)
            }
            let up = web.over(zip(heights, ceiling).map { min($0, $1) }), down = web.under(zip(heights, floor).map { max($0, $1) })
            return heights.indices.map { node in
                let road = floor[node] <= ceiling[node] ? (up[node] + down[node]) * 0.5 : (floor[node] + ceiling[node]) * 0.5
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
