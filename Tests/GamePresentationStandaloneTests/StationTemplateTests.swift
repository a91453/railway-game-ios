import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1206: prebuilt 1-, 2- and 4-track straight station templates,
/// 2-track island/side switching, per-end crossover toggles, large-expense
/// warning and trilingual copy.
@MainActor
final class StationTemplateTests: XCTestCase {
    private func straightLine(double: Bool, balance: Money = 100_000_000) throws -> GameSession {
        let world = try makeWorld(width: 40_960, height: 20_480, balance: balance, speed: .paused)
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.networkBuildsDouble = double
        session.tapNetwork(at: PlanPoint(x: 2_048, y: 10_240), reach: 16)
        session.tapNetwork(at: PlanPoint(x: 34_816, y: 10_240), reach: 16)
        session.buildNetworkTrack()
        XCTAssertEqual(session.message?.kind, .success, session.message?.text ?? "")
        session.setNetworkMode(.platform)
        return session
    }

    func testTemplatesApplyMatchingLayoutAndDefaultCars() throws {
        let double = try straightLine(double: true)
        double.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)

        double.applyStationTemplate(.fourTracks)
        XCTAssertEqual(double.stationLayout, .doubleTwoIslands)
        XCTAssertEqual(double.selectedStationTemplate, .fourTracks)
        XCTAssertEqual(double.platformCars, 8)
        XCTAssertFalse(double.showsTwoTrackStylePicker)
        XCTAssertTrue(double.showsStationCrossoverControls)

        double.applyStationTemplate(.twoTracks)
        XCTAssertEqual(double.stationLayout, .doubleIsland)
        XCTAssertEqual(double.selectedStationTemplate, .twoTracks)
        XCTAssertEqual(double.platformCars, 6)
        XCTAssertTrue(double.showsTwoTrackStylePicker)
        XCTAssertTrue(double.showsStationCrossoverControls)

        double.setStationTwoTrackStyle(.side)
        XCTAssertEqual(double.stationLayout, .doubleSide)
        XCTAssertEqual(double.stationTwoTrackStyle, .side)

        let single = try straightLine(double: false)
        single.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)
        single.applyStationTemplate(.oneTrack)
        XCTAssertEqual(single.stationLayout, .singleSide)
        XCTAssertEqual(single.platformCars, 4)
        XCTAssertFalse(single.showsStationCrossoverControls)

        single.applyStationTemplate(.twoTracks)
        XCTAssertEqual(single.stationLayout, .singleIsland)
        XCTAssertEqual(single.platformCars, 6)
        XCTAssertFalse(single.showsTwoTrackStylePicker)
        XCTAssertFalse(single.showsStationCrossoverControls)
    }

    func testTemplateCardsReportFitStatusOnSingleAndDoubleTrack() throws {
        let single = try straightLine(double: false)
        // Before tapping track, all three cards can be pre-selected.
        XCTAssertEqual(single.stationTemplateCards.map(\.fits), [true, true, true])

        single.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)
        XCTAssertEqual(single.stationTemplateCards.map(\.fits), [true, true, false])
        XCTAssertEqual(single.stationTemplateCards[2].unfitReason, "Needs double track")

        let double = try straightLine(double: true)
        double.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)
        XCTAssertEqual(double.stationTemplateCards.map(\.fits), [false, true, true])
        XCTAssertEqual(double.stationTemplateCards[0].unfitReason, "This track is double")
    }

    func testPerEndCrossoversToggleOnTwoTrackSideAndFourTrackTemplates() throws {
        // 2-track side platforms on double track.
        let sideBoth = try straightLine(double: true)
        sideBoth.stationLayout = .doubleSide
        sideBoth.platformCars = 4
        sideBoth.stationTemplateCrossovers = .both
        sideBoth.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)
        XCTAssertEqual(sideBoth.networkPlatformCrossoverCount, 2)

        sideBoth.toggleStationCrossoverStart()
        XCTAssertEqual(sideBoth.stationTemplateCrossovers, StationTemplateCrossovers(start: false, end: true))
        XCTAssertEqual(sideBoth.networkPlatformCrossoverCount, 1)

        sideBoth.toggleStationCrossoverEnd()
        XCTAssertEqual(sideBoth.stationTemplateCrossovers, .none)
        XCTAssertEqual(sideBoth.networkPlatformCrossoverCount, 0)

        // 4-track overtaking template plans crossovers beyond the island turnouts.
        let four = try straightLine(double: true)
        four.applyStationTemplate(.fourTracks, applyDefaultLength: false)
        four.platformCars = 4
        four.tapNetwork(at: PlanPoint(x: 18_432, y: 10_240), reach: 64)
        four.stationName = "Overtake"
        guard case .success(let draft) = four.networkPlatformDraft(),
              case .success(let planBoth) = four.stationLayoutPlan(.doubleTwoIslands, platform: draft.addition, crossovers: .both),
              case .success(let planOne) = four.stationLayoutPlan(.doubleTwoIslands, platform: draft.addition, crossovers: StationTemplateCrossovers(start: true, end: false)),
              case .success(let planNone) = four.stationLayoutPlan(.doubleTwoIslands, platform: draft.addition, crossovers: .none) else {
            return XCTFail("expected 4-track station plans")
        }
        XCTAssertEqual(planBoth.crossovers.count, 2)
        XCTAssertEqual(planOne.crossovers.count, 1)
        XCTAssertEqual(planNone.crossovers.count, 0)

        // Command log round-trip keeps the layout crossovers intact.
        let command = PlayerCommand.buildStationLayout(planBoth)
        let decoded = try JSONDecoder().decode(PlayerCommand.self, from: JSONEncoder().encode(command))
        XCTAssertEqual(decoded, command)

        // Building applies all 4 platforms and both crossovers cleanly.
        four.stationTemplateCrossovers = .both
        four.addNetworkPlatform()
        XCTAssertEqual(four.message?.kind, .success, four.message?.text ?? "")
        let station = try XCTUnwrap(four.world.stations.first { $0.name == "Overtake" })
        XCTAssertEqual(four.world.trackPlatforms(of: station.id).count, 4)
        XCTAssertEqual(four.world.network.nodes.filter { $0.ends.count == 1 }.count, 4)
    }

    func testLargeExpenseWarningTriggersAboveHalfOfCash() throws {
        var managedWorld = try makeWorld(width: 40_960, height: 20_480, balance: 1_000_000, speed: .paused)
        managedWorld.setEconomyMode(.management)
        let managed = GameSession(world: managedWorld)
        let cash = managed.world.economy.balance.amount
        XCTAssertNil(managed.stationTemplateCostWarning(for: Money(cash * 40 / 100)))
        XCTAssertNil(managed.stationTemplateCostWarning(for: Money(cash / 2)))
        let warning = managed.stationTemplateCostWarning(for: Money(cash * 62 / 100))
        XCTAssertEqual(warning, "Large expense: uses 62% of your cash.")

        var freeWorld = managedWorld
        freeWorld.setEconomyMode(.free)
        let free = GameSession(world: freeWorld)
        XCTAssertNil(free.stationTemplateCostWarning(for: Money(cash * 62 / 100)))
    }

    func testTemplatesAndHelpEntryHaveTrilingualCopy() throws {
        for template in StationTemplate.allCases {
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                XCTAssertFalse(template.badge(in: language).isEmpty)
                XCTAssertFalse(template.title(in: language).isEmpty)
                XCTAssertFalse(template.subtitle(doubleTrack: true, twoTrackStyle: .island, in: language).isEmpty)
            }
            XCTAssertNotEqual(template.badge(in: .japanese), template.badge(in: .english))
            XCTAssertNotEqual(template.title(in: .japanese), template.title(in: .english))
        }
        let entry = try XCTUnwrap(HelpGuide.entries.first { $0.id == "stationTemplates" })
        XCTAssertTrue(HelpGuide.entries(matching: "車站模板").contains(entry))
        XCTAssertTrue(HelpGuide.entries(matching: "station template").contains(entry))
        XCTAssertNotEqual(entry.question(in: .japanese), entry.question(in: .english))
        XCTAssertNotEqual(entry.answer(in: .japanese), entry.answer(in: .english))
    }
}
