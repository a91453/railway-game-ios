import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Regression tests for real-device THSR bugs (0.6.0 #156):
/// 1. Non-stopping THSR express trains pass intermediate 4-track/6-track
///    stations along the central through track instead of bending into side loops.
/// 2. Early-morning express runs (notably Taipei -> Zuoying `0203`, next stop
///    Taichung around 07:01:53) smoothly overtake stopping trains standing on
///    outer loops instead of stalling at 0 km/h while reporting on-time.
@MainActor
final class ThsrExpressThroughAndSpeedTests: XCTestCase {
    private func clockText(_ seconds: Int64) -> String {
        let daySec = ((seconds % 86_400) + 86_400) % 86_400
        return String(format: "%02d:%02d:%02d", daySec / 3_600, (daySec % 3_600) / 60, daySec % 60)
    }

    func testHighSpeedDemoExpressPassesOnThroughTracks() throws {
        var world = try HighSpeedDemoTests.built.get().world
        let tracks = try HighSpeedDemoTests.built.get().tracks
        world.setSpeed(.normal)
        try world.advance(ticks: 6 * 60 + 30)

        let allLoopEdges = tracks.loops.south.union(tracks.loops.north)
        var stationOfPlatformEdge: [TrackEdgeID: StationID] = [:]
        for p in world.network.platforms { stationOfPlatformEdge[p.edge] = p.station }
        // Decision 2354: the day's positioning runs carry no one, so they are
        // no passenger expresses, and their times cannot be kept to (Zuoying
        // to Taichung in 39 minutes, calling at all four between). One comes
        // up behind the real train at Chiayi's only northbound platform and
        // waits outside for it to leave. Told by where and when a run ends.
        let line = try XCTUnwrap(world.lines.first)
        let day = try XCTUnwrap(HighSpeedDemoTests.railways().metroRuns[ThsrSaleTests.id])
        XCTAssertEqual(day.runs.count, line.runs.count)
        let positioning = Set(day.runs.indices.filter { day.runs[$0].positioning }.map { run in
            "\(line.stops[line.runs[run].to]) \(line.runs[run].times.last?.arrival ?? -1)"
        })
        XCTAssertFalse(positioning.isEmpty)

        var loopViolations: [String] = []
        var zeroSpeedViolations: [String] = []

        // Check passenger expresses over 06:30..07:15 (every 5 seconds at 1 s/tick).
        world.setSpeed(.x10)
        for _ in 0..<540 {
            try world.advance(ticks: 5)
            let now = world.clock.now.seconds
            for train in world.trains where !train.isDeadheading {
                guard case .travellingToStop(let stop, _)? = train.execution,
                      let pos = train.position, case .onEdge(let trav, _) = pos else { continue }
                let stopsSet = Set(train.timetable.map(\.station))
                guard stopsSet.count < 12 else { continue }
                let allEdges = [trav.edge] + train.movement.remainingEdges
                for edge in allEdges where allLoopEdges.contains(edge) {
                    if let st = stationOfPlatformEdge[edge], !stopsSet.contains(st) {
                        loopViolations.append("\(clockText(now)) \(train.name) used loop \(edge) at non-stop \(world.station(id: st)?.name ?? "?")")
                    }
                }
                if let hud = world.map3DDriverHUD(of: train.id, in: .traditionalChinese),
                   let left = world.pathDistanceLeft(of: train), left > 200 * WorldCoordinate.unitsPerMetre,
                   let dep = train.times?.departure, now > dep.seconds + 5,
                   hud.speed == 0, let last = train.timetable.last,
                   !positioning.contains("\(last.station) \(last.arrival.seconds)") {
                    let nextName = world.station(id: train.timetable[stop].station)?.name ?? "?"
                    zeroSpeedViolations.append("\(clockText(now)) \(train.name) next=\(nextName) speed=0")
                }
            }
        }

        XCTAssertEqual(loopViolations, [], "HighSpeedDemo passenger express should stay on central through tracks")
        XCTAssertEqual(zeroSpeedViolations, [], "HighSpeedDemo passenger express should not stall at 0 km/h mid-run")
    }

    func testAcquiredThsrExpressPassesOnThroughTracksAndOvertakesWithoutStalling() throws {
        var world = try DepotReturnReportTests.bought(
            ThsrSaleTests.id, rules: .realistic, side: 1 << 25, balance: Money(1_000_000_000_000)
        )

        var stationOfPlatformEdge: [TrackEdgeID: StationID] = [:]
        for p in world.network.platforms { stationOfPlatformEdge[p.edge] = p.station }

        // 1. Static route checks: non-stop express paths through 4-track and 6-track stations
        //    must stay strictly on central through tracks (never passing-loop edges).
        let byName = Dictionary(uniqueKeysWithValues: world.stations.map { ($0.name, $0.id) })
        let banqiao = try XCTUnwrap(byName["板橋"])
        let taichung = try XCTUnwrap(byName["台中"])
        let chiayi = try XCTUnwrap(byName["嘉義"])
        let taoyuan = try XCTUnwrap(byName["桃園"])
        let hsinchu = try XCTUnwrap(byName["新竹"])
        let miaoli = try XCTUnwrap(byName["苗栗"])
        let changhua = try XCTUnwrap(byName["彰化"])
        let yunlin = try XCTUnwrap(byName["雲林"])

        // Southbound express Banqiao -> Chiayi skips Taoyuan, Hsinchu, Miaoli, Taichung (6-track), Changhua, Yunlin.
        let bqSouth = try XCTUnwrap(world.network.platforms(of: banqiao).last)
        let southStart = TrainPosition.onEdge(TrackTraversal(edge: bqSouth.edge, direction: .forward), offset: bqSouth.end)
        let southPath = try XCTUnwrap(world.path(from: southStart, toStation: chiayi, length: 0))
        let skippedSouth: Set<StationID> = [taoyuan, hsinchu, miaoli, taichung, changhua, yunlin]
        var passedSouth: Set<StationID> = []
        for traversal in southPath.traversals {
            guard let st = stationOfPlatformEdge[traversal.edge], skippedSouth.contains(st) else { continue }
            passedSouth.insert(st)
            XCTAssertFalse(world.isPassingLoop(edge: traversal.edge),
                           "Southbound express bent into passing loop \(traversal.edge) at \(world.station(id: st)?.name ?? "?")")
            XCTAssertFalse(world.callingPlatforms(of: st).contains(traversal.edge),
                           "Southbound express entered calling platform \(traversal.edge) at \(world.station(id: st)?.name ?? "?")")
        }
        XCTAssertEqual(passedSouth, skippedSouth, "Southbound express path should traverse every skipped intermediate station")

        // 2. Dynamic early-morning simulation (06:30..07:20), verifying:
        //    - No passing express enters any intermediate station's passing loop.
        //    - Express 0203 (Taipei -> Zuoying, next stop Taichung) smoothly overtakes
        //      0803 at Taoyuan/Hsinchu/Miaoli without stalling at 0 km/h (including at 07:01:53).
        let startMin = world.clock.now.minute
        let targetMin: Int64 = 6 * 60 + 30
        let advanceMins = startMin <= targetMin ? (targetMin - startMin) : (1_440 - startMin + targetMin)
        world.setSpeed(.normal)
        try world.advance(ticks: Int(advanceMins))

        let intermediatePassingNames: Set<String> = ["台北", "桃園", "新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南"]
        // Precompute static station/loop lookups once (network topology is unchanged during the sim)
        // so the 52-minute sampling loop doesn't recompute graph traversals thousands of times.
        let stationNameByID = Dictionary(uniqueKeysWithValues: world.stations.map { ($0.id, $0.name) })
        let passingLoopEdges = Set(stationOfPlatformEdge.keys.filter { world.isPassingLoop(edge: $0) })
        let callingPlatformsByStation = Dictionary(
            uniqueKeysWithValues: Set(stationOfPlatformEdge.values).map { ($0, Set(world.callingPlatforms(of: $0))) }
        )
        var loopViolations: [String] = []
        var seenLoopKey: Set<String> = []
        var express0203LateZeroStalls: [String] = []
        var express0203ZeroStreakSeconds: Int64 = 0
        var express0203MaxZeroStreakSeconds: Int64 = 0
        var express0203PassedThrough: Set<String> = []
        var express0203ReachedTaichung = false
        var express0203TaichungLateness: Int64?
        var checked070153 = false

        world.setSpeed(.x10)
        // Advance 06:30..07:22 at 1 s/tick (5-second steps normally; 1-second steps across 07:00..07:03 to sample exact 07:01:53).
        let endSeconds: Int64 = world.clock.now.seconds + 52 * 60
        while world.clock.now.seconds < endSeconds {
            let nowBefore = world.clock.now.seconds
            let daySecBefore = nowBefore % 86_400
            let stepSeconds: Int64 = (daySecBefore >= 7 * 3_600 && daySecBefore < 7 * 3_600 + 3 * 60) ? 1 : 5
            try world.advance(ticks: Int(stepSeconds))
            let now = world.clock.now.seconds
            let daySec = now % 86_400

            for train in world.trains {
                let stopsSet = Set(train.timetable.map(\.station))
                let isExpress0203 = stopsSet.contains(banqiao) && stopsSet.contains(taichung)
                    && !stopsSet.contains(taoyuan) && !stopsSet.contains(hsinchu) && !stopsSet.contains(miaoli)
                    && train.timetable.first.flatMap { stationNameByID[$0.station] } == "台北"
                    && train.timetable.last.flatMap { stationNameByID[$0.station] } == "左營"

                if isExpress0203, !express0203ReachedTaichung, world.isStopped(train, at: taichung) {
                    express0203ReachedTaichung = true
                    express0203TaichungLateness = world.lateness(of: train.id)
                }

                guard case .travellingToStop(let stop, _)? = train.execution,
                      let pos = train.position, case .onEdge(let trav, _) = pos else { continue }
                guard stopsSet.count < 12 else { continue }

                // Inspect both current edge and planned remaining edges so no skipped station pass is missed.
                for edge in [trav.edge] + train.movement.remainingEdges {
                    guard let st = stationOfPlatformEdge[edge],
                          let stName = stationNameByID[st],
                          intermediatePassingNames.contains(stName),
                          !stopsSet.contains(st) else { continue }
                    if passingLoopEdges.contains(edge) || (callingPlatformsByStation[st]?.contains(edge) ?? false) {
                        let key = "\(train.name)|\(stName)|\(edge)"
                        if seenLoopKey.insert(key).inserted {
                            loopViolations.append("\(clockText(now)) \(train.name) used side loop \(edge) at non-stop \(stName)")
                        }
                    } else if isExpress0203 {
                        express0203PassedThrough.insert(stName)
                    }
                }

                // Specifically track Taipei -> Zuoying express 0203 on its Banqiao -> Taichung leg.
                if isExpress0203, train.timetable[stop].station == taichung,
                   let left = world.pathDistanceLeft(of: train), left > 200 * WorldCoordinate.unitsPerMetre,
                   let dep = train.times?.departure, now > dep.seconds + 5,
                   let hud = world.map3DDriverHUD(of: train.id, in: .traditionalChinese) {
                    if daySec == 7 * 3_600 + 1 * 60 + 53 {
                        checked070153 = true
                        XCTAssertGreaterThan(hud.speed, 0, "0203 must be moving (not 0 km/h) at 07:01:53")
                    }
                    if hud.speed == 0 {
                        express0203ZeroStreakSeconds += stepSeconds
                        express0203MaxZeroStreakSeconds = max(express0203MaxZeroStreakSeconds, express0203ZeroStreakSeconds)
                        // After 06:47:00 (once 0803 has pulled into Taoyuan's outer loop), 0203 must never stall.
                        if daySec >= 6 * 3_600 + 47 * 60 {
                            express0203LateZeroStalls.append("\(clockText(now)) \(train.name) next=台中 speed=0 lateness=\(hud.lateness ?? -999)s edge=\(trav.edge)")
                        }
                    } else {
                        express0203ZeroStreakSeconds = 0
                    }
                }
            }
        }

        XCTAssertEqual(loopViolations, [], "Acquired THSR express trains must pass non-stop stations on central through tracks")
        XCTAssertTrue(express0203PassedThrough.isSuperset(of: ["桃園", "新竹", "苗栗"]),
                      "0203 should pass Taoyuan, Hsinchu, and Miaoli on central through tracks; saw \(express0203PassedThrough)")
        XCTAssertTrue(checked070153, "0203 should be active on Banqiao -> Taichung leg at 07:01:53")
        XCTAssertLessThanOrEqual(express0203MaxZeroStreakSeconds, 20, "0203 may pause briefly for turnout clearance, never stall behind a stopped train")
        XCTAssertEqual(express0203LateZeroStalls, [], "0203 must not stall at 0 km/h after overtaking 0803 at Taoyuan (including 07:01:53)")
        XCTAssertTrue(express0203ReachedTaichung, "0203 should reach Taichung by 07:22")
        if let lateness = express0203TaichungLateness {
            XCTAssertLessThanOrEqual(lateness, 60, "0203 should arrive Taichung within 1 minute of schedule, not ~10 minutes late behind 0803")
        }
    }
}
