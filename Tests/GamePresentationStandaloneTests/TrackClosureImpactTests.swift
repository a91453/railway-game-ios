import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1097 (`REF-TRIP-IMPACT-ANALYSIS`): pure, deterministic analysis of
/// direct line disruption, rail detour paths, cross-line interchange impact,
/// ridership estimation, and trilingual player-facing summaries when closing track.
final class TrackClosureImpactTests: XCTestCase {
    private static let bannedTerms = [
        "舊版", "old website", "earlier version", "previous version", "legacy site",
    ]

    // MARK: - Helpers

    /// Builds a realistic single-track corridor (~1 km station spacing, well beyond
    /// the 450 m walking transfer radius): A --(edgeAB)-- B --(edgeBC)-- C.
    private func makeSingleCorridorWorld() throws -> (
        world: GameWorld,
        stationA: StationID,
        stationB: StationID,
        stationC: StationID,
        edgeAB: TrackEdgeID,
        edgeBC: TrackEdgeID,
        mainLine: LineID
    ) {
        var world = try makeWorld(width: 220_000, height: 120_000, balance: 5_000_000)
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 40_000))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 70_000, y: 40_000))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 140_000, y: 40_000))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 210_000, y: 40_000))

        let edgeA = try world.buildTrackEdge(from: n0, to: n1)
        let edgeAB = try world.buildTrackEdge(from: n1, to: n2)
        let edgeBC = try world.buildTrackEdge(from: n2, to: n3)

        let stationA = try world.buildStation(named: "Alpha", at: PlanPoint(x: 30_000, y: 40_512)).id
        let stationB = try world.buildStation(named: "Beta", at: PlanPoint(x: 100_000, y: 40_512)).id
        let stationC = try world.buildStation(named: "Gamma", at: PlanPoint(x: 170_000, y: 40_512)).id

        try world.addTrackPlatform(stationA, on: edgeA, from: 18_000, to: 22_000)
        try world.addTrackPlatform(stationB, on: edgeAB, from: 28_000, to: 32_000)
        try world.addTrackPlatform(stationC, on: edgeBC, from: 28_000, to: 32_000)

        try world.setStationDemand(stationA, to: StationDemand(kind: .residential, dailyTrips: 1_200))
        try world.setStationDemand(stationB, to: StationDemand(kind: .office, dailyTrips: 1_200))
        try world.setStationDemand(stationC, to: StationDemand(kind: .shopping, dailyTrips: 1_200))

        let mainLine = try world.createLine(named: "Main Line", stops: [stationA, stationB, stationC]).id
        return (world, stationA, stationB, stationC, edgeAB, edgeBC, mainLine)
    }

    // MARK: - 1. Single-Corridor Closure with No Detour

    func testSingleCorridorClosureHasHighSeverityAndStrandedWarning() throws {
        let (world, stationA, stationB, _, edgeAB, _, mainLine) = try makeSingleCorridorWorld()

        let impact = world.trackClosureImpact(of: edgeAB)

        XCTAssertEqual(impact.severity, .high)
        XCTAssertFalse(impact.detourAvailable)
        XCTAssertEqual(impact.strandedLines, [mainLine])
        XCTAssertTrue(impact.suggestedDetourLines.isEmpty)
        XCTAssertEqual(impact.affectedLines.count, 1)
        XCTAssertEqual(impact.affectedLines[0].id, mainLine)
        XCTAssertEqual(impact.affectedLines[0].status, .stranded)
        XCTAssertFalse(impact.affectedLines[0].brokenStopPairs.isEmpty)
        XCTAssertTrue(
            impact.affectedLines[0].brokenStopPairs.contains {
                ($0.from == stationA && $0.to == stationB) || ($0.from == stationB && $0.to == stationA)
            },
            "closing edgeAB should break the Alpha-Beta link"
        )
        XCTAssertGreaterThanOrEqual(impact.impactedStationPairs, 2)
        XCTAssertGreaterThan(impact.estimatedDailyPassengers, 0)

        // Determinism: running the analysis twice produces identical output.
        XCTAssertEqual(impact, world.trackClosureImpact(of: edgeAB))
    }

    // MARK: - 2. Parallel / Loop Line Detour

    func testParallelLoopLineProvidesValidDetourWithModerateSeverity() throws {
        // Upper corridor (Mountain Line): North Hub --(eAB)-- Mountain Town --(eBC)-- South Hub
        // Lower loop (Coast Line):        North Coast -- Coast Town -- South Coast
        // Linked at both ends via TransferGroups (like parallel rail systems sharing hub complexes).
        var world = try makeWorld(width: 240_000, height: 140_000, balance: 5_000_000)

        // Upper track: straight along y = 40_000.
        let u0 = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 40_000))
        let u1 = try world.buildTrackNode(at: WorldCoordinate(x: 70_000, y: 40_000))
        let u2 = try world.buildTrackNode(at: WorldCoordinate(x: 150_000, y: 40_000))
        let u3 = try world.buildTrackNode(at: WorldCoordinate(x: 220_000, y: 40_000))
        let eA = try world.buildTrackEdge(from: u0, to: u1)
        let eAB = try world.buildTrackEdge(from: u1, to: u2)
        let eBC = try world.buildTrackEdge(from: u2, to: u3)

        // Lower track (independent corridor for Coast Line): straight along y = 100_000.
        let l0 = try world.buildTrackNode(at: WorldCoordinate(x: 10_000, y: 100_000))
        let l1 = try world.buildTrackNode(at: WorldCoordinate(x: 70_000, y: 100_000))
        let l2 = try world.buildTrackNode(at: WorldCoordinate(x: 150_000, y: 100_000))
        let l3 = try world.buildTrackNode(at: WorldCoordinate(x: 220_000, y: 100_000))
        let lA = try world.buildTrackEdge(from: l0, to: l1)
        let lD = try world.buildTrackEdge(from: l1, to: l2)
        let lC = try world.buildTrackEdge(from: l2, to: l3)

        let northHub = try world.buildStation(named: "North Hub", at: PlanPoint(x: 40_000, y: 40_512)).id
        let southHub = try world.buildStation(named: "South Hub", at: PlanPoint(x: 185_000, y: 40_512)).id
        let northCoast = try world.buildStation(named: "North Coast", at: PlanPoint(x: 40_000, y: 100_512)).id
        let coastTown = try world.buildStation(named: "Coast Town", at: PlanPoint(x: 110_000, y: 100_512)).id
        let southCoast = try world.buildStation(named: "South Coast", at: PlanPoint(x: 185_000, y: 100_512)).id

        try world.addTrackPlatform(northHub, on: eA, from: 20_000, to: 26_000)
        try world.addTrackPlatform(southHub, on: eBC, from: 25_000, to: 31_000)
        try world.addTrackPlatform(northCoast, on: lA, from: 20_000, to: 26_000)
        try world.addTrackPlatform(coastTown, on: lD, from: 35_000, to: 41_000)
        try world.addTrackPlatform(southCoast, on: lC, from: 25_000, to: 31_000)

        try world.linkTransfer(northHub, northCoast)
        try world.linkTransfer(southHub, southCoast)

        try world.setStationDemand(northHub, to: StationDemand(kind: .residential, dailyTrips: 1_500))
        try world.setStationDemand(southHub, to: StationDemand(kind: .office, dailyTrips: 1_500))
        try world.setStationDemand(coastTown, to: StationDemand(kind: .shopping, dailyTrips: 800))

        // Mountain Line goes North Hub -> South Hub along the upper track (eA -> eAB -> eBC).
        let mountainLine = try world.createLine(named: "Mountain Line", stops: [northHub, southHub]).id
        // Coast Line goes North Coast -> Coast Town -> South Coast along the lower track.
        let coastLine = try world.createLine(named: "Coast Line", stops: [northCoast, coastTown, southCoast]).id

        // Close upper mid-corridor edge `eAB`: Mountain Line is broken, Coast Line provides detour!
        let impact = world.trackClosureImpact(of: eAB)

        XCTAssertEqual(impact.severity, .moderate, "detour line should lower severity from high to moderate")
        XCTAssertTrue(impact.detourAvailable)
        XCTAssertTrue(impact.strandedLines.isEmpty)
        XCTAssertEqual(impact.suggestedDetourLines, [coastLine])
        XCTAssertEqual(impact.suggestedDetourLineNames, ["Coast Line"])
        XCTAssertGreaterThanOrEqual(impact.detourHopDelta, 1, "detour via Coast Town adds at least 1 stop")
        XCTAssertEqual(impact.affectedLines.map(\.id), [mountainLine])
        if case .detoured(let detourLines, let extraHops, _) = impact.affectedLines[0].status {
            XCTAssertEqual(detourLines, [coastLine])
            XCTAssertGreaterThanOrEqual(extraHops, 1)
        } else {
            XCTFail("expected Mountain Line to be .detoured, got \(impact.affectedLines[0].status)")
        }
        XCTAssertGreaterThan(impact.estimatedDailyPassengers, 0)
        XCTAssertGreaterThanOrEqual(impact.impactedStationPairs, 1)
    }

    // MARK: - 3. Double-Track Parallel Reroute (Low Severity)

    func testDoubleTrackSingleSideClosureReroutesOnOwnTrackWithLowSeverity() throws {
        // Two parallel tracks joining at switches between Station A and Station B.
        var world = try makeWorld(width: 24_576, height: 12_288, balance: 2_000_000)
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 6_144))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 6_144, y: 6_144))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 16_384, y: 6_144))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 22_528, y: 6_144))

        let eWest = try world.buildTrackEdge(from: n0, to: n1)
        let eStraight = try world.buildTrackEdge(from: n1, to: n2)
        let eEast = try world.buildTrackEdge(from: n2, to: n3)

        // Parallel loop track between switches n1 and n2 using smooth horizontal tangents.
        let p1 = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: 5_120))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 13_312, y: 5_120))
        _ = try world.buildTrackEdge(
            from: n1, to: p1,
            curve: .cubic(PlanPoint(x: 7_680, y: 6_144), PlanPoint(x: 7_680, y: 5_120))
        )
        _ = try world.buildTrackEdge(from: p1, to: p2)
        _ = try world.buildTrackEdge(
            from: p2, to: n2,
            curve: .cubic(PlanPoint(x: 14_848, y: 5_120), PlanPoint(x: 14_848, y: 6_144))
        )

        let stationA = try world.buildStation(named: "West", at: PlanPoint(x: 3_584, y: 6_656)).id
        let stationB = try world.buildStation(named: "East", at: PlanPoint(x: 19_456, y: 6_656)).id
        try world.addTrackPlatform(stationA, on: eWest, from: 1_024, to: 4_096)
        try world.addTrackPlatform(stationB, on: eEast, from: 1_024, to: 4_096)

        let line = try world.createLine(named: "Express", stops: [stationA, stationB]).id

        let impact = world.trackClosureImpact(of: eStraight)
        XCTAssertEqual(impact.severity, .low)
        XCTAssertTrue(impact.detourAvailable)
        XCTAssertTrue(impact.strandedLines.isEmpty)
        XCTAssertEqual(impact.affectedLines.map(\.id), [line])
        if case .reroutedOnOwnTrack = impact.affectedLines[0].status {
            // Expected!
        } else {
            XCTFail("expected Express to reroute on its parallel track, got \(impact.affectedLines[0].status)")
        }
        XCTAssertEqual(impact.impactedStationPairs, 0)
    }

    // MARK: - 4. Cross-Line Interchange Impact Detection

    func testCrossLineInterchangeImpactDetectedWhenBranchTransfersAtSeveredCorridor() throws {
        var (world, _, _, stationC, edgeAB, _, mainLine) = try makeSingleCorridorWorld()

        // Build a branch line departing from Gamma (interchange station) to Delta (~1 km south).
        let b0 = try world.buildTrackNode(at: WorldCoordinate(x: 170_000, y: 44_000))
        let b1 = try world.buildTrackNode(at: WorldCoordinate(x: 170_000, y: 112_000))
        let branchEdge = try world.buildTrackEdge(from: b0, to: b1)

        let stationCBranch = try world.buildStation(named: "Gamma Branch", at: PlanPoint(x: 170_512, y: 46_000)).id
        let stationD = try world.buildStation(named: "Delta", at: PlanPoint(x: 170_512, y: 108_000)).id
        try world.addTrackPlatform(stationCBranch, on: branchEdge, from: 1_000, to: 5_000)
        try world.addTrackPlatform(stationD, on: branchEdge, from: 60_000, to: 64_000)
        try world.setStationDemand(stationD, to: StationDemand(kind: .scenic, dailyTrips: 900))

        // Link Gamma and Gamma Branch into a transfer group (interchange complex).
        try world.linkTransfer(stationC, stationCBranch)
        let branchLine = try world.createLine(named: "Harbor Branch", stops: [stationCBranch, stationD]).id

        // Closing edgeAB on Main Line does not touch Harbor Branch's track, yet riders
        // transferring between Alpha and Delta via Gamma/Gamma Branch are stranded!
        let impact = world.trackClosureImpact(of: edgeAB)

        XCTAssertEqual(impact.severity, .high)
        XCTAssertEqual(impact.affectedLines.map(\.id), [mainLine])
        XCTAssertEqual(impact.crossLineImpacts.count, 1)
        XCTAssertEqual(impact.crossLineImpacts[0].id, branchLine)
        XCTAssertEqual(impact.crossLineImpacts[0].name, "Harbor Branch")
        XCTAssertEqual(impact.crossLineImpacts[0].interchangeStations, [stationCBranch])
        XCTAssertTrue(impact.crossLineImpacts[0].isStranded)

        // All three languages mention Harbor Branch in the cross-line summary.
        for lang in DisplayLanguage.allCases {
            let crossText = try XCTUnwrap(impact.crossLineSummary(in: lang))
            XCTAssertTrue(crossText.contains("Harbor Branch"), "missing branch name in \(lang): \(crossText)")
        }
    }

    // MARK: - 5. Session Hook Works Both Before and After Closing Track

    @MainActor
    func testSessionHookReportsImpactBeforeAndAfterClosingSelectedTrack() throws {
        let (world, _, _, _, edgeAB, _, mainLine) = try makeSingleCorridorWorld()
        let session = GameSession(world: world, language: .traditionalChinese)

        // Pick edgeAB on the map (midway between x=70_000 and x=140_000 at y=40_000).
        session.selectTool(.select)
        session.tapMap(at: PlanPoint(x: 105_000, y: 40_000), reach: 512)
        XCTAssertEqual(session.selectedTrackEdge, edgeAB)
        XCTAssertTrue(session.canCloseSelectedTrack)

        let previewImpact = try XCTUnwrap(session.selectedTrackClosureImpact)
        XCTAssertEqual(previewImpact.severity, .high)
        XCTAssertEqual(previewImpact.strandedLines, [mainLine])

        // Close the track and verify impact analysis still reflects the severed service.
        session.toggleSelectedTrackClosure()
        XCTAssertTrue(session.isSelectedTrackClosed)

        let activeImpact = try XCTUnwrap(session.selectedTrackClosureImpact)
        XCTAssertEqual(activeImpact.severity, .high)
        XCTAssertEqual(activeImpact.strandedLines, [mainLine])
        XCTAssertEqual(activeImpact.affectedLines.map(\.id), [mainLine])
    }

    // MARK: - 6. Unused Track Closure (Clear / Low Severity)

    func testUnusedTrackClosureIsLowSeverityWithZeroImpact() throws {
        var world = try makeWorld(width: 16_384, height: 8_192, balance: 1_000_000)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 8_192, y: 4_096))
        let siding = try world.buildTrackEdge(from: a, to: b)

        let impact = world.trackClosureImpact(of: siding)
        XCTAssertEqual(impact.severity, .low)
        XCTAssertTrue(impact.affectedLines.isEmpty)
        XCTAssertTrue(impact.strandedLines.isEmpty)
        XCTAssertTrue(impact.crossLineImpacts.isEmpty)
        XCTAssertEqual(impact.estimatedDailyPassengers, 0)
        XCTAssertEqual(impact.impactedStationPairs, 0)
        XCTAssertNil(impact.detourAdvice(in: .english))
        XCTAssertNil(impact.crossLineSummary(in: .english))
        XCTAssertNil(impact.metricsSummary(in: .english))
    }

    // MARK: - 7. Trilingual Summary Formatting & Zero Banned Terms

    func testTrilingualSummariesAreDistinctNaturalAndContainZeroBannedTerms() throws {
        let (world, _, _, _, edgeAB, _, _) = try makeSingleCorridorWorld()
        let strandedImpact = world.trackClosureImpact(of: edgeAB)

        let detourImpact = TrackClosureImpact(
            edges: [.edge(1)],
            severity: .moderate,
            affectedLines: [
                TrackClosureImpact.AffectedLine(
                    id: LineID(rawValue: 1),
                    name: "Mountain Line",
                    isFreight: false,
                    status: .detoured(detourLines: [LineID(rawValue: 2)], extraHops: 2, extraDistanceMetres: 4_500),
                    brokenStopPairs: []
                )
            ],
            strandedLines: [],
            detourAvailable: true,
            suggestedDetourLines: [LineID(rawValue: 2)],
            suggestedDetourLineNames: ["Coast Line"],
            detourHopDelta: 2,
            detourDistanceDeltaMetres: 4_500,
            crossLineImpacts: [
                TrackClosureImpact.CrossLineImpact(
                    id: LineID(rawValue: 3),
                    name: "Branch Line",
                    interchangeStations: [StationID(rawValue: 4)],
                    isStranded: false
                )
            ],
            estimatedDailyPassengers: 2_400,
            impactedStationPairs: 6
        )

        let emptyImpact = TrackClosureImpact.clear(edges: [.edge(9)])

        for impact in [strandedImpact, detourImpact, emptyImpact] {
            var summariesByLang: [DisplayLanguage: String] = [:]
            for lang in DisplayLanguage.allCases {
                let badge = impact.severity.badgeText(in: lang)
                let headline = impact.headline(in: lang)
                let advice = impact.detourAdvice(in: lang) ?? ""
                let cross = impact.crossLineSummary(in: lang) ?? ""
                let metrics = impact.metricsSummary(in: lang) ?? ""
                let full = impact.summary(in: lang)

                XCTAssertFalse(badge.isEmpty, "empty badge in \(lang)")
                XCTAssertFalse(headline.isEmpty, "empty headline in \(lang)")
                XCTAssertFalse(full.isEmpty, "empty summary in \(lang)")

                let combined = [badge, headline, advice, cross, metrics, full].joined(separator: " ").lowercased()
                for banned in Self.bannedTerms {
                    XCTAssertFalse(combined.contains(banned.lowercased()), "found banned term '\(banned)' in \(lang): \(combined)")
                }
                summariesByLang[lang] = "\(badge)|\(full)|\(advice)"
            }

            // All three languages produce distinct localized copy (no silent fallback to English for Japanese!).
            XCTAssertNotEqual(summariesByLang[.english], summariesByLang[.traditionalChinese])
            XCTAssertNotEqual(summariesByLang[.english], summariesByLang[.japanese])
            XCTAssertNotEqual(summariesByLang[.traditionalChinese], summariesByLang[.japanese])
        }

        // Verify detour metrics appear in all three languages.
        XCTAssertTrue(detourImpact.detourAdvice(in: .english)?.contains("Coast Line") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .english)?.contains("+2 stops") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .english)?.contains("+4.5 km") == true)

        XCTAssertTrue(detourImpact.detourAdvice(in: .traditionalChinese)?.contains("Coast Line") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .traditionalChinese)?.contains("多 2 站") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .traditionalChinese)?.contains("4.5 公里") == true)

        XCTAssertTrue(detourImpact.detourAdvice(in: .japanese)?.contains("Coast Line") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .japanese)?.contains("+2駅") == true)
        XCTAssertTrue(detourImpact.detourAdvice(in: .japanese)?.contains("+4.5 km") == true)
    }
}
