import Foundation
import XCTest
@testable import GameCore

/// Decision 1488: ``MultiRegionDelayRecoveryEngine`` over the types of
/// `MultiRegionDelayDispatchSpec.swift` (``DispatchPriorityTier``,
/// ``StationPassingCapability``, ``CorridorDispatchStation``,
/// ``ScheduledTrainLeg``, ``TurnaroundPolicy``, ``DelayInjection``,
/// ``OvertakeDecision``, ``PortalDelaySnapshot``, ``DelayCascadeReport``):
/// the seven tiers and the headway, overtakes only where there is a loop,
/// the turnaround's slack, one delay carried from Tokyo to Hakata through
/// the four portals of ``BorderPortalCatalog``, and inputs refused.
///
/// The tables (`TurnaroundRow`, `OvertakeRow`, `CascadeRow`, the fixture's
/// calls and the summary) are read by
/// `tools/japan-corridor/delay_recovery_audit.py --check`, whose Python
/// model must give the same numbers.
final class MultiRegionDelayRecoveryTests: XCTestCase {
    private typealias Engine = MultiRegionDelayRecoveryEngine
    private typealias Call = ScheduledTrainLeg.Call

    // MARK: The five-region line

    private static func station(
        _ id: String, _ region: RegionID, _ capability: StationPassingCapability, portal: String? = nil
    ) -> CorridorDispatchStation {
        CorridorDispatchStation(id: id, regionID: region, passingCapability: capability, minimumDwellSeconds: 30, portalToNextID: portal)
    }

    private static let loop = StationPassingCapability.sideSiding(passingTracks: 2)
    private static let noLoop = StationPassingCapability.none

    /// Tokyo to Hakata through the five regions and the four portals between
    /// them: Atami, Shin-Kobe, Okayama and Hiroshima have no passing loop,
    /// Hamamatsu, Maibara, Himeji and Fukuyama have one.
    private static var stations: [CorridorDispatchStation] {
        [
            station("tokyo", .jpTokyo, noLoop),
            station("atami", .jpTokyo, noLoop, portal: "portal-tokaido-east"),
            station("hamamatsu", .jpNagoya, loop),
            station("nagoya", .jpNagoya, noLoop, portal: "portal-tokaido-central"),
            station("maibara", .jpKansai, loop),
            station("shin-kobe", .jpKansai, noLoop, portal: "portal-sanyo-kansai"),
            station("himeji", .jpSanyo, loop),
            station("okayama", .jpSanyo, noLoop),
            station("fukuyama", .jpSanyo, loop),
            station("hiroshima", .jpSanyo, noLoop, portal: "portal-kanmon"),
            station("hakata", .fukuoka, noLoop),
        ]
    }

    private static func stop(_ station: String, _ arrival: Int64, _ departure: Int64, allow: Int64) -> Call {
        Call(stationID: station, arrivalSeconds: arrival, departureSeconds: departure, stops: true, recoveryAllowanceSeconds: allow)
    }

    private static func pass(_ station: String, _ time: Int64, allow: Int64) -> Call {
        Call(stationID: station, arrivalSeconds: time, departureSeconds: time, stops: false, recoveryAllowanceSeconds: allow)
    }

    /// From 06:00: a Kodama calling everywhere, waiting at Hamamatsu for
    /// Nozomi 1 and Hikari 501 and at Himeji for Nozomi 3 (planned
    /// overtakes), the Nozomi and the Hikari calling at Nagoya, Shin-Kobe,
    /// Okayama and Hiroshima.
    private static var trains: [ScheduledTrainLeg] {
        [
            ScheduledTrainLeg(trainID: "kodama-701", tier: .shinkansenLocal, calls: [
                stop("tokyo", 21600, 21600, allow: 60),
                stop("atami", 24300, 24360, allow: 60),
                stop("hamamatsu", 26760, 27480, allow: 60),
                stop("nagoya", 28980, 29040, allow: 60),
                stop("maibara", 30540, 30600, allow: 60),
                stop("shin-kobe", 32400, 32460, allow: 60),
                stop("himeji", 33660, 34200, allow: 60),
                stop("okayama", 35400, 35460, allow: 60),
                stop("fukuyama", 36660, 36720, allow: 60),
                stop("hiroshima", 38220, 38280, allow: 60),
                stop("hakata", 41880, 41880, allow: 0),
            ], turnaround: .shinkansenTerminal(scheduledTurnaroundSeconds: 1200, returnTrainID: "kodama-702")),
            ScheduledTrainLeg(trainID: "nozomi-1", tier: .shinkansenSuperExpress, calls: [
                stop("tokyo", 22500, 22500, allow: 30),
                pass("atami", 24900, allow: 30),
                pass("hamamatsu", 27000, allow: 30),
                stop("nagoya", 28200, 28260, allow: 30),
                pass("maibara", 29460, allow: 30),
                stop("shin-kobe", 30960, 31020, allow: 30),
                pass("himeji", 31920, allow: 30),
                stop("okayama", 32820, 32880, allow: 30),
                pass("fukuyama", 33780, allow: 30),
                stop("hiroshima", 34980, 35040, allow: 30),
                stop("hakata", 38040, 38040, allow: 0),
            ], turnaround: .shinkansenTerminal(scheduledTurnaroundSeconds: 900, returnTrainID: "nozomi-2")),
            ScheduledTrainLeg(trainID: "hikari-501", tier: .shinkansenExpress, calls: [
                stop("tokyo", 22800, 22800, allow: 30),
                pass("atami", 25200, allow: 30),
                pass("hamamatsu", 27300, allow: 30),
                stop("nagoya", 28500, 28560, allow: 30),
                pass("maibara", 29760, allow: 30),
                stop("shin-kobe", 31260, 31320, allow: 30),
                pass("himeji", 32220, allow: 30),
                stop("okayama", 33120, 33180, allow: 30),
                pass("fukuyama", 34080, allow: 30),
                stop("hiroshima", 35280, 35340, allow: 30),
                stop("hakata", 38340, 38340, allow: 0),
            ]),
            ScheduledTrainLeg(trainID: "nozomi-3", tier: .shinkansenSuperExpress, calls: [
                stop("tokyo", 24600, 24600, allow: 30),
                pass("atami", 27000, allow: 30),
                pass("hamamatsu", 29100, allow: 30),
                stop("nagoya", 30300, 30360, allow: 30),
                pass("maibara", 31560, allow: 30),
                stop("shin-kobe", 33060, 33120, allow: 30),
                pass("himeji", 34020, allow: 30),
                stop("okayama", 34920, 34980, allow: 30),
                pass("fukuyama", 35880, allow: 30),
                stop("hiroshima", 37080, 37140, allow: 30),
                stop("hakata", 40140, 40140, allow: 0),
            ]),
        ]
    }

    private func cascade(
        _ delays: [DelayInjection], stations: [CorridorDispatchStation] = MultiRegionDelayRecoveryTests.stations,
        trains: [ScheduledTrainLeg] = MultiRegionDelayRecoveryTests.trains
    ) throws -> DelayCascadeReport {
        try Engine.simulateCorridorCascade(
            stations: stations, trains: trains, initialDelays: delays,
            minHeadwaySeconds: DelayDispatchDefaults.shinkansenStandardHeadwaySeconds,
            overtakeClearanceSeconds: DelayDispatchDefaults.overtakeClearanceSeconds
        )
    }

    /// Scenario A: the Kodama leaves Tokyo ten minutes late.
    private static let kodamaLateAtTokyo = [DelayInjection(trainID: "kodama-701", stationID: "tokyo", extraSeconds: 600)]
    /// Scenario D: the Kodama stands thirty minutes at Shin-Kobe.
    private static let kodamaHeldAtShinKobe = [DelayInjection(trainID: "kodama-701", stationID: "shin-kobe", extraSeconds: 1800)]
    /// Scenario E: the Kodama stands fifteen minutes at Maibara.
    private static let kodamaHeldAtMaibara = [DelayInjection(trainID: "kodama-701", stationID: "maibara", extraSeconds: 900)]

    // MARK: Priority and headway

    func testTheSevenTiersAreStrictlyOrdered() {
        XCTAssertEqual(DispatchPriorityTier.allCases, [
            .shinkansenSuperExpress, .shinkansenExpress, .shinkansenLocal, .conventionalLimitedExpress,
            .conventionalRapid, .conventionalLocal, .deadhead,
        ])
        XCTAssertEqual(DispatchPriorityTier.allCases.map(\.rank), Array(1...7))
        for a in DispatchPriorityTier.allCases {
            XCTAssertFalse(a.outranks(a), "no tier passes its own")
            XCTAssertFalse(a < a)
            for b in DispatchPriorityTier.allCases where a != b {
                XCTAssertEqual(a.outranks(b), a.rank < b.rank)
                XCTAssertNotEqual(a.outranks(b), b.outranks(a), "exactly one of two tiers goes first")
                XCTAssertEqual(b < a, a.outranks(b), "the lesser gives way")
            }
        }
        XCTAssertEqual(DispatchPriorityTier.allCases.sorted(), Array(DispatchPriorityTier.allCases.reversed()))
        XCTAssertTrue(DispatchPriorityTier.shinkansenSuperExpress.outranks(.shinkansenLocal))
        XCTAssertFalse(DispatchPriorityTier.deadhead.outranks(.conventionalLocal))
    }

    func testTheDefaultsAreTheStandardValues() {
        XCTAssertEqual(DelayDispatchDefaults.shinkansenStandardHeadwaySeconds, 180)
        XCTAssertEqual(DelayDispatchDefaults.shinkansenPeakHeadwaySeconds, 150)
        XCTAssertEqual(DelayDispatchDefaults.metropolitanTrunkHeadwaySeconds, 120)
        XCTAssertEqual(DelayDispatchDefaults.overtakeClearanceSeconds, 60)
        XCTAssertEqual(DelayDispatchDefaults.shinkansenMinimumTurnaroundSeconds, 720)
        XCTAssertEqual(DelayDispatchDefaults.metroMinimumTurnaroundSeconds, 180)
        XCTAssertEqual(TurnaroundPolicy.shinkansenTerminal(scheduledTurnaroundSeconds: 900).minTurnaroundSeconds, 720)
        XCTAssertEqual(TurnaroundPolicy.metroTerminal(scheduledTurnaroundSeconds: 300).minTurnaroundSeconds, 180)
        XCTAssertEqual(Self.trains[0].calls[0].scheduledDeparture, GameTime(seconds: 21600))
        XCTAssertEqual(Self.trains[0].calls[0].scheduledDeparture.minute, 360, "06:00")
    }

    func testNoTwoTrainsAreCloserThanTheHeadway() throws {
        for delays in [[], Self.kodamaLateAtTokyo, Self.kodamaHeldAtShinKobe, Self.kodamaHeldAtMaibara] {
            let report = try cascade(delays)
            for station in Self.stations {
                let records = report.trains.compactMap { outcome in
                    outcome.stations.first(where: { record in record.stationID == station.id })
                }
                for times in [records.compactMap(\.departureSeconds).sorted(), records.compactMap(\.arrivalSeconds).sorted()] {
                    for (earlier, later) in zip(times, times.dropFirst()) {
                        XCTAssertGreaterThanOrEqual(later - earlier, 180, "\(station.id): \(earlier) then \(later)")
                    }
                }
            }
            for overtake in report.overtakes {
                let heldRun = try XCTUnwrap(report.outcome(of: overtake.heldTrainID))
                let held = try XCTUnwrap(heldRun.stations.first(where: { $0.stationID == overtake.stationID }))
                let left = try XCTUnwrap(held.departureSeconds)
                XCTAssertGreaterThanOrEqual(left - overtake.overtakingDepartureSeconds, 60, "the clearance at \(overtake.stationID)")
            }
        }
    }

    // MARK: Overtakes

    private struct OvertakeRow {
        let aheadReady, behindReady, aheadRun, behindRun, clearance, headway, held, extra, saved: Int64
    }

    /// A Kodama (calling) ahead of a Nozomi (passing), each running to the
    /// next station in `Run` seconds on time: when the Kodama may leave,
    /// how much later than without the overtake, how much the Nozomi saves.
    private static var overtakeRows: [OvertakeRow] {
        [
            OvertakeRow(aheadReady: 1000, behindReady: 1100, aheadRun: 600, behindRun: 300, clearance: 60, headway: 180, held: 1160, extra: 280, saved: 380),
            OvertakeRow(aheadReady: 1000, behindReady: 1100, aheadRun: 600, behindRun: 300, clearance: 300, headway: 180, held: 1400, extra: 400, saved: 380),
            OvertakeRow(aheadReady: 1000, behindReady: 1100, aheadRun: 600, behindRun: 300, clearance: 60, headway: 150, held: 1160, extra: 250, saved: 350),
            OvertakeRow(aheadReady: 27480, behindReady: 27000, aheadRun: 1500, behindRun: 1200, clearance: 60, headway: 180, held: 27480, extra: 0, saved: 960),
            OvertakeRow(aheadReady: 1000, behindReady: 1050, aheadRun: 900, behindRun: 600, clearance: 60, headway: 120, held: 1110, extra: 170, saved: 370),
        ]
    }

    private static func kodama(ready: Int64, run: Int64) -> DispatchTrainState {
        DispatchTrainState(
            trainID: "slow", tier: .shinkansenLocal, readySeconds: ready, scheduledDepartureSeconds: ready, canWaitHere: true,
            minimumRunSecondsToNext: run, scheduledArrivalAtNextSeconds: ready + run
        )
    }

    private static func nozomi(ready: Int64, run: Int64) -> DispatchTrainState {
        DispatchTrainState(
            trainID: "fast", tier: .shinkansenSuperExpress, readySeconds: ready, scheduledDepartureSeconds: ready, canWaitHere: false,
            minimumRunSecondsToNext: run, scheduledArrivalAtNextSeconds: ready + run
        )
    }

    func testTheOvertakeTable() throws {
        let hamamatsu = Self.stations[2]
        for row in Self.overtakeRows {
            let decision = try XCTUnwrap(Engine.evaluateOvertake(
                ahead: Self.kodama(ready: row.aheadReady, run: row.aheadRun), behind: Self.nozomi(ready: row.behindReady, run: row.behindRun),
                at: hamamatsu, clearanceSeconds: row.clearance, minHeadwaySeconds: row.headway
            ))
            XCTAssertEqual(decision.heldEarliestDepartureSeconds, row.held)
            XCTAssertEqual(decision.heldExtraDelaySeconds, row.extra)
            XCTAssertEqual(decision.overtakingSavedSeconds, row.saved)
            XCTAssertEqual(decision.overtakingDepartureSeconds, row.behindReady)
            XCTAssertEqual(decision.overtakingArrivalAtNextSeconds, row.behindReady + row.behindRun)
            XCTAssertEqual(decision.wasPlanned, row.behindReady < row.aheadReady)
        }
    }

    func testNozomiPassesKodamaAtHamamatsuAndFukuyama() throws {
        for station in [Self.stations[2], Self.stations[8]] {
            XCTAssertEqual(station.passingCapability, .sideSiding(passingTracks: 2))
            let decision = try XCTUnwrap(Engine.evaluateOvertake(
                ahead: Self.kodama(ready: 1000, run: 600), behind: Self.nozomi(ready: 1100, run: 300), at: station, clearanceSeconds: 60
            ))
            XCTAssertEqual(decision, OvertakeDecision(
                stationID: station.id, heldTrainID: "slow", heldTier: .shinkansenLocal, overtakingTrainID: "fast",
                overtakingTier: .shinkansenSuperExpress, overtakingDepartureSeconds: 1100, overtakingArrivalAtNextSeconds: 1400,
                heldEarliestDepartureSeconds: 1160, heldExtraDelaySeconds: 280, overtakingSavedSeconds: 380, wasPlanned: false
            ))
        }
    }

    func testNoOvertakeWhereThereIsNoPassingLoop() {
        let noLoops = Self.stations.filter { !$0.passingCapability.allowsOvertake }
        XCTAssertEqual(noLoops.map(\.id), ["tokyo", "atami", "nagoya", "shin-kobe", "okayama", "hiroshima", "hakata"])
        for id in ["atami", "shin-kobe", "okayama", "hiroshima"] {
            guard let station = Self.stations.first(where: { $0.id == id }) else {
                XCTFail("\(id) is on the line")
                continue
            }
            XCTAssertEqual(station.passingCapability.passingTracks, 0)
            XCTAssertNil(Engine.evaluateOvertake(
                ahead: Self.kodama(ready: 1000, run: 600), behind: Self.nozomi(ready: 1100, run: 300), at: station, clearanceSeconds: 60
            ), "\(id) has no loop")
        }
    }

    func testNoOvertakeOfTheSameOrAHigherTierOrOfAPassingTrain() {
        let hamamatsu = Self.stations[2]
        var hikariAhead = Self.kodama(ready: 1000, run: 600)
        hikariAhead.tier = .shinkansenExpress
        var hikariBehind = Self.nozomi(ready: 1100, run: 300)
        hikariBehind.tier = .shinkansenExpress
        XCTAssertNil(Engine.evaluateOvertake(ahead: hikariAhead, behind: hikariBehind, at: hamamatsu, clearanceSeconds: 60), "same tier")

        var nozomiAhead = Self.nozomi(ready: 1000, run: 600)
        nozomiAhead.canWaitHere = true
        XCTAssertNil(Engine.evaluateOvertake(ahead: nozomiAhead, behind: Self.kodama(ready: 1100, run: 300), at: hamamatsu, clearanceSeconds: 60), "lower tier")

        var passing = Self.kodama(ready: 1000, run: 600)
        passing.canWaitHere = false
        XCTAssertNil(Engine.evaluateOvertake(ahead: passing, behind: Self.nozomi(ready: 1100, run: 300), at: hamamatsu, clearanceSeconds: 60), "not calling")

        XCTAssertNil(Engine.evaluateOvertake(
            ahead: Self.kodama(ready: 1000, run: 600), behind: Self.nozomi(ready: 2000, run: 300), at: hamamatsu, clearanceSeconds: 60
        ), "too far behind to catch up")
    }

    func testAStationWithoutALoopMakesTheFasterTrainFollow() throws {
        // The Kodama stands at Shin-Kobe (no loop) while Nozomi 3 comes up
        // behind it: the Nozomi follows it out at the headway and passes it
        // only at Himeji, the next loop.
        let report = try cascade(Self.kodamaHeldAtShinKobe)
        XCTAssertFalse(report.overtakes.contains { $0.stationID == "shin-kobe" })
        let loops = Set(Self.stations.filter(\.passingCapability.allowsOvertake).map(\.id))
        XCTAssertTrue(report.overtakes.allSatisfy { loops.contains($0.stationID) })

        let nozomi = try XCTUnwrap(report.outcome(of: "nozomi-3"))
        let atShinKobe = try XCTUnwrap(nozomi.stations.first(where: { $0.stationID == "shin-kobe" }))
        XCTAssertEqual(atShinKobe.arrivalDelaySeconds, 0)
        XCTAssertEqual(atShinKobe.departureDelaySeconds, 1320, "out at the headway behind the Kodama, 1800 late")
        XCTAssertEqual(nozomi.maximumDelaySeconds, 1560)
        XCTAssertEqual(nozomi.terminalDelaySeconds, 1380)

        let atHimeji = try XCTUnwrap(report.overtakes.last)
        XCTAssertEqual(atHimeji.stationID, "himeji")
        XCTAssertEqual(atHimeji.overtakingTrainID, "nozomi-3")
        XCTAssertEqual(atHimeji.overtakingDepartureSeconds, 35580)
        XCTAssertEqual(atHimeji.heldEarliestDepartureSeconds, 35640)
        XCTAssertEqual(atHimeji.heldExtraDelaySeconds, 330)
        XCTAssertEqual(atHimeji.overtakingSavedSeconds, 300)

        let kodama = try XCTUnwrap(report.outcome(of: "kodama-701"))
        XCTAssertEqual(kodama.maximumDelaySeconds, 1800)
        XCTAssertEqual(kodama.terminalDelaySeconds, 1230)
        XCTAssertNil(kodama.recoveryStationID, "still late at Hakata")
        XCTAssertEqual(kodama.turnaround, TurnaroundRecovery(
            arrivalDelaySeconds: 1230, slackSeconds: 480, absorbedSeconds: 480, propagatedReturnDelaySeconds: 750, returnTrainID: "kodama-702"
        ))
        XCTAssertEqual(report.summary, DelayCascadeReport.Summary(
            maximumDelaySeconds: 1800, affectedTrainCount: 2, unrecoveredTrainCount: 2, totalTerminalDelaySeconds: 2610,
            totalAbsorbedSeconds: 480, totalPropagatedReturnDelaySeconds: 750, crossRegionSpilloverSeconds: 5865, unplannedOvertakeCount: 0
        ))
    }

    func testTheDispatcherHoldsTheKodamaAtMaibaraWhenItRunsLate() throws {
        // Nozomi 3 is timetabled to pass the Kodama at Himeji; fifteen
        // minutes late, the Kodama is passed one loop earlier, at Maibara.
        let report = try cascade(Self.kodamaHeldAtMaibara)
        let unplanned = report.overtakes.filter { !$0.wasPlanned }
        XCTAssertEqual(unplanned, [OvertakeDecision(
            stationID: "maibara", heldTrainID: "kodama-701", heldTier: .shinkansenLocal, overtakingTrainID: "nozomi-3",
            overtakingTier: .shinkansenSuperExpress, overtakingDepartureSeconds: 31560, overtakingArrivalAtNextSeconds: 33060,
            heldEarliestDepartureSeconds: 31620, heldExtraDelaySeconds: 240, overtakingSavedSeconds: 360, wasPlanned: false
        )])
        XCTAssertFalse(report.overtakes.contains { $0.stationID == "himeji" }, "no longer needed at Himeji")
        XCTAssertEqual(report.outcome(of: "nozomi-3")?.maximumDelaySeconds, 0, "the Nozomi keeps its time")
        XCTAssertEqual(report.outcome(of: "kodama-701")?.maximumDelaySeconds, 1140)
        XCTAssertEqual(report.outcome(of: "kodama-701")?.turnaround?.absorbedSeconds, 150)
        XCTAssertEqual(report.summary.unplannedOvertakeCount, 1)
    }

    // MARK: Turnarounds

    private struct TurnaroundRow {
        let arrival, scheduled, minimum, absorbed, propagated: Int64
    }

    private static var turnaroundRows: [TurnaroundRow] {
        [
            TurnaroundRow(arrival: 0, scheduled: 900, minimum: 720, absorbed: 0, propagated: 0),
            TurnaroundRow(arrival: 120, scheduled: 900, minimum: 720, absorbed: 120, propagated: 0),
            TurnaroundRow(arrival: 180, scheduled: 900, minimum: 720, absorbed: 180, propagated: 0),
            TurnaroundRow(arrival: 600, scheduled: 900, minimum: 720, absorbed: 180, propagated: 420),
            TurnaroundRow(arrival: -90, scheduled: 900, minimum: 720, absorbed: 0, propagated: 0),
            TurnaroundRow(arrival: 300, scheduled: 600, minimum: 720, absorbed: 0, propagated: 300),
            TurnaroundRow(arrival: 240, scheduled: 300, minimum: 180, absorbed: 120, propagated: 120),
            TurnaroundRow(arrival: 3600, scheduled: 1200, minimum: 720, absorbed: 480, propagated: 3120),
        ]
    }

    func testTheTurnaroundTable() {
        for row in Self.turnaroundRows {
            let recovery = Engine.computeTurnaroundRecovery(
                arrivalDelaySeconds: row.arrival,
                policy: TurnaroundPolicy(scheduledTurnaroundSeconds: row.scheduled, minTurnaroundSeconds: row.minimum)
            )
            XCTAssertEqual(recovery.absorbedSeconds, row.absorbed, "\(row.arrival) into \(row.scheduled)")
            XCTAssertEqual(recovery.propagatedReturnDelaySeconds, row.propagated, "\(row.arrival) into \(row.scheduled)")
            XCTAssertEqual(recovery.absorbedSeconds + recovery.propagatedReturnDelaySeconds, max(0, row.arrival))
            XCTAssertGreaterThanOrEqual(recovery.propagatedReturnDelaySeconds, 0)
            XCTAssertGreaterThanOrEqual(recovery.absorbedSeconds, 0)
        }
    }

    func testTheTurnaroundSwallowsAllSomeOrNoneOfTheDelay() {
        let policy = TurnaroundPolicy.shinkansenTerminal(scheduledTurnaroundSeconds: 1200, returnTrainID: "kodama-702")
        XCTAssertEqual(policy.slackSeconds, 480)
        XCTAssertEqual(
            Engine.computeTurnaroundRecovery(arrivalDelaySeconds: 300, policy: policy),
            TurnaroundRecovery(arrivalDelaySeconds: 300, slackSeconds: 480, absorbedSeconds: 300, propagatedReturnDelaySeconds: 0, returnTrainID: "kodama-702"),
            "all of it"
        )
        XCTAssertEqual(Engine.computeTurnaroundRecovery(arrivalDelaySeconds: 480, policy: policy).propagatedReturnDelaySeconds, 0, "exactly the slack")
        XCTAssertEqual(Engine.computeTurnaroundRecovery(arrivalDelaySeconds: 481, policy: policy).propagatedReturnDelaySeconds, 1, "one second over")
        XCTAssertEqual(
            Engine.computeTurnaroundRecovery(arrivalDelaySeconds: 900, policy: .metroTerminal(scheduledTurnaroundSeconds: 180)),
            TurnaroundRecovery(arrivalDelaySeconds: 900, slackSeconds: 0, absorbedSeconds: 0, propagatedReturnDelaySeconds: 900, returnTrainID: nil),
            "none of it: no slack"
        )
    }

    // MARK: The five regions

    private struct CascadeRow {
        let train: String
        let worst, terminal: Int64
        let recovery: String?
    }

    /// Scenario A, train by train.
    private static var cascadeRows: [CascadeRow] {
        [
            CascadeRow(train: "kodama-701", worst: 600, terminal: 0, recovery: "shin-kobe"),
            CascadeRow(train: "nozomi-1", worst: 390, terminal: 30, recovery: nil),
            CascadeRow(train: "hikari-501", worst: 270, terminal: 0, recovery: "fukuyama"),
            CascadeRow(train: "nozomi-3", worst: 0, terminal: 0, recovery: nil),
        ]
    }

    /// Scenario A's summary.
    private static let expectedSummaryA = DelayCascadeReport.Summary(
        maximumDelaySeconds: 600, affectedTrainCount: 3, unrecoveredTrainCount: 1, totalTerminalDelaySeconds: 30,
        totalAbsorbedSeconds: 30, totalPropagatedReturnDelaySeconds: 0, crossRegionSpilloverSeconds: 1935, unplannedOvertakeCount: 0
    )

    func testOneDelayFromTokyoToHakataThroughFourPortals() throws {
        let report = try cascade(Self.kodamaLateAtTokyo)
        XCTAssertEqual(report.trains.map(\.trainID), ["kodama-701", "nozomi-1", "hikari-501", "nozomi-3"])
        for row in Self.cascadeRows {
            let outcome = try XCTUnwrap(report.outcome(of: row.train))
            XCTAssertEqual(outcome.maximumDelaySeconds, row.worst, row.train)
            XCTAssertEqual(outcome.terminalDelaySeconds, row.terminal, row.train)
            XCTAssertEqual(outcome.recoveryStationID, row.recovery, row.train)
        }
        XCTAssertEqual(report.summary, Self.expectedSummaryA)

        // The Kodama runs off its delay with the recovery time and short
        // stops and leaves Shin-Kobe on time; Nozomi 1, caught behind it at
        // Atami (no loop), passes it at Hamamatsu and reaches Hakata 30 s
        // late, which its turnaround swallows.
        let kodama = try XCTUnwrap(report.outcome(of: "kodama-701"))
        XCTAssertEqual(kodama.stations.map(\.delaySeconds), [600, 510, 270, 180, 90, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(kodama.recoveredAtSeconds, 32460)
        XCTAssertEqual(kodama.stations.map(\.regionID), [
            .jpTokyo, .jpTokyo, .jpNagoya, .jpNagoya, .jpKansai, .jpKansai, .jpSanyo, .jpSanyo, .jpSanyo, .jpSanyo, .fukuoka,
        ])
        let nozomi = try XCTUnwrap(report.outcome(of: "nozomi-1"))
        XCTAssertEqual(nozomi.stations[1].arrivalDelaySeconds, 120, "behind the Kodama into Atami")
        XCTAssertEqual(nozomi.stations[2].departureDelaySeconds, 390, "behind it into Hamamatsu, then past it")
        XCTAssertEqual(nozomi.turnaround?.absorbedSeconds, 30)
        XCTAssertEqual(nozomi.turnaround?.propagatedReturnDelaySeconds, 0)
        XCTAssertEqual(nozomi.turnaround?.returnTrainID, "nozomi-2")
        XCTAssertEqual(report.outcome(of: "hikari-501")?.recoveredAtSeconds, 34080)

        XCTAssertEqual(report.overtakes.map(\.stationID), ["hamamatsu", "hamamatsu", "himeji"])
        XCTAssertEqual(report.overtakes.map(\.overtakingTrainID), ["nozomi-1", "hikari-501", "nozomi-3"])
        XCTAssertEqual(report.overtakes.map(\.heldExtraDelaySeconds), [90, 180, 0])
        XCTAssertTrue(report.overtakes.allSatisfy(\.wasPlanned))
    }

    func testPortalSnapshotsFollowTheCatalog() throws {
        let report = try cascade(Self.kodamaLateAtTokyo)
        let order = ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
        XCTAssertEqual(report.portalSnapshots.count, 16, "four trains through four portals")
        XCTAssertEqual(report.portalSnapshots.map(\.portalID), order.flatMap { Array(repeating: $0, count: 4) })
        for snapshot in report.portalSnapshots {
            let portal = try XCTUnwrap(BorderPortalCatalog.portal(id: snapshot.portalID))
            XCTAssertTrue(portal.connects(snapshot.fromRegion, snapshot.toRegion), snapshot.portalID)
            XCTAssertEqual(snapshot.delaySeconds, snapshot.crossingTimeSeconds - snapshot.scheduledCrossingTimeSeconds)
            XCTAssertGreaterThanOrEqual(snapshot.delaySeconds, 0)
        }
        for portalID in order {
            let times = report.portalSnapshots.filter { $0.portalID == portalID }.map(\.crossingTimeSeconds)
            XCTAssertEqual(times, times.sorted(), portalID)
        }
        let east = report.portalSnapshots.filter { $0.portalID == "portal-tokaido-east" }
        XCTAssertEqual(east.map(\.trainID), ["kodama-701", "nozomi-1", "hikari-501", "nozomi-3"])
        XCTAssertEqual(east.map(\.delaySeconds), [480, 270, 150, 0])
        XCTAssertEqual(east.first?.fromRegion, .jpTokyo)
        XCTAssertEqual(east.first?.toRegion, .jpNagoya)
        XCTAssertEqual(report.portalSnapshots.filter { $0.portalID == "portal-kanmon" }.map(\.delaySeconds), [45, 0, 0, 0])
        XCTAssertEqual(report.portalSnapshots.reduce(Int64(0)) { $0 + $1.delaySeconds }, report.summary.crossRegionSpilloverSeconds)
    }

    // MARK: No delay, the same twice, any order

    func testNoDelayGivesNoDelay() throws {
        let report = try cascade([])
        XCTAssertEqual(report.summary, DelayCascadeReport.Summary(
            maximumDelaySeconds: 0, affectedTrainCount: 0, unrecoveredTrainCount: 0, totalTerminalDelaySeconds: 0,
            totalAbsorbedSeconds: 0, totalPropagatedReturnDelaySeconds: 0, crossRegionSpilloverSeconds: 0, unplannedOvertakeCount: 0
        ))
        for outcome in report.trains {
            XCTAssertTrue(outcome.stations.allSatisfy { $0.arrivalDelaySeconds == 0 && $0.departureDelaySeconds == 0 }, outcome.trainID)
            XCTAssertNil(outcome.recoveryStationID)
            XCTAssertFalse(outcome.wasDelayed)
        }
        XCTAssertEqual(report.overtakes.map(\.stationID), ["hamamatsu", "hamamatsu", "himeji"], "only the planned ones")
        XCTAssertTrue(report.overtakes.allSatisfy { $0.wasPlanned && $0.heldExtraDelaySeconds == 0 })
        XCTAssertNil(Engine.validateInputs(stations: Self.stations, trains: Self.trains, initialDelays: []))
    }

    func testTheSameInputsGiveTheSameReportInAnyOrder() throws {
        let delays = Self.kodamaLateAtTokyo + [DelayInjection(trainID: "nozomi-1", stationID: "nagoya", extraSeconds: 300)]
        let first = try cascade(delays)
        XCTAssertEqual(try cascade(delays), first, "twice")
        XCTAssertEqual(try cascade(Array(delays.reversed()), trains: Array(Self.trains.reversed())), first, "trains and delays reversed")
        XCTAssertEqual(try cascade(delays, trains: [Self.trains[2], Self.trains[0], Self.trains[3], Self.trains[1]]), first, "shuffled")
        XCTAssertEqual(first.summary.maximumDelaySeconds, 630)
        XCTAssertEqual(first.summary.totalPropagatedReturnDelaySeconds, 150)
    }

    // MARK: Refused inputs

    private func refusal(
        stations: [CorridorDispatchStation] = MultiRegionDelayRecoveryTests.stations,
        trains: [ScheduledTrainLeg] = MultiRegionDelayRecoveryTests.trains, delays: [DelayInjection] = [],
        headway: Int64 = 180, clearance: Int64 = 60
    ) -> DelayDispatchInputError? {
        let found = Engine.validateInputs(
            stations: stations, trains: trains, initialDelays: delays, minHeadwaySeconds: headway, overtakeClearanceSeconds: clearance
        )
        XCTAssertThrowsError(try Engine.simulateCorridorCascade(
            stations: stations, trains: trains, initialDelays: delays, minHeadwaySeconds: headway, overtakeClearanceSeconds: clearance
        )) { error in
            XCTAssertEqual(error as? DelayDispatchInputError, found, "the run throws what validation finds")
        }
        return found
    }

    func testBadSettingsAndStationsAreRefused() {
        XCTAssertEqual(refusal(headway: 0), .headwayOutOfRange(0))
        XCTAssertEqual(refusal(headway: -180), .headwayOutOfRange(-180))
        XCTAssertEqual(refusal(headway: 3601), .headwayOutOfRange(3601))
        XCTAssertEqual(refusal(clearance: -1), .clearanceOutOfRange(-1))
        XCTAssertEqual(refusal(stations: [Self.stations[0]]), .corridorTooShort)
        XCTAssertEqual(refusal(stations: Self.stations + [Self.stations[0]]), .duplicateStationID("tokyo"))

        var stations = Self.stations
        stations[2].passingCapability = .sideSiding(passingTracks: 0)
        XCTAssertEqual(refusal(stations: stations), .stationOutOfShape(stationID: "hamamatsu"))
        stations = Self.stations
        stations[3].minimumDwellSeconds = -1
        XCTAssertEqual(refusal(stations: stations), .stationOutOfShape(stationID: "nagoya"))
        stations = Self.stations
        stations[1].portalToNextID = nil
        XCTAssertEqual(refusal(stations: stations), .regionChangeWithoutPortal(stationID: "atami"))
        stations[1].portalToNextID = "portal-nowhere"
        XCTAssertEqual(refusal(stations: stations), .unknownPortal(stationID: "atami", portalID: "portal-nowhere"))
        stations[1].portalToNextID = "portal-kanmon"
        XCTAssertEqual(refusal(stations: stations), .portalDoesNotJoin(stationID: "atami", portalID: "portal-kanmon"))
        stations = Self.stations
        stations[0].portalToNextID = "portal-tokaido-east"
        XCTAssertEqual(refusal(stations: stations), .portalDoesNotJoin(stationID: "tokyo", portalID: "portal-tokaido-east"), "Tokyo to Atami stays in one region")
        stations = Self.stations
        stations[10].portalToNextID = "portal-kanmon"
        XCTAssertEqual(refusal(stations: stations), .portalPastLastStation(stationID: "hakata"))
    }

    func testBadTrainsAndDelaysAreRefused() {
        XCTAssertEqual(refusal(trains: Self.trains + [Self.trains[0]]), .duplicateTrainID("kodama-701"))

        var trains = Self.trains
        trains[0].calls = [trains[0].calls[0]]
        XCTAssertEqual(refusal(trains: trains), .trainOutOfShape(trainID: "kodama-701"))
        trains = Self.trains
        trains[0].calls[1].stationID = "kyoto"
        XCTAssertEqual(refusal(trains: trains), .unknownStation(trainID: "kodama-701", stationID: "kyoto"))
        trains = Self.trains
        trains[0].calls.remove(at: 1)
        XCTAssertEqual(refusal(trains: trains), .callsNotInCorridorOrder(trainID: "kodama-701"))
        trains = Self.trains
        trains[0].calls[1].departureSeconds = 24200
        XCTAssertEqual(refusal(trains: trains), .timesOutOfOrder(trainID: "kodama-701", stationID: "atami"))
        trains = Self.trains
        trains[1].calls[1].departureSeconds = 24960
        XCTAssertEqual(refusal(trains: trains), .timesOutOfOrder(trainID: "nozomi-1", stationID: "atami"), "a pass with a stop's times")
        trains = Self.trains
        trains[0].calls[0].recoveryAllowanceSeconds = 2700
        XCTAssertEqual(refusal(trains: trains), .timesOutOfOrder(trainID: "kodama-701", stationID: "tokyo"), "recovery time as long as the run")
        trains = Self.trains
        trains[0].turnaround = TurnaroundPolicy(scheduledTurnaroundSeconds: 600, minTurnaroundSeconds: 720)
        XCTAssertEqual(refusal(trains: trains), .trainOutOfShape(trainID: "kodama-701"), "a turnaround shorter than its minimum")

        XCTAssertEqual(refusal(delays: [DelayInjection(trainID: "sakura-541", stationID: "tokyo", extraSeconds: 60)]), .unknownInjectionTrain(trainID: "sakura-541"))
        XCTAssertEqual(refusal(delays: [DelayInjection(trainID: "kodama-701", stationID: "hakata", extraSeconds: 60)]), .injectionOffRoute(trainID: "kodama-701", stationID: "hakata"))
        XCTAssertEqual(refusal(delays: [DelayInjection(trainID: "kodama-701", stationID: "tokyo", extraSeconds: 0)]), .injectionOutOfRange(trainID: "kodama-701", stationID: "tokyo"))
        XCTAssertEqual(refusal(delays: [DelayInjection(trainID: "kodama-701", stationID: "tokyo", extraSeconds: 86401)]), .injectionOutOfRange(trainID: "kodama-701", stationID: "tokyo"))
        XCTAssertEqual(refusal(delays: Self.kodamaLateAtTokyo + Self.kodamaLateAtTokyo), .duplicateInjection(trainID: "kodama-701", stationID: "tokyo"))
    }

    func testATimetableThatCannotRunOnTimeIsRefused() {
        // Without Hamamatsu's loop Nozomi 1 cannot pass the Kodama there as
        // timetabled: it follows it, and passes it at Maibara instead,
        // holding it there.
        var stations = Self.stations
        stations[2].passingCapability = .none
        XCTAssertEqual(refusal(stations: stations), .timetableNotRunnable(trainID: "kodama-701", stationID: "maibara"))
        XCTAssertEqual(refusal(headway: 600), .timetableNotRunnable(trainID: "kodama-701", stationID: "hamamatsu"))
    }

    // MARK: Codable

    private func roundTrip<T: Codable & Equatable>(_ value: T, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(value)
        XCTAssertEqual(try JSONDecoder().decode(T.self, from: data), value, file: file, line: line)
        XCTAssertEqual(try encoder.encode(JSONDecoder().decode(T.self, from: data)), data, "the same bytes again", file: file, line: line)
    }

    func testEverythingReadsBackWhatItWrote() throws {
        try roundTrip(Self.stations)
        try roundTrip(Self.trains)
        try roundTrip(Self.kodamaHeldAtShinKobe)
        try roundTrip(DispatchPriorityTier.allCases)
        try roundTrip(try cascade(Self.kodamaLateAtTokyo))
        try roundTrip(try cascade(Self.kodamaHeldAtShinKobe))
        try roundTrip(Engine.computeTurnaroundRecovery(arrivalDelaySeconds: 600, policy: .shinkansenTerminal(scheduledTurnaroundSeconds: 900)))
    }

    func testAPassingLoopIsCodedByItsKind() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(StationPassingCapability.none), as: UTF8.self), #"{"kind":"none"}"#)
        XCTAssertEqual(
            String(decoding: try encoder.encode(StationPassingCapability.sideSiding(passingTracks: 2)), as: UTF8.self),
            #"{"kind":"sideSiding","passingTracks":2}"#
        )
        XCTAssertEqual(String(decoding: try encoder.encode(DispatchPriorityTier.shinkansenSuperExpress), as: UTF8.self), #""shinkansenSuperExpress""#)
        for bad in [#"{"kind":"sideSiding","passingTracks":0}"#, #"{"kind":"sideSiding","passingTracks":17}"#, #"{"kind":"sideSiding"}"#, #"{"kind":"loop"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(StationPassingCapability.self, from: Data(bad.utf8)), bad)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(DispatchPriorityTier.self, from: Data(#""bullet""#.utf8)))
    }
}
