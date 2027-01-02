import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1297 (ONTRACK-SET-ORDER): `RealLineLaying.onTrack(nearest:among:in:)`
/// iterates `edges.sorted()` so exact distance ties always pick the lowest
/// `TrackEdgeID` deterministically, independent of `Set` hash order.
final class RealLineJoiningTests: XCTestCase {
    func testCorridorCutsScreenBeforePricingAndIsolateEachTrial() throws {
        let metre = WorldCoordinate.unitsPerMetre
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        func point(_ metres: Int64, y: Int64 = 0) -> WorldCoordinate {
            WorldCoordinate(x: 4096 + metres * metre, y: 4096 + y * metre)
        }
        let start = try world.buildTrackNode(at: point(0))
        let end = try world.buildTrackNode(at: point(240))
        let edge = try world.buildTrackEdge(from: start, to: end)
        var copies = 0
        var cuts = RealLineLaying.CorridorCuts(in: world) {
            copies += 1
            return $0.pricingCopy()
        }
        XCTAssertTrue(cuts.mayBeCut(near: point(0), far: point(240)))
        XCTAssertFalse(cuts.mayBeCut(near: point(60, y: 2), far: point(120)))
        XCTAssertFalse(cuts.mayBeCut(near: point(1), far: point(120)))
        XCTAssertFalse(cuts.mayBeCut(near: point(0), far: point(239)))
        XCTAssertEqual(copies, 0)
        XCTAssertTrue(cuts.mayBeCut(near: point(60, y: 1), far: point(60)), "the first cut supplies the second node")
        XCTAssertTrue(cuts.mayBeCut(near: point(0), far: point(60)))

        // Compare both directions with independent, unfiltered trials.
        // The second cut must see the first cut's pieces, the next trial
        // must not. A point exactly a metre away is still in reach.
        func reference(_ near: WorldCoordinate, _ far: WorldCoordinate) -> Bool {
            var trial = world.pricingCopy()
            for at in [near, far] where !trial.network.nodes.contains(where: { $0.position == at }) {
                guard let under = RealLineLaying.edge(under: at, in: trial),
                      (try? trial.splitTrackEdge(under.edge, at: under.distance)) != nil else { return false }
            }
            return true
        }
        // Decision 1889: the copy it takes by itself leaves the passengers
        // alone, and answers the same.
        var byItself = RealLineLaying.CorridorCuts(in: world)
        for direction in [Int64(1), -1] {
            for step in 0..<RealLineLaying.corridorTries {
                let x = 120 + direction * Int64(step)
                let near = point(x, y: step == 0 ? 1 : 0)
                let far = point(x + direction * (step.isMultiple(of: 2) ? 1 : 40))
                let expected = reference(near, far)
                XCTAssertEqual(expected, !step.isMultiple(of: 2))
                XCTAssertEqual(cuts.mayBeCut(near: near, far: far), expected)
                XCTAssertEqual(byItself.mayBeCut(near: near, far: far), expected)
            }
        }
        XCTAssertEqual(copies, 1)
        XCTAssertEqual(world.network.edges.map(\.id), [edge])
    }

    func testCorridorSamplesKeepTheFirstTieAndTheMinimumCutDistance() throws {
        let metre = WorldCoordinate.unitsPerMetre
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 4096, y: 4096))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 4096 + 120 * metre, y: 4096))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let samples = RealLineLaying.TrackSamples([edge], in: world)
        func sample(_ distance: Int64) throws -> RealLineLaying.OnTrack {
            let point = WorldVector(x: Double(4096 + distance), y: 4096)
            return try XCTUnwrap(samples.abreast(of: point, way: WorldVector(x: 1, y: 0), reach: Double(metre)).first?.on)
        }
        let minimum = GameWorld.minimumSplitPiece
        XCTAssertFalse(try sample(minimum - metre / 8).cuts)
        let tied = try sample(minimum + metre / 16)
        XCTAssertEqual(tied.at.x, 4096 + minimum, "halfway between fine samples, keep the earlier one")
        XCTAssertTrue(tied.cuts)
    }

    /// Decision 2612: Haruka's junctions onto the outer two of four tracks, on
    /// a bend with a station in the middle, at nodes those two have and cut
    /// where there are none in reach. The Android engine's test
    /// (`HighSpeedDemoAndJoiningEnginesTest`) has the same rows.
    func testTheJunctionsOntoTheOuterTwoOfFourTracks() throws {
        let metre = RealLineAcquisition.metre
        var world = GameWorld(bounds: try WorldBounds(width: 524_288, height: 524_288), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts))
        func centre(_ i: Int) -> (point: WorldVector, way: WorldVector, z: Int64) {
            let x = Double(i), way = WorldVector(x: 9_600, y: 120 * x).unit
            return (WorldVector(x: 50_000 + 9_600 * x, y: 50_000 + 60 * x * x), way, 0)
        }
        func lay(_ nodes: [Int], _ offset: (Int) -> Double) throws -> [TrackEdgeID] {
            var edges: [TrackEdgeID] = [], last: (id: TrackNodeID, point: WorldVector, way: WorldVector)?
            for i in nodes {
                let on = centre(i), point = on.point + on.way.normal * (offset(i) * metre)
                let id = try world.buildTrackNode(at: point.coordinate(z: on.z))
                if let last {
                    let reach = (point - last.point).length / 3
                    edges.append(try world.buildTrackEdge(
                        from: last.id, to: id, curve: .cubic((last.point + last.way * reach).plan, (point - on.way * reach).plan)
                    ))
                }
                last = (id, point, on.way)
            }
            return edges
        }
        let isStation = { (i: Int) in (9...11).contains(i) }
        let track = try lay([0, 3, 7, 9, 11, 14, 18, 24]) { isStation($0) ? 11 : 5 } + lay([0, 5, 10, 15, 24]) { _ in 0 }
            + lay([0, 6, 12, 24]) { _ in -5 } + lay([0, 4, 8, 9, 11, 13, 17, 24]) { isStation($0) ? -16 : -10 }
        let samples = RealLineLaying.TrackSamples(Set(track), outerPair: true, in: world)
        func say(_ at: WorldCoordinate) -> String { "\(at.x):\(at.y):\(at.z)" }
        var rows: [String] = []
        for (i, onward) in [(1, true), (3, true), (10, true), (22, false), (14, false)] {
            for side in [-26.0, 26.0] {
                let on = centre(i), first = on.point + on.way.normal * (side * metre), second = first - on.way.normal * (5 * metre)
                for atNodes in [true, false] {
                    let found = RealLineLaying.corridorJunction(
                        first: first, second: second, way: onward ? on.way : on.way.reversed, tracks: samples, atNodes: atNodes
                    )
                    rows.append("\(i) \(Int(side)) \(atNodes) " + (found.map {
                        "\($0.nearIsFirst) \($0.height) near \(say($0.onNear.at)) after \($0.under.count) \($0.under.last.map { say($0.at) } ?? "-") "
                            + "far \(say($0.onFar.at)) after \($0.over.count) \($0.over.last.map { say($0.at) } ?? "-")"
                    } ?? "-"))
                }
            }
        }
        XCTAssertEqual(rows.joined(separator: "\n"), """
        1 -26 true -
        1 -26 false true 0 near 93160:50572:0 after 7 91041:50135:0 far 129060:54653:0 after 14 123938:54313:0
        1 26 true -
        1 26 false false 0 near 93148:51532:0 after 7 90995:51736:0 far 129304:53390:0 after 14 124194:52619:0
        3 -26 true true 0 near 126864:53203:0 after 11 124762:52675:0 far 155504:57957:0 after 16 150375:57591:0
        3 -26 false true 0 near 112336:51887:0 after 7 110225:51399:0 far 148073:56971:0 after 14 142910:56651:0
        3 26 true false 0 near 117172:53259:0 after 8 115010:53394:0 far 155739:56246:0 after 16 150741:55252:0
        3 26 false false 0 near 112292:52847:0 after 7 110130:52996:0 far 148394:55271:0 after 14 143308:54314:0
        10 -26 true -
        10 -26 false true 0 near 176751:59810:0 after 7 174692:59149:0 far 212747:67571:0 after 14 207663:66836:0
        10 26 true false 0 near 184345:62075:0 after 9 182175:62029:0 far 213333:66714:0 after 14 208069:65288:0
        10 26 false -
        22 -26 true true 0 near 213333:66714:0 after 11 215502:66851:0 far 184345:62075:0 after 16 189336:63290:0
        22 -26 false true 0 near 228828:70163:0 after 7 230984:70339:0 far 193306:63695:0 after 14 198266:64964:0
        22 26 true false 0 near 222730:69752:0 after 8 224758:70539:0 far 174903:59508:0 after 19 179985:60026:0
        22 26 false false 0 near 228591:71093:0 after 7 230601:71893:0 far 193455:62747:0 after 14 198547:63389:0
        14 -26 true -
        14 -26 false true 0 near 151386:55660:0 after 7 153548:55625:0 far 110236:52683:0 after 14 115291:53418:0
        14 26 true -
        14 26 false false 0 near 151105:57365:0 after 7 153182:57964:0 far 110200:51718:0 after 14 115346:51816:0
        """)
        // So many metres past a station, where the two ways are still together.
        func drawn(_ y: Double, _ stops: [String: Double]) -> DrawnLine {
            let path = WorldPath([WorldVector(x: 0, y: y), WorldVector(x: 400_000, y: y)])
            return DrawnLine(path: path, stops: stops.sorted { $0.value < $1.value }.map { ($0.key, WorldVector(x: $0.value, y: y)) })
        }
        let spec = SharedCorridorSpec(line: "x:L", host: "x:H", merge: .past("A"), diverge: .beyond("C", metres: 1_700))
        let solved = SharedCorridor.solve(
            spec, line: drawn(0, ["A": 10_000, "B": 390_000]), host: drawn(640, ["A": 10_000, "C": 200_000]), reach: 1_600, clear: 8_000
        )
        XCTAssertEqual(solved.issues, [])
        XCTAssertEqual([solved.from, solved.to], [18_000, 200_000 + 1_700 * 64])
        XCTAssertEqual(spec.junctionStops, ["A", "C"])
    }

    func testOnTrackBreaksExactDistanceTiesDeterministicallyByTrackEdgeID() throws {
        let metre = Int64(RealLineAcquisition.metre)
        var world = GameWorld(
            bounds: try WorldBounds(width: 32_768, height: 32_768),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .paused)
        )

        // Pair 1: lower ID on the south side (y = 4096), higher ID 5 m north (y = 4096 + 320).
        // Midpoint at y = 4096 + 160 is exactly 2.5 m (<= 3 m) from both edges.
        let a0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 4_096))
        let a1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 4_096))
        let lowerA = try world.buildTrackEdge(from: a0, to: a1)

        let b0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 4_096 + 5 * metre))
        let b1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 4_096 + 5 * metre))
        let higherA = try world.buildTrackEdge(from: b0, to: b1)
        XCTAssertLessThan(lowerA, higherA)

        // Pair 2: lower ID on the north side (y = 12288 + 5 m), higher ID on the south side (y = 12288).
        let c0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 12_288 + 5 * metre))
        let c1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 12_288 + 5 * metre))
        let lowerB = try world.buildTrackEdge(from: c0, to: c1)

        let d0 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: 12_288))
        let d1 = try world.buildTrackNode(at: WorldCoordinate(x: 4_096 + 120 * metre, y: 12_288))
        let higherB = try world.buildTrackEdge(from: d0, to: d1)
        XCTAssertLessThan(lowerB, higherB)

        let midA = WorldVector(x: Double(4_096 + 60 * metre), y: Double(4_096) + 2.5 * RealLineAcquisition.metre)
        let midB = WorldVector(x: Double(4_096 + 60 * metre), y: Double(12_288) + 2.5 * RealLineAcquisition.metre)

        // Vary insertion orders and extraneous non-existent IDs to exercise different Set bucket layouts.
        for extra in 0..<16 {
            let padding = (0..<extra).map { TrackEdgeID.edge(1_000 + $0) }
            let setAForward = Set([lowerA, higherA] + padding)
            let setAReverse = Set(([higherA, lowerA] + padding).reversed())
            let setBForward = Set([lowerB, higherB] + padding)
            let setBReverse = Set(([higherB, lowerB] + padding).reversed())

            let pickedAForward = try XCTUnwrap(RealLineLaying.onTrack(nearest: midA, among: setAForward, in: world))
            let pickedAReverse = try XCTUnwrap(RealLineLaying.onTrack(nearest: midA, among: setAReverse, in: world))
            XCTAssertEqual(pickedAForward.edge, lowerA, "lower TrackEdgeID must win tie (padding=\(extra))")
            XCTAssertEqual(pickedAReverse.edge, lowerA, "lower TrackEdgeID must win tie in reverse set (padding=\(extra))")

            let pickedBForward = try XCTUnwrap(RealLineLaying.onTrack(nearest: midB, among: setBForward, in: world))
            let pickedBReverse = try XCTUnwrap(RealLineLaying.onTrack(nearest: midB, among: setBReverse, in: world))
            XCTAssertEqual(pickedBForward.edge, lowerB, "lower TrackEdgeID must win tie regardless of side (padding=\(extra))")
            XCTAssertEqual(pickedBReverse.edge, lowerB, "lower TrackEdgeID must win tie in reverse set (padding=\(extra))")
        }
    }
}
