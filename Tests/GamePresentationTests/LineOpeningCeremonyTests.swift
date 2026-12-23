import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1044: a bought line's opening ceremony (``LineOpening``,
/// ``GameSession/noteLineOpenings()``).
@MainActor
final class LineOpeningCeremonyTests: XCTestCase {
    /// Advances `session` a few minutes at a time until its ceremony shows,
    /// for at most `days` game days; the minutes it took.
    private func advanceToOpening(_ session: GameSession, days: Int = 2) -> Int {
        var minutes = 0
        while session.lineOpening == nil, minutes < days * 24 * 60 {
            session.advance(ticks: 5)
            minutes += 5
        }
        return minutes
    }

    /// The Pingxi Line bought: nothing while its purchase card is open;
    /// once it is closed, its first train out holds the ceremony once: the
    /// banner, the bugle call, a line in the news log that goes to the
    /// line, the map over the line.
    func testABoughtLinesFirstTrainOutHoldsItsCeremonyOnce() throws {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        var heard: [SoundCue] = []
        session.playSound = { heard.append($0) }
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let id = try XCTUnwrap(session.lastLineAcquired?.line)

        session.advance(ticks: 24 * 60)
        XCTAssertNil(session.lineOpening, "it waits for the purchase card")
        XCTAssertFalse(heard.contains(.lineOpened))

        session.lastLineAcquired = nil
        session.dismissTrainArrival(all: true)
        _ = advanceToOpening(session)
        let opening = try XCTUnwrap(session.lineOpening, "its first train went out within two days")
        XCTAssertEqual(opening.line, id)
        XCTAssertEqual(opening.title(in: .traditionalChinese), "\(opening.name)通車")
        XCTAssertFalse(opening.from.isEmpty)
        XCTAssertFalse(opening.to.isEmpty)
        XCTAssertEqual(heard.filter { $0 == .lineOpened }.count, 1)
        let items = session.news.items.filter { $0.category == .opening }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.target, .line(id.rawValue))
        XCTAssertEqual(items.first?.text(in: .traditionalChinese), "\(opening.name)通車：首班車從\(opening.from)開往\(opening.to)。")
        XCTAssertNotNil(session.cameraRequest?.region, "the map looks over the line")

        session.dismissLineOpening()
        XCTAssertNil(session.lineOpening)
        session.advance(ticks: 24 * 60)
        XCTAssertNil(session.lineOpening, "once only")
        XCTAssertEqual(session.news.items.count { $0.category == .opening }, 1)
        XCTAssertEqual(heard.filter { $0 == .lineOpened }.count, 1)
    }

    /// "Go" on the banner selects the line and closes the banner.
    func testGoOnTheBannerSelectsTheLine() throws {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let id = try XCTUnwrap(session.lastLineAcquired?.line)
        session.lastLineAcquired = nil
        session.dismissTrainArrival(all: true)
        _ = advanceToOpening(session)
        XCTAssertNotNil(session.lineOpening)
        session.goToLineOpening()
        XCTAssertNil(session.lineOpening)
        XCTAssertEqual(session.selectedLineID, id)
    }

    /// A line removed before its first train went out waits no more.
    func testALineRemovedBeforeItOpensHasNoCeremony() throws {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let id = try XCTUnwrap(session.lastLineAcquired?.line)
        session.lastLineAcquired = nil
        session.dismissTrainArrival(all: true)
        session.selectLine(id)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: id))
        session.advance(ticks: 2 * 24 * 60)
        XCTAssertNil(session.lineOpening)
        XCTAssertTrue(session.awaitingOpenings.isEmpty)
        XCTAssertEqual(session.news.items.count { $0.category == .opening }, 0)
    }

    /// REVIEW-L39 P3-2: a line that opens while the player holds the
    /// train tool (which leaves the game running) has its banner and
    /// bugle call, and leaves the map where the player works.
    func testACeremonyLeavesTheMapWhileThePlayerBuilds() throws {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        session.lastLineAcquired = nil
        session.dismissTrainArrival(all: true)
        session.selectTool(.train)
        XCTAssertFalse(session.tool.pausesGame)
        session.cameraRequest = nil
        _ = advanceToOpening(session)
        XCTAssertNotNil(session.lineOpening, "the banner")
        XCTAssertNil(session.cameraRequest?.region, "the map stays")
    }

    // MARK: - Decision 1890: "Watch in 3D"

    private static let stages: [MapStage] = [.scene3D] + MapStage.Reason.allCases.map { .flat($0) }

    /// Offered with the first opening since the game was opened, on the 2D
    /// map the player chose; nowhere without 3D, nor over the 3D map.
    func testTheBannerOffers3DOnlyWhereThePlayerChose2D() throws {
        let session = try RealLineAcquisitionTests.game(round: "PINGXI")
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == "PINGXI" }, "on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        session.lastLineAcquired = nil
        session.dismissTrainArrival(all: true)
        _ = advanceToOpening(session)
        let opening = try XCTUnwrap(session.lineOpening)
        XCTAssertTrue(opening.isFirstOfSession)
        XCTAssertEqual(Self.stages.filter { opening.offers3DView(stage: $0, isMap3DOpen: false) }, [.scene3D, .flat(.playerPrefers2D)])
        XCTAssertEqual(Self.stages.filter { opening.offers3DView(stage: $0, isMap3DOpen: true) }, [], "in 3D already")

        // The next opening of the session has the plain banner.
        session.dismissLineOpening()
        session.holdCeremony(opening)
        let second = try XCTUnwrap(session.lineOpening)
        XCTAssertFalse(second.isFirstOfSession)
        XCTAssertEqual(Self.stages.filter { second.offers3DView(stage: $0, isMap3DOpen: false) }, [])

        // The button follows the train that opened the line.
        XCTAssertEqual(session.watchLineOpeningIn3D(), opening.train)
        XCTAssertNil(session.lineOpening, "the banner closes")
        XCTAssertEqual(session.followedTrain?.id, opening.train)
        XCTAssertEqual(session.world.line(id: opening.line)?.assignedTrains.contains(opening.train), true)
        XCTAssertNil(session.watchLineOpeningIn3D(), "nothing without a banner")
    }

    func testTheButtonsWords() {
        XCTAssertEqual(LineOpening.view3DText(in: .traditionalChinese), "在 3D 看")
        for words in [LineOpening.view3DText, LineOpening.view3DHint] {
            XCTAssertEqual(Set([DisplayLanguage.english, .traditionalChinese, .japanese].map(words)).count, 3)
        }
    }
}
