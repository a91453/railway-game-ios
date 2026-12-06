import Foundation
@testable import GameCore
import XCTest

/// Decision 1199 (TICK-PERF): verifies that every zero-allocation fast path,
/// spatial index, platform index, and incremental track-release shortcut
/// matches the exact reference computation bit for bit.
final class TickPerf1199Tests: XCTestCase {
    func testBlockedTrackSingleStretchMatchesTrackCover() throws {
        for blocks in [false, true] {
            var world = try TickScaleReportTests.world(trains: 10, layout: .meet, blocks: blocks, budget: 900)
            for _ in 0..<30 { try world.advance(ticks: 1) }
            var memo = GameWorld.DirectionMemo()
            let holders = world.trackHolders(memo: &memo)
            let foulingEnds = world.foulingEndsTable(memo: &memo.paths)
            for train in world.trains {
                let blocked = world.blockedTrack(except: train.id, holders: holders)
                for edge in world.network.edges {
                    let length = edge.length
                    let samples: [(Int64, Int64)] = [
                        (0, length),
                        (0, min(length, 1_024)),
                        (max(0, length - 1_024), length),
                        (length / 4, min(length, (length * 3) / 4)),
                        (length / 2, length / 2),
                    ]
                    for traversal in [TrackTraversal(edge: edge.id, direction: .forward), TrackTraversal(edge: edge.id, direction: .backward)] {
                        for (from, to) in samples where from <= to {
                            let stretch = TrackStretch(traversal: traversal, from: from, to: to)
                            let fast = blocked.blocks(stretch, in: world.network, foulingEnds: foulingEnds)
                            let slow = blocked.blocks(world.cover(of: [stretch]), in: world.network)
                            XCTAssertEqual(fast, slow, "blocks(\(stretch)) mismatch for train \(train.id), blocks=\(blocks)")
                        }
                    }
                }
            }
        }
    }

    func testBlockBoundaryFastPathMatchesExhaustive() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 500_000, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        try world.setTrafficControl(true)
        world.setBlockSections(true)
        // Build a 3-edge chain with lengths shorter than, multiple of, and non-multiple of blockLength (96_000), plus a junction.
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 50_000, y: 8_192))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 50_000 + 192_000, y: 8_192))
        let n4 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 50_000 + 192_000 + 230_000, y: 8_192))
        let n5 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024 + 50_000 + 192_000 + 20_000, y: 12_000))
        let e1 = try world.buildTrackEdge(from: n1, to: n2)
        let e2 = try world.buildTrackEdge(from: n2, to: n3)
        let e3 = try world.buildTrackEdge(from: n3, to: n4)
        _ = try world.buildTrackEdge(from: n3, to: n5) // Makes n3 a junction

        func referenceBoundaries(on stretch: TrackStretch, upTo limit: Int64) -> [Int64] {
            guard let edge = world.network.edge(stretch.traversal.edge) else { return [] }
            let forward = stretch.traversal.direction == .forward
            let low = stretch.from
            let high = limit >= stretch.to - low ? stretch.to : low + limit
            guard low <= high else { return [] }
            var points: [Int64] = [0, edge.length]
            var block = GameWorld.blockLength
            while block < edge.length {
                points.append(forward ? block : edge.length - block)
                block += GameWorld.blockLength
            }
            func isClear(_ chainage: Int64) -> Bool {
                let spans = world.network.spans(of: edge.id, length: edge.length)
                return !spans.contains { $0.start <= chainage && chainage <= $0.end && world.network.foulingSpans[$0]?.isEmpty == false }
            }
            func isBoundary(_ chainage: Int64) -> Bool {
                if (world.network.node(edge.from)?.ends.count ?? 0) > 2, chainage < RailwayNetwork.junctionZone { return false }
                if (world.network.node(edge.to)?.ends.count ?? 0) > 2, edge.length - chainage < RailwayNetwork.junctionZone { return false }
                guard chainage == 0 || chainage == edge.length || chainage % GameWorld.blockLength == 0 else { return false }
                return isClear(chainage)
            }
            return points
                .filter { $0 > low || ($0 == low && low == 0) }
                .filter { $0 <= high && ($0 < stretch.to || stretch.to == edge.length) }
                .filter { isBoundary(forward ? $0 : edge.length - $0) }
                .sorted()
                .map { $0 - low }
        }

        let forwardStretches = [
            TrackStretch(traversal: TrackTraversal(edge: e1, direction: .forward), from: 12_000, to: world.network.edge(e1)!.length),
            TrackStretch(traversal: TrackTraversal(edge: e2, direction: .forward), from: 0, to: world.network.edge(e2)!.length),
            TrackStretch(traversal: TrackTraversal(edge: e3, direction: .forward), from: 0, to: 210_000),
        ]
        let backwardStretches = [
            TrackStretch(traversal: TrackTraversal(edge: e3, direction: .backward), from: 15_000, to: world.network.edge(e3)!.length),
            TrackStretch(traversal: TrackTraversal(edge: e2, direction: .backward), from: 0, to: world.network.edge(e2)!.length),
            TrackStretch(traversal: TrackTraversal(edge: e1, direction: .backward), from: 0, to: 40_000),
        ]
        for stretches in [forwardStretches, backwardStretches] {
            var ends: [Int64] = []
            var acc: Int64 = 0
            for s in stretches {
                acc += s.to - s.from
                ends.append(acc)
            }
            let envelopes = GameWorld.AuthorityEnvelopes(stretches: stretches, ends: ends, base: [])
            var probe: Int64 = 0
            while probe <= envelopes.length + 10_000 {
                // Reference atOrBefore
                var refBefore: Int64 = 0
                if probe > 0 {
                    let last = ends.firstIndex { probe <= $0 } ?? stretches.count - 1
                    let d = min(probe, envelopes.length)
                    for idx in stride(from: last, through: 0, by: -1) {
                        let start = idx == 0 ? 0 : ends[idx - 1]
                        let lim = idx == last ? d - start : ends[idx] - start
                        if let along = referenceBoundaries(on: stretches[idx], upTo: lim).last {
                            refBefore = start + along
                            break
                        }
                    }
                }
                XCTAssertEqual(world.blockBoundary(envelopes, atOrBefore: probe), refBefore, "atOrBefore mismatch at \(probe)")

                // Reference after
                var refAfter: Int64? = nil
                if let first = ends.firstIndex(where: { probe < $0 }) {
                    for idx in first..<stretches.count {
                        let start = idx == 0 ? 0 : ends[idx - 1]
                        let s = stretches[idx]
                        if let along = referenceBoundaries(on: s, upTo: s.to - s.from).first(where: { start + $0 > probe }) {
                            refAfter = start + along
                            break
                        }
                    }
                }
                XCTAssertEqual(world.blockBoundary(envelopes, after: probe), refAfter, "after mismatch at \(probe)")
                probe += 17_321
            }
        }
    }

    func testRailwayNetworkPlatformIndexMatchesScan() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_000, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 65_024, y: 8_192))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 129_024, y: 8_192))
        let e1 = try world.buildTrackEdge(from: n1, to: n2)
        let e2 = try world.buildTrackEdge(from: n2, to: n3)
        let s1 = try world.buildStation(named: "A", at: PlanPoint(x: 10_000, y: 10_240)).id
        try world.addTrackPlatform(s1, on: e1, from: 4_096, to: 12_288)
        let s2 = try world.buildStation(named: "B", at: PlanPoint(x: 40_000, y: 10_240)).id
        try world.addTrackPlatform(s2, on: e1, from: 32_768, to: 40_960)
        try world.addTrackPlatform(s1, on: e2, from: 4_096, to: 12_288)

        func assertIndexesMatch(_ net: RailwayNetwork) {
            for edge in [e1, e2] {
                XCTAssertEqual(net.platforms(on: edge), net.platforms.filter { $0.edge == edge })
            }
            for station in [s1, s2] {
                XCTAssertEqual(net.platforms(of: station), net.platforms.filter { $0.station == station })
            }
        }
        assertIndexesMatch(world.network)

        // Removing a platform updates both edge and station indexes cleanly.
        try world.removeTrackPlatform(s1, on: e2, from: 4_096)
        assertIndexesMatch(world.network)

        // Codable round-trip rebuilds indexes identically and preserves Equatable.
        let data = try JSONEncoder().encode(world.network)
        let decoded = try JSONDecoder().decode(RailwayNetwork.self, from: data)
        XCTAssertEqual(decoded, world.network)
        assertIndexesMatch(decoded)
    }

    func testTrainIndexFastHandlesExtremeAndMissingIDsWithoutOverflow() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_000, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        XCTAssertNil(world.train(id: TrainID(rawValue: Int.min)))
        XCTAssertNil(world.train(id: TrainID(rawValue: -1)))
        XCTAssertNil(world.train(id: TrainID(rawValue: 0)))
        XCTAssertNil(world.train(id: TrainID(rawValue: 1)))
        XCTAssertNil(world.train(id: TrainID(rawValue: Int.max)))

        let t1 = try world.purchaseTrain(named: "T1").id
        let t2 = try world.purchaseTrain(named: "T2").id
        XCTAssertEqual(world.train(id: t1)?.id, t1)
        XCTAssertEqual(world.train(id: t2)?.id, t2)
        XCTAssertNil(world.train(id: TrainID(rawValue: Int.min)))
        XCTAssertNil(world.train(id: TrainID(rawValue: -1)))
        XCTAssertNil(world.train(id: TrainID(rawValue: 0)))
        XCTAssertNil(world.train(id: TrainID(rawValue: Int.max)))
    }

    func testFollowerCutOffIndexAndReleaseAuditOnMultiTrainWorlds() throws {
        for blocks in [false, true] {
            var world = try TickScaleReportTests.world(trains: 12, layout: .meet, blocks: blocks, budget: 900)
            var unchecked = world
            for _ in 0..<180 { try unchecked.advance(ticks: 1) }
            let (_, audit) = try AnswerAuditTests.audited {
                let (_, holderAudit) = try HolderUpdateTests.audited {
                    for _ in 0..<180 { try world.advance(ticks: 1) }
                }
                XCTAssertGreaterThan(holderAudit.updates, 0)
            }
            XCTAssertEqual(world, unchecked, "audited run diverged for blocks=\(blocks)")
            XCTAssertGreaterThan(audit.checked, 0, "expected audited checks for blocks=\(blocks)")
        }
    }
}
