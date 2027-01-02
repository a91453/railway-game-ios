import XCTest
@testable import GamePresentation

/// Decision 2611: roads' heights held to a grade with what cannot move left out, each bit as it was
/// before, when every road of a square was worked out with the others as often as the worst of them.
final class Map3DRoadSlopeSpeedupTests: XCTestCase {
    typealias Slope = Map3DRoadSlope

    /// A fixed run of numbers (SplitMix64), from 0 up to 1.
    private struct Dice {
        var state: UInt64
        mutating func roll() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
    }

    /// Some roads of three classes over hills `steepness` steep, joined, meeting higher ones, with
    /// level stretches and heights that stay.
    private func streets(_ dice: inout Dice, steepness: Double) -> Slope {
        var slope = Slope()
        var roads: [(rank: Int, nodes: Range<Int>)] = []
        for _ in 0..<14 {
            let rank = Int(dice.roll() * 3), x = dice.roll() * 500, z = dice.roll() * 500, turn = dice.roll() * 2 * .pi
            let first = slope.nodes.count, count = 8 + Int(dice.roll() * 90), grade = Float(0.05 + dice.roll() * 0.1)
            let isPlain = dice.roll() < 0.3, phase = dice.roll() * 6
            for index in 0..<count {
                let s = Double(index) * 2
                let h = isPlain ? Float(40) : Float(40 + steepness * (6 * sin(s / 17 + phase) + 2 * sin(s / 5)))
                let stays = dice.roll() < 0.04
                slope.nodes.append(.init(x: x + cos(turn) * s, z: z + sin(turn) * s, height: h, low: stays ? h : h - 4.5, high: stays ? h : h + 2.6, rank: rank))
                if index > 0 {
                    slope.links.append(.init(from: first + index - 1, to: first + index, climb: dice.roll() < 0.06 ? 0 : grade * 2, length: 2))
                }
            }
            roads.append((rank, first..<first + count))
        }
        for (number, road) in roads.enumerated() {
            for other in roads[..<number] where dice.roll() < 0.35 {
                let here = Self.one(of: road.nodes, &dice), there = Self.one(of: other.nodes, &dice)
                if road.rank == other.rank {
                    slope.links.append(.init(from: here, to: there, climb: dice.roll() < 0.5 ? 0 : abs(slope.nodes[here].height - slope.nodes[there].height), length: 0))
                } else {
                    let (low, high, road) = road.rank < other.rank ? (here, there, other) : (there, here, road)
                    let first = min(high, road.nodes.upperBound - 2)
                    slope.meetings.append(.init(node: low, first: first, second: first + 1, share: Float(dice.roll())))
                }
            }
        }
        return slope
    }

    private static func one(of nodes: Range<Int>, _ dice: inout Dice) -> Int { nodes.lowerBound + Int(dice.roll() * Double(nodes.count)) }

    func testEveryHeightIsTheSameToTheBit() {
        var dice = Dice(state: 2_611), moved = 0
        for round in 0..<60 {
            let slope = streets(&dice, steepness: [0, 0.1, 0.4, 1][round % 4])
            let before = Reference(nodes: slope.nodes, links: slope.links, meetings: slope.meetings).levelled()
            let now = slope.levelled()
            XCTAssertEqual(now.map(\.bitPattern), before.map(\.bitPattern), "round \(round)")
            moved += zip(now, slope.nodes).filter { $0 != $1.height }.count
        }
        XCTAssertGreaterThan(moved, 1_000, "the hills do move the roads")
    }

    /// ``Map3DRoadSlope/levelled()`` as it was before decision 2611, whole.
    private struct Reference {
        typealias Link = Map3DRoadSlope.Link
        typealias Meeting = Map3DRoadSlope.Meeting
        let nodes: [Map3DRoadSlope.Node], links: [Link], meetings: [Meeting]

        /// Every node's height, its road held to its links' climbs.
        func levelled() -> [Float] {
            let steep = links.contains { abs(nodes[$0.from].height - nodes[$0.to].height) > $0.climb + 0.005 }
            guard steep else { return nodes.map(\.height) }
            // The squares each node lies in, and how much each has to say there.
            let half = Slope.block / 2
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
            let half = Slope.block / 2
            return Int(((metres - Slope.blockMargin) / half).rounded(.down)) - 1...Int(((metres + Slope.blockMargin) / half).rounded(.down))
        }

        /// The heights of one square's nodes, class by class.
        private func levelled(_ square: [Int], local: [Int], links inside: [Int], met: [[Int]]) -> [Float] {
            var heights = square.map { nodes[$0].height }
            for rank in Set(square.map { nodes[$0].rank }).sorted(by: >) {
                let own = square.filter { nodes[$0].rank == rank }
                var place = [Int](repeating: -1, count: square.count)
                for (index, node) in own.enumerated() { place[local[node]] = index }
                var wanted = own.map { nodes[$0].height }, low = own.map { nodes[$0].low }, high = own.map { nodes[$0].high }
                var joined = [Int]()
                for (index, node) in own.enumerated() where low[index] < high[index] {
                    for meeting in met[node] {
                        let one = meetings[meeting]
                        guard local[one.first] >= 0, local[one.second] >= 0 else { continue }
                        let first = heights[local[one.first]] - nodes[one.first].height, second = heights[local[one.second]] - nodes[one.second].height
                        wanted[index] += first + (second - first) * one.share
                        low[index] = wanted[index]
                        high[index] = wanted[index]
                        joined.append(index)
                        break
                    }
                }
                let web = Web(count: own.count, links: inside.compactMap { number in
                    let link = links[number]
                    guard nodes[link.from].rank == rank else { return nil }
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

        /// One class's nodes in a square, each with the nodes it is joined to.
        private struct Web {
            private var starts: [Int]
            private var ends: [(to: Int, climb: Float, length: Float)]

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
                var web = self
                var low = low
                var needed = [Float](repeating: 1, count: heights.count)
                /// The links as steep as `needed` has them, `eased` with a little to spare.
                func steepen(eased: Bool) {
                    for node in heights.indices {
                        for index in starts[node]..<starts[node + 1] {
                            var more = max(needed[node], needed[ends[index].to])
                            guard more > 1 else { continue }
                            if eased { more *= Slope.steepeningEase }
                            web.ends[index].climb = ends[index].climb * more
                            if eased {
                                let give = ends[index].climb > 0 ? Slope.slopeGive : Slope.levelGive
                                web.ends[index].climb += give * ends[index].length * (more - 1)
                            }
                        }
                    }
                }
                var ceiling = under(high), floor = over(low), isEased = true
                for _ in 0..<Slope.steepenings {
                    let stuck = heights.indices.filter { floor[$0] > ceiling[$0] + 0.01 }
                    guard !stuck.isEmpty else { break }
                    for node in stuck {
                        needed[node] *= Slope.steepening
                        low[node] = max(low[node], heights[node] - Slope.tallestFill)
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
}
