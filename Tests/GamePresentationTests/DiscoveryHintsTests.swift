@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1890: the one-time line about trains' appearances on a line's
/// page (``TrainAppearanceHint``).
@MainActor
final class DiscoveryHintsTests: XCTestCase {
    /// Shown for one of the 32 cases alone.
    func testItShowsOnlyWhenEverythingFits() {
        for bits in 0..<32 {
            func bit(_ n: Int) -> Bool { bits >> n & 1 == 1 }
            let shows = TrainAppearanceHint.shows(
                seen: bit(0), offersRow: bit(1), wearsBoughtLook: bit(2), lessonRuns: bit(3), isAutomatedTest: bit(4)
            )
            XCTAssertEqual(shows, bits == 0b00110, "\(bits)")
        }
    }

    /// A company with a line of its own and one more, which `buying` a real
    /// line's name makes the bought one.
    private func company(buying real: String? = nil) throws -> (session: GameSession, own: LineID) {
        let track = TestLine(tiles: 9, row: 1)
        var world = try makeWorld(width: 9_216, height: 4_096, balance: 100_000_000, speed: .normal)
        try track.build(in: &world)
        let stops = try [("Alpha", 1), ("Beta", 3), ("Gamma", 5), ("Delta", 7)].map {
            try track.buildStation(named: $0.0, beside: $0.1, at: 0, in: &world)
        }
        let own = try world.createLine(named: "Own", stops: [stops[0], stops[1]]).id
        let other = try world.createLine(named: "Other", stops: [stops[2], stops[3]]).id
        if let real {
            world.acquisitions.append(LineAcquisition(realLine: real, line: other, day: 0, value: .zero))
        }
        return (GameSession(world: world, language: .traditionalChinese), own)
    }

    /// The real line the appearance `id` comes with.
    private func realLine(of id: String) throws -> String {
        let option = try XCTUnwrap(TrainAppearanceOverrideRegistry.catalog.first { $0.id == id })
        return option.sourceRealLineID
    }

    /// Nothing before a real line is bought, whatever the map unlock has
    /// opened: the player is never pointed at something to pay for.
    func testNothingBeforeARealLineIsBought() throws {
        let (session, own) = try company()
        for access in [TrainAppearanceEntitlementContext.freeStarter(.taiwan), .allRegionsUnlocked()] {
            session.setTrainAppearanceAccess(access, region: .taiwan)
            XCTAssertTrue(session.offersTrainAppearance(on: own), "the row is there")
            XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: false))
        }
    }

    func testItShowsOnceABoughtLinesLookCanBeWorn() throws {
        let (session, own) = try company(buying: realLine(of: "tw.metro.c341"))
        session.setTrainAppearanceAccess(.freeStarter(.taiwan), region: .taiwan)
        XCTAssertTrue(session.showsTrainAppearanceHint(on: own, seen: false))
        XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: true), "once")
        XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: false, isAutomatedTest: true))
        let bought = try XCTUnwrap(session.world.acquisitions.first?.line)
        XCTAssertFalse(session.showsTrainAppearanceHint(on: bought, seen: false), "a bought line keeps its own trains")

        session.setTrainAppearanceAccess(.freeStarter(.kansai), region: .taiwan)
        XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: false), "every look is locked")
    }

    /// A bought line with no look of its own in the list: the map unlock
    /// opens others', but the hint speaks of the bought line's.
    func testNotForABoughtLineWithNoLookToGive() throws {
        let (session, own) = try company(buying: "test:NO-SUCH-LINE")
        session.setTrainAppearanceAccess(.allRegionsUnlocked(), region: .taiwan)
        XCTAssertFalse(try XCTUnwrap(session.trainAppearanceMenu(for: own)).availableOptions.isEmpty)
        XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: false))
    }

    func testNotInTheTutorial() throws {
        let (session, own) = try company(buying: realLine(of: "tw.metro.c341"))
        session.setTrainAppearanceAccess(.freeStarter(.taiwan), region: .taiwan)
        session.startTutorial()
        XCTAssertNotNil(session.tutorial)
        XCTAssertFalse(session.showsTrainAppearanceHint(on: own, seen: false))
    }

    func testItsWordsAndItsKey() {
        XCTAssertEqual(Set([DisplayLanguage.english, .traditionalChinese, .japanese].map(TrainAppearanceHint.text)).count, 3)
        XCTAssertEqual(TrainAppearanceHint.seenKey, "hints.trainAppearance.seen", "the device's key: changing it shows the line again to everyone")
    }
}
