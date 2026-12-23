@testable import GameCore
import XCTest

/// Decision 1896: laying track asks only the track near by, and drives only
/// the lines an edit can touch, with the answers of asking everything. Each
/// shortcut is compared with the rule it stands for, kept here as the
/// reference, and what it leaves to do is counted, on a network and on one
/// many times its size; nothing here reads a clock.
final class TrackEditCostTests: XCTestCase {
    /// SplitMix64: the same networks on every run.
    private struct Generator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func value(in range: ClosedRange<Int64>) -> Int64 {
            range.lowerBound + Int64(next() % UInt64(range.upperBound - range.lowerBound + 1))
        }
    }

    // MARK: - The edges near a box

    /// Adds an edge however it lies, crossing and close to others; `nil`,
    /// and nothing added, where the shape has no geometry.
    @discardableResult
    private func addEdge(_ from: TrackNodeID, _ to: TrackNodeID, curve: TrackCurve = .straight, in network: inout RailwayNetwork) -> TrackEdgeID? {
        guard from != to, let geometry = TrackGeometry(from: network.node(from)!.position, to: network.node(to)!.position, curve: curve) else { return nil }
        return network.addEdge(from: from, to: to, curve: curve, profile: .uniform, structure: .surface, geometry: geometry, next: network.nextEdgeNumber + 1)
    }

    private func addNode(_ x: Int64, _ y: Int64, _ z: Int64 = 0, in network: inout RailwayNetwork) -> TrackNodeID {
        network.addNode(at: WorldCoordinate(x: x, y: y, z: z), next: network.nextNodeNumber + 1)
    }

    /// Short edges, long ones and ones too wide for the grid's squares, on
    /// both sides of the origin, some curved.
    private func randomNetwork(_ random: inout Generator, edges: Int) -> RailwayNetwork {
        var network = RailwayNetwork()
        for _ in 0..<edges {
            let reach: Int64 = [600, 6_000, 60_000, 400_000][Int(random.next() % 4)]
            let x = random.value(in: -200_000...200_000), y = random.value(in: -200_000...200_000)
            let from = random.next() % 3 == 0 && !network.nodes.isEmpty
                ? network.nodes[Int(random.next() % UInt64(network.nodes.count))].id
                : addNode(x, y, random.value(in: 0...1) * 512, in: &network)
            let start = network.node(from)!.position
            let to = addNode(start.x + random.value(in: -reach...reach), start.y + random.value(in: -reach...reach), start.z, in: &network)
            let end = network.node(to)!.position
            let curve: TrackCurve = random.next() % 2 == 0 ? .straight : .cubic(
                PlanPoint(x: start.x + (end.x - start.x) / 3 + reach / 8, y: start.y + (end.y - start.y) / 3),
                PlanPoint(x: start.x + (end.x - start.x) * 2 / 3, y: start.y + (end.y - start.y) * 2 / 3 + reach / 8)
            )
            addEdge(from, to, curve: curve, in: &network)
        }
        return network
    }

    /// The grid never misses an edge the rules' own tests pass, lists each
    /// once in order, and forgets an edge taken out, on random networks.
    func testTheGridFindsEveryEdgeThatGoingThroughThemAllFinds() {
        var random = Generator(state: 1_896)
        var found = 0
        for _ in 0..<12 {
            var network = randomNetwork(&random, edges: 60)
            for round in 0..<3 {
                for _ in 0..<40 {
                    let x = random.value(in: -260_000...260_000), y = random.value(in: -260_000...260_000), z = random.value(in: 0...512)
                    let wide = random.value(in: 0...(round == 0 ? 2_000 : 90_000)), high = random.value(in: 0...20_000)
                    let box = PlanBox(minimum: PlanPoint(x: x, y: y), maximum: PlanPoint(x: x + wide, y: y + high), lowest: z, highest: z)
                    for margin in [0, RailwayNetwork.trackSpacing] {
                        let near = network.edgeGrid.edges(near: box, margin: margin)
                        XCTAssertEqual(near, Set(near).sorted(), "each once, in order")
                        XCTAssertTrue(near.allSatisfy { network.edge($0) != nil }, "only edges the network has")
                        let asked = near.filter { id in
                            let other = network.planBox(of: network.edge(id)!)!
                            return margin == 0 ? other.meets(box) : other.mayComeClose(to: box)
                        }
                        let all = network.edges.filter { edge in
                            let other = network.planBox(of: edge)!
                            return margin == 0 ? other.meets(box) : other.mayComeClose(to: box)
                        }
                        XCTAssertEqual(asked, all.map(\.id))
                        found += all.count
                    }
                }
                for edge in network.edges where random.next() % 4 == 0 { network.removeEdge(edge.id) }
            }
        }
        XCTAssertGreaterThan(found, 500, "the boxes meet track")
    }

    /// The edges at some nodes are those with an end there.
    func testTheEdgesEndingAtNodesAreThoseWithAnEndThere() {
        var random = Generator(state: 29)
        let network = randomNetwork(&random, edges: 80)
        for _ in 0..<20 {
            let nodes = Set(network.nodes.map(\.id).filter { _ in random.next() % 5 == 0 })
            XCTAssertEqual(network.edges(endingAt: nodes), Set(network.edges.filter { nodes.contains($0.from) || nodes.contains($0.to) }.map(\.id)))
        }
    }

    /// The fouling kept up as edges come, one by one and as a batch, and go
    /// is the fouling worked out from nothing, on tracks close together.
    func testTheFoulingKeptUpIsTheFoulingWorkedOutAgain() {
        var random = Generator(state: 53)
        var fouled = 0
        for batched in [false, true] {
            for _ in 0..<6 {
                var network = RailwayNetwork()
                let nodes = (0..<24).map { _ in addNode(random.value(in: 0...9_000), random.value(in: 0...1_200), in: &network) }
                if batched { network.beginDeferringFouling() }
                for _ in 0..<30 {
                    addEdge(nodes[Int(random.next() % 24)], nodes[Int(random.next() % 24)], in: &network)
                }
                if batched { network.endDeferringFouling() }
                XCTAssertEqual(network.foulingSpans, network.workOutFouling())
                fouled += network.foulingSpans.count
                for edge in network.edges where random.next() % 3 == 0 { network.removeEdge(edge.id) }
                XCTAssertEqual(network.foulingSpans, network.workOutFouling(), "after taking edges out")
            }
        }
        XCTAssertGreaterThan(fouled, 100, "tracks foul each other")
    }

    /// Double track `kilometres` long, in 200 m edges.
    private func doubleTrack(kilometres: Int64) -> RailwayNetwork {
        var network = RailwayNetwork()
        network.beginDeferringFouling()
        for track in 0..<2 {
            var last = addNode(0, Int64(track) * 320, in: &network)
            for step in 1...(kilometres * 5) {
                let next = addNode(step * 12_800, Int64(track) * 320, in: &network)
                addEdge(last, next, in: &network)
                last = next
            }
        }
        network.endDeferringFouling()
        return network
    }

    /// A new edge is checked against as many edges on 100 km of double
    /// track as on 5 km: the ones beside it.
    func testANewEdgeIsCheckedAgainstTheTrackBesideItHoweverMuchThereIs() {
        let box = PlanBox(minimum: PlanPoint(x: 160_000, y: 640), maximum: PlanPoint(x: 172_800, y: 640), lowest: 0, highest: 0)
        let counts = [Int64(5), 100].map { kilometres -> Int in
            let network = doubleTrack(kilometres: kilometres)
            XCTAssertEqual(network.edges.count, Int(kilometres) * 10)
            return network.edgeGrid.edges(near: box, margin: RailwayNetwork.trackSpacing).count
        }
        XCTAssertEqual(counts[0], counts[1])
        XCTAssertLessThanOrEqual(counts[1], 12)
    }

    // MARK: - The lines an edit can touch

    private struct Built {
        var world: GameWorld
        let edges: [TrackEdgeID]
        let nodes: [TrackNodeID]
        let line: LineID
        let train: TrainID
    }

    /// Three 64 m edges in a row at `y` of `gauge`, a station on the first
    /// and the last, and a line between them with a train of `type` on it.
    private func addLine(_ gauge: TrackGauge, y: Int64, type: TrainType, to world: GameWorld, named name: String) throws -> Built {
        var world = world
        let nodes = try [2_048, 6_144, 10_240, 14_336].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let edges = try (0..<3).map { try world.buildTrackEdge(from: nodes[$0], to: nodes[$0 + 1], gauge: gauge) }
        let a = try world.buildStation(named: name + " A", at: PlanPoint(x: 4_096, y: y + 512)).id
        try world.addTrackPlatform(a, on: edges[0], from: 0, to: 4_096)
        let b = try world.buildStation(named: name + " B", at: PlanPoint(x: 12_288, y: y + 512)).id
        try world.addTrackPlatform(b, on: edges[2], from: 0, to: 4_096)
        let line = try world.createLine(named: name, stops: [a, b]).id
        let train = try world.purchaseTrain(named: name, as: type).id
        try world.assignTrain(train, to: line)
        return Built(world: world, edges: edges, nodes: nodes, line: line, train: train)
    }

    private func emptyWorld() throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 262_144),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500))
        )
    }

    private func types(in world: GameWorld) -> [TrainID: TrainType?] {
        Dictionary(uniqueKeysWithValues: world.trains.map { ($0.id, $0.type) })
    }

    /// Laying track drives no line whose trains run on all the track it can
    /// reach, however many lines there are.
    func testNoLineIsDrivenForGaugesWhereItsTrainsRunOnAllItsTrack() throws {
        var world = try emptyWorld()
        for index in 0..<12 {
            let real = index % 2 == 0
            world = try addLine(real ? .cape : .shinkansen, y: 4_096 + Int64(index) * 8_192, type: real ? .emu3000 : .highSpeed, to: world, named: "Line \(index)").world
        }
        XCTAssertEqual(world.linesToDriveForGauges(types(in: world)), [])
        XCTAssertTrue(world.lines.allSatisfy { $0.assignedTrains.count == 1 })
    }

    /// A line is driven once track its trains do not run on is joined to
    /// its own, wherever that lies; its trains stay while its way keeps to
    /// theirs, and leave when it does not.
    func testALineIsDrivenOnceTrackItsTrainsDoNotRunOnIsJoinedToIts() throws {
        let first = try addLine(.cape, y: 4_096, type: .emu3000, to: emptyWorld(), named: "Cape")
        let second = try addLine(.shinkansen, y: 20_480, type: .highSpeed, to: first.world, named: "High speed")
        var world = second.world
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 4_096))
        try world.buildTrackEdge(from: first.nodes[3], to: end, gauge: .standard)
        XCTAssertEqual(world.linesToDriveForGauges(types(in: world)).map { world.lines[$0].id }, [first.line], "the other line's track is as it was")
        XCTAssertEqual(world.line(id: first.line)?.assignedTrains, [first.train], "its way does not run there")

        try world.removeTrackEdge(first.edges[1])
        XCTAssertEqual(world.line(id: first.line)?.assignedTrains, [first.train], "no way through takes no train off")
        try world.buildTrackEdge(from: first.nodes[1], to: first.nodes[2], gauge: .standard)
        XCTAssertEqual(world.line(id: first.line)?.assignedTrains, [], "its way runs over it now")
        XCTAssertEqual(world.line(id: second.line)?.assignedTrains, [second.train])
    }

    /// A new depot is checked against the lines whose track its own joins,
    /// and still refused where it is on one's only way.
    func testANewDepotIsCheckedAgainstTheLinesItsTrackJoins() throws {
        var world = try emptyWorld()
        var built: [Built] = []
        for index in 0..<8 {
            built.append(try addLine(.cape, y: 4_096 + Int64(index) * 8_192, type: .emu3000, to: world, named: "Line \(index)"))
            world = built[index].world
        }
        let beside = try world.buildStation(named: "Yard", at: PlanPoint(x: 18_432, y: 4_096 + 512)).id
        XCTAssertEqual(world.linesOnTrack(of: beside).map(\.id), [], "a station with no platform is in no one's way")
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 4_096))
        let siding = try world.buildTrackEdge(from: built[0].nodes[3], to: end)
        try world.addTrackPlatform(beside, on: siding, from: 1_024, to: 5_120)
        XCTAssertEqual(world.linesOnTrack(of: beside).map(\.id), [built[0].line])
        try world.setStationDepot(beside, to: true)
        XCTAssertTrue(world.station(id: beside)?.isDepot == true)

        let middle = try world.buildStation(named: "Middle", at: PlanPoint(x: 8_192, y: 4_096 + 2 * 8_192 + 512)).id
        try world.addTrackPlatform(middle, on: built[2].edges[1], from: 0, to: 4_096)
        let before = world
        XCTAssertThrowsError(try world.setStationDepot(middle, to: true)) { XCTAssertEqual($0 as? GameError, .depotBlocksLine(built[2].line)) }
        XCTAssertEqual(world, before)
    }

    // MARK: - The trains near a new edge

    /// The first train holding track within a junction's reach of a node is
    /// the one that working out what every train holds finds, with trains
    /// standing at the ends and in the middle of edges, and near a turnout.
    func testTheTrainNearANewEdgeIsTheOneThatAskingEveryTrainFinds() throws {
        var world = try emptyWorld()
        var nodes: [TrackNodeID] = []
        var edges: [TrackEdgeID] = []
        for row in 0..<4 {
            let y = 8_192 + Int64(row) * 8_192
            let line = try [0, 1, 2, 3].map { try world.buildTrackNode(at: WorldCoordinate(x: 2_048 + $0 * 6_144, y: y)) }
            edges += try (0..<3).map { try world.buildTrackEdge(from: line[$0], to: line[$0 + 1]) }
            let branch = try world.buildTrackNode(at: WorldCoordinate(x: 14_336 + 6_144, y: y + 380))
            edges.append(try world.buildTrackEdge(from: line[2], to: branch))
            nodes += line + [branch]
        }
        try world.setTrafficControl(true)
        for (index, offset) in [(0, 600), (1, 3_000), (2, 5_800), (4, 6_144), (7, 700), (9, 1_100), (13, 5_300), (15, 3_000)] as [(Int, Int64)] {
            let train = try world.purchaseTrain(named: "Train \(index)", as: .emu3000).id
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edges[index], direction: .forward), offset: offset))
        }
        var near = 0
        for first in nodes {
            for second in [first, nodes[0], nodes[7]] {
                let asked = world.firstTrainHolding(within: [first, second])
                let reference = world.trains.first { train in
                    world.held(train).contains { resource in [first, second].contains { world.isWithinJunctionZone(resource, of: $0) } }
                }
                XCTAssertEqual(asked, reference?.id)
                if reference != nil { near += 1 }
            }
        }
        XCTAssertGreaterThan(near, 10)
        XCTAssertLessThan(near, nodes.count * 3)
    }
}
